// DiskWake: the disk's answers are seen at once.
//
// How Apple's driver for NVMe disks works (IONVMeFamily 2.1.0, read in its machine code): the disk sends a message, and
// FilterInterruptRequest forbids it to send more (register INTMS) and wakes the driver's thread. The thread,
// HandleInterruptRequest, collects the finished requests, tells everybody who has waited for them, and only then allows
// messages again (register INTMC). If the disk finishes another request in between, it has to send its message as soon as
// it is allowed to. The Samsung PM9A1 in this Mac does not: such an answer lies in memory, and whoever asked for it waits
// until something else uses the disk. That happened to about one group of reads in seven, and took up to one second.
//
// This driver changes no code of Apple's. While it is on (debug.diskwake.on=1) it stands behind HandleInterruptRequest:
// when that has allowed messages again, it looks whether another answer has come in the meantime, and if so, has Apple's
// function collect it, too. An answer that comes just while the permission is on its way to the disk is found by looking
// again a little later. With debug.diskwake.on=0, or when it is unloaded, everything is as before.
//
// The queues of answers are only read, and only if Apple's code is the one that was studied. In another version of macOS
// Apple's own question (FilterInterruptRequest) is asked instead.
#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/IOWorkLoop.h>
#include <IOKit/IOEventSource.h>
#include <IOKit/IOInterruptEventSource.h>
#include <IOKit/IOFilterInterruptEventSource.h>
#include <IOKit/IODeviceMemory.h>
#include <libkern/c++/OSMetaClass.h>
#include <mach/kmod.h>
#include <sys/sysctl.h>
#include <sys/errno.h>
#include <stdarg.h>

extern "C" {
typedef struct thread_call *Call;
Call thread_call_allocate(void (*)(void *, void *), void *);
boolean_t thread_call_enter_delayed(Call, uint64_t), thread_call_cancel(Call), thread_call_free(Call), ml_set_interrupts_enabled(boolean_t);
unsigned pmap_find_phys(void *, uint64_t); extern void *kernel_pmap; int vsnprintf(char *, size_t, const char *, va_list);
extern const uint64_t loops[] __asm__("__ZTV10IOWorkLoop"), filters[] __asm__("__ZTV28IOFilterInterruptEventSource");   // how a work loop and a source of messages are recognised in memory
}
struct Block { void *isa; int flags, reserved; void (*invoke)(void); void *about; };   // how a block lies in memory
class Peek : public IOEventSource { public: static OSObject *&who(IOEventSource *e) { return static_cast<Peek *>(e)->owner; } static IOEventSource::Action &what(IOEventSource *e) { return static_cast<Peek *>(e)->action; } static IOEventSource *next(IOEventSource *e) { return static_cast<Peek *>(e)->eventChainNext; } };
class PeekFilter : public IOFilterInterruptEventSource { public: static Filter &what(IOFilterInterruptEventSource *e) { return static_cast<PeekFilter *>(e)->filterAction; } };
class PeekCount : public IOInterruptEventSource { public: static uint32_t made(IOInterruptEventSource *e) { return (uint32_t)static_cast<PeekCount *>(e)->producerCount; } };
class PeekLoop : public IOWorkLoop { public: static IOEventSource *first(IOWorkLoop *w) { return static_cast<PeekLoop *>(w)->eventChain; } };

typedef void (*Act)(OSObject *, IOInterruptEventSource *, int); typedef void (*ActBlock)(Block *, IOInterruptEventSource *, int);
typedef bool (*Ask)(OSObject *, IOFilterInterruptEventSource *); typedef bool (*AskBlock)(Block *, IOFilterInterruptEventSource *);
enum { MOST = 64, LOOPS = 16, STEPS = 2, BUSY = 500, ROUNDS = 64, ROW = 8, END = 200, SLOWLY = 5000, LONG = 400 };   // BUSY: microseconds until the next look while the disk is at work. SLOWLY: as long as a request is under way, at most LONG times
enum { NOTHING, THERE, TOLD };   // an answer that has not been collected: none, one, or one that the driver's thread has already been told about
static struct Source {
    IOFilterInterruptEventSource *es; IOWorkLoop *loop; OSObject *owner; Block *act_block, *ask_block; Act act; Ask ask; Call later;
    uint64_t last; uint32_t runs, looks; uint32_t again, late; int step, row, latest; bool mine, waiting, gone, known;   // again: found right afterwards, late: found by looking again a little later
} source[MOST];
static int on, many, delay[STEPS] = { 150, 1000 }, seen_disks, seen_sources; static int deeper; static uint64_t tick_us; static char names[600]; static size_t named; static Call keeper;

// ---------- is there an answer that has not been collected?
// Apple's question in the version that was studied. The two queues of answers (0: orders to the disk itself, 1: reading and writing) are
// at 0x188 in the controller, 0x30 apart. In each: the place of the next answer (0x18), the answers (0x20, 16 bytes each, the status at 14),
// and in bit 1 of 0x28 what the lowest bit of a new answer's status looks like
static const uint8_t question[] = { 0x48, 0x8b, 0x83, 0x88, 1, 0, 0, 0x0f, 0xb7, 0x48, 0x48, 0x48, 0x8b, 0x50, 0x50, 0xc1, 0xe1, 4, 0x0f, 0xb7, 0x4c, 0x0a, 0x0e, 0x8b, 0x50, 0x58, 0xd1, 0xea, 0x31, 0xca, 0xf6, 0xc2, 1, 0x74, 0x1b,
    0x0f, 0xb7, 0x48, 0x18, 0x48, 0x8b, 0x50, 0x20, 0xc1, 0xe1, 4, 0x0f, 0xb7, 0x4c, 0x0a, 0x0e, 0x8b, 0x40, 0x28, 0xd1, 0xe8, 0x31, 0xc8, 0xa8, 1 };
static bool familiar(Ask f)
{
    const uint8_t *p = (const uint8_t *)(const void *)f;
#ifdef STRANGE   // only for a test: as if this were another version of macOS
    return false;
#endif
    for (unsigned i = 0, k; i < 192; i++) { for (k = 0; k < sizeof question && p[i + k] == question[k]; k++) {} if (k == sizeof question) return true; }
    return false;
}
static const uint8_t *queues(const Source *s) { return s->known ? *(const uint8_t *const *)(const void *)((const uint8_t *)(const void *)s->owner + 0x188) : 0; }
static uint32_t heads(const Source *s) { const uint8_t *q = queues(s); return q ? *(const volatile uint16_t *)(const void *)(q + 0x18) | (uint32_t)*(const volatile uint16_t *)(const void *)(q + 0x48) << 16 : 0; }   // changes whenever something is collected
static uint32_t under_way(const Source *s) { return s->known ? *(const volatile uint32_t *)(const void *)((const uint8_t *)(const void *)s->owner + 0x200) : 0; }   // requests that the disk has not finished, or whose answer has not been collected
static int asks(const Source *s)
{
    if (s->known) {
        const uint8_t *q = queues(s); if (!q) return NOTHING;
        for (int i = 0; i < 2; i++, q += 0x30) {
            const uint8_t *a = *(const uint8_t *const *)(const void *)(q + 0x20); if (!a) continue;
            if (!((*(const volatile uint32_t *)(const void *)(q + 0x28) >> 1 ^ *(const volatile uint16_t *)(const void *)(a + *(const volatile uint16_t *)(const void *)(q + 0x18) * 16 + 14)) & 1)) return THERE;
        }
        return NOTHING;
    }
    const uint32_t made = PeekCount::made(s->es); const boolean_t was = ml_set_interrupts_enabled(FALSE);
    const bool yes = s->ask_block ? ((AskBlock)s->ask_block->invoke)(s->ask_block, s->es) : s->ask(s->owner, s->es);
    ml_set_interrupts_enabled(was); return yes ? THERE : PeekCount::made(s->es) != made ? TOLD : NOTHING;   // Apple's function may itself wake the thread, and answer no
}

// ---------- collecting it
static void original(Source *s, OSObject *owner, IOInterruptEventSource *es, int n) { if (s->act_block) ((ActBlock)s->act_block->invoke)(s->act_block, es, n); else s->act(owner, es, n); }
static void wait(Source *s, int us)   // look again after so many microseconds. While the disk is busy one waiting look is enough: it puts itself off
{
    if (s->waiting) return; s->waiting = true; thread_call_enter_delayed(s->later, mach_absolute_time() + tick_us * (uint64_t)us);
}
static IOReturn look(OSObject *, void *p, void *, void *, void *)   // the gate of the work loop is closed: its thread is not in the disk driver now
{
    Source *s = (Source *)p; s->waiting = false; if (!on || !s->es) return kIOReturnSuccess;
    if (mach_absolute_time() - s->last < tick_us * (uint64_t)delay[0]) { wait(s, BUSY); return kIOReturnSuccess; }   // there was something just now
    s->looks++; int r = s->es->isEnabled() ? asks(s) : NOTHING; if (r == THERE && s->known) { IODelay(3); r = asks(s); }   // twice: it is not the driver clearing its memory just now
    if (r != NOTHING) { s->late++; if (s->step > s->latest) s->latest = s->step; s->mine = true; if (r == THERE) s->es->signalInterrupt(); return kIOReturnSuccess; }
    if (++s->step < STEPS) wait(s, delay[s->step]); else if (s->step < LONG && under_way(s)) wait(s, SLOWLY);   // whatever else may go wrong with a message: nobody waits longer than this
    return kIOReturnSuccess;
}
static void later(void *p, void *) { Source *s = (Source *)p; IOWorkLoop *w = s->loop; if (w) w->runAction(look, s->owner, s); }
static void behind(Source *s, OSObject *owner, IOInterruptEventSource *es, int n)   // in place of the driver's function, on its thread
{
    uint32_t was = heads(s); original(s, owner, es, n); s->runs++; if (!on) return;
    const bool own = s->mine && n <= 1; s->mine = false; s->row = own ? s->row + 1 : 0; bool moved = false, step; int r, left = s->known ? ROUNDS : 4;
    const bool pause = !s->known && s->row >= ROW;   // in an unknown version nobody can tell whether the driver collects anything: after a few rounds there are pauses between them, and an end
    for (;;) {
        const uint32_t is = heads(s); step = is != was; moved |= step; was = is; r = pause ? NOTHING : asks(s);
        if (r != THERE || !left || (s->known && !step)) break;   // nothing new, or the driver does not collect at the moment: then it is not pressed
        left--; s->again++; original(s, owner, es, 1);
    }
    s->last = mach_absolute_time();
    if (r == TOLD || (r == THERE && !left)) { if (r == TOLD) s->again++; else s->es->signalInterrupt(); s->mine = true; if (moved) s->step = 0; return; }   // the thread comes back at once; others in its loop get their turn in between
    if (own && !moved && (!pause || s->row >= END)) { if (++s->step >= STEPS) return; } else s->step = 0;
    wait(s, delay[s->step]);
}
static Source *of(const IOEventSource *es) { for (int i = 0; i < many; i++) if (source[i].es == es) return &source[i]; return 0; }
static void act(OSObject *owner, IOInterruptEventSource *es, int n) { Source *s = of(es); if (s) behind(s, owner, es, n); }
static void act_block(Block *, IOInterruptEventSource *es, int n) { Source *s = of(es); if (s) behind(s, s->owner, es, n); }
static struct { unsigned long reserved, size; } about = { 0, sizeof(Block) };
static Block stand_in = { 0, 1 << 28, 0, (void (*)(void))act_block, &about };   // 1 << 28: never freed

// ---------- finding the disk driver's sources and standing behind them
static void note(const char *a) { for (; *a && named + 2 < sizeof names; a++) names[named++] = *a; if (named + 2 < sizeof names) names[named++] = ' '; names[named] = 0; }
static bool taken(IOEventSource *es) { Source *s = of(es); if (!s) return false; void *const a = (void *)Peek::what(es); return a == (void *)act || a == (void *)&stand_in; }
static void take(IOFilterInterruptEventSource *es, IOWorkLoop *w)
{
    Source *s = of(es); if (!s) { if (many == MOST) return; s = &source[many]; }
    void *const a = (void *)Peek::what(es), *const f = (void *)PeekFilter::what(es); if (!a || !f) return;
    const bool ab = !es->getAction(), fb = !es->getFilterAction(); s->act = ab ? 0 : (Act)a; s->act_block = ab ? (Block *)a : 0; s->ask = fb ? 0 : (Ask)f; s->ask_block = fb ? (Block *)f : 0; s->owner = Peek::who(es); s->known = !fb && familiar(s->ask);
    if (!s->later && !(s->later = thread_call_allocate(later, s))) return;
    if (s == &source[many]) { es->retain(); w->retain(); s->loop = w; s->es = es; __atomic_store_n(&many, many + 1, __ATOMIC_RELEASE); }
    s->step = s->row = 0; s->mine = s->waiting = false; Peek::what(es) = ab ? (IOEventSource::Action)(void *)&stand_in : (IOEventSource::Action)(void *)act;
}
static IOReturn walk(OSObject *c, void *w_, void *do_, void *, void *)   // gate closed
{
    IOWorkLoop *w = (IOWorkLoop *)w_; const IOService *disk = OSDynamicCast(IOService, c); int n = 0;
    for (IOEventSource *e = PeekLoop::first(w); e && n < 64; e = Peek::next(e), n++) {
        IOFilterInterruptEventSource *f = OSDynamicCast(IOFilterInterruptEventSource, e); if (!do_) note(e->getMetaClass()->getClassName());
        if (!f || (Peek::who(e) != c && f->getProvider() != disk->getProvider())) continue;
        if (!do_) seen_sources++; else if (!taken(f)) take(f, w);
    }
    return kIOReturnSuccess;
}
#ifndef UPPER
#define UPPER 0x1ffff   // the kernel's half of memory (the test on another computer runs in the lower half)
#endif
static bool ordinary(IOService *c, uint64_t a)   // is there memory at this address, and not the disk's own registers? Those are never touched
{
    const uint64_t at = a >> 47 == UPPER && !(a & 7) ? (uint64_t)pmap_find_phys(kernel_pmap, a) << 12 : 0; if (!at) return false;
    IOService *p = c->getProvider(); const unsigned n = p ? (unsigned)p->getDeviceMemoryCount() : 0;
    for (unsigned i = 0; i < n && i < 8; i++) { IODeviceMemory *m = p->getDeviceMemoryWithIndex(i); if (m && at + 4096 - m->getPhysicalSegment(0, 0) < m->getLength() + 4096) return false; }
    return true;
}
static void one_disk(IOService *c, void *do_, bool deep)   // deep: also search the disk driver's memory for work loops that it keeps to itself
{
    if (!do_) { seen_disks++; note(c->getMetaClass()->getClassName()); note(":"); }
    IOWorkLoop *own = c->getWorkLoop(), *done[LOOPS]; int n = 0; if (own) { done[n++] = own; own->runAction(walk, c, own, do_); }
    const uint64_t *m = (const uint64_t *)(void *)c; const unsigned z = deep ? c->getMetaClass()->getClassSize() / 8 : 2 + (unsigned)many;
    for (unsigned i = 2; i < z && n < LOOPS; i++) {
        const uint64_t a = deep ? m[i] : source[i - 2].gone ? 0 : (uint64_t)(uintptr_t)source[i - 2].loop; if (!a) continue; IOWorkLoop *w = (IOWorkLoop *)a;
        if (deep) {   // a work loop, or a source of messages: Apple's disk driver has a work loop of a kind of its own, and says of another one that it is its own
            if (!ordinary(c, a)) continue; const uint64_t v = *(const uint64_t *)a; if (v == (uint64_t)(uintptr_t)&filters[2]) w = ((IOFilterInterruptEventSource *)a)->getWorkLoop(); else if (v != (uint64_t)(uintptr_t)&loops[2]) continue; if (!w) continue;
        }
        int k = 0; while (k < n && done[k] != w) k++; if (k < n) continue; done[n++] = w; if (!do_) note("+"); w->runAction(walk, c, w, do_);
    }
}
static void each_disk(void *do_, bool deep)
{
    IOService *had[8]; int n = 0;
    for (int k = 0; k < 2 && !n; k++) {   // a search only finds drivers that have announced themselves. If the disk driver has not, it is found as the driver of its PCI device
        OSDictionary *d = IOService::serviceMatching(k ? "IOPCIDevice" : "IONVMeController"); if (!d) continue; OSIterator *it = IOService::getMatchingServices(d); d->release(); if (!it) continue;
        while (OSObject *o = it->getNextObject()) {
            IOService *s = OSDynamicCast(IOService, o); if (!s) continue; OSIterator *of_it = k ? s->getClientIterator() : 0;
            for (OSObject *p = !k ? o : of_it ? of_it->getNextObject() : 0; p; p = of_it ? of_it->getNextObject() : 0) {
                if (!p->metaCast("IONVMeController")) continue; IOService *c = (IOService *)p; int i = 0; while (i < n && had[i] != c) i++; if (i < n || n == 8 || c->isInactive()) continue; had[n++] = c; one_disk(c, do_, deep);
            }
            if (of_it) of_it->release();
        }
        it->release();
    }
}
static IOReturn give_back(OSObject *, void *p, void *, void *, void *) { Source *s = (Source *)p; if (taken(s->es)) Peek::what(s->es) = s->act_block ? (IOEventSource::Action)(void *)s->act_block : (IOEventSource::Action)(void *)s->act; return kIOReturnSuccess; }
static void again(void) { if (keeper && on) thread_call_enter_delayed(keeper, mach_absolute_time() + tick_us * 5000000ull); }
static void keep(void *, void *)   // after sleep the disk driver may have made itself new sources: if one has left its work loop, everything is searched again for a minute
{
    if (!on) return; each_disk((void *)1, deeper > 0); if (deeper) deeper--;
    for (int i = 0; i < many; i++) { Source *s = &source[i]; const bool gone = !s->es->getWorkLoop(); if (gone && !s->gone) deeper = 12; s->gone = gone; }
    again();
}
static int apply(int want)
{
    if (want == on) return 0;
    if (want) { on = 1; each_disk((void *)1, true); if (!many) { on = 0; return ENXIO; } again(); return 0; }
    on = 0; thread_call_cancel(keeper); for (int i = 0; i < many; i++) { Source *s = &source[i]; s->loop->runAction(give_back, s->owner, s); thread_call_cancel(s->later); }
    return 0;
}

// ---------- the switches
static int dw_switch SYSCTL_HANDLER_ARGS
{
    int v = arg2 ? delay[0] : on, e = SYSCTL_OUT(req, &v, sizeof v); if (e || !req->newptr) return e; if ((e = SYSCTL_IN(req, &v, sizeof v))) return e;
    if (arg2 ? v < 20 || v > 100000 : v < 0 || v > 1) return EINVAL;
    static volatile int busy; if (!__sync_bool_compare_and_swap(&busy, 0, 1)) return EBUSY; if (arg2) delay[0] = v; else e = apply(v); busy = 0; return e;
}
static void add(char *b, size_t *n, size_t z, const char *f, ...) { va_list v; va_start(v, f); const int r = vsnprintf(b + *n, z - *n, f, v); va_end(v); if (r > 0) { *n += (size_t)r; if (*n >= z) *n = z - 1; } }
static int dw_info SYSCTL_HANDLER_ARGS
{
    (void)oidp; (void)arg1; (void)arg2; enum { Z = 2048 }; char *b = (char *)IOMalloc(Z); if (!b) return ENOMEM; size_t n = 0;
    add(b, &n, Z, "diskwake 1.1.0 on %d disks %d sources %d taken %d first %d us\nfound: %s\n", on, seen_disks, seen_sources, many, delay[0], names);
    for (int i = 0; i < many; i++) { const Source *s = &source[i]; if (!s->es->getWorkLoop()) continue; add(b, &n, Z, "source %d index %d blocks %d%d known %d enabled %d runs %u again %u looks %u late %u at %d now %u there %d\n", i, s->es->getIntIndex(), !!s->act_block, !!s->ask_block, s->known, s->es->isEnabled(), s->runs, s->again, s->looks, s->late, s->latest, under_way(s), s->known && asks(s) == THERE); }
    const int e = SYSCTL_OUT(req, b, n + 1); IOFree(b, Z); return e;
}
SYSCTL_DECL(_debug);
SYSCTL_NODE(_debug, OID_AUTO, diskwake, CTLFLAG_RW | CTLFLAG_LOCKED, 0, "answers of the disk that were overlooked");
SYSCTL_PROC(_debug_diskwake, OID_AUTO, on, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_LOCKED, 0, 0, dw_switch, "I", "look again after every message of the disk");
SYSCTL_PROC(_debug_diskwake, OID_AUTO, first, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_LOCKED, 0, 1, dw_switch, "I", "microseconds until the first look");
SYSCTL_PROC(_debug_diskwake, OID_AUTO, info, CTLTYPE_STRING | CTLFLAG_RD | CTLFLAG_LOCKED, 0, 0, dw_info, "A", "everything in words");
static struct sysctl_oid *const all[] = { &sysctl__debug_diskwake, &sysctl__debug_diskwake_on, &sysctl__debug_diskwake_first, &sysctl__debug_diskwake_info };

extern "C" {
static kern_return_t dw_start(kmod_info_t *, void *)
{
    uint64_t t; clock_interval_to_absolutetime_interval(1, kMicrosecondScale, &t); tick_us = t; if (!tick_us) return KERN_FAILURE;
    if (!(keeper = thread_call_allocate(keep, 0))) return KERN_RESOURCE_SHORTAGE; each_disk(0, true);
    for (unsigned i = 0; i < sizeof all / sizeof *all; i++) sysctl_register_oid(all[i]);
    IOLog("DiskWake 1.1.0: loaded, %d disk(s), %d source(s)\n", seen_disks, seen_sources); return KERN_SUCCESS;
}
static kern_return_t dw_stop(kmod_info_t *, void *)
{
    for (unsigned i = sizeof all / sizeof *all; i-- > 0;) sysctl_unregister_oid(all[i]);
    apply(0); IOSleep(200); for (int i = 0; i < many; i++) { Source *s = &source[i]; thread_call_cancel(s->later); }   // whoever is still in here gets out first
    IOSleep(50); for (int i = 0; i < many; i++) { Source *s = &source[i]; thread_call_free(s->later); s->es->release(); s->loop->release(); }
    thread_call_cancel(keeper); thread_call_free(keeper); return KERN_SUCCESS;
}
}
KMOD_EXPLICIT_DECL(local.y9000p.diskwake, "1.1.0", dw_start, dw_stop)

// CoreSpeed: the right speed requests for a 12th generation Intel laptop under macOS.
//
// macOS steers the clock of such a chip with the rules for the last Intel MacBook Pro. It asks for speeds in steps of
// 100 MHz, but the fast cores of this chip count in smaller steps (their top step is 64 for 5.0 GHz), and it lowers the
// request itself when the cores have little to do, instead of leaving that to the chip. Short work that comes back
// sixty times a second, such as showing a film, then runs far too slowly.
//
// This driver changes nothing by itself when it is loaded. Told to (debug.corespeed.hook=1, debug.corespeed.on=1), it
// follows the one kernel function that writes the request and corrects each request: right units, and the chip chooses
// the speed on its own within the limits macOS gave. Everything is undone by debug.corespeed.on=0 or by unloading.
//
// Written from scratch for this Mac. That the function sits in the kernel, how to recognise it, and that this laptop
// model uses the package-wide request was found by the authors of XE-PM (JulioNectar), HybridPM (yusufklncc and
// others) and XEPM (Leaf-tk).
#include <mach/mach_types.h>
#include <mach/kmod.h>
#include <mach-o/loader.h>
#include <mach/machine.h>
#include <sys/sysctl.h>
#include <sys/errno.h>
#include <libkern/libkern.h>
#include <stdarg.h>
#include "snap.h"

extern void mp_rendezvous_no_intrs(void (*)(void *), void *);
extern int cpu_number(void), rdmsr_carefully(uint32_t, uint32_t *, uint32_t *);
extern boolean_t ml_set_interrupts_enabled(boolean_t);
extern void IOLog(const char *, ...) __attribute__((format(printf, 1, 2))), IOSleep(unsigned), *IOMalloc(vm_size_t), IOFree(void *, vm_size_t);
extern uint64_t mach_absolute_time(void);
extern void *thread_call_allocate(void (*)(void *, void *), void *), clock_interval_to_deadline(uint32_t, uint32_t, uint64_t *); extern boolean_t thread_call_enter_delayed(void *, uint64_t), thread_call_cancel(void *), thread_call_free(void *);

enum { CORES = 64, REACH = 0x8000 };   // REACH: how many pages to look back for the start of the kernel (128 MB)
enum { ENABLE = 0x770, ABILITY = 0x771, PACKAGE = 0x772, REQUEST = 0x774, FASTCORE = 0x40, SLOWCORE = 0x20 };
#define SHARED (1ull << 42)   // this core follows the package-wide request instead of its own

static struct core { uint64_t first, system, package, mine; uint32_t calls, sum, lost; uint16_t last, lo, hi; uint8_t type, top, base, best, low, turbo, hwp, seen; } core[CORES];
static int hooked, on, forget, alone, own = 1, epp_fast = -1, epp_slow = -1, least, full = 1, matches, sites, state;   // state: 0 nothing changed, 1 following the function, 2 not found, 3 found more than once, 4 out of reach, 5 could not be written, 6 the writes of macOS are left out instead. alone: macOS had not switched this kind of steering on, so it writes no requests and there is nothing to follow
static uint8_t *place, *site[8]; static uint64_t before, after; static const uint8_t *start_;
uint64_t cs_rest __asm__("_cs_rest");   // where the kernel's function goes on after the bytes that were replaced

static inline uint64_t rd(uint32_t m) { uint32_t a, d; __asm__ volatile("rdmsr" : "=a"(a), "=d"(d) : "c"(m)); return (uint64_t)d << 32 | a; }
static inline void wr(uint32_t m, uint64_t v) { __asm__ volatile("wrmsr" : : "c"(m), "a"((uint32_t)v), "d"((uint32_t)(v >> 32))); }
static inline void id(uint32_t leaf, uint32_t r[4]) { __asm__ volatile("cpuid" : "=a"(r[0]), "=b"(r[1]), "=c"(r[2]), "=d"(r[3]) : "a"(leaf), "c"(0)); }
static uint64_t ask(uint32_t m) { uint32_t a = 0, d = 0; return rdmsr_carefully(m, &a, &d) ? 0 : (uint64_t)d << 32 | a; }   // 0 where the chip does not have it

// ---------- one core
static void learn(struct core *k)
{
    uint32_t r[4]; id(0, r); const uint32_t most = r[0]; k->type = 0; if (most >= 0x1a) { id(7, r); if (r[3] & 1u << 15) { id(0x1a, r); k->type = (uint8_t)(r[0] >> 24); } }
    id(6, r); k->hwp = (r[0] & 1u << 7) ? (uint8_t)(1 + (ask(ENABLE) & 1)) : 0;   // 0 the chip cannot, 1 it can but it is off, 2 on
    k->turbo = (uint8_t)ask(0x1ad); if (k->hwp != 2) return;
    const uint64_t a = rd(ABILITY); k->top = (uint8_t)a; k->base = (uint8_t)(a >> 8); k->best = (uint8_t)(a >> 16); k->low = (uint8_t)(a >> 24);
    k->system = rd(REQUEST); k->package = k->system & SHARED ? rd(PACKAGE) : 0; k->mine = 0; if (!k->seen) k->first = k->system; k->seen = 1;
}
static uint32_t steps(uint32_t v, uint32_t top, uint32_t turbo) { return (v * top + turbo / 2) / turbo; }
static uint64_t right(const struct core *k)   // the request macOS meant, in this core's own steps
{
    const uint32_t a = (uint32_t)(k->system & SHARED ? k->package : k->system), top = k->top; uint32_t min = a & 255, max = a >> 8 & 255, want = a >> 16 & 255, epp = a >> 24;
    const int fine = k->type == FASTCORE && k->turbo && k->turbo < top; uint32_t floor_ = (uint32_t)least / 100;
    if (fine) { max = steps(max, top, k->turbo); want = steps(want, top, k->turbo); floor_ = steps((uint32_t)least, top, k->turbo * 100u); }
    if (!max || max > top || full) max = top;
    if (min < floor_) min = floor_;
    if (min > max) min = max;
    if (own) want = 0; else { if (want > max) want = max; if (want && want < min) want = min; }
    const int e = k->type == SLOWCORE ? epp_slow : epp_fast; if (e >= 0) epp = (uint32_t)e;
    return min | max << 8 | want << 16 | (uint64_t)epp << 24;
}
static void listen(struct core *k)   // what macOS wrote last. It may have left this register alone and written only the package-wide one: then what stands here is still from this driver
{
    const uint64_t v = rd(REQUEST); if (!k->mine || v != k->mine) k->system = v; if (k->system & SHARED) k->package = rd(PACKAGE);
}
static void correct(struct core *k) { const uint64_t v = right(k); if (rd(REQUEST) != v) wr(REQUEST, v); k->mine = v; }
static void each(void *what)   // on every core at once, interrupts off. 0 look, 2 give back, 3 correct, 4 look after it
{
    const int c = cpu_number(); if ((unsigned)c >= CORES) return; struct core *k = &core[c]; const long w = (long)what;
    if (w == 0) { learn(k); return; }
    if (w == 3 && (k->hwp == 1 || (forget && k->hwp == 2))) { wr(ENABLE, 1); learn(k); }   // the chip steers itself only after this; it stays so until the next start
    if (k->hwp != 2 || !(rd(ENABLE) & 1)) return;
    if (w == 2) { if (k->mine) wr(REQUEST, k->system); k->mine = 0; return; }
    if (w == 4 && rd(REQUEST) != k->mine) k->lost++;
    listen(k); correct(k);
}

// ---------- behind the kernel's function
__asm__(".text\n.p2align 4\n_cs_original:\n pushq %rbp\n movq %rsp, %rbp\n pushq %rbx\n jmpq *_cs_rest(%rip)\n");   // the bytes that were replaced, then on with the rest
extern uint64_t cs_original(uint64_t, uint64_t, uint64_t, uint64_t) __asm__("_cs_original");
__attribute__((used, noinline)) static uint64_t follow(uint64_t mult, uint64_t b, uint64_t c, uint64_t d)
{
    const uint64_t r = cs_original(mult, b, c, d); const boolean_t was = ml_set_interrupts_enabled(FALSE); const int n = cpu_number();
    if ((unsigned)n < CORES && rd(ENABLE) & 1) {
        struct core *k = &core[n]; const uint16_t m = (uint16_t)mult; if (k->hwp != 2) learn(k);
        listen(k);
        if (!k->calls || m < k->lo) k->lo = m; if (!k->calls || m > k->hi) k->hi = m; k->last = m; k->calls++; k->sum += m;
        if (on) correct(k);
    }
    ml_set_interrupts_enabled(was); return r;
}

// ---------- finding it and leading it here
static const uint8_t head[] = { 0x55, 0x48, 0x89, 0xe5, 0x53, 0x50, 0x89, 0xfb }, body[] = { 0x89, 0xf8, 0xc1, 0xea, 0x18, 0xb9, 0x74, 0x07, 0x00, 0x00, 0x0f, 0x30 }; enum { BODY = 0x168 };
static int same(const uint8_t *a, const uint8_t *b, unsigned n) { while (n--) if (*a++ != *b++) return 0; return 1; }
static const struct mach_header_64 *kernel(void)
{
    uintptr_t a = (uintptr_t)&mp_rendezvous_no_intrs & ~(uintptr_t)4095;
    for (int i = 0; i < REACH; i++, a -= 4096) { const struct mach_header_64 *h = (const void *)a; if (h->magic == MH_MAGIC_64 && h->cputype == CPU_TYPE_X86_64 && h->filetype == MH_EXECUTE) return h; if (h->magic == MH_MAGIC_64 && h->filetype == 0xc) return 0; }
    return 0;
}
static void find(void)
{
    const struct mach_header_64 *h = kernel(); if (!h) return; start_ = (const uint8_t *)h; const uint8_t *p = (const uint8_t *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; i++) {
        const struct load_command *l = (const void *)p; p += l->cmdsize; const struct segment_command_64 *g = (const void *)l; if (l->cmd != LC_SEGMENT_64 || strncmp(g->segname, "__TEXT", 16)) continue;
        const struct section_64 *s = (const void *)(g + 1); for (uint32_t j = 0; j < g->nsects; j++, s++) if (!strncmp(s->sectname, "__text", 16) && s->size > BODY + sizeof body) {
            const uint8_t *t = (const uint8_t *)h + (s->addr - g->vmaddr), *end = t + s->size - BODY - sizeof body;
            for (; t < end; t++) if (*t == head[0] && same(t, head, sizeof head) && same(t + BODY, body, sizeof body)) { matches++; place = (uint8_t *)(uintptr_t)t; }
            for (t = (const uint8_t *)h + (s->addr - g->vmaddr); t < end; t++) if (*t == 0xb9 && t[1] == 0x74 && t[2] == 7 && !t[3] && !t[4]) for (int k = 5; k < 20; k++) if (t[k] == 0x0f && t[k + 1] == 0x30) { if (sites < 8) site[sites] = (uint8_t *)(uintptr_t)t + k; sites++; break; }
        }
        return;
    }
}
struct change { uint64_t from, to; volatile uint32_t taken; int many; };
static void poke(void *a)   // on every core at once: one of them writes, the others are in here and not in the function
{
    struct change *c = a; uint32_t r[4]; uint64_t cr0;
    if (__sync_bool_compare_and_swap(&c->taken, 0, 1)) {
        __asm__ volatile("movq %%cr0, %0" : "=r"(cr0)); __asm__ volatile("movq %0, %%cr0" : : "r"(cr0 & ~(1ull << 16)));
        if (c->many) { for (int i = 0; i < sites; i++) if (*(volatile uint16_t *)site[i] == (uint16_t)c->from) *(volatile uint16_t *)site[i] = (uint16_t)c->to; }
        else if (*(volatile uint64_t *)place == c->from) *(volatile uint64_t *)place = c->to;
        __asm__ volatile("movq %0, %%cr0" : : "r"(cr0));
    }
    id(0, r);
}
enum { WRITE = 0x300f, NOTHING = 0x9066 };   // the two bytes of "write the register", and two bytes that do nothing
static int leave_out(int want)   // where the function cannot be followed: the places where macOS writes the request do nothing any more
{
    if (want && (!sites || sites > 8)) return ENOENT;
    struct change c = { want ? WRITE : NOTHING, want ? NOTHING : WRITE, 0, 1 }; mp_rendezvous_no_intrs(poke, &c);
    for (int i = 0; i < sites; i++) if (*(volatile uint16_t *)site[i] != (uint16_t)c.to) { state = 5; return EIO; }
    hooked = want; state = want ? 6 : 0; return 0;
}
static int hook(int want)
{
    if (want == hooked || alone) return 0;
    if (!want && state == 6) return leave_out(0);
    if (want) {
        const int64_t far = matches == 1 ? (int64_t)((uintptr_t)&follow - ((uintptr_t)place + 5)) : 0;
        if (matches != 1 || far != (int32_t)far || ((uintptr_t)place & 7)) { state = matches == 1 ? 4 : matches ? 3 : 2; return leave_out(1); }
        before = *(volatile uint64_t *)place; after = (before & ~0xffffffffffull) | (uint64_t)(uint32_t)far << 8 | 0xe9; cs_rest = (uint64_t)(uintptr_t)place + 5;
    }
    struct change c = { want ? before : after, want ? after : before, 0, 0 }; mp_rendezvous_no_intrs(poke, &c);
    if (*(volatile uint64_t *)place != c.to) { state = 5; return EIO; }
    hooked = want; state = want; return 0;
}

// ---------- the switches
static void *keeper;
static void again(int on_) { uint64_t t; if (keeper && on_) { clock_interval_to_deadline(3, 1000000000, &t); thread_call_enter_delayed(keeper, t); } }
static void keep(void *a, void *b)   // every three seconds: after sleep the chip has forgotten the request, and macOS might write it from somewhere else
{
    (void)a; (void)b; if (!on) return; forget = core[0].hwp == 2 && !(ask(ENABLE) & 1); mp_rendezvous_no_intrs(each, (void *)(long)(forget ? 3 : 4)); forget = 0; again(on);
}
static int apply(int want) { if (want && !core[0].hwp) return ENOTSUP; if (want && !hooked && !alone) return ENXIO; on = want; mp_rendezvous_no_intrs(each, (void *)(long)(want ? 3 : 2)); if (keeper) thread_call_cancel(keeper); again(on); return 0; }
static int cs_switch SYSCTL_HANDLER_ARGS
{
    static int *const at[] = { &on, &hooked, &own, &epp_fast, &epp_slow, &least, &full }; static const int low[] = { 0, 0, 0, -1, -1, 0, 0 }, high[] = { 1, 1, 1, 255, 255, 6000, 1 };
    int v = *at[arg2], e = SYSCTL_OUT(req, &v, sizeof v); if (e || !req->newptr) return e; if ((e = SYSCTL_IN(req, &v, sizeof v))) return e; if (v < low[arg2] || v > high[arg2]) return EINVAL;
    static volatile uint32_t busy; if (!__sync_bool_compare_and_swap(&busy, 0, 1)) return EBUSY;
    if (arg2 == 0) e = apply(v);
    else if (arg2 == 1) { if (!v && on) apply(0); e = hook(v); }
    else { *at[arg2] = v; e = on ? apply(1) : 0; }
    busy = 0; return e;
}
static struct cs_snaps shot; static uint64_t shot_at;
static void take(void *unused)
{
    const int c = cpu_number(); (void)unused; if ((unsigned)c >= CORES) return; struct core *k = &core[c]; struct cs_snap *s = &shot.c[c]; uint32_t a, d;
    __asm__ volatile("rdtsc" : "=a"(a), "=d"(d)); s->tsc = (uint64_t)d << 32 | a; s->aperf = rd(0xe8); s->mperf = rd(0xe7); s->now = k->hwp == 2 && rd(ENABLE) & 1 ? rd(REQUEST) : 0; s->system = k->system & SHARED ? k->package | SHARED : k->system;
    s->calls = k->calls; s->sum = k->sum; s->lo = k->lo; s->hi = k->hi; s->last = k->last; k->calls = k->sum = 0; s->cpu = (uint8_t)c; s->type = k->type; s->top = k->top; s->heat = (uint8_t)(rd(0x19c) >> 16 & 127);
}
static int cs_snapshot SYSCTL_HANDLER_ARGS
{
    static volatile uint32_t busy; if (!req->oldptr) return SYSCTL_OUT(req, &shot, sizeof shot); if (!__sync_bool_compare_and_swap(&busy, 0, 1)) return EBUSY;
    const uint64_t t = mach_absolute_time(); if (!shot_at || t - shot_at > 20000000ull) { mp_rendezvous_no_intrs(take, 0); shot_at = t; }   // not more often than every 20 ms: it interrupts all cores
    shot.version = 1; shot.n = 0; for (int i = 0; i < CORES; i++) if (shot.c[i].tsc) shot.n = (unsigned)i + 1;
    const int e = SYSCTL_OUT(req, &shot, sizeof shot); busy = 0; return e;
}
static void add(char *b, size_t *n, size_t z, const char *f, ...) __attribute__((format(printf, 4, 5)));
static void add(char *b, size_t *n, size_t z, const char *f, ...) { va_list v; va_start(v, f); const int r = vsnprintf(b + *n, z - *n, f, v); va_end(v); if (r > 0) { *n += (size_t)r; if (*n >= z) *n = z - 1; } }
static int cs_info SYSCTL_HANDLER_ARGS
{
    enum { Z = 12288 }; char *b = IOMalloc(Z); if (!b) return ENOMEM; size_t n = 0; static const uint32_t m[] = { 0x770, 0x772, 0x777, 0xce, 0x1a0, 0x1a2, 0x1ad, 0x650, 0x1b1, 0x1fc, 0x606, 0x610, 0x611, 0x64f, 0x620, 0x1b0 };
    add(b, &n, Z, "corespeed 1.0.0 state %d alone %d matches %d hook %d on %d own %d epp %d %d floor %d full %d\nmsr", state, alone, matches, hooked, on, own, epp_fast, epp_slow, least, full); for (unsigned i = 0; i < sizeof m / sizeof *m; i++) add(b, &n, Z, " %x=%llx", m[i], ask(m[i])); add(b, &n, Z, "\n");
    for (int i = 0; i < CORES; i++) { const struct core *k = &core[i]; if (k->type || k->seen) add(b, &n, Z, "core %d type %x hwp %d top %d base %d best %d low %d turbo %d first %llx system %llx package %llx right %llx mine %llx asked %d lost %u\n", i, k->type, k->hwp, k->top, k->base, k->best, k->low, k->turbo, k->first, k->system, k->package, k->hwp == 2 ? right(k) : 0, k->mine, k->last, k->lost); }
    if (start_) { add(b, &n, Z, "writes %d at", sites); for (int i = 0; i < sites && i < 8; i++) add(b, &n, Z, " %llx", (uint64_t)(site[i] - start_)); add(b, &n, Z, "\n"); }
    for (int i = 0; i < 1 + (matches != 1 && sites > 0 ? (sites < 4 ? sites : 4) : 0); i++) { const uint8_t *p = matches == 1 ? place : i ? site[i - 1] - 192 : 0; if (!p) continue; add(b, &n, Z, "code %llx ", (uint64_t)(p - start_)); for (int j = 0; j < 480; j++) add(b, &n, Z, "%02x", p[j]); add(b, &n, Z, "\n"); }   // the kernel's own function, to read afterwards
    const int e = SYSCTL_OUT(req, b, n + 1); IOFree(b, Z); return e;
}
SYSCTL_NODE(_debug, OID_AUTO, corespeed, CTLFLAG_RW | CTLFLAG_LOCKED, 0, "speed requests of the cores");
#define SWITCH(name, n, text) SYSCTL_PROC(_debug_corespeed, OID_AUTO, name, CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_LOCKED, 0, n, cs_switch, "I", text)
SWITCH(on, 0, "correct the requests"); SWITCH(hook, 1, "follow the kernel's function"); SWITCH(own, 2, "the chip chooses the speed itself"); SWITCH(epp_fast, 3, "0 fastest .. 255 thriftiest, -1 as macOS"); SWITCH(epp_slow, 4, "the same for the slow cores"); SWITCH(floor, 5, "never slower than this, MHz"); SWITCH(full, 6, "ignore the ceiling of macOS");
SYSCTL_PROC(_debug_corespeed, OID_AUTO, snap, CTLTYPE_OPAQUE | CTLFLAG_RD | CTLFLAG_LOCKED, 0, 0, cs_snapshot, "S,cs_snaps", "all cores at one moment");
SYSCTL_PROC(_debug_corespeed, OID_AUTO, info, CTLTYPE_STRING | CTLFLAG_RD | CTLFLAG_LOCKED, 0, 0, cs_info, "A", "everything in words");
static struct sysctl_oid *const all[] = { &sysctl__debug_corespeed, &sysctl__debug_corespeed_on, &sysctl__debug_corespeed_hook, &sysctl__debug_corespeed_own, &sysctl__debug_corespeed_epp_fast, &sysctl__debug_corespeed_epp_slow, &sysctl__debug_corespeed_floor, &sysctl__debug_corespeed_full, &sysctl__debug_corespeed_snap, &sysctl__debug_corespeed_info };

static kern_return_t cs_start(kmod_info_t *ki, void *d)
{
    (void)ki; (void)d; uint32_t r[4]; id(0, r); if (r[1] != 0x756e6547) return KERN_NOT_SUPPORTED;   // Intel only
    keeper = thread_call_allocate(keep, 0); mp_rendezvous_no_intrs(each, 0); alone = core[0].hwp == 1; find(); state = matches == 1 ? 0 : matches ? 3 : 2;
    for (unsigned i = 0; i < sizeof all / sizeof *all; i++) sysctl_register_oid(all[i]);
    IOLog("CoreSpeed: loaded, function %s, hwp %d\n", matches == 1 ? "found" : "not found", core[0].hwp); return KERN_SUCCESS;
}
static kern_return_t cs_stop(kmod_info_t *ki, void *d)
{
    (void)ki; (void)d; for (unsigned i = sizeof all / sizeof *all; i-- > 0;) sysctl_unregister_oid(all[i]);
    if (on) apply(0); if (hooked && hook(0)) return KERN_FAILURE; if (keeper) thread_call_cancel(keeper); IOSleep(200); if (keeper) thread_call_free(keeper); return KERN_SUCCESS;   // whoever is still in here gets out first
}
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL(local.y9000p.corespeed, "1.0.0", cs_start, cs_stop)

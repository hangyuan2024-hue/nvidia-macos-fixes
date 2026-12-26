// What the video decoder does with every single picture, written down while a film plays in this process.
// The decoder library (libnvencvt.dylib) calls the system through a table of addresses. Those that can take long are led through here,
// timed, and passed on. Two of its own routines (hand work to the card, wait for it) are replaced by the same thing with a watch on it,
// or by the improved one that is to be tried.
#pragma once
enum { E_SLEEP, E_POOL, E_POOLAUX, E_NEWPIC, E_LOCK, E_UNLOCK, E_MARK, E_EMIT, E_APPLY, E_MUTEX, E_COND, E_RM, E_RMS, E_ENGINE, E_KINDS };
static const char *const KIND[E_KINDS] = { "sleep", "pool", "poolaux", "newpicture", "lock", "unlock", "mark", "emit", "spread", "mutex", "handover", "driver", "drivers", "engine" };
typedef struct { double at; float ms; unsigned kind, from; const void *who; int note; } Ev;
typedef struct { double ask, out, end; double film; } Pic;
enum { EVS = 8192, PICS_MAX = 8192 };
static Ev evs[EVS]; static unsigned nev; static Pic pics[PICS_MAX]; static unsigned nask, nout, nbad;
static unsigned long cnt[E_KINDS]; static double sum[E_KINDS], top[E_KINDS];
static const char *hook_base; static int hook_state;      // 0 decoder not seen, 1 calls led through here, 3 its two routines too
static int how_wait, how_ring, how_ask, how_kick;         // to be tried: wait without the system's timers / also tell the card again / also have its firmware answer. how_kick: find out which of these frees a stuck card
static unsigned long rung, helped, unfetched, late, asked;   // told again, that helped within 5 ms, the card had not even fetched the work, waits over 25 ms, firmware asked
static unsigned long kicks[4], freed[4]; static int (*rm_ask)(void *, unsigned, unsigned, void *, unsigned);
static void note(unsigned kind, double t0, double ms, const void *from, int extra)
{
    __atomic_fetch_add(&cnt[kind], 1, __ATOMIC_RELAXED); sum[kind] += ms; if (ms > top[kind]) top[kind] = ms; if (ms < 8 && extra == 0) return;
    const unsigned i = __atomic_fetch_add(&nev, 1, __ATOMIC_RELAXED); if (i >= EVS) return;
    evs[i] = (Ev){ t0, (float)ms, kind, from && hook_base ? (unsigned)((const char *)from - hook_base) : 0, pthread_self(), extra };
}
#define FROM __builtin_return_address(0)
// ---- waiting for a picture without the system's timers: the processor itself watches the memory cell the card will write
static int can_watch(void) { static int k = -1; if (k < 0) { unsigned a = 7, b, c = 0, d; __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d)); k = c >> 5 & 1; } return k; }
static uint64_t ticks(void) { unsigned a, d; __asm__ volatile("rdtsc" : "=a"(a), "=d"(d)); return (uint64_t)d << 32 | a; }
static void doze(const volatile uint32_t *cell, uint32_t want, unsigned us)   // at most this long; ends at once when the cell is written
{
    if (!can_watch()) { for (int i = 0; i < 24; i++) __asm__ volatile("pause"); return; }
    const uint64_t e = ticks() + us * 2900ull;
    if (cell) { __asm__ volatile(".byte 0xf3, 0x0f, 0xae, 0xf0" : : "a"(cell) : "memory"); if (*cell == want) return; __asm__ volatile(".byte 0xf2, 0x0f, 0xae, 0xf1" : : "a"((unsigned)e), "d"((unsigned)(e >> 32)), "c"(0) : "memory", "cc"); }
    else __asm__ volatile(".byte 0x66, 0x0f, 0xae, 0xf1" : : "a"((unsigned)e), "d"((unsigned)(e >> 32)), "c"(0) : "memory", "cc");
}
// ---- the calls of the decoder
typedef struct { long s, ns; } Spec;
static int (*o_sleep)(const Spec *, Spec *); static void *(*o_data)(void *); static CMTime (*o_pts)(void *); static int (*o_emit)(void *, void *, int, unsigned, void *);
static int (*o_pool)(void *, void *, void **), (*o_poolaux)(void *, void *, void *, void **), (*o_newpic)(void *, size_t, size_t, unsigned, void *, void **), (*o_lock)(void *, uint64_t), (*o_unlock)(void *, uint64_t);
static void (*o_setv)(void *, void *, void *), (*o_remv)(void *, void *); static void *(*o_getv)(void *, void *); static void (*o_apply)(size_t, void *, void *); static int (*o_mutex)(void *), (*o_cond)(void *, void *);
static int (*o_rm)(unsigned, unsigned, const uint64_t *, unsigned, const void *, size_t, uint64_t *, unsigned *, void *, size_t *), (*o_rms)(unsigned, unsigned, const uint64_t *, unsigned, uint64_t *, unsigned *);
static int h_sleep(const Spec *a, Spec *b) { const double t = now(); int r = 0; if (how_wait && a && !a->s && a->ns <= 100000) doze(0, 0, 25); else r = o_sleep(a, b); note(E_SLEEP, t, now() - t, FROM, 0); return r; }
static void *h_data(void *sb)
{
    const unsigned i = __atomic_fetch_add(&nask, 1, __ATOMIC_RELAXED); if (i < PICS_MAX) { pics[i].ask = now(); pics[i].film = -1; if (o_pts && sb) { const CMTime t = o_pts(sb); if (t.flags & 1 && t.scale) pics[i].film = (double)t.value / t.scale; } } return o_data(sb);
}
static int h_emit(void *s, void *f, int st, unsigned fl, void *pb)
{
    const double t = now(); const unsigned i = __atomic_load_n(&nout, __ATOMIC_RELAXED); if (st || !pb) __atomic_fetch_add(&nbad, 1, __ATOMIC_RELAXED); if (i < PICS_MAX) pics[i].out = t; __atomic_store_n(&nout, i + 1, __ATOMIC_RELEASE);
    const int r = o_emit(s, f, st, fl, pb); const double e = now(); if (i < PICS_MAX) pics[i].end = e; note(E_EMIT, t, e - t, FROM, st); return r;
}
#define TIMED(kind, call) const double t = now(); const int r = call; note(kind, t, now() - t, FROM, 0); return r
static int h_pool(void *a, void *p, void **o) { TIMED(E_POOL, o_pool(a, p, o)); }
static int h_poolaux(void *a, void *p, void *x, void **o) { TIMED(E_POOLAUX, o_poolaux(a, p, x, o)); }
static int h_newpic(void *a, size_t w, size_t h, unsigned f, void *d, void **o) { TIMED(E_NEWPIC, o_newpic(a, w, h, f, d, o)); }
static int h_lock(void *p, uint64_t f) { TIMED(E_LOCK, o_lock(p, f)); }
static int h_unlock(void *p, uint64_t f) { TIMED(E_UNLOCK, o_unlock(p, f)); }
static void h_setv(void *s, void *k, void *v) { const double t = now(); o_setv(s, k, v); note(E_MARK, t, now() - t, FROM, 0); }
static void h_remv(void *s, void *k) { const double t = now(); o_remv(s, k); note(E_MARK, t, now() - t, FROM, 0); }
static void *h_getv(void *s, void *k) { const double t = now(); void *r = o_getv(s, k); note(E_MARK, t, now() - t, FROM, 0); return r; }
static void h_apply(size_t n, void *q, void *b) { const double t = now(); o_apply(n, q, b); note(E_APPLY, t, now() - t, FROM, 0); }
static int h_mutex(void *m) { TIMED(E_MUTEX, o_mutex(m)); }
static int h_cond(void *c, void *m) { TIMED(E_COND, o_cond(c, m)); }
static int h_rm(unsigned c, unsigned s, const uint64_t *i, unsigned ni, const void *is, size_t nis, uint64_t *o, unsigned *no, void *os, size_t *nos) { TIMED(E_RM, o_rm(c, s, i, ni, is, nis, o, no, os, nos)); }
static int h_rms(unsigned c, unsigned s, const uint64_t *i, unsigned ni, uint64_t *o, unsigned *no) { TIMED(E_RMS, o_rms(c, s, i, ni, o, no)); }
// ---- the decoder's own two routines. Places in its Chan record, read off the installed library: 0x70 control block, 0x180 doorbell, 0x188 token, 0x18c put
typedef struct { const void *who; char *chan; } Last; static Last lasts[32];
static char **last_of(void) { const void *me = pthread_self(); for (int i = 0; i < 32; i++) { const void *w = __atomic_load_n(&lasts[i].who, __ATOMIC_ACQUIRE); if (w == me) return &lasts[i].chan; if (!w) { const void *none = 0; if (__atomic_compare_exchange_n(&lasts[i].who, &none, me, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE) || none == me) return &lasts[i].chan; } } return 0; }
#define AT(T, c, o) (*(T *)((c) + (o)))
static int h_submit(char *c)   // the same steps as chan_submit
{
    uint32_t *cur = AT(uint32_t *, c, 0x198), *seg = AT(uint32_t *, c, 0x1a0); const uint32_t n = (uint32_t)(cur - seg); if (!n) return 0;
    const uint64_t va = AT(uint64_t, c, 0x118) + (uint64_t)((char *)seg - AT(char *, c, 0x110)); uint32_t *e = AT(uint32_t *, c, 0xc0) + 2 * (size_t)AT(uint32_t, c, 0x18c);
    e[0] = (uint32_t)va & ~3u; e[1] = (uint32_t)(va >> 32 & 0xff) | (n << 10 & 0x7ffffc00); AT(uint32_t, c, 0x18c) = (AT(uint32_t, c, 0x18c) + 1) % AT(uint32_t, c, 0x190); AT(uint32_t *, c, 0x1a0) = cur;
    __atomic_thread_fence(__ATOMIC_SEQ_CST); *(volatile uint32_t *)(AT(char *, c, 0x70) + 0x8c) = AT(uint32_t, c, 0x18c); __atomic_thread_fence(__ATOMIC_SEQ_CST); *AT(volatile uint32_t *, c, 0x180) = AT(uint32_t, c, 0x188);
    char **l = last_of(); if (l) *l = c; return 0;
}
static void bell(char *c)   // tell the card once more that there is work, and look at both of its windows, which also pushes out whatever is still under way
{
    __atomic_thread_fence(__ATOMIC_SEQ_CST); (void)*(volatile uint32_t *)(AT(char *, c, 0x70) + 0x88); *(volatile uint32_t *)(AT(char *, c, 0x70) + 0x8c) = AT(uint32_t, c, 0x18c); __atomic_thread_fence(__ATOMIC_SEQ_CST);
    volatile uint32_t *b = AT(volatile uint32_t *, c, 0x180); *b = AT(uint32_t, c, 0x188); (void)b[-4];
}
static void question(char *c) { char *rm = AT(char *, c, 0); unsigned x = 0; if (rm_ask && rm) rm_ask(rm, AT(unsigned, rm, 0x28), 0x20802068, &x, 4); __atomic_fetch_add(&asked, 1, __ATOMIC_RELAXED); }   // which speed step is it in? Answered by the card's own firmware
static int unread(char *c) { return *(volatile uint32_t *)(AT(char *, c, 0x70) + 0x88) != AT(uint32_t, c, 0x18c); }
static void kick(char *c, int k)   // one thing at a time
{
    if (k == 0) (void)unread(c); else if (k == 1) { __atomic_thread_fence(__ATOMIC_SEQ_CST); *(volatile uint32_t *)(AT(char *, c, 0x70) + 0x8c) = AT(uint32_t, c, 0x18c); __atomic_thread_fence(__ATOMIC_SEQ_CST); *AT(volatile uint32_t *, c, 0x180) = AT(uint32_t, c, 0x188); } else if (k == 2) (void)AT(volatile uint32_t *, c, 0x180)[-4]; else question(c);
    __atomic_fetch_add(&kicks[k], 1, __ATOMIC_RELAXED);
}
static void h_wait(volatile uint32_t *cell, uint32_t want, double submit_ms)   // the same as nvdec_wait_ampere, with a watch on it
{
    if (*cell == want) return; const uint64_t s = (uint64_t)(submit_ms * 1000000.0), end = s + 1000000000ull, spin = s + 50000ull; const double t = now(); double told = 0, next = t + 12; int is_late = 0, code = 0, last = -1; unsigned rounds = 0; char **l = last_of(), *c = l ? *l : 0;
    while (*cell != want) {
        const uint64_t n = clock_gettime_nsec_np(6); if (n >= end) { code |= 8; break; } if (n < spin && !how_wait) { __asm__ volatile("pause"); continue; } const double m = now();
        if (!is_late && m - t > 25) { is_late = 1; __atomic_fetch_add(&late, 1, __ATOMIC_RELAXED); if (!how_kick && c && unread(c)) { code |= 2; __atomic_fetch_add(&unfetched, 1, __ATOMIC_RELAXED); } }
        if (how_kick && c && m > next) { if (last < 0 && unread(c)) { code |= 2; __atomic_fetch_add(&unfetched, 1, __ATOMIC_RELAXED); } last = (last + 1) & 3; kick(c, last); next = now() + 12; }
        if (how_ring && c && rounds && !(rounds & 63)) { told = m; code |= 4; __atomic_fetch_add(&rung, 1, __ATOMIC_RELAXED); bell(c); if (how_ask && !(rounds & 255)) { code |= 16; question(c); } }
        if (how_wait) { rounds++; doze(cell, want, 100); } else { const uint64_t left = end - n; const Spec d = { 0, (long)(left < 50000 ? left : 50000) }; const double a = now(); if (o_sleep) o_sleep(&d, 0); note(E_SLEEP, a, now() - a, FROM, 0); }
    }
    const double e = now(); if (*cell == want) { if (told > 0 && e - told < 5) __atomic_fetch_add(&helped, 1, __ATOMIC_RELAXED); if (last >= 0) __atomic_fetch_add(&freed[last], 1, __ATOMIC_RELAXED); } note(E_ENGINE, t, e - t, FROM, is_late ? code | 1 : code & 8 ? code : 0);
}
// ---- finding the places: the library's own symbol list
typedef struct { uint32_t magic, cpu, sub, type, ncmds, size, flags, pad; } Head; typedef struct { uint32_t cmd, size; } Cmd;
typedef struct { uint32_t cmd, size; char name[16]; uint64_t va, vsize, off, fsize; uint32_t max, init, nsects, flags; } Seg; typedef struct { char sect[16], seg[16]; uint64_t va, size; uint32_t off, align, reloff, nreloc, flags, r1, r2, r3; } Sect; typedef struct { uint32_t str; uint8_t type, sect; uint16_t desc; uint64_t val; } Sym;
extern unsigned mach_task_self_; extern int vm_protect(unsigned, size_t, size_t, int, int);
static int open_up(void *p, size_t n) { const size_t a = (size_t)p & ~4095ul, e = ((size_t)p + n + 4095) & ~4095ul; return vm_protect(mach_task_self_, a, e - a, 0, 0x13); }
static void close_up(void *p, size_t n, int prot) { const size_t a = (size_t)p & ~4095ul, e = ((size_t)p + n + 4095) & ~4095ul; vm_protect(mach_task_self_, a, e - a, 0, prot); }
static int same(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }
#define SLOT(name, h, o) { name, (void *)h, (void **)&o }
static const struct { const char *name; void *to; void **old; } TABLE[] = {
    SLOT("_nanosleep", h_sleep, o_sleep), SLOT("_CMSampleBufferGetDataBuffer", h_data, o_data), SLOT("_CMSampleBufferGetPresentationTimeStamp", 0, o_pts), SLOT("_VTDecoderSessionEmitDecodedFrame", h_emit, o_emit), SLOT("_CVPixelBufferPoolCreatePixelBuffer", h_pool, o_pool),
    SLOT("_CVPixelBufferPoolCreatePixelBufferWithAuxAttributes", h_poolaux, o_poolaux), SLOT("_CVPixelBufferCreate", h_newpic, o_newpic), SLOT("_CVPixelBufferLockBaseAddress", h_lock, o_lock), SLOT("_CVPixelBufferUnlockBaseAddress", h_unlock, o_unlock),
    SLOT("_IOSurfaceSetValue", h_setv, o_setv), SLOT("_IOSurfaceRemoveValue", h_remv, o_remv), SLOT("_IOSurfaceCopyValue", h_getv, o_getv), SLOT("_dispatch_apply", h_apply, o_apply), SLOT("_pthread_mutex_lock", h_mutex, o_mutex), SLOT("_pthread_cond_wait", h_cond, o_cond),
    SLOT("_IOConnectCallMethod", h_rm, o_rm), SLOT("_IOConnectCallScalarMethod", h_rms, o_rms) };
static int jump(char *at, void *to)   // the first bytes of a routine become: go there
{
    unsigned char b[14] = { 0xff, 0x25, 0, 0, 0, 0 }; memcpy(b + 6, &to, 8); if (open_up(at, 14)) return 0; memcpy(at, b, 14); close_up(at, 14, 5); return 1;
}
static void hook(const Head *h, long slide)
{
    if (hook_state || h->magic != 0xfeedfacf || h->type != 6) return; const char *p = (const char *)(h + 1); const Seg *le = 0; const uint32_t *st = 0, *dy = 0; const Sect *got[4]; int ng = 0;
    for (uint32_t i = 0; i < h->ncmds; i++, p += ((const Cmd *)p)->size) {
        const Cmd *c = (const Cmd *)p; if (c->cmd == 2) st = (const uint32_t *)p; else if (c->cmd == 11) dy = (const uint32_t *)p; else if (c->cmd == 0x19) { const Seg *s = (const Seg *)p; if (!memcmp(s->name, "__LINKEDIT", 11)) le = s; const Sect *k = (const Sect *)(s + 1); for (uint32_t j = 0; j < s->nsects && ng < 4; j++) if ((k[j].flags & 255) == 6 || (k[j].flags & 255) == 7) got[ng++] = &k[j]; }
    }
    if (!le || !st || !dy) return; const char *b = (const char *)(size_t)(slide + (long)(le->va - le->off)); const Sym *sy = (const Sym *)(b + st[2]); const char *names = b + st[4]; const uint32_t *ind = (const uint32_t *)(b + dy[14]); hook_base = (const char *)h; int led = 0;
    for (int g = 0; g < ng; g++) for (uint64_t k = 0; k < got[g]->size / 8; k++) {
        const uint32_t q = ind[got[g]->r1 + k]; if (q & 0xc0000000 || q >= st[3]) continue; const char *nm = names + sy[q].str; void **slot = (void **)(size_t)(slide + (long)got[g]->va) + k;
        for (unsigned i = 0; i < sizeof TABLE / sizeof *TABLE; i++) if (same(nm, TABLE[i].name)) { *TABLE[i].old = *slot; if (!TABLE[i].to) continue; if (open_up(slot, 8)) continue; *slot = TABLE[i].to; led++; }
    }
    if (!led) return; char *sub = 0, *wait = 0; for (uint32_t i = 0; i < st[3]; i++) if ((sy[i].type & 14) == 14) { const char *nm = names + sy[i].str; if (same(nm, "_chan_submit")) sub = (char *)(size_t)(slide + (long)sy[i].val); else if (same(nm, "_nvdec_wait_ampere")) wait = (char *)(size_t)(slide + (long)sy[i].val); else if (same(nm, "_rm_ctrl")) *(void **)&rm_ask = (void *)(size_t)(slide + (long)sy[i].val); }
    static const unsigned char s0[14] = { 0x48, 0x8b, 0x8f, 0x98, 1, 0, 0, 0x48, 0x8b, 0x97, 0xa0, 1, 0, 0 }, w0[6] = { 0x8b, 7, 0x39, 0xf0, 0x74, 0x2a };   // only when they look the way they did when this was written
    int k = 1; if (sub && wait && !memcmp(sub, s0, 14) && !memcmp(wait, w0, 6) && jump(sub, (void *)h_submit) && jump(wait, (void *)h_wait)) k = 3;
    __atomic_store_n(&hook_state, k, __ATOMIC_RELEASE);
}
// ---- afterwards: which picture came late, and what was it waiting for?
typedef struct { double at, ms, film; char why[96]; int kind; } Stall;   // kind: -1 nobody asked the decoder for a picture, else one of the above, E_KINDS = its own work
static int reason(unsigned i, Stall *s)   // between picture i-1 and i
{
    const double a = pics[i - 1].end > pics[i - 1].out ? pics[i - 1].end : pics[i - 1].out, b = pics[i].out, g = b - pics[i - 1].out; s->at = pics[i - 1].out; s->ms = g; s->film = pics[i].film; const double ask = pics[i].ask;
    double w[E_KINDS] = { 0 }, big[E_KINDS] = { 0 }; int cd[E_KINDS] = { 0 }; const unsigned n = nev < EVS ? nev : EVS;
    for (unsigned k = 0; k < n; k++) { const Ev *e = &evs[k]; const double x = e->at > s->at ? e->at : s->at, y = e->at + (double)e->ms < b ? e->at + (double)e->ms : b; if (y - x <= 0) continue; w[e->kind] += y - x; if (y - x > big[e->kind]) { big[e->kind] = y - x; cd[e->kind] = e->note; } }
    if (w[E_EMIT] > g * 0.4 && a - s->at > g * 0.4) { s->kind = E_EMIT; snprintf(s->why, sizeof s->why, "emit %.0f ms, passing on the picture before", w[E_EMIT]); return E_EMIT; }
    if (ask - a > g * 0.6) { s->kind = -1; snprintf(s->why, sizeof s->why, "not asked for %.0f ms", ask - a); return -1; }
    if (big[E_SLEEP] > g * 0.4) { s->kind = E_SLEEP; snprintf(s->why, sizeof s->why, "a sleep of 0.05 ms took %.0f ms", big[E_SLEEP]); return E_SLEEP; }
    int m = -1; for (int k = 0; k < E_KINDS; k++) if (k != E_SLEEP && k != E_COND && w[k] > g * 0.4 && (m < 0 || w[k] > w[m])) m = k; if (m < 0 && w[E_COND] > g * 0.4) m = E_COND;
    if (m < 0) { s->kind = E_KINDS; snprintf(s->why, sizeof s->why, "asked %.0f ms after the last one, own work", ask - a); return E_KINDS; }
    s->kind = m; snprintf(s->why, sizeof s->why, "%s %.0f ms (code %d)", KIND[m], w[m], cd[m]); return m;
}
static int stalls(double from, Stall *o, int room, double least) { int n = 0; const unsigned e = nout < PICS_MAX ? nout : PICS_MAX; for (unsigned i = 1; i < e && n < room; i++) if (pics[i].out - pics[i - 1].out > least && pics[i - 1].out >= from) { reason(i, &o[n]); n++; } return n; }

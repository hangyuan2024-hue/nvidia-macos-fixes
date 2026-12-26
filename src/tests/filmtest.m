// filmtest play MOVIE SECONDS [HOW]    a movie in a window, played the way QuickTime Player does it. Every picture is followed through the decoder; when none comes for a while,
//                                      every thread is asked where it stands. HOW: comma separated, what to try against the pauses:
//                                      wait (no system timers in the decoder)  ring (also tell the card again)  ask (also have its firmware answer)  poke (keep the disk awake)  cpu (keep the processor awake)
//                                      gpu (keep the card awake)  cache (read the whole movie into memory first)  kick (find out what frees a stuck card)  plain (nothing is followed, only counted)
//                                      quiet (without its sound track, so that the sound device does not set the pace)  knock (a question to the graphics driver every 4 ms)
//                                      show (a dot in the corner that never stops changing, so that the screen is put together anew at every refresh)
// filmtest disk MOVIE SECONDS          reads the movie at the speed it plays, straight from the disk: does a read ever take long?
// filmtest timers SECONDS              short sleeps while nothing else happens: does one ever take long?
// filmtest awake HOW SECONDS           the same helpers by themselves, while another program is playing something
// filmtest keep HOW FILE [PROGRAM]     runs for ever: poke, cpu, gpu, knock or show, but only while a film is playing, or while that program is running
#include "mac.h"
#include "snap.h"
typedef struct { int64_t value; int32_t scale; uint32_t flags; int64_t epoch; } CMTime;
@interface NSURL : NSObject + (NSURL *)fileURLWithPath:(NSString *)p; @end
@interface AVPlayerItem : NSObject - (CMTime)currentTime; - (CMTime)duration; - (NSArray *)tracks; - (void *)timebase; @end
@interface NSString (More) - (BOOL)isEqualToString:(NSString *)o; @end
@interface AVPlayerItemTrack : NSObject - (id)assetTrack; - (void)setEnabled:(BOOL)e; - (NSString *)mediaType; @end extern CMTime CMTimebaseGetTime(void *);
@interface AVPlayer : NSObject + (AVPlayer *)playerWithURL:(NSURL *)u; - (void)play; - (void)pause; - (void)setMuted:(BOOL)m; - (AVPlayerItem *)currentItem; - (NSError *)error; @end
@interface AVPlayerLayer : CALayer + (AVPlayerLayer *)playerLayerWithPlayer:(AVPlayer *)p; - (BOOL)isReadyForDisplay; @end
@interface CALayer (More) + (id)layer; - (void)addSublayer:(CALayer *)l; @end
@interface NSDate : NSObject + (NSDate *)dateWithTimeIntervalSinceNow:(double)s; @end
@interface NSNumber : NSObject + (NSNumber *)numberWithDouble:(double)d; @end
@interface NSColor : NSObject + (NSColor *)grayColor; - (void *)CGColor; @end
@interface CABasicAnimation : NSObject + (CABasicAnimation *)animationWithKeyPath:(NSString *)k; - (void)setFromValue:(id)v; - (void)setToValue:(id)v; - (void)setDuration:(double)d; - (void)setAutoreverses:(BOOL)v; - (void)setRepeatCount:(float)n; @end
@interface CALayer (Motion) - (void)addAnimation:(id)a forKey:(NSString *)k; - (void)setBackgroundColor:(void *)c; @end
@interface NSWindow (Small) - (void)setIgnoresMouseEvents:(BOOL)v; - (void)setAlphaValue:(double)a; - (void)setCollectionBehavior:(NSUInteger)b; - (void)orderFrontRegardless; @end
extern int nanosleep(const void *, void *);
extern id objc_msgSend(id, SEL, ...); extern SEL sel_registerName(const char *); extern double atof(const char *); extern int memcmp(const void *, const void *, size_t);
extern void *pthread_self(void); extern int pthread_create(void **, const void *, void *(*)(void *), void *), pthread_set_qos_class_self_np(unsigned, int); extern char *strrchr(const char *, int), *strstr(const char *, const char *);
static double now(void) { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }
#include "hooks.h"
static NSString *str(const char *s) { return [NSString stringWithUTF8String:s]; }
static const char *why(NSError *e) { const char *s = e ? [[e localizedDescription] UTF8String] : 0; return s ? s : "no reason given"; }
static void stop(const char *what, NSError *e) { printf("STOP %s: %s\n", what, why(e)); fflush((FILE *)0); _exit(3); }
// ---------- where does every thread stand
extern int task_threads(unsigned, unsigned **, unsigned *), thread_suspend(unsigned), thread_resume(unsigned), thread_get_state(unsigned, int, uint64_t *, unsigned *), thread_info(unsigned, unsigned, int *, unsigned *), mach_port_deallocate(unsigned, unsigned), vm_deallocate(unsigned, size_t, size_t);
extern int mach_vm_read_overwrite(unsigned, uint64_t, uint64_t, uint64_t, uint64_t *); extern unsigned mach_thread_self(void); extern void *pthread_from_mach_thread_np(unsigned); extern int pthread_getname_np(void *, char *, size_t);
typedef struct { const char *file; void *base; const char *name; void *at; } Where; extern int dladdr(const void *, Where *);
enum { DEEP = 26, THREADS = 48, SHOTS = 36 }; typedef struct { unsigned port; short n, state; uint64_t pc[DEEP]; } Th; typedef struct { double at, since; int n; Th th[THREADS]; } Shot; static Shot shot[SHOTS]; static int nshot;
static int peek(uint64_t a, uint64_t *o) { uint64_t got = 0; return a > 4096 && !(a & 7) && !mach_vm_read_overwrite(mach_task_self_, a, 16, (uint64_t)(size_t)o, &got) && got == 16; }
static __attribute__((noinline)) void shoot(double since)
{
    if (nshot >= SHOTS) return; Shot *s = &shot[nshot]; unsigned *l = 0, n = 0; if (task_threads(mach_task_self_, &l, &n) || !l) return; const unsigned me = mach_thread_self(); s->at = now(); s->since = since; s->n = 0;
    for (unsigned i = 0; i < n; i++) {
        if (l[i] != me && s->n < THREADS) {
            Th *t = &s->th[s->n]; int b[10]; unsigned c = 10; t->port = l[i]; t->n = 0; t->state = thread_info(l[i], 3, b, &c) ? 0 : (short)b[6]; uint64_t r[21]; c = 42;
            if (!thread_suspend(l[i])) {
                if (!thread_get_state(l[i], 4, r, &c)) { uint64_t p[2], bp = r[6]; t->pc[t->n++] = r[16]; if (peek(r[7] & ~7ull, p)) t->pc[t->n++] = p[0]; while (t->n < DEEP && peek(bp, p) && p[1]) { t->pc[t->n++] = p[1]; if (p[0] <= bp) break; bp = p[0]; } }
                thread_resume(l[i]); s->n++;
            }
        }
        mach_port_deallocate(mach_task_self_, l[i]);
    }
    mach_port_deallocate(mach_task_self_, me); vm_deallocate(mach_task_self_, (size_t)l, n * sizeof *l); nshot++;
}
static const char *base(const char *f) { const char *s = f ? strrchr(f, '/') : 0; return s ? s + 1 : f ? f : "?"; }
static int idle(const Th *t)   // a worker that waits for work, as most threads do all the time
{
    Where w; for (int i = 0; i < t->n && i < 5; i++) if (dladdr((void *)(size_t)t->pc[i], &w) && w.name && (same(w.name, "_dispatch_sema4_timedwait") || same(w.name, "__workq_kernreturn") || same(w.name, "_pthread_wqthread") || same(w.name, "start_wqthread"))) return 1; return 0;
}
static double playing_from; static int watching;
static void *beat; typedef struct { double at, by; } Jump; static Jump jumps[40]; static unsigned njump; static double jump_top;   // the film's own clock against the clock of the machine
static __attribute__((noinline)) void tell(void)
{
    static uint64_t seen[256]; int ns = 0; char nm[64];
    for (int i = 0; i < nshot; i++) {
        const Shot *s = &shot[i]; int quiet = 0; printf("SHOT %d at %.2f s, no picture for %.0f ms, %d threads\n", i + 1, (s->at - playing_from) / 1000, s->since, s->n);
        for (int j = 0; j < s->n; j++) {
            const Th *t = &s->th[j]; if (idle(t)) { quiet++; continue; } uint64_t h = 1469598103934665603ull; for (int k = 0; k < t->n; k++) h = (h ^ t->pc[k]) * 1099511628211ull; h ^= t->port; int old = 0; for (int k = 0; k < ns; k++) if (seen[k] == h) old = k + 1;
            nm[0] = 0; void *p = pthread_from_mach_thread_np(t->port); if (p) pthread_getname_np(p, nm, sizeof nm); printf("  thread %x %s state %d", t->port, nm[0] ? nm : "-", t->state); if (old) { printf(" same as S%d\n", old); continue; } if (ns < 256) seen[ns++] = h; printf(" S%d:", ns);
            for (int k = 0; k < t->n; k++) { Where w; if (!dladdr((void *)(size_t)t->pc[k], &w)) { if (k != 1) printf(" 0x%llx", (unsigned long long)t->pc[k]); continue; } printf(" %s+0x%llx", base(w.file), (unsigned long long)(t->pc[k] - (uint64_t)(size_t)w.base)); if (w.name) printf("(%.60s+%llu)", w.name, (unsigned long long)(t->pc[k] - (uint64_t)(size_t)w.at)); }
            printf("\n");
        }
        printf("  %d threads without work\n", quiet);
    }
}
static void *watch(void *a)
{
    (void)a; pthread_set_qos_class_self_np(0x21, 0); double shot_at = 0, off = 0; unsigned seen = 0; int many = 0, have = 0; const Spec d = { 0, 15000000 }; 
    while (__atomic_load_n(&watching, __ATOMIC_ACQUIRE)) {
        nanosleep(&d, 0); if (beat && playing_from > 0) { const double h = now(); const CMTime c = CMTimebaseGetTime(beat); if (c.scale && now() - h < 1 && h - playing_from > 700) { const double x = (double)c.value * 1000 / c.scale - h, y = x - off, z = y < 0 ? -y : y; if (!have) { have = 1; off = x; } else if (z > 8) { if (njump < 40) jumps[njump] = (Jump){ h, y }; njump++; if (z > jump_top) jump_top = z; off = x; } } }
        const unsigned n = __atomic_load_n(&nout, __ATOMIC_ACQUIRE); if (!n || n > PICS_MAX || playing_from <= 0) continue; const double t = now(), since = t - pics[n - 1].out; if (n != seen) { seen = n; many = 0; }
        if (since > 90 && many < 4 && t - shot_at > 70) { shot_at = t; many++; shoot(since); }
    }
    return 0;
}
// ---------- things that keep a part of the machine awake
extern int open(const char *, int, ...), fcntl(int, int, ...); extern long pread(int, void *, size_t, long long); extern long long lseek(int, long long, int);
static int awake; static const char *film_path; static id<MTLDevice> dev;
static void rest(double ms) { const Spec d = { 0, (long)(ms * 1e6) }; nanosleep(&d, 0); }
static void *poke(void *a)
{
    (void)a; const int f = open(film_path, 0); if (f < 0) return 0; fcntl(f, 48, 1); static char b[8192]; char *p = (char *)(((size_t)b + 4095) & ~4095ul); const long long z = lseek(f, 0, 2) / 4096; unsigned long long x = 88172645463325252ull;
    while (__atomic_load_n(&awake, __ATOMIC_ACQUIRE)) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; if (z > 0) pread(f, p, 4096, (long long)(x % (unsigned long long)z) * 4096); rest(8); } return 0;
}
static void cache(void) { static char b[1 << 20]; const int f = open(film_path, 0); long long at = 0, sum = 0; long n; const double t = now(); if (f < 0) return; while ((n = pread(f, b, sizeof b, at)) > 0) { at += n; sum += b[0]; } printf("CACHE %lld MB in %.0f ms%s\n", at >> 20, now() - t, sum == 1 ? "." : ""); }
static void *stay(void *a) { (void)a; pthread_set_qos_class_self_np(0x11, 0); while (__atomic_load_n(&awake, __ATOMIC_ACQUIRE)) doze(0, 0, 90); return 0; }
static void *tick(void *a)
{
    (void)a; if (!dev) dev = MTLCreateSystemDefaultDevice(); if (!dev) return 0; id<MTLCommandQueue> q = [dev newCommandQueue]; id<MTLBuffer> x = [dev newBufferWithLength:4096 options:0], y = [dev newBufferWithLength:4096 options:0]; if (!q || !x || !y) return 0;
    while (__atomic_load_n(&awake, __ATOMIC_ACQUIRE)) { @autoreleasepool { id<MTLCommandBuffer> c = [q commandBuffer]; id<MTLBlitCommandEncoder> e = [c blitCommandEncoder]; [e copyFromBuffer:x sourceOffset:0 toBuffer:y destinationOffset:0 size:256]; [e endEncoding]; [c commit]; } rest(3); } return 0;
}
// a question to the graphics driver, answered by the card's own firmware. Whatever sleeps in the driver and missed its wake-up goes on; and how long do such questions take?
extern void *dlopen(const char *, int), *dlsym(void *, const char *); static unsigned long knocks, knocks20; static double knock_top;
static void *knock(void *a)
{
    (void)a; void *h = dlopen("/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/libnvencvt.dylib", 5); int (*op)(void *) = h ? (int (*)(void *))dlsym(h, "rm_open") : 0; int (*ct)(void *, unsigned, unsigned, void *, unsigned) = h ? (int (*)(void *, unsigned, unsigned, void *, unsigned))dlsym(h, "rm_ctrl") : 0;
    static uint64_t rm[128]; if (!op || !ct || op(rm)) { printf("KNOCK cannot reach the driver\n"); return 0; }
    while (__atomic_load_n(&awake, __ATOMIC_ACQUIRE)) { unsigned x = 0; const double t = now(); ct(rm, ((unsigned *)rm)[10], 0x20802068, &x, 4); const double e = now() - t; knocks++; if (e > knock_top) knock_top = e; if (e > 20) { knocks20++; if (knocks20 < 30) printf("KNOCK took %.0f ms, over at %.3f\n", e, (t + e) / 1000); } rest(4); } return 0;
}
static int has(const char *l, const char *w) { return l && strstr(l, w) != 0; }
extern int sysctlbyname(const char *, void *, size_t *, void *, size_t);
static void wake(const char *how)
{
    void *t; __atomic_store_n(&awake, 1, __ATOMIC_RELEASE); if (has(how, "poke")) pthread_create(&t, 0, poke, 0); if (has(how, "gpu")) pthread_create(&t, 0, tick, 0); if (has(how, "knock")) pthread_create(&t, 0, knock, 0);
    if (has(how, "cpu")) { int n = 0; size_t z = sizeof n; if (sysctlbyname("hw.logicalcpu", &n, &z, 0, 0) || n < 1 || n > 64) n = 14; for (int i = 0; i < n; i++) pthread_create(&t, 0, stay, 0); }
}
// a dot of 3 points, nearly invisible, on top of everything: its brightness never stops changing, so the screen is put together anew at every refresh
static NSWindow *dot;
static void show(void)
{
    if (dot) { [dot orderFrontRegardless]; return; } const CGRect f = [[NSScreen mainScreen] frame], r = { { f.s.w - 6, 3 }, { 3, 3 } }, in = { { 0, 0 }, { 3, 3 } }; dot = [[NSWindow alloc] initWithContentRect:r styleMask:0 backing:2 defer:NO]; [dot setLevel:25]; [dot setOpaque:NO]; [dot setIgnoresMouseEvents:YES]; [dot setAlphaValue:0.03]; [dot setCollectionBehavior:0x151];
    CALayer *root = [CALayer layer], *l = [CALayer layer]; NSView *v = [dot contentView]; [v setLayer:root]; [v setWantsLayer:YES]; [l setFrame:in]; [l setBackgroundColor:[[NSColor grayColor] CGColor]]; [root addSublayer:l];
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:str("opacity")]; [a setFromValue:[NSNumber numberWithDouble:0.1]]; [a setToValue:[NSNumber numberWithDouble:1.0]]; [a setDuration:0.7]; [a setAutoreverses:YES]; [a setRepeatCount:1e9f]; [l addAnimation:a forKey:str("dot")]; [dot orderFrontRegardless];
}
static NSApplication *helper(void) { NSApplication *app = [NSApplication sharedApplication]; [app setActivationPolicy:1]; [app finishLaunching]; return app; }
// ---------- playing
static double seconds(CMTime t) { return t.scale ? (double)t.value / t.scale : 0; }
static double number(id o, const char *a, const char *b, int real) { if (!o) return -1; SEL s = sel_registerName(a); if (![o respondsToSelector:s]) s = sel_registerName(b); if (![o respondsToSelector:s]) return -1; return real ? ((double (*)(id, SEL))objc_msgSend)(o, s) : (double)((unsigned long (*)(id, SEL))objc_msgSend)(o, s); }
static void run(NSApplication *app, double ms) { const double e = now() + ms; while (now() < e) { @autoreleasepool { NSEvent *v = [app nextEventMatchingMask:~0ull untilDate:[NSDate dateWithTimeIntervalSinceNow:0.02] inMode:NSDefaultRunLoopMode dequeue:YES]; if (v) [app sendEvent:v]; } } }
static struct cs_snaps s0, s1; static double hz(void) { uint64_t f = 0; size_t z = sizeof f; return sysctlbyname("machdep.tsc.frequency", &f, &z, 0, 0) || !f ? 2918.4 : (double)f / 1e6; }
static int snap(struct cs_snaps *s) { size_t z = sizeof *s; return !sysctlbyname("debug.corespeed.snap", s, &z, 0, 0) && z == sizeof *s && s->n && s->n <= 64; }
extern void _dyld_register_func_for_add_image(void (*)(const Head *, long));
static int play(const char *path, double secs, const char *how)
{
    film_path = path; how_ask = has(how, "ask"); how_ring = how_ask || has(how, "ring"); how_wait = how_ring || has(how, "wait"); how_kick = has(how, "kick"); const int plain = has(how, "plain"); if (has(how, "cache")) cache(); if (!plain) _dyld_register_func_for_add_image(hook);
    NSApplication *app = [NSApplication sharedApplication]; [app setActivationPolicy:0]; [app finishLaunching]; NSScreen *scr = [NSScreen mainScreen]; if (!scr) stop("screen", nil); const CGRect f = [scr frame]; const double w = f.s.w * 0.8, h = w * 9 / 16; const CGRect r = { { (f.s.w - w) / 2, (f.s.h - h) / 2 }, { w, h } };
    NSWindow *win = [[NSWindow alloc] initWithContentRect:r styleMask:1 backing:2 defer:NO]; AVPlayer *p = [AVPlayer playerWithURL:[NSURL fileURLWithPath:str(path)]]; [p retain]; [p setMuted:YES]; AVPlayerLayer *l = [AVPlayerLayer playerLayerWithPlayer:p]; [l retain]; const CGRect in = { { 0, 0 }, { w, h } }; [l setFrame:in]; [l setContentsScale:[scr backingScaleFactor]];
    CALayer *root = [CALayer layer]; NSView *v = [win contentView]; [v setLayer:root]; [v setWantsLayer:YES]; [root addSublayer:l]; [win makeKeyAndOrderFront:nil]; [app activateIgnoringOtherApps:YES];
    const double t0 = now(); while (![l isReadyForDisplay] && now() - t0 < 15000) run(app, 50); if (![l isReadyForDisplay]) stop("the movie does not open", [p error]); const double opened = now() - t0, whole = seconds([[p currentItem] duration]); if (whole > 1.6 && secs > whole - 0.8) secs = whole - 0.8;
    SEL ms = sel_registerName("videoPerformanceMetrics"); const int can = [l respondsToSelector:ms]; id a = can ? ((id (*)(id, SEL))objc_msgSend)(l, ms) : nil; const double f0 = number(a, "totalNumberOfVideoFrames", "totalNumberOfFrames", 0), d0 = number(a, "numberOfDroppedVideoFrames", "numberOfDroppedFrames", 0);
    if (has(how, "quiet")) { NSArray *a = [[p currentItem] tracks]; int q = 0; const unsigned long all = [a count]; for (unsigned long i = 0; i < all; i++) { AVPlayerItemTrack *k = [a objectAtIndex:i]; if ([[[k assetTrack] mediaType] isEqualToString:str("soun")]) { [k setEnabled:NO]; q++; } } printf("QUIET %d of %lu tracks\n", q, all); }
    beat = plain ? 0 : [[p currentItem] timebase]; if (how) wake(how); if (has(how, "show")) { show(); run(app, 300); } void *t; __atomic_store_n(&watching, 1, __ATOMIC_RELEASE); pthread_create(&t, 0, watch, 0); const int sp = snap(&s0); [p play]; const double t1 = now(); playing_from = t1; char line[1024]; size_t at = 0; double pf = f0, pd = d0;
    double fs = f0, ft = t1, sw = 0, sl = 0; int sn = 0;
    while (now() - t1 < secs * 1000 - 100) { if (!plain) run(app, 500); else for (int i = 0; i < 8; i++) { run(app, 60); const double g = number(can ? ((id (*)(id, SEL))objc_msgSend)(l, ms) : nil, "totalNumberOfVideoFrames", "totalNumberOfFrames", 0), n = now(); if (g < fs) fs = g; if (g > fs) { if (n - ft > 190) { sn++; sl += n - ft; if (n - ft > sw) sw = n - ft; } fs = g; ft = n; } } id b = can ? ((id (*)(id, SEL))objc_msgSend)(l, ms) : nil; const double g = number(b, "totalNumberOfVideoFrames", "totalNumberOfFrames", 0), q = number(b, "numberOfDroppedVideoFrames", "numberOfDroppedFrames", 0); if (at < sizeof line - 40) at += (size_t)snprintf(line + at, sizeof line - at, " %.0f/%.0f", q - pd, g - pf); pf = g; pd = q; }
    __atomic_store_n(&watching, 0, __ATOMIC_RELEASE); __atomic_store_n(&awake, 0, __ATOMIC_RELEASE); const double t2 = now(), m = seconds([[p currentItem] currentTime]); const unsigned pn = nout; [p pause]; if (at) printf("HALVES missing/pictures%s\n", line);
    if (sp && snap(&s1)) { double g[2][2] = { { 0 } }; for (unsigned i = 0; i < s1.n; i++) { const int k = s1.c[i].type != 0x40; g[k][0] += (double)(s1.c[i].aperf - s0.c[i].aperf); g[k][1] += (double)(s1.c[i].mperf - s0.c[i].mperf); } printf("SPEED fast %.0f slow %.0f mhz\n", g[0][1] > 0 ? g[0][0] / g[0][1] * hz() : 0.0, g[1][1] > 0 ? g[1][0] / g[1][1] * hz() : 0.0); }
    static Stall s[64]; const int n = hook_state ? stalls(t1 - 400, s, 64, 60) : 0; double worst = 0, lost = 0; int kinds[E_KINDS + 2] = { 0 };
    for (int i = 0; i < n; i++) { if (s[i].at > t2) break; printf("STALL at %.2f s film %.2f s for %.0f ms: %s, over at %.3f\n", (s[i].at - t1) / 1000, s[i].film, s[i].ms, s[i].why, (s[i].at + s[i].ms) / 1000); if (s[i].ms > worst) worst = s[i].ms; lost += s[i].ms; kinds[s[i].kind + 1]++; }
    for (unsigned i = 0; i < njump && i < 40; i++) printf("CLOCK of the film at %.2f s jumped by %.0f ms\n", (jumps[i].at - t1) / 1000, jumps[i].by); printf("CLOCK jumps %u worst_ms %.0f\n", njump, jump_top);
    int k = 0, all = 0; for (int i = 0; i < E_KINDS + 2; i++) { all += kinds[i]; if (kinds[i] > kinds[k]) k = i; } if (plain) { all = sn; worst = sw; lost = sl; } const char *what = plain ? all ? "shown" : "none" : !hook_state ? "elsewhere" : !all ? "none" : k == 0 ? "notasked" : k == E_KINDS + 1 ? "own" : KIND[k - 1];
    printf("STEPS"); for (int i = 0; i < E_KINDS; i++) if (cnt[i]) printf(" %s:%lu:%.2f:%.1f", KIND[i], cnt[i], sum[i] / (double)cnt[i], top[i]); printf("\n"); tell();
    if (knocks) printf("KNOCK asked %lu worst_ms %.1f over20 %lu\n", knocks, knock_top, knocks20);
    printf("CARD late %lu unfetched %lu told_again %lu helped %lu asked %lu watch %d\n", late, unfetched, rung, helped, asked, can_watch()); if (how_kick) printf("KICKS look %lu/%lu bell %lu/%lu clock %lu/%lu ask %lu/%lu\n", kicks[0], freed[0], kicks[1], freed[1], kicks[2], freed[2], kicks[3], freed[3]);
    printf("PLAY how %s open_ms %.0f seconds %.1f film %.1f pictures %.0f missing %.0f decoded %u bad %u stalls %d worst_ms %.0f stalled_ms %.0f cause %s hook %d\n", how ? how : "-", opened, (t2 - t1) / 1000, m, pf - f0, pd - d0, pn, nbad, all, worst, lost, what, hook_state); fflush((FILE *)0); return 0;
}
// ---------- the disk by itself
static int cmp(const void *a, const void *b) { const double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }
static int disk(const char *path, double secs)
{
    enum { MB = 1 << 20, MOST = 4096 }; static char buf[MB + 4096]; char *b = (char *)(((size_t)buf + 4095) & ~4095ul); static double v[MOST]; const int f = open(path, 0); if (f < 0) { printf("STOP the movie cannot be read\n"); return 3; } fcntl(f, 48, 1);
    const long long z = lseek(f, 0, 2); long long at = 0; int n = 0; const double t0 = now(), end = t0 + secs * 1000; double next = t0;
    while (now() < end && n < MOST) { if (at + MB > z) at = 0; const double t = now(); const long g = pread(f, b, MB, at); const double e = now(); if (g != MB) { printf("STOP reading ends at %lld\n", at); return 3; } v[n++] = e - t; if (e - t > 40) printf("SLOW read at %.2f s took %.0f ms\n", (t - t0) / 1000, e - t); at += MB; next += 110; if (next > e) rest(next - e); else next = e; }
    if (!n) return 3; double top_ = 0; int o20 = 0, o100 = 0; for (int i = 0; i < n; i++) { if (v[i] > top_) top_ = v[i]; o20 += v[i] > 20; o100 += v[i] > 100; } qsort(v, (size_t)n, 8, cmp); printf("DISK reads %d typical_ms %.2f worst_ms %.1f over20 %d over100 %d\n", n, v[n / 2], top_, o20, o100); fflush((FILE *)0); return 0;
}
// ---------- the system's timers by themselves
extern int pthread_mutex_init(void *, const void *), pthread_mutex_lock(void *), pthread_cond_init(void *, const void *), pthread_cond_timedwait_relative_np(void *, void *, const Spec *);
typedef struct { double worst, end; unsigned long n, over5, over50; int kind; volatile int done; } Nap; static Nap naps[2];
static void *napper(void *a)
{
    Nap *k = a; uint64_t mu[8] = { 0 }, cv[6] = { 0 }; pthread_mutex_init(mu, 0); pthread_cond_init(cv, 0); pthread_mutex_lock(mu); const Spec s = { 0, 50000 }, l = { 0, 8000000 };
    while (now() < k->end) { const double t = now(); if (k->kind == 0) { for (int i = 0; i < 90; i++) { const double u = now(); nanosleep(&s, 0); const double e = now() - u - 0.05; k->n++; if (e > k->worst) k->worst = e; k->over5 += e > 5; k->over50 += e > 50; if (e > 20) printf("SLOW sleep of 0.05 ms at %.2f s took %.0f ms\n", (u - k->end) / 1000, e); } rest(10); }
        else { pthread_cond_timedwait_relative_np(cv, mu, &l); const double e = now() - t - 8; k->n++; if (e > k->worst) k->worst = e; k->over5 += e > 5; k->over50 += e > 50; if (e > 20) printf("SLOW wait of 8 ms at %.2f s took %.0f ms more\n", (t - k->end) / 1000, e); } }
    k->done = 1; return 0;
}
static int timers(double secs)
{
    void *t; for (int i = 0; i < 2; i++) { naps[i].kind = i; naps[i].end = now() + secs * 1000; pthread_create(&t, 0, napper, &naps[i]); } while (!naps[0].done || !naps[1].done) rest(200);
    printf("TIMERS short %lu worst_ms %.2f over5 %lu over50 %lu long %lu worst_ms %.2f over5 %lu over50 %lu\n", naps[0].n, naps[0].worst, naps[0].over5, naps[0].over50, naps[1].n, naps[1].worst, naps[1].over5, naps[1].over50); fflush((FILE *)0); return 0;
}
// ---------- for good: only while a film plays (macOS then keeps the screen on, and says so)
extern int IOPMCopyAssertionsStatus(void **); extern const void *CFDictionaryGetValue(const void *, const void *); extern unsigned char CFNumberGetValue(const void *, long, void *); extern void CFRelease(const void *);
static int film_on(void) { void *d = 0; int v = 0; if (IOPMCopyAssertionsStatus(&d) || !d) return 0; const void *n = CFDictionaryGetValue(d, str("PreventUserIdleDisplaySleep")); if (n) CFNumberGetValue(n, 9, &v); CFRelease(d); return v > 0; }
extern int proc_listallpids(void *, int), proc_name(int, void *, unsigned);
static int runs(const char *name) { static int p[4096]; char n[64]; const int k = proc_listallpids(p, sizeof p); for (int i = 0; i < k && i < 4096; i++) { n[0] = 0; if (proc_name(p[i], n, sizeof n) > 0 && !strcmp(n, name)) return 1; } return 0; }
static int keep(const char *how, const char *path, const char *prog)
{
    film_path = path; int on = 0; NSApplication *app = has(how, "show") ? helper() : nil; for (;;) { @autoreleasepool { const int f = film_on() || (prog && runs(prog)); if (f && !on) { on = 1; wake(how); if (app) show(); } else if (!f && on) { on = 0; __atomic_store_n(&awake, 0, __ATOMIC_RELEASE); if (app) { [dot orderOut:nil]; run(app, 60); } rest(300); } } if (app && on) run(app, 900); else rest(on ? 900 : 700); }
}
static int alone(const char *how, double secs)
{
    film_path = "/System/Library/CoreServices/SystemVersion.plist"; wake(how); NSApplication *app = has(how, "show") ? helper() : nil; if (app) show(); const double e = now() + secs * 1000; while (now() < e) { if (app) run(app, 100); else rest(100); } __atomic_store_n(&awake, 0, __ATOMIC_RELEASE); rest(150);
    printf("AWAKE how %s seconds %.0f asked %lu worst_ms %.1f over20 %lu\n", how, secs, knocks, knock_top, knocks20); fflush((FILE *)0); return 0;
}
int main(int c, char **v)
{
    @autoreleasepool {
        if (c == 4 && !strcmp(v[1], "awake")) { const int r = alone(v[2], atof(v[3])); _exit(r); }
        if ((c == 4 || c == 5) && !strcmp(v[1], "play")) { const int r = play(v[2], atof(v[3]), c == 5 ? v[4] : 0); fflush((FILE *)0); _exit(r); }
        if (c == 4 && !strcmp(v[1], "disk")) { const int r = disk(v[2], atof(v[3])); fflush((FILE *)0); _exit(r); }
        if (c == 3 && !strcmp(v[1], "timers")) { const int r = timers(atof(v[2])); fflush((FILE *)0); _exit(r); }
        if ((c == 4 || c == 5) && !strcmp(v[1], "keep")) return keep(v[2], v[3], c == 5 ? v[4] : 0);
    }
    return 2;
}

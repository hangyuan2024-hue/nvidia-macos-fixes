// mactest6 shaders LIBRARY CORE      the video editor's own shaders with the library they lean on: how many the driver takes, and whether two of them draw the right picture
// mactest6 play MOVIE SECONDS         a movie in a window, played the way QuickTime Player does it: how many pictures came late or not at all, and when
// mactest6 compositor                 what the screen compositor asks of the driver: memory it may only read, and video pictures; right picture? how long does it hold the caller up?
// mactest6 cores                      which processor numbers are fast ones and which are slow ones
// mactest6 light SECONDS              short work sixty times a second, as when a film plays: how fast does the processor run it?
#include "mac.h"
#include "../kext/snap.h"
typedef struct { int64_t value; int32_t scale; uint32_t flags; int64_t epoch; } CMTime;
@interface NSURL : NSObject + (NSURL *)fileURLWithPath:(NSString *)p; @end
@interface NSRunLoop : NSObject + (NSRunLoop *)currentRunLoop; - (BOOL)runMode:(NSString *)m beforeDate:(id)d; @end
@interface AVPlayerItem : NSObject - (NSInteger)status; - (CMTime)currentTime; - (CMTime)duration; @end
@interface AVPlayer : NSObject + (AVPlayer *)playerWithURL:(NSURL *)u; - (void)play; - (void)pause; - (void)setMuted:(BOOL)m; - (AVPlayerItem *)currentItem; - (NSError *)error; @end
@interface AVPlayerLayer : CALayer + (AVPlayerLayer *)playerLayerWithPlayer:(AVPlayer *)p; - (BOOL)isReadyForDisplay; @end
@interface CALayer (More) + (id)layer; - (void)addSublayer:(CALayer *)l; @end
@protocol Lib - (id)newFunctionWithName:(NSString *)n constantValues:(id)v error:(NSError **)e; - (id)newFunctionWithName:(NSString *)n; - (NSArray *)functionNames; @end
@protocol Dev - (id)newLibraryWithURL:(NSURL *)u error:(NSError **)e; - (id)newDynamicLibraryWithURL:(NSURL *)u error:(NSError **)e; - (id)newComputePipelineStateWithDescriptor:(id)d options:(NSUInteger)o reflection:(id *)r error:(NSError **)e;
- (id)newBufferWithBytesNoCopy:(void *)p length:(NSUInteger)n options:(NSUInteger)o deallocator:(void (^)(void *, NSUInteger))b; - (id)newTextureWithDescriptor:(id)d iosurface:(void *)s plane:(NSUInteger)p; @end
@protocol Buf - (id)newTextureWithDescriptor:(id)d offset:(NSUInteger)o bytesPerRow:(NSUInteger)r; @end
@interface MTLRenderPipelineDescriptor (Dyn) - (void)setFragmentPreloadedLibraries:(NSArray *)a; @end
@interface MTLComputePipelineDescriptor : NSObject - (void)setComputeFunction:(id)f; - (void)setPreloadedLibraries:(NSArray *)a; @end
@interface NSArray (One) + (NSArray *)arrayWithObject:(id)o; @end
@interface NSNumber : NSObject + (NSNumber *)numberWithUnsignedLong:(unsigned long)v; @end
@interface NSMutableDictionary : NSObject - (void)setObject:(id)o forKey:(id)k; @end
@interface NSMutableArray : NSArray - (void)addObject:(id)o; @end
extern id objc_msgSend(id, SEL, ...); extern SEL sel_registerName(const char *); extern double fabs(double); extern double fmax(double, double); extern double atof(const char *);
@interface NSDate : NSObject + (NSDate *)dateWithTimeIntervalSinceNow:(double)s; @end
static id<MTLDevice> dev; static id<MTLCommandQueue> queue; static NSArray *core;
static double now(void) { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }
static NSString *str(const char *s) { return [NSString stringWithUTF8String:s]; }
static const char *why(NSError *e) { const char *s = e ? [[e localizedDescription] UTF8String] : 0; return s ? s : "no reason given"; }
static void stop(const char *what, NSError *e) { printf("STOP %s: %s\n", what, why(e)); fflush((FILE *)0); _exit(3); }
// ---------- shaders
static id<MTLTexture> picture(NSUInteger fmt, NSUInteger w, NSUInteger h, const void *px, NSUInteger row)
{
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:fmt width:w height:h mipmapped:NO]; [d setUsage:px ? 1 : 5]; [d setStorageMode:px ? 1 : 2]; id<MTLTexture> t = [dev newTextureWithDescriptor:d]; if (!t) stop("texture", nil);
    if (px) { const MTLRegion r = { { 0, 0, 0 }, { w, h, 1 } }; [t replaceRegion:r mipmapLevel:0 withBytes:px bytesPerRow:row]; } return t;
}
static id<MTLRenderPipelineState> pipe(id v, id f, NSError **e)
{
    MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor]; for (unsigned i = 0; i < 2; i++) { MTLVertexAttribute *a = [[vd attributes] objectAtIndexedSubscript:i]; [a setFormat:29]; [a setOffset:i * 8]; [a setBufferIndex:1]; } [(MTLVertexLayout *)[[vd layouts] objectAtIndexedSubscript:1] setStride:16];
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new]; [d setVertexFunction:v]; [d setFragmentFunction:f]; [d setVertexDescriptor:vd]; [(MTLColorSlot *)[[d colorAttachments] objectAtIndexedSubscript:0] setPixelFormat:115]; if (core) [d setFragmentPreloadedLibraries:core]; id p = [dev newRenderPipelineStateWithDescriptor:d error:e]; [d release]; return p;
}
typedef struct { const void *p; unsigned n; } Bytes;
static float half(uint16_t h) { const int e = h >> 10 & 31; if (e == 31) return 99; double v = e ? 1 + (h & 1023) / 1024.0 : (h & 1023) / 512.0; for (int i = e; i < 15; i++) v /= 2; for (int i = 15; i < e; i++) v *= 2; return (float)(h >> 15 ? -v : v); }
static float *draw(id pl, id *t, int nt, const Bytes *b, int nb, NSUInteger w, NSUInteger h)   // RGBA in floats
{
    static const float quad[16] = { -1, -1, 0, 1, 1, -1, 1, 1, -1, 1, 0, 0, 1, 1, 1, 0 }, unit[16] = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }; id<MTLTexture> out = picture(115, w, h, 0, 0); id<MTLBuffer> back = [dev newBufferWithLength:w * h * 8 options:0]; float *res = malloc(w * h * 16);
    MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new]; [sd setMinFilter:1]; [sd setMagFilter:1]; id sm = [dev newSamplerStateWithDescriptor:sd]; id<MTLCommandBuffer> c = [queue commandBuffer];
    MTLRenderPassDescriptor *pd = [MTLRenderPassDescriptor renderPassDescriptor]; MTLPassSlot *s = [[pd colorAttachments] objectAtIndexedSubscript:0]; [s setTexture:out]; [s setLoadAction:2]; [s setStoreAction:1]; const MTLClearColor k = { 9, 9, 9, 9 }; [s setClearColor:k];
    id<MTLRenderCommandEncoder> e = [c renderCommandEncoderWithDescriptor:pd]; [e setRenderPipelineState:pl]; [e setVertexBytes:unit length:64 atIndex:0]; [e setVertexBytes:quad length:64 atIndex:1];
    for (int i = 0; i < nt; i++) [e setFragmentTexture:t[i] atIndex:(NSUInteger)i]; for (int i = 0; i < nb; i++) [e setFragmentBytes:b[i].p length:b[i].n atIndex:(NSUInteger)i]; [e setFragmentSamplerState:sm atIndex:0]; [e drawPrimitives:4 vertexStart:0 vertexCount:4]; [e endEncoding];
    id<MTLBlitCommandEncoder> bl = [c blitCommandEncoder]; const MTLOrigin o = { 0, 0, 0 }; const MTLSize z = { w, h, 1 }; [bl copyFromTexture:out sourceSlice:0 sourceLevel:0 sourceOrigin:o sourceSize:z toBuffer:back destinationOffset:0 destinationBytesPerRow:w * 8 destinationBytesPerImage:w * h * 8]; [bl endEncoding];
    [c commit]; [c waitUntilCompleted]; if ([c status] != 4) stop("drawing", [c error]); const uint16_t *b2 = [back contents]; for (NSUInteger i = 0; i < w * h * 4; i++) res[i] = half(b2[i]); return res;
}
static int shaders(const char *path, const char *cpath)
{
    NSError *e = nil; if (cpath) { id k = [(id<Dev>)dev newDynamicLibraryWithURL:[NSURL fileURLWithPath:str(cpath)] error:&e]; printf("CORE %s\n", k ? "loaded" : why(e)); if (k) { core = [NSArray arrayWithObject:k]; [core retain]; } e = nil; } id<Lib> l = [(id<Dev>)dev newLibraryWithURL:[NSURL fileURLWithPath:str(path)] error:&e]; if (!l) stop("library", e); NSArray *names = [l functionNames]; const NSUInteger n = [names count]; if (!n) stop("empty library", nil);
    MTLFunctionConstantValues *c = [MTLFunctionConstantValues new]; const BOOL yes = YES; [c setConstantValue:&yes type:53 atIndex:0]; id vs = [l newFunctionWithName:str("COMMON_MVP_vs_main")]; if (!vs) stop("vertex function", nil);
    int ok = 0, bad = 0, made = 0, failed = 0, kern = 0, kbad = 0; const double t0 = now(); id lan = nil, hdr = nil;
    for (NSUInteger i = 0; i < n; i++) {
        NSString *s = [names objectAtIndex:i]; const char *u = [s UTF8String]; const size_t z = strlen(u); e = nil; id f = [l newFunctionWithName:s constantValues:c error:&e]; if (!f) { if (bad++ < 4) printf("REFUSED %s: %.160s\n", u, why(e)); continue; } ok++;
        if (z > 8 && !strcmp(u + z - 8, "_cs_main") && kern + kbad < 12) { e = nil; MTLComputePipelineDescriptor *d = [MTLComputePipelineDescriptor new]; [d setComputeFunction:f]; if (core) [d setPreloadedLibraries:core]; id p = [(id<Dev>)dev newComputePipelineStateWithDescriptor:d options:0 reflection:0 error:&e]; [d release]; if (p) kern++; else if (kbad++ < 2) printf("NOKERNEL %s: %.900s\n", u, why(e)); continue; }
        if ((z > 5 && !strcmp(u + z - 5, "_main")) || !strcmp(u, "COLOR") || now() - t0 > 60000) continue;   // drawing functions only, and those that take a picture
        e = nil; id p = pipe(vs, f, &e); if (p) made++; else if (failed++ < 4) printf("NOPIPE %s: %.900s\n", u, why(e)); if (!strcmp(u, "TEXTURE_MVP_RGBA_LANCZOS")) lan = p; else if (!strcmp(u, "HLG2SDR_Y_CB_CR_TO_RGBA")) hdr = p; else [p release];
    }
    printf("SHADERS %d taken %d refused %d drawable %d failed %d computing %d failed %d in %.1f s\n", (int)n, ok, bad, made, failed, kern, kbad, (now() - t0) / 1000); fflush((FILE *)0); int good = 0;
    if (lan) {   // fine scaling: an even colour stays even, a slope stays the same slope
        static uint8_t px[48][64][4]; for (int y = 0; y < 48; y++) for (int x = 0; x < 64; x++) { px[y][x][0] = (uint8_t)(x * 4); px[y][x][1] = (uint8_t)(y * 5); px[y][x][2] = 77; px[y][x][3] = 255; } id t[1] = { picture(70, 64, 48, px, 256) }; const int zero = 0; const Bytes b[1] = { { &zero, 4 } };
        const float *o = draw(lan, t, 1, b, 1, 160, 120); double w = 0; for (int y = 12; y < 108; y++) for (int x = 12; x < 148; x++) { const float *p = o + (y * 160 + x) * 4; const double r = ((x + 0.5) * 64 / 160 - 0.5) * 4 / 255, g = ((y + 0.5) * 48 / 120 - 0.5) * 5 / 255; w = fmax(w, fmax(fabs((double)p[0] - r), fmax(fabs((double)p[1] - g), fabs((double)p[2] - 77.0 / 255)))); }
        printf("SCALING worst %.4f %s\n", w, w < 0.025 ? "right" : "WRONG"); good += w < 0.025;
    } else printf("SCALING no\n");
    if (hdr) {   // phone HDR to ordinary colours: grey stays grey, brighter stays brighter, red stays red
        static uint16_t y[2][64], cc[2][64][2]; for (int i = 0; i < 64; i++) { y[0][i] = (uint16_t)((64 + 876.0 * i / 63) / 1023 * 65535); cc[0][i][0] = cc[0][i][1] = (uint16_t)(512.0 / 1023 * 65535); y[1][i] = (uint16_t)((64 + 876 * 0.35) / 1023 * 65535); cc[1][i][0] = (uint16_t)((512 - 896 * 0.12) / 1023 * 65535); cc[1][i][1] = (uint16_t)((512 + 896 * 0.32) / 1023 * 65535); }
        id ty = picture(20, 64, 2, y, 128), tc = picture(60, 64, 2, cc, 256), t[3] = { ty, tc, ty }; static const float m[12] = { 1, 1, 1, 0, 0, -0.16455f, 1.8814f, 0, 1.4746f, -0.57135f, 0, 0 }, yv[4] = { 0.2627f, 0.678f, 0.0593f, 0 }, g[12] = { 1.6605f, -0.1246f, -0.0182f, 0, -0.5876f, 1.1329f, -0.1006f, 0, -0.0728f, -0.0083f, 1.1187f, 0 }, so[4] = { 1023.0f / 876, 1023.0f / 896, 64.0f / 1023, 512.0f / 1023 }, one = 1; const int none = 0; int any = 0;
        for (int k = 0; k < 12; k++) {   // the two ways it can map, each switched fully on and off, for a bright and a less bright phone picture
            static const float peak[3] = { 1000, 203, 100 }; const float kind = (float)(k & 1), mix = k & 2 ? 0 : 1, nits = peak[k >> 2]; const Bytes b[9] = { { m, 48 }, { yv, 16 }, { g, 48 }, { so, 16 }, { &nits, 4 }, { &mix, 4 }, { &none, 4 }, { &one, 4 }, { &kind, 4 } }; const float *o = draw(hdr, t, 3, b, 9, 64, 2); double grey = 0, last = -1; int up = 1, real = 1;
            for (int i = 0; i < 64; i++) { const float *p = o + i * 4; for (int j = 0; j < 3; j++) real &= p[j] > -0.01f && p[j] < 1.5f; grey = fmax(grey, fmax(fabs((double)p[0] - (double)p[1]), fabs((double)p[1] - (double)p[2]))); up &= (double)p[1] > last - 0.002; last = p[1]; }
            const float *q = o + (64 + 32) * 4; const int right = real && up && grey < 0.03 && o[63 * 4 + 1] - o[1] > 0.3f && q[0] > q[1] && q[0] > q[2]; any |= right;
            printf("HDR way %d mix %d peak %d grey off %.4f rising %d levels %.3f %.3f %.3f %.3f red %.3f %.3f %.3f %s\n", k & 1, (int)mix, (int)nits, grey, up, (double)o[1], (double)o[21 * 4 + 1], (double)o[42 * 4 + 1], (double)o[63 * 4 + 1], (double)q[0], (double)q[1], (double)q[2], right ? "right" : "WRONG");
        }
        good += any;
    } else printf("HDR no\n");
    printf("RESULT %s\n", bad == 0 && failed < 5 && kbad == 0 && good == 2 ? "all right" : "not all"); return bad == 0 && failed < 5 && kbad == 0 && good == 2 ? 0 : 1;
}
// ---------- playing
static double seconds(CMTime t) { return t.scale ? (double)t.value / t.scale : 0; }
static double number(id o, const char *a, const char *b, int real) { if (!o) return -1; SEL s = sel_registerName(a); if (![o respondsToSelector:s]) s = sel_registerName(b); if (![o respondsToSelector:s]) return -1; return real ? ((double (*)(id, SEL))objc_msgSend)(o, s) : (double)((unsigned long (*)(id, SEL))objc_msgSend)(o, s); }
static void run(NSApplication *app, double ms) { const double e = now() + ms; while (now() < e) { @autoreleasepool { NSEvent *v = [app nextEventMatchingMask:~0ull untilDate:[NSDate dateWithTimeIntervalSinceNow:0.02] inMode:NSDefaultRunLoopMode dequeue:YES]; if (v) [app sendEvent:v]; } } }
typedef struct { unsigned t[4]; } Ticks; extern unsigned mach_host_self(void); extern int host_processor_info(unsigned, int, unsigned *, Ticks **, unsigned *);
static unsigned load(Ticks *o) { unsigned n = 0, c = 0; Ticks *p = 0; if (host_processor_info(mach_host_self(), 2, &n, &p, &c) || !p) return 0; if (n > 64) n = 64; memcpy(o, p, n * sizeof *o); return n; }
static void busy(const Ticks *a, const Ticks *b, unsigned n) { printf("CPU"); for (unsigned i = 0; i < n; i++) { const unsigned id = b[i].t[2] - a[i].t[2], all = id + (b[i].t[0] - a[i].t[0]) + (b[i].t[1] - a[i].t[1]) + (b[i].t[3] - a[i].t[3]); printf(" %u", all ? 100 - 100 * id / all : 0); } printf("\n"); }
extern FILE *popen(const char *, const char *); extern int pclose(FILE *); extern char *fgets(char *, int, FILE *);
static double compositor_s(void) { char b[64]; double s = -1; FILE *p = popen("/bin/ps -o time= -p $(/usr/bin/pgrep -x WindowServer | /usr/bin/head -n 1) 2>/dev/null", "r"); if (!p) return -1; if (fgets(b, sizeof b, p)) { char *c = b; s = 0; while (1) { char *e = c; while (*e && *e != ':') e++; const int more = *e == ':'; *e = 0; s = s * 60 + atof(c); if (!more) break; c = e + 1; } } pclose(p); return s; }
extern int sysctlbyname(const char *, void *, size_t *, void *, size_t);
static struct cs_snaps s0, s1; static double hz(void) { uint64_t f = 0; size_t z = sizeof f; return sysctlbyname("machdep.tsc.frequency", &f, &z, 0, 0) || !f ? 2918.4 : (double)f / 1e6; }
static int snap(struct cs_snaps *s) { size_t z = sizeof *s; return !sysctlbyname("debug.corespeed.snap", s, &z, 0, 0) && z == sizeof *s && s->n && s->n <= 64; }   // only while the speed driver is loaded
static void speeds(const struct cs_snaps *a, const struct cs_snaps *b, char *o, size_t room, size_t *at)   // speed of the fast cores while they worked / of the slow ones / what macOS asked for on average (x100 MHz)
{
    double f[2][2] = { { 0 } }, ask = 0, n = 0; for (unsigned i = 0; i < b->n; i++) { const struct cs_snap *p = &a->c[i], *q = &b->c[i]; const int k = q->type != 0x40; f[k][0] += (double)(q->aperf - p->aperf); f[k][1] += (double)(q->mperf - p->mperf); if (!k) { ask += q->sum; n += q->calls; } }
    if (*at < room - 40) *at += (size_t)snprintf(o + *at, room - *at, " %.0f/%.0f/%.0f", f[0][1] > 0 ? f[0][0] / f[0][1] * hz() : 0.0, f[1][1] > 0 ? f[1][0] / f[1][1] * hz() : 0.0, n ? ask / n : 0.0);
}
static int play(const char *path, double secs)
{
    NSApplication *app = [NSApplication sharedApplication]; [app setActivationPolicy:0]; [app finishLaunching]; NSScreen *scr = [NSScreen mainScreen]; if (!scr) stop("screen", nil); const CGRect f = [scr frame]; const double w = f.s.w * 0.8, h = w * 9 / 16; const CGRect r = { { (f.s.w - w) / 2, (f.s.h - h) / 2 }, { w, h } };
    NSWindow *win = [[NSWindow alloc] initWithContentRect:r styleMask:1 backing:2 defer:NO]; AVPlayer *p = [AVPlayer playerWithURL:[NSURL fileURLWithPath:str(path)]]; [p retain]; [p setMuted:YES]; AVPlayerLayer *l = [AVPlayerLayer playerLayerWithPlayer:p]; [l retain]; const CGRect in = { { 0, 0 }, { w, h } }; [l setFrame:in]; [l setContentsScale:[scr backingScaleFactor]];
    CALayer *root = [CALayer layer]; NSView *v = [win contentView]; [v setLayer:root]; [v setWantsLayer:YES]; [root addSublayer:l]; [win makeKeyAndOrderFront:nil]; [app activateIgnoringOtherApps:YES];
    const double t0 = now(); while (![l isReadyForDisplay] && now() - t0 < 15000) run(app, 50); if (![l isReadyForDisplay]) stop("the movie does not open", [p error]); const double opened = now() - t0, whole = seconds([[p currentItem] duration]); if (whole > 2.6 && secs > whole - 1.6) secs = whole - 1.6; [p play]; run(app, 1000);
    SEL ms = sel_registerName("videoPerformanceMetrics"); const int has = [l respondsToSelector:ms]; id a = has ? ((id (*)(id, SEL))objc_msgSend)(l, ms) : nil; const double f0 = number(a, "totalNumberOfVideoFrames", "totalNumberOfFrames", 0), d0 = number(a, "numberOfDroppedVideoFrames", "numberOfDroppedFrames", 0), m0 = seconds([[p currentItem] currentTime]), t1 = now(), late0 = number(a, "totalFrameDelay", "totalAccumulatedFrameDelay", 1);
    static Ticks c0[64], c1[64]; const double w0 = compositor_s(); const unsigned nc = load(c0); char line[1024], fast[1024]; size_t at = 0, fat = 0; double pf = f0, pd = d0; const int sp = snap(&s0);
    while (now() - t1 < secs * 1000 - 100) { run(app, 500); id b = has ? ((id (*)(id, SEL))objc_msgSend)(l, ms) : nil; const double f = number(b, "totalNumberOfVideoFrames", "totalNumberOfFrames", 0), q = number(b, "numberOfDroppedVideoFrames", "numberOfDroppedFrames", 0); if (at < sizeof line - 40) at += (size_t)snprintf(line + at, sizeof line - at, " %.0f/%.0f", q - pd, f - pf); pf = f; pd = q; if (sp && snap(&s1)) { speeds(&s0, &s1, fast, sizeof fast, &fat); s0 = s1; } }
    if (nc && load(c1) == nc) busy(c0, c1, nc); const double w1 = compositor_s(); if (at) printf("HALVES missing/pictures%s\n", line); if (fat) printf("SPEED fast/slow/asked%s\n", fast); if (sp) { printf("CORES"); for (unsigned i = 0; i < s1.n; i++) printf(" %x:%llx:%llx:%u-%u", s1.c[i].type, s1.c[i].now, s1.c[i].system, s1.c[i].lo, s1.c[i].hi); printf("\n"); } a = has ? ((id (*)(id, SEL))objc_msgSend)(l, ms) : nil; const double f1 = number(a, "totalNumberOfVideoFrames", "totalNumberOfFrames", 0), d1 = number(a, "numberOfDroppedVideoFrames", "numberOfDroppedFrames", 0), m1 = seconds([[p currentItem] currentTime]), late1 = number(a, "totalFrameDelay", "totalAccumulatedFrameDelay", 1);
    const double shown = f1 - f0 > 0 ? f1 - f0 : (m1 - m0) * 60; printf("PLAY open_ms %.0f pictures %.0f missing %.0f late_s %.2f movie %.2f of %.2f s metrics %s compositor_ms %.2f\n", opened, f1 - f0, d1 - d0, late1 - late0, m1 - m0, (now() - t1) / 1000, a ? "yes" : "no", w0 >= 0 && w1 >= w0 && shown > 0 ? (w1 - w0) * 1000 / shown : -1.0); [p pause]; fflush((FILE *)0); return 0;
}
// ---------- the compositor's part
extern void setprogname(const char *); extern unsigned mach_task_self_; extern int mach_vm_allocate(unsigned, uint64_t *, uint64_t, int), mach_vm_deallocate(unsigned, uint64_t, uint64_t), mach_make_memory_entry_64(unsigned, uint64_t *, uint64_t, int, unsigned *, unsigned), mach_vm_map(unsigned, uint64_t *, uint64_t, uint64_t, int, unsigned, uint64_t, int, int, int, unsigned), mach_port_deallocate(unsigned, unsigned);
extern void *IOSurfaceCreate(id), *IOSurfaceGetBaseAddressOfPlane(void *, size_t); extern size_t IOSurfaceGetBytesPerRowOfPlane(void *, size_t); extern int IOSurfaceLock(void *, uint32_t, uint32_t *), IOSurfaceUnlock(void *, uint32_t, uint32_t *); extern uint32_t IOSurfaceGetID(void *), IOSurfaceGetSeed(void *); extern void IOSurfaceSetValue(void *, id, id); extern void CFRelease(const void *);
static const char *msl = "#include <metal_stdlib>\nusing namespace metal;\nstruct V { float4 p [[position]]; };\nvertex V vs(uint i [[vertex_id]]) { V o; o.p = float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); return o; }\n"
    "constexpr sampler s(coord::pixel, filter::nearest, address::clamp_to_edge);\nfragment float4 one(V i [[stage_in]], texture2d<float> t [[texture(0)]]) { return t.sample(s, floor(i.p.xy) * 8 + 3.5); }\n"
    "fragment float4 two(V i [[stage_in]], texture2d<float> y [[texture(0)]], texture2d<float> c [[texture(1)]]) { const float2 q = floor(i.p.xy); const float2 u = c.sample(s, q * 4 + 1.5).rg; return float4(y.sample(s, q * 8 + 3.5).r, u.x, u.y, 1); }\n";
static id lib_, pone, ptwo, target, back;
static id simple(const char *f) { NSError *e = nil; MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new]; [d setVertexFunction:[lib_ newFunctionWithName:str("vs")]]; [d setFragmentFunction:[lib_ newFunctionWithName:str(f)]]; [(MTLColorSlot *)[[d colorAttachments] objectAtIndexedSubscript:0] setPixelFormat:70]; id p = [dev newRenderPipelineStateWithDescriptor:d error:&e]; if (!p) stop(f, e); return p; }
typedef struct { double bind, commit, whole; } Cost;
static int cmp(const void *a, const void *b) { const double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }
static const uint8_t *shot(id p, id a, id b, NSUInteger w, NSUInteger h, Cost *k)   // one picture, the way the compositor does it: one pass, the textures bound, the buffer handed in
{
    const double t0 = now(); id<MTLCommandBuffer> c = [queue commandBuffer]; MTLRenderPassDescriptor *pd = [MTLRenderPassDescriptor renderPassDescriptor]; MTLPassSlot *s = [[pd colorAttachments] objectAtIndexedSubscript:0]; [s setTexture:target]; [s setLoadAction:0]; [s setStoreAction:1];
    id<MTLRenderCommandEncoder> e = [c renderCommandEncoderWithDescriptor:pd]; const MTLViewport vp = { 0, 0, (double)w, (double)h, 0, 1 }; [e setViewport:vp]; [e setRenderPipelineState:p]; const double t1 = now(); [e setFragmentTexture:a atIndex:0]; if (b) [e setFragmentTexture:b atIndex:1]; const double t2 = now(); [e drawPrimitives:3 vertexStart:0 vertexCount:3]; [e endEncoding];
    id<MTLBlitCommandEncoder> bl = [c blitCommandEncoder]; const MTLOrigin o = { 0, 0, 0 }; const MTLSize z = { w, h, 1 }; [bl copyFromTexture:target sourceSlice:0 sourceLevel:0 sourceOrigin:o sourceSize:z toBuffer:back destinationOffset:0 destinationBytesPerRow:w * 4 destinationBytesPerImage:w * h * 4]; [bl endEncoding];
    const double t3 = now(); [c commit]; const double t4 = now(); [c waitUntilCompleted]; if ([c status] != 4) stop("drawing", [c error]); k->bind = t2 - t1; k->commit = t4 - t3; k->whole = now() - t0; return [back contents];
}
enum { W = 3840, H = 2400, VH = 2160, PICS = 60 }; static double cb[3][PICS];
static void costs(const char *what, int n, int wrong) { for (int i = 0; i < 3; i++) qsort(cb[i], (size_t)n, 8, cmp); printf("%s wrong %d bind_ms %.3f commit_ms %.3f whole_ms %.3f worst_bind %.3f worst_commit %.3f\n", what, wrong, cb[0][n / 2], cb[1][n / 2], cb[2][n / 2], cb[0][n - 1], cb[1][n - 1]); fflush((FILE *)0); }
static uint8_t val(int x, int y, int f, int k) { return (uint8_t)(k == 0 ? x * 3 + f * 5 : k == 1 ? y * 7 + f : (x ^ y) + f * 11); }
static int shared(uint64_t bytes, uint64_t *rw, uint64_t *ro) { unsigned port = 0; uint64_t n = bytes; *rw = *ro = 0; if (mach_vm_allocate(mach_task_self_, rw, bytes, 1)) return 0; if (mach_make_memory_entry_64(mach_task_self_, &n, *rw, 1, &port, 0) || n != bytes) return 0; const int r = mach_vm_map(mach_task_self_, ro, bytes, 0, 1, port, 0, 0, 1, 1, 2); mach_port_deallocate(mach_task_self_, port); return !r; }
static int readonly_(void)   // a picture in another program's memory, which the compositor may only read
{
    const NSUInteger row = W * 4, bytes = row * H; uint64_t rw, ro; if (!shared(bytes, &rw, &ro)) { printf("READONLY no shared memory\n"); return 0; }
    for (NSUInteger y = 0; y < H; y++) memset((void *)(rw + y * row), (int)(y & 255), row);
    id b = [(id<Dev>)dev newBufferWithBytesNoCopy:(void *)ro length:bytes options:0 deallocator:0]; if (!b) { printf("READONLY no buffer\n"); return 0; }
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:80 width:W height:H mipmapped:NO]; [d setUsage:1]; [d setStorageMode:0]; id t = [(id<Buf>)b newTextureWithDescriptor:d offset:0 bytesPerRow:row]; if (!t) { printf("READONLY no texture\n"); return 0; } int wrong = 0;
    for (int f = 0; f < PICS; f++) {   // the other program changes the picture between two updates: the change must be seen
        for (int y = 0; y < H / 8; y++) { uint8_t *p = (uint8_t *)rw + (NSUInteger)(y * 8 + 3) * row; for (int x = 0; x < W / 8; x++) { uint8_t *q = p + (x * 8 + 3) * 4; q[0] = val(x, y, f, 0); q[1] = val(x, y, f, 1); q[2] = val(x, y, f, 2); q[3] = 255; } }
        Cost k; const uint8_t *g = shot(pone, t, nil, W / 8, H / 8, &k); cb[0][f] = k.bind; cb[1][f] = k.commit; cb[2][f] = k.whole; int bad = 0; for (int y = 0; y < H / 8; y++) for (int x = 0; x < W / 8; x++) { const uint8_t *q = g + (y * (W / 8) + x) * 4; bad += q[0] != val(x, y, f, 2) || q[1] != val(x, y, f, 1) || q[2] != val(x, y, f, 0); } wrong += bad != 0;
    }
    costs("READONLY", PICS, wrong); [t release]; [b release]; mach_vm_deallocate(mach_task_self_, ro, bytes); mach_vm_deallocate(mach_task_self_, rw, bytes);
    int lost = 0, made = 0;   // many small ones, made and given back
    for (int i = 0; i < 300; i++) { @autoreleasepool { const NSUInteger r2 = 1920 * 4, z = r2 * 480; if (!shared(z, &rw, &ro)) { lost++; continue; } memset((void *)rw, i & 255, z); b = [(id<Dev>)dev newBufferWithBytesNoCopy:(void *)ro length:z options:0 deallocator:0]; d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:80 width:1920 height:480 mipmapped:NO]; [d setUsage:1]; [d setStorageMode:0]; t = b ? [(id<Buf>)b newTextureWithDescriptor:d offset:0 bytesPerRow:r2] : nil;
        if (!t) lost++; else { Cost k; const uint8_t *g = shot(pone, t, nil, 240, 60, &k); lost += g[0] != (i & 255) || g[240 * 60 * 4 - 3] != (i & 255); made++; } [t release]; [b release]; mach_vm_deallocate(mach_task_self_, ro, z); mach_vm_deallocate(mach_task_self_, rw, z); } }
    printf("MANY made %d wrong %d\n", made, lost); fflush((FILE *)0); return wrong == 0 && lost == 0;
}
static void put(NSMutableDictionary *d, const char *k, unsigned long v) { [d setObject:[NSNumber numberWithUnsignedLong:v] forKey:str(k)]; }
static void *film(int ten)   // one picture of a film the way the decoder hands it over: brightness and colour as two planes in shared memory
{
    const unsigned long k = ten ? 2 : 1, row = W * k, a = row * VH, all = a + a / 2; NSMutableDictionary *d = [NSMutableDictionary new]; put(d, "IOSurfaceWidth", W); put(d, "IOSurfaceHeight", VH); put(d, "IOSurfacePixelFormat", ten ? 0x78343230 : 0x34323076); put(d, "IOSurfaceAllocSize", all); NSMutableArray *p = [NSMutableArray new];
    for (unsigned long i = 0; i < 2; i++) { NSMutableDictionary *q = [NSMutableDictionary new]; put(q, "IOSurfacePlaneWidth", W >> i); put(q, "IOSurfacePlaneHeight", VH >> i); put(q, "IOSurfacePlaneBytesPerElement", k << i); put(q, "IOSurfacePlaneBytesPerRow", row); put(q, "IOSurfacePlaneOffset", i ? a : 0); put(q, "IOSurfacePlaneSize", i ? a / 2 : a); [p addObject:q]; }
    [d setObject:p forKey:str("IOSurfacePlaneInfo")]; return IOSurfaceCreate(d);
}
static int pictures(int ten)
{
    enum { N = 6 }; void *s[N]; id y[N], c[N]; int wrong = 0; const char *what = ten ? "TENBIT" : "EIGHTBIT";
    for (int i = 0; i < N; i++) { s[i] = film(ten); if (!s[i]) { printf("%s no surface\n", what); return 0; } for (int p = 0; p < 2; p++) { MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:ten ? (p ? 60 : 20) : (p ? 30 : 10) width:W >> p height:VH >> p mipmapped:NO]; [d setUsage:1]; id t = [(id<Dev>)dev newTextureWithDescriptor:d iosurface:s[i] plane:(NSUInteger)p]; if (!t) { printf("%s no texture\n", what); return 0; } if (p) c[i] = t; else y[i] = t; } }
    for (int f = 0; f < PICS; f++) {
        void *m = s[f % N]; if (IOSurfaceLock(m, 0, 0)) { printf("%s no lock\n", what); return 0; } uint8_t *py = IOSurfaceGetBaseAddressOfPlane(m, 0), *pc = IOSurfaceGetBaseAddressOfPlane(m, 1); const size_t ry = IOSurfaceGetBytesPerRowOfPlane(m, 0), rc = IOSurfaceGetBytesPerRowOfPlane(m, 1);
        for (int j = 0; j < VH / 8; j++) { uint8_t *a = py + (size_t)(j * 8 + 3) * ry, *b = pc + (size_t)(j * 4 + 1) * rc; for (int i = 0; i < W / 8; i++) { const uint8_t v = val(i, j, f, 0), u = val(i, j, f, 1), w = val(i, j, f, 2); if (ten) { a[(i * 8 + 3) * 2] = a[(i * 8 + 3) * 2 + 1] = v; b[(i * 4 + 1) * 4] = b[(i * 4 + 1) * 4 + 1] = u; b[(i * 4 + 1) * 4 + 2] = b[(i * 4 + 1) * 4 + 3] = w; } else { a[i * 8 + 3] = v; b[(i * 4 + 1) * 2] = u; b[(i * 4 + 1) * 2 + 1] = w; } } }
        IOSurfaceUnlock(m, 0, 0); if (ten) IOSurfaceSetValue(m, str("org.nvmtl.p010.pool-frame.v1"), [NSNumber numberWithUnsignedLong:(unsigned long)IOSurfaceGetID(m) << 32 | IOSurfaceGetSeed(m)]);   // the decoder's mark
        Cost k; const uint8_t *g = shot(ptwo, y[f % N], c[f % N], W / 8, VH / 8, &k); cb[0][f] = k.bind; cb[1][f] = k.commit; cb[2][f] = k.whole; int bad = 0; for (int j = 0; j < VH / 8; j++) for (int i = 0; i < W / 8; i++) { const uint8_t *q = g + (j * (W / 8) + i) * 4; bad += q[0] != val(i, j, f, 0) || q[1] != val(i, j, f, 1) || q[2] != val(i, j, f, 2); } wrong += bad != 0;
    }
    costs(what, PICS, wrong); for (int i = 0; i < N; i++) { [y[i] release]; [c[i] release]; CFRelease(s[i]); } return wrong == 0;
}
static int compositor(void)
{
    NSError *e = nil; lib_ = [dev newLibraryWithSource:str(msl) options:nil error:&e]; if (!lib_) stop("shader", e); pone = simple("one"); ptwo = simple("two"); target = picture(70, W / 8, H / 8, 0, 0); back = [dev newBufferWithLength:(W / 8) * (H / 8) * 4 options:0];
    const int a = readonly_(), b = pictures(0), c = pictures(1); printf("COMPOSITOR %s\n", a && b && c ? "all right" : "not all"); return a && b && c ? 0 : 1;
}
// ---------- fast and slow processors
extern int pthread_create(void **, const void *, void *(*)(void *), void *), pthread_join(void *, void **), pthread_cpu_number_np(size_t *); static uint64_t done_[64][64], took[64][64];
static void *spin(void *a)
{
    const size_t me = (size_t)a; uint64_t x = me + 1; const double end = now() + 1500;
    while (now() < end) { size_t c0 = 0, c1 = 0; pthread_cpu_number_np(&c0); const uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); for (int i = 0; i < 200000; i++) x = x * 6364136223846793005ull + 1442695040888963407ull; const uint64_t t1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); pthread_cpu_number_np(&c1); if (c0 == c1 && c0 < 64) { done_[me][c0] += 200000; took[me][c0] += t1 - t0; } }
    return (void *)(size_t)(x | 1);
}
static int cores(void)
{
    static Ticks t[64]; unsigned n = load(t); if (!n) n = 14; void *th[64]; for (size_t i = 0; i < n; i++) pthread_create(&th[i], 0, spin, (void *)i); for (unsigned i = 0; i < n; i++) pthread_join(th[i], 0);
    printf("CORES %u steps per microsecond:", n); for (unsigned c = 0; c < n; c++) { uint64_t a = 0, b = 0; for (unsigned i = 0; i < n; i++) { a += done_[i][c]; b += took[i][c]; } printf(" %.0f", b ? (double)a * 1000 / (double)b : 0.0); } printf("\n"); return 0;
}
// ---------- short work sixty times a second
extern int pthread_set_qos_class_self_np(unsigned, int); extern int usleep(unsigned);
static int light(double secs)
{
    enum { PARTS = 4, STEPS = 4000000, MOST = 600 }; static double v[PARTS][MOST]; uint64_t x = 1; int n = 0, fast = 0; pthread_set_qos_class_self_np(0x21, 0); const double end = now() + secs * 1000; double next = now();   // as eager as the program that draws the screen
    const int sp = snap(&s0);
    while (now() < end && n < MOST) {
        size_t c0 = 99, c1 = 98; pthread_cpu_number_np(&c0); double t = now();
        for (int k = 0; k < PARTS; k++) { for (int i = 0; i < STEPS; i++) x = x * 6364136223846793005ull + 1442695040888963407ull; const double u = now(); v[k][n] = STEPS / (u - t) / 1000 / 2; t = u; }   // a fast core makes two steps in each of its cycles
        pthread_cpu_number_np(&c1); fast += c0 == c1 && c0 < 6; n++; next += 1000.0 / 60; const double w = next - now(); if (w > 0) usleep((unsigned)(w * 1000)); else next = now();
    }
    if (!n) return 1; for (int k = 0; k < PARTS; k++) qsort(v[k], (size_t)n, 8, cmp); printf("LIGHT mhz first %.0f then %.0f %.0f %.0f lowest %.0f times %d on_fast %d x %d\n", v[0][n / 2], v[1][n / 2], v[2][n / 2], v[3][n / 2], v[0][n / 20], n, fast, (int)(x & 1));
    if (sp && snap(&s1)) { char b[64]; size_t at = 0; speeds(&s0, &s1, b, sizeof b, &at); printf("SPEED fast/slow/asked%s\n", b); } return 0;
}
int main(int c, char **v)
{
    @autoreleasepool {
        if (c == 2 && !strcmp(v[1], "cores")) { const int r = cores(); fflush((FILE *)0); _exit(r); }
        if (c == 3 && !strcmp(v[1], "light")) { const int r = light(atof(v[2])); fflush((FILE *)0); _exit(r); }
        if (c == 2 && !strcmp(v[1], "compositor")) setprogname("WindowServer");   // the driver goes by the name: this process gets what the compositor gets
        if (c == 4 && !strcmp(v[1], "play")) { const int r = play(v[2], atof(v[3])); fflush((FILE *)0); _exit(r); }
        dev = MTLCreateSystemDefaultDevice(); if (!dev) stop("device", nil); queue = [dev newCommandQueue]; if ((c == 3 || c == 4) && !strcmp(v[1], "shaders")) { const int r = shaders(v[2], c == 4 ? v[3] : 0); fflush((FILE *)0); _exit(r); }
        if (c == 2 && !strcmp(v[1], "compositor")) { const int r = compositor(); fflush((FILE *)0); _exit(r); }
    }
    return 2;
}

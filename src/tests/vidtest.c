// Encoder test for the video editor's path: how fast does a video encoder take 4K pictures, and is the result right?
// enctest LIBRARY|- ENTRY CODEC(h264|hevc) FORMAT(nv12|bgra|x420) WRITER(cpu|gpu) LOAD(0|1) MILLISECONDS MBIT
// enctest pipe MOVIE LIBRARY|- ENTRY CODEC OUTPUT(nv12|bgra) PICTURES MBIT: decode, two passes on the card, encode, like an export
// enctest info MOVIE
// enctest dec LIBRARY|- ENTRY CODEC(h264|hevc) FORMAT(nv12|x420) LOAD(0|1): the card encodes 36 pictures; the card's decoder must give back exactly what the processor's decoder gives
// enctest cpu
#include <stdint.h>
#include <stddef.h>
#ifndef W
#define W 3840
#define H 2160
#define CHECK 36
#endif
#define NP 3
#ifndef TESTING
int printf(const char *, ...); int atoi(const char *); void *malloc(size_t); void free(void *); int strcmp(const char *, const char *); size_t strlen(const char *);
#endif
// ---------- plain C, also compiled and tested elsewhere: three pictures that move, and the comparison
static uint16_t *refY[NP], *refC[NP];                     // what a decoder should give back, 10 bits
static unsigned tri(unsigned v, unsigned p) { v %= 2 * p; return v < p ? v : 2 * p - v; }
static uint32_t rnd = 1; static unsigned noise(unsigned n) { rnd = rnd * 1664525u + 1013904223u; return (rnd >> 24) % n; }
static void yuv_picture(int k, int ten, uint8_t *y, size_t ys, uint8_t *c, size_t cs)
{
    rnd = 77u + (uint32_t)k;
    for (unsigned r = 0; r < H; r++) for (unsigned x = 0; x < W; x++) {
        const unsigned X = x + 24u * (unsigned)k, Y = r + 8u * (unsigned)k, v = 40 + tri(X, 640) * 100 / 640 + tri(Y, 360) * 50 / 360 + (((X >> 4) ^ (Y >> 4)) & 1) * 12 + noise(4), t = v * 4 + (ten ? noise(4) : 0);
        refY[k][r * W + x] = (uint16_t)t; if (ten) ((uint16_t *)(y + r * ys))[x] = (uint16_t)(t << 6); else y[r * ys + x] = (uint8_t)v; }
    for (unsigned r = 0; r < H / 2; r++) for (unsigned x = 0; x < W; x++) {
        const unsigned X = (x >> 1) + 12u * (unsigned)k, Y = r + 4u * (unsigned)k, v = x & 1 ? 170 - tri(Y, 270) * 60 / 270 : 90 + tri(X, 480) * 60 / 480, t = v * 4;
        refC[k][r * W + x] = (uint16_t)t; if (ten) ((uint16_t *)(c + r * cs))[x] = (uint16_t)(t << 6); else c[r * cs + x] = (uint8_t)v; }
}
static void bgra_picture(int k, uint8_t *p, size_t st)
{
    rnd = 99u + (uint32_t)k;
    for (unsigned r = 0; r < H; r += 2) for (unsigned x = 0; x < W; x += 2) {
        const unsigned X = x + 24u * (unsigned)k, Y = r + 8u * (unsigned)k, n = noise(4), R = 30 + tri(X, 640) * 180 / 640 + n, G = 40 + tri(Y, 360) * 150 / 360 + n, B = 60 + tri(X + Y, 500) * 120 / 500 + n;
        for (unsigned j = 0; j < 4; j++) { uint8_t *q = p + (r + (j >> 1)) * st + (x + (j & 1)) * 4; q[0] = (uint8_t)B; q[1] = (uint8_t)G; q[2] = (uint8_t)R; q[3] = 255; }
        const double f = 0.2126 * R + 0.7152 * G + 0.0722 * B, y = 16 + f * 219 / 255, u = 128 + (B - f) / 1.8556 * 224 / 255, v = 128 + (R - f) / 1.5748 * 224 / 255; const uint16_t t = (uint16_t)(y * 4 + 0.5);
        for (unsigned j = 0; j < 4; j++) refY[k][(r + (j >> 1)) * W + x + (j & 1)] = t;
        refC[k][r / 2 * W + x] = (uint16_t)(u * 4 + 0.5); refC[k][r / 2 * W + x + 1] = (uint16_t)(v * 4 + 0.5);
    }
}
static double log10_(double v)                            // enough for a score in decibels
{
    int e = 0; while (v >= 10) { v /= 10; e++; } while (v < 1) { v *= 10; e--; }
    const double t = (v - 3.1622776601683795) / (v + 3.1622776601683795), q = t * t; double s = 0, p = t; for (int i = 1; i < 40; i += 2) { s += p / i; p *= q; } return e + 0.5 + 2 * s / 2.302585092994046;
}
static double score(const uint16_t *ref, const uint8_t *p, size_t st, int ten, unsigned rows)
{
    double e = 0; unsigned long n = 0;
    for (unsigned r = 0; r < rows; r += 3) { const uint16_t *a = ref + (size_t)r * W, *w = (const uint16_t *)(p + r * st); const uint8_t *b = p + r * st; uint64_t s = 0;
        for (unsigned x = 0; x < W; x++) { const int d = (int)a[x] - (ten ? w[x] >> 6 : b[x] * 4); s += (uint64_t)(d * d); } e += (double)s; n += W; }
    e /= (double)n; return e < 0.01 ? 80 : 10 * log10_(1020.0 * 1020.0 / e);
}
#ifndef TESTING
// ---------- macOS
typedef const void *Ref; typedef struct { int64_t value; int32_t scale; uint32_t flags; int64_t epoch; } CMTime;
extern Ref kCFBooleanTrue, kCFBooleanFalse; extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
Ref CFDictionaryCreate(Ref, const void **, const void **, long, const void *, const void *); Ref CFNumberCreate(Ref, long, const void *); void CFRelease(Ref); Ref CFRetain(Ref);
Ref CFStringCreateWithCString(Ref, const char *, uint32_t); unsigned char CFStringGetCString(Ref, char *, long, uint32_t); Ref CFURLCreateFromFileSystemRepresentation(Ref, const uint8_t *, long, unsigned char); unsigned char CFBooleanGetValue(Ref);
Ref CMSampleBufferGetFormatDescription(Ref); CMTime CMSampleBufferGetPresentationTimeStamp(Ref); Ref CMSampleBufferGetDataBuffer(Ref); size_t CMBlockBufferGetDataLength(Ref);
uint64_t CMVideoFormatDescriptionGetDimensions(Ref); uint32_t CMFormatDescriptionGetMediaSubType(Ref);
extern Ref kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferIOSurfacePropertiesKey, kCVPixelBufferMetalCompatibilityKey, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, kCVMetalTextureUsage;
int CVPixelBufferCreate(Ref, size_t, size_t, uint32_t, Ref, Ref *); int CVPixelBufferLockBaseAddress(Ref, uint64_t); int CVPixelBufferUnlockBaseAddress(Ref, uint64_t); void CVBufferSetAttachment(Ref, Ref, Ref, uint32_t);
void *CVPixelBufferGetBaseAddressOfPlane(Ref, size_t); size_t CVPixelBufferGetBytesPerRowOfPlane(Ref, size_t); void *CVPixelBufferGetBaseAddress(Ref); size_t CVPixelBufferGetBytesPerRow(Ref); uint32_t CVPixelBufferGetPixelFormatType(Ref);
typedef void (*DecCb)(void *, void *, int32_t, uint32_t, Ref, CMTime, CMTime); typedef struct { DecCb cb; void *ref; } DecRec;
int VTDecompressionSessionCreate(Ref, Ref, Ref, Ref, const DecRec *, Ref *); int VTDecompressionSessionDecodeFrame(Ref, Ref, uint32_t, void *, uint32_t *);
int VTDecompressionSessionWaitForAsynchronousFrames(Ref); void VTDecompressionSessionInvalidate(Ref);
int VTSessionCopyProperty(Ref, Ref, Ref, void *); int VTSessionSetProperty(Ref, Ref, Ref); extern Ref kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder;
extern Ref kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder, kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder, kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder;
extern Ref kVTCompressionPropertyKey_AverageBitRate, kVTCompressionPropertyKey_ExpectedFrameRate, kVTCompressionPropertyKey_ProfileLevel, kVTCompressionPropertyKey_EncoderID, kVTProfileLevel_H264_High_AutoLevel, kVTProfileLevel_HEVC_Main_AutoLevel, kVTProfileLevel_HEVC_Main10_AutoLevel;
typedef void (*EncCb)(void *, void *, int32_t, uint32_t, Ref);
int VTCompressionSessionCreate(Ref, int32_t, int32_t, uint32_t, Ref, Ref, Ref, EncCb, void *, Ref *); int VTCompressionSessionEncodeFrame(Ref, Ref, CMTime, CMTime, Ref, void *, uint32_t *); int VTCompressionSessionCompleteFrames(Ref, CMTime); void VTCompressionSessionInvalidate(Ref);
void *MTLCreateSystemDefaultDevice(void); int CVMetalTextureCacheCreate(Ref, Ref, void *, Ref, Ref *); int CVMetalTextureCacheCreateTextureFromImage(Ref, Ref, Ref, Ref, unsigned long, size_t, size_t, size_t, Ref *); void *CVMetalTextureGetTexture(Ref);
void *objc_getClass(const char *); void *sel_registerName(const char *); void objc_msgSend(void); void *objc_autoreleasePoolPush(void); void objc_autoreleasePoolPop(void *);
typedef void *Sem; Sem dispatch_semaphore_create(long); long dispatch_semaphore_wait(Sem, uint64_t); long dispatch_semaphore_signal(Sem);
typedef void *Th; int pthread_create(Th *, const void *, void *(*)(void *), void *); int usleep(unsigned); uint64_t clock_gettime_nsec_np(int); typedef struct FILE FILE; int fflush(FILE *); void _exit(int);
void *dlopen(const char *, int); void *dlsym(void *, const char *); char *dlerror(void); int setenv(const char *, const char *, int);
#define S(x) sel_registerName(x)
#define MSG(R, ...) ((R (*)(void *, void *, ##__VA_ARGS__))objc_msgSend)
static double now(void) { return (double)clock_gettime_nsec_np(6) / 1e6; }
static Ref dict(int n, const void **k, const void **v) { return CFDictionaryCreate(NULL, k, v, n, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks); }
static Ref str(const char *s) { return CFStringCreateWithCString(NULL, s, 0x08000100); }
static Ref num(int v) { return CFNumberCreate(NULL, 3, &v); }
typedef struct { unsigned long x, y, z; } Vec;
static volatile int stop; static long copied; static void *device;
static void *copies(void *x)                              // what an export does at the same time: data between memory and the card
{
    (void)x; const unsigned long n = 96ul << 20;
    void *q = MSG(void *)(device, S("newCommandQueue")), *a = MSG(void *, unsigned long, unsigned long)(device, S("newBufferWithLength:options:"), n, 0ul), *b = MSG(void *, unsigned long, unsigned long)(device, S("newBufferWithLength:options:"), n, 32ul), *last[3] = { 0 };
    if (!q || !a || !b) { printf("no copy load\n"); return NULL; }
    for (int k = 0; !stop; k++) {
        void *pool = objc_autoreleasePoolPush(), *cb = MSG(void *)(q, S("commandBuffer")), *e = MSG(void *)(cb, S("blitCommandEncoder"));
        for (int up = 1; up >= 0; up--) MSG(void, void *, unsigned long, void *, unsigned long, unsigned long)(e, S("copyFromBuffer:sourceOffset:toBuffer:destinationOffset:size:"), up ? a : b, 0ul, up ? b : a, 0ul, n);
        MSG(void)(e, S("endEncoding")); MSG(void)(cb, S("commit")); const int s = k % 3;
        if (last[s]) { MSG(void)(last[s], S("waitUntilCompleted")); MSG(void)(last[s], S("release")); copied += 192; }
        last[s] = MSG(void *)(cb, S("retain")); objc_autoreleasePoolPop(pool);
    }
    for (int s = 0; s < 3; s++) if (last[s]) MSG(void)(last[s], S("waitUntilCompleted"));
    return NULL;
}
static Sem slots; static long done, errors; static int firsterr; static uint64_t bytes; static Ref keep[CHECK]; static long kept;
static void encoded(void *r, void *f, int32_t st, uint32_t info, Ref s)
{
    (void)r; (void)f; (void)info;
    if (st || !s) { errors++; if (!firsterr) firsterr = st; }
    else { Ref b = CMSampleBufferGetDataBuffer(s); if (b) bytes += CMBlockBufferGetDataLength(b); if (kept < CHECK) keep[kept++] = CFRetain(s); done++; }
    dispatch_semaphore_signal(slots);
}
static int ten; static long shown, lost; static double lowY = 99, lowC = 99, sumY, sumC;
static void decoded(void *ref, void *fr, int32_t st, uint32_t info, Ref img, CMTime p, CMTime du)
{
    (void)ref; (void)fr; (void)info; (void)du;
    if (st || !img) { lost++; return; }
    if (CVPixelBufferLockBaseAddress(img, 1)) { lost++; return; }
    const int k = (int)(p.scale ? p.value * 30 / p.scale % NP : 0);
    const double y = score(refY[k], CVPixelBufferGetBaseAddressOfPlane(img, 0), CVPixelBufferGetBytesPerRowOfPlane(img, 0), ten, H), c = score(refC[k], CVPixelBufferGetBaseAddressOfPlane(img, 1), CVPixelBufferGetBytesPerRowOfPlane(img, 1), ten, H / 2);
    CVPixelBufferUnlockBaseAddress(img, 1); sumY += y; sumC += c; shown++; if (y < lowY) lowY = y; if (c < lowC) lowC = c;
}
static void check(void)                                   // decode with the processor and compare with what went in
{
    if (!kept) return;
    const DecRec cb = { decoded, NULL }; Ref ds = NULL, hw = NULL, none = dict(0, NULL, NULL);
    Ref spec = dict(1, (const void *[]){ kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder }, (const void *[]){ kCFBooleanFalse });
    Ref attrs = dict(2, (const void *[]){ kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferIOSurfacePropertiesKey }, (const void *[]){ num(ten ? 0x78343230 : 0x34323076), none });
    const int st = VTDecompressionSessionCreate(NULL, CMSampleBufferGetFormatDescription(keep[0]), spec, attrs, &cb, &ds);
    if (st) { printf("decoder did not open: %d\n", st); lost = kept; return; }
    VTSessionCopyProperty(ds, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder, NULL, &hw); if (hw && CFBooleanGetValue(hw)) printf("note: checked with the card's decoder\n");
    for (long i = 0; i < kept; i++) { uint32_t info = 0; if (VTDecompressionSessionDecodeFrame(ds, keep[i], 0, NULL, &info)) lost++; }
    VTDecompressionSessionWaitForAsynchronousFrames(ds); VTDecompressionSessionInvalidate(ds);
}
static void results(void) { printf("CHECK %ld lost %ld luma %.1f low %.1f chroma %.1f low %.1f\n", shown, lost, shown ? sumY / (double)shown : 0, shown ? lowY : 0, shown ? sumC / (double)shown : 0, shown ? lowC : 0); }
static int movie_info(const char *path)
{
    Ref url = CFURLCreateFromFileSystemRepresentation(NULL, (const uint8_t *)path, (long)strlen(path), 0);
    void *asset = MSG(void *, Ref, Ref)(objc_getClass("AVURLAsset"), S("URLAssetWithURL:options:"), url, NULL), *tracks = MSG(void *, Ref)(asset, S("tracksWithMediaType:"), str("vide"));
    if (!tracks || !MSG(unsigned long)(tracks, S("count"))) { printf("no video track\n"); return 1; }
    void *track = MSG(void *, unsigned long)(tracks, S("objectAtIndex:"), 0ul), *fd = MSG(void *)(track, S("formatDescriptions"));
    Ref f = MSG(unsigned long)(fd, S("count")) ? MSG(Ref, unsigned long)(fd, S("objectAtIndex:"), 0ul) : NULL; const uint32_t cc = f ? CMFormatDescriptionGetMediaSubType(f) : 0x3f3f3f3f; const uint64_t wh = f ? CMVideoFormatDescriptionGetDimensions(f) : 0;
    printf("MOVIE %d x %d %c%c%c%c %.2f fps %.1f Mbit/s\n", (int)(uint32_t)wh, (int)(wh >> 32), cc >> 24, cc >> 16 & 255, cc >> 8 & 255, cc & 255, (double)MSG(float)(track, S("nominalFrameRate")), (double)MSG(float)(track, S("estimatedDataRate")) / 1e6);
    return 0;
}
static int take_library(const char *lib, const char *entry, uint32_t codec)
{
    if (strcmp(lib, "-")) {
        setenv("NVENCVT_AMPERE_ENC", "1", 1);
        void *h = dlopen(lib, 2); if (!h) { printf("library: %s\n", dlerror()); return 4; }
        void *f = dlsym(h, entry); if (!f) { printf("no entry\n"); return 4; }
        int r;
        if (!strcmp(entry, "NVEncVT_RegisterCodecs")) r = ((int (*)(int, unsigned))f)(3000, 2);
        else {
            int (*reg)(uint32_t, Ref, void *) = (int (*)(uint32_t, Ref, void *))dlsym((void *)-2, "VTRegisterVideoEncoderWithInfo"); if (!reg) { printf("no registration\n"); return 4; }
            r = reg(codec, dict(3, (const void *[]){ str("CMClassImplementationID"), str("VTRating"), str("VTIsHardwareAccelerated") }, (const void *[]){ str("test.nvenc"), num(3000), kCFBooleanTrue }), f);
        }
        if (r) { printf("registration: %d\n", r); return 4; }
    }
    return 0;
}
static Ref open_encoder(uint32_t codec, int mbit)
{
    Ref cs = NULL, spec = dict(1, (const void *[]){ kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder }, (const void *[]){ kCFBooleanTrue });
    slots = dispatch_semaphore_create(5); const int st = VTCompressionSessionCreate(NULL, W, H, codec, spec, NULL, NULL, encoded, NULL, &cs); if (st) { printf("encoder did not open: %d\n", st); return NULL; }
    VTSessionSetProperty(cs, kVTCompressionPropertyKey_AverageBitRate, num(mbit * 1000000)); VTSessionSetProperty(cs, kVTCompressionPropertyKey_ExpectedFrameRate, num(30));
    VTSessionSetProperty(cs, kVTCompressionPropertyKey_ProfileLevel, codec == 0x68766331 ? ten ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_High_AutoLevel);
    return cs;
}
static void tag(Ref pb)
{
    CVBufferSetAttachment(pb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, 1); CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, 1); CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, 1);
}
// ---------- decode -> two passes on the card -> encode
static const char *KERNELS = "#include <metal_stdlib>\nusing namespace metal;\n"
    "kernel void to_rgb(texture2d<float, access::read> y [[texture(0)]], texture2d<float, access::read> c [[texture(1)]], texture2d<float, access::write> o [[texture(2)]], uint2 p [[thread_position_in_grid]]) {\n"
    " float Y = (y.read(p).r - 0.0625f) * 1.1689f; float2 C = (c.read(p / 2).rg - float2(0.5f)) * 1.1429f;\n"
    " float3 v = saturate(float3(Y + 1.4746f * C.y, Y - 0.1646f * C.x - 0.5714f * C.y, Y + 1.8814f * C.x));\n"
    " float3 hi = (exp((v - float3(0.5599f)) / 0.1788f) + float3(0.2847f)) / 12.0f, lo = v * v / 3.0f; v = select(hi, lo, v <= float3(0.5f));\n"
    " float l = max(dot(v, float3(0.2627f, 0.6780f, 0.0593f)), 0.0001f); v = v * pow(l, 0.2f);\n"
    " v = float3(dot(v, float3(1.6605f, -0.5876f, -0.0728f)), dot(v, float3(-0.1246f, 1.1329f, -0.0083f)), dot(v, float3(-0.0182f, -0.1006f, 1.1187f)));\n"
    " o.write(float4(pow(saturate(v * 2.0f), float3(0.4545f)), 1.0f), p); }\n"
    "kernel void to_bgra(texture2d<float, access::read> i [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], uint2 p [[thread_position_in_grid]]) { o.write(saturate(i.read(p)), p); }\n"
    "kernel void to_nv12(texture2d<float, access::read> i [[texture(0)]], texture2d<float, access::write> y [[texture(1)]], texture2d<float, access::write> c [[texture(2)]], uint2 p [[thread_position_in_grid]]) {\n"
    " float3 v = saturate(i.read(p).rgb); float Y = dot(v, float3(0.2126f, 0.7152f, 0.0722f)); y.write(float4(Y * 0.8588f + 0.0627f, 0.0f, 0.0f, 1.0f), p);\n"
    " if ((p.x & 1u) == 0u && (p.y & 1u) == 0u) { c.write(float4((v.b - Y) / 1.8556f * 0.8784f + 0.502f, (v.r - Y) / 1.5748f * 0.8784f + 0.502f, 0.0f, 1.0f), p / 2); } }\n";
#define MAXM 400
static Ref msamples[MAXM]; static int mcount; static Ref ring[8]; static long rin, rlost; static Sem rfree, rfull;
static void picture_out(void *ref, void *fr, int32_t st, uint32_t info, Ref img, CMTime p, CMTime du)
{
    (void)ref; (void)fr; (void)info; (void)p; (void)du;
    if (st || !img) { rlost++; dispatch_semaphore_signal(rfull); return; }                 // counted, but nothing to take
    dispatch_semaphore_wait(rfree, ~0ull); ring[rin % 8] = CFRetain(img); __atomic_add_fetch(&rin, 1, __ATOMIC_SEQ_CST); dispatch_semaphore_signal(rfull);
}
static Ref dsession;
static void *decode_all(void *x) { (void)x; for (int i = 0; i < mcount; i++) { uint32_t info = 0; if (VTDecompressionSessionDecodeFrame(dsession, msamples[i], 1, NULL, &info)) { rlost++; dispatch_semaphore_signal(rfull); } } VTDecompressionSessionWaitForAsynchronousFrames(dsession); return NULL; }
static int pipe_test(int ac, char **av)
{
    (void)ac; const char *path = av[2], *lib = av[3], *entry = av[4]; const uint32_t codec = !strcmp(av[5], "hevc") ? 0x68766331 : 0x61766331; const int bgra = !strcmp(av[6], "bgra"), mbit = atoi(av[8]); int want = atoi(av[7]); if (want > MAXM) want = MAXM;
    device = MTLCreateSystemDefaultDevice(); if (!device) { printf("no graphics card\n"); return 3; }
    usleep(300000); { const int r = take_library(lib, entry, codec); if (r) return r; }
    void *pool = objc_autoreleasePoolPush(), *err = NULL;
    Ref url = CFURLCreateFromFileSystemRepresentation(NULL, (const uint8_t *)path, (long)strlen(path), 0), fmt = NULL;
    void *asset = MSG(void *, Ref, Ref)(objc_getClass("AVURLAsset"), S("URLAssetWithURL:options:"), url, NULL), *tracks = MSG(void *, Ref)(asset, S("tracksWithMediaType:"), str("vide"));
    if (!tracks || !MSG(unsigned long)(tracks, S("count"))) { printf("no video track\n"); return 4; }
    void *track = MSG(void *, unsigned long)(tracks, S("objectAtIndex:"), 0ul), *rd = MSG(void *, void *, void **)(objc_getClass("AVAssetReader"), S("assetReaderWithAsset:error:"), asset, &err), *out = MSG(void *, void *, void *)(objc_getClass("AVAssetReaderTrackOutput"), S("assetReaderTrackOutputWithTrack:outputSettings:"), track, NULL);
    if (!rd || !out) { printf("cannot read the movie\n"); return 4; }
    MSG(void, void *)(rd, S("addOutput:"), out); if (!MSG(signed char)(rd, S("startReading"))) { printf("reading did not start\n"); return 4; }
    while (mcount < want) { Ref s = MSG(Ref)(out, S("copyNextSampleBuffer")); if (!s) break; if (!CMSampleBufferGetDataBuffer(s)) { CFRelease(s); continue; } if (!fmt) fmt = CFRetain(CMSampleBufferGetFormatDescription(s)); msamples[mcount++] = s; }
    objc_autoreleasePoolPop(pool); if (!mcount) { printf("empty movie\n"); return 4; }
    const uint64_t wh = CMVideoFormatDescriptionGetDimensions(fmt); if (wh != ((uint64_t)H << 32 | W)) { printf("not a 3840 x 2160 movie\n"); return 4; }
    void *lb = MSG(void *, Ref, void *, void **)(device, S("newLibraryWithSource:options:error:"), str(KERNELS), NULL, &err), *ps[2] = { 0 }; if (!lb) { printf("the shader did not compile\n"); return 5; }
    for (int i = 0; i < 2; i++) { void *f = MSG(void *, Ref)(lb, S("newFunctionWithName:"), str(i ? bgra ? "to_bgra" : "to_nv12" : "to_rgb")); if (f) ps[i] = MSG(void *, void *, void **)(device, S("newComputePipelineStateWithFunction:error:"), f, &err); if (!ps[i]) { printf("no pipeline %d\n", i); return 5; } }
    void *td = MSG(void *, unsigned long, unsigned long, unsigned long, signed char)(objc_getClass("MTLTextureDescriptor"), S("texture2DDescriptorWithPixelFormat:width:height:mipmapped:"), 115ul, (unsigned long)W, (unsigned long)H, 0);
    MSG(void, unsigned long)(td, S("setStorageMode:"), 2ul); MSG(void, unsigned long)(td, S("setUsage:"), 3ul); void *mid = MSG(void *, void *)(device, S("newTextureWithDescriptor:"), td), *q = MSG(void *)(device, S("newCommandQueue")); Ref cache = NULL;
    if (!mid || !q || CVMetalTextureCacheCreate(NULL, NULL, device, NULL, &cache)) { printf("no textures\n"); return 5; }
    enum { NO = 8 }; Ref none = dict(0, NULL, NULL), attrs = dict(2, (const void *[]){ kCVPixelBufferIOSurfacePropertiesKey, kCVPixelBufferMetalCompatibilityKey }, (const void *[]){ none, kCFBooleanTrue }), pb[NO] = { 0 }, ot[NO][2] = { { 0 } }, use = dict(1, (const void *[]){ kCVMetalTextureUsage }, (const void *[]){ num(7) });
    for (int i = 0; i < NO; i++) { if (CVPixelBufferCreate(NULL, W, H, bgra ? 0x42475241 : 0x34323076, attrs, &pb[i])) { printf("no picture buffer\n"); return 5; } tag(pb[i]);
        for (int p = 0; p < (bgra ? 1 : 2); p++) if (CVMetalTextureCacheCreateTextureFromImage(NULL, cache, pb[i], use, bgra ? 80 : p ? 30 : 10, (size_t)W >> p, (size_t)H >> p, (size_t)p, &ot[i][p])) { printf("no texture\n"); return 5; } }
    const DecRec cb = { picture_out, NULL }; Ref dattrs = dict(3, (const void *[]){ kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferIOSurfacePropertiesKey, kCVPixelBufferMetalCompatibilityKey }, (const void *[]){ num(0x78343230), none, kCFBooleanTrue });
    int st = VTDecompressionSessionCreate(NULL, fmt, NULL, dattrs, &cb, &dsession); if (st) { printf("decoder did not open: %d\n", st); return 6; }
    Ref cs = open_encoder(codec, mbit); if (!cs) return 6;
    rfree = dispatch_semaphore_create(4); rfull = dispatch_semaphore_create(0); Th t; const double t0 = now(); pthread_create(&t, NULL, decode_all, NULL);
    double wd = 0, tx = 0, wg = 0, card = 0, em = 0; long k = 0, taken = 0; const CMTime inv = { 0, 0, 0, 0 };
    for (int n = 0; n < mcount && errors < 8; n++) {
        double a = now(); dispatch_semaphore_wait(rfull, ~0ull); if (taken >= __atomic_load_n(&rin, __ATOMIC_SEQ_CST)) continue; Ref img = ring[taken++ % 8]; double b = now(); wd += b - a;
        pool = objc_autoreleasePoolPush(); Ref it[2] = { 0 }; const int i = (int)(k % NO);
        for (int p = 0; p < 2; p++) CVMetalTextureCacheCreateTextureFromImage(NULL, cache, img, NULL, p ? 60 : 20, (size_t)W >> p, (size_t)H >> p, (size_t)p, &it[p]);
        a = now(); tx += a - b; dispatch_semaphore_wait(slots, ~0ull); em += now() - a; a = now();
        if (it[0] && it[1]) {
            void *c = MSG(void *)(q, S("commandBuffer")), *e = MSG(void *)(c, S("computeCommandEncoder"));
            void *in[2][3] = { { CVMetalTextureGetTexture(it[0]), CVMetalTextureGetTexture(it[1]), mid }, { mid, CVMetalTextureGetTexture(ot[i][0]), bgra ? NULL : CVMetalTextureGetTexture(ot[i][1]) } };
            for (int j = 0; j < 2; j++) { MSG(void, void *)(e, S("setComputePipelineState:"), ps[j]); for (unsigned long x = 0; x < 3; x++) if (in[j][x]) MSG(void, void *, unsigned long)(e, S("setTexture:atIndex:"), in[j][x], x);
                MSG(void, Vec, Vec)(e, S("dispatchThreadgroups:threadsPerThreadgroup:"), (Vec){ W / 8, H / 8, 1 }, (Vec){ 8, 8, 1 }); }
            MSG(void)(e, S("endEncoding")); MSG(void)(c, S("commit")); MSG(void)(c, S("waitUntilCompleted")); b = now(); wg += b - a; if (MSG(unsigned long)(c, S("status")) != 4) rlost++;
            if (MSG(signed char, void *)(c, S("respondsToSelector:"), S("GPUEndTime"))) card += (MSG(double)(c, S("GPUEndTime")) - MSG(double)(c, S("GPUStartTime"))) * 1000;
            if ((st = VTCompressionSessionEncodeFrame(cs, pb[i], (CMTime){ k, 30, 1, 0 }, inv, NULL, NULL, NULL))) { errors++; if (!firsterr) firsterr = st; dispatch_semaphore_signal(slots); }
            em += now() - b; k++;
        } else { rlost++; dispatch_semaphore_signal(slots); }
        for (int p = 0; p < 2; p++) if (it[p]) CFRelease(it[p]);
        CFRelease(img); dispatch_semaphore_signal(rfree); objc_autoreleasePoolPop(pool);
    }
    VTCompressionSessionCompleteFrames(cs, inv); const double el = now() - t0, n = k ? (double)k : 1; char id[96] = "?"; Ref nm = NULL; if (!VTSessionCopyProperty(cs, kVTCompressionPropertyKey_EncoderID, NULL, &nm) && nm) CFStringGetCString(nm, id, sizeof id, 0x08000100);
    printf("PIPE %s fps %.1f frames %ld lost %ld errors %ld %d\n", id, (double)done * 1000 / el, done, rlost, errors, firsterr);
    printf("STEPS wait-decoder %.1f textures %.1f card-wall %.1f card-busy %.1f encode %.1f mbit %.1f\n", wd / n, tx / n, wg / n, card / n, em / n, done ? (double)bytes * 8 * 30 / (double)done / 1e6 : 0);
    fflush(NULL); usleep(200000); _exit(0); return 0;
}
// ---------- the card's decoder against the processor's
static uint64_t mix(uint64_t h, uint64_t w) { h = (h ^ w) * 0x9E3779B97F4A7C15ull; return h ^ (h >> 29); }
static uint64_t picture_hash(Ref img)                     // every sample counts; of the 16 bits of a ten-bit sample the ten that are used
{
    uint64_t h = 7; const uint64_t M = ten ? 0xFFC0FFC0FFC0FFC0ull : ~0ull;
    for (size_t p = 0; p < 2; p++) { const uint8_t *b = CVPixelBufferGetBaseAddressOfPlane(img, p); const size_t st = CVPixelBufferGetBytesPerRowOfPlane(img, p), n = (size_t)W * (ten ? 2 : 1) / 8;
        for (size_t r = 0; r < (size_t)H >> p; r++) { const uint64_t *q = (const uint64_t *)(b + r * st); uint64_t a = r, c = 1; for (size_t x = 0; x + 2 <= n; x += 2) { a = mix(a, q[x] & M); c = mix(c, q[x + 1] & M); } h = mix(h, a ^ (c << 1)); } }
    return h;
}
static uint64_t hashes[2][CHECK]; static char have[2][CHECK]; static long wrong, gone, refused, seen; static int made; static int (*real_factory)(uint32_t, Ref, void *);
static int counted(uint32_t t, Ref al, void *out) { made++; return real_factory(t, al, out); }
static void hashed(void *ref, void *fr, int32_t st, uint32_t info, Ref img, CMTime p, CMTime du)
{
    const long w = (long)ref - 1, i = (long)fr; (void)info; (void)p; (void)du;
    if (i < 0 || i >= CHECK || st || !img || CVPixelBufferGetPixelFormatType(img) != (ten ? 0x78343230 : 0x34323076) || CVPixelBufferLockBaseAddress(img, 1)) return;
    hashes[w][i] = picture_hash(img); have[w][i] = 1; CVPixelBufferUnlockBaseAddress(img, 1);
}
static double pass(long w)                                // w: 0 the processor, 1 the card. Milliseconds, or below zero if it does not open
{
    const DecRec cb = { hashed, (void *)(w + 1) }; Ref ds = NULL, hw = NULL, none = dict(0, NULL, NULL);
    Ref spec = w ? dict(1, (const void *[]){ kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder }, (const void *[]){ kCFBooleanTrue }) : dict(1, (const void *[]){ kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder }, (const void *[]){ kCFBooleanFalse });
    Ref attrs = dict(2, (const void *[]){ kCVPixelBufferPixelFormatTypeKey, kCVPixelBufferIOSurfacePropertiesKey }, (const void *[]){ num(ten ? 0x78343230 : 0x34323076), none });
    const int st = VTDecompressionSessionCreate(NULL, CMSampleBufferGetFormatDescription(keep[0]), spec, attrs, &cb, &ds); if (st) { printf("decoder %ld did not open: %d\n", w, st); return -1; }
    VTSessionCopyProperty(ds, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder, NULL, &hw); const int is = hw ? CFBooleanGetValue(hw) != 0 : -1; if (is != (int)w) printf("note: decoder %ld, on the card %d\n", w, is);
    const double t = now(); for (long i = 0; i < kept; i++) { uint32_t info = 0; if (VTDecompressionSessionDecodeFrame(ds, keep[i], w ? 1 : 0, (void *)i, &info)) refused += w; }
    VTDecompressionSessionWaitForAsynchronousFrames(ds); const double el = now() - t; VTDecompressionSessionInvalidate(ds); return el;
}
static int dec_test(char **av)
{
    const char *lib = av[2], *entry = av[3]; const int hevc = !strcmp(av[4], "hevc"), load = atoi(av[6]); ten = !strcmp(av[5], "x420"); const uint32_t codec = hevc ? 0x68766331 : 0x61766331;
    device = MTLCreateSystemDefaultDevice(); if (!device) { printf("no graphics card\n"); return 3; }
    usleep(300000);
    if (strcmp(lib, "-")) {
        void *h = dlopen(lib, 2); if (!h) { printf("library: %s\n", dlerror()); return 4; }
        real_factory = (int (*)(uint32_t, Ref, void *))dlsym(h, entry); int (*reg)(uint32_t, Ref, void *) = (int (*)(uint32_t, Ref, void *))dlsym((void *)-2, "VTRegisterVideoDecoderWithInfo"); if (!real_factory || !reg) { printf("no entry\n"); return 4; }
        const int r = reg(codec, dict(3, (const void *[]){ str("CMClassImplementationID"), str("VTRating"), str("VTIsHardwareAccelerated") }, (const void *[]){ str("test.nvdec"), num(3000), kCFBooleanTrue }), (void *)counted); if (r) { printf("registration: %d\n", r); return 4; }
    } else made = -1;
    for (int k = 0; k < NP; k++) { refY[k] = malloc(W * H * 2); refC[k] = malloc(W * H); }
    Ref pb[NP] = { 0 }, none = dict(0, NULL, NULL), attrs = dict(2, (const void *[]){ kCVPixelBufferIOSurfacePropertiesKey, kCVPixelBufferMetalCompatibilityKey }, (const void *[]){ none, kCFBooleanTrue });
    for (int i = 0; i < NP; i++) {
        if (CVPixelBufferCreate(NULL, W, H, ten ? 0x78343230 : 0x34323076, attrs, &pb[i])) { printf("no picture buffer\n"); return 5; }
        tag(pb[i]); CVPixelBufferLockBaseAddress(pb[i], 0); yuv_picture(i, ten, CVPixelBufferGetBaseAddressOfPlane(pb[i], 0), CVPixelBufferGetBytesPerRowOfPlane(pb[i], 0), CVPixelBufferGetBaseAddressOfPlane(pb[i], 1), CVPixelBufferGetBytesPerRowOfPlane(pb[i], 1)); CVPixelBufferUnlockBaseAddress(pb[i], 0);
    }
    Ref cs = open_encoder(codec, 60); if (!cs) return 6;
    const CMTime inv = { 0, 0, 0, 0 };
    for (long k = 0; k < CHECK && errors < 8; k++) { dispatch_semaphore_wait(slots, ~0ull); if (VTCompressionSessionEncodeFrame(cs, pb[k % NP], (CMTime){ k, 30, 1, 0 }, inv, NULL, NULL, NULL)) { errors++; dispatch_semaphore_signal(slots); usleep(5000); } }
    VTCompressionSessionCompleteFrames(cs, inv); VTCompressionSessionInvalidate(cs); if (kept < CHECK) { printf("only %ld pictures encoded, %ld errors %d\n", kept, errors, firsterr); return 6; }
    if (pass(0) < 0) return 7;
    for (long i = 0; i < CHECK; i++) if (!have[0][i]) { printf("the processor's decoder lost picture %ld\n", i); return 7; }
    Th t; if (load) { pthread_create(&t, NULL, copies, NULL); usleep(400000); }
    double ms = 0; int n = 0; for (; n < 4; n++) {
        for (long i = 0; i < CHECK; i++) have[1][i] = 0;
        const double e = pass(1); if (e < 0) return 7;
        ms += e; for (long i = 0; i < CHECK; i++) { if (!have[1][i]) gone++; else { seen++; if (hashes[1][i] != hashes[0][i]) wrong++; } }
    }
    stop = 1; printf("DEC used %d pictures %ld wrong %ld lost %ld refused %ld fps %.1f\n", made, seen, wrong, gone, refused, ms > 0 ? n * CHECK * 1000.0 / ms : 0); fflush(NULL); usleep(200000); _exit(0); return 0;
}
static void cpuid(uint32_t leaf, uint32_t r[4]) { __asm__ volatile("cpuid" : "=a"(r[0]), "=b"(r[1]), "=c"(r[2]), "=d"(r[3]) : "a"(leaf), "c"(0)); }
static int cpu(void)                                      // what the chip itself says; the system may have been told another model
{
    uint32_t r[4], a[4], x[4] = { 0 }, h[4] = { 0 }; cpuid(0, r); cpuid(1, a); if (r[0] >= 7) cpuid(7, x); if (r[0] >= 6) cpuid(6, h);
    const uint32_t fam = (a[0] >> 8 & 15) + ((a[0] >> 8 & 15) == 15 ? a[0] >> 20 & 255 : 0), mod = (a[0] >> 4 & 15) | (a[0] >> 16 & 15) << 4; const int intel = r[1] == 0x756e6547, vm = (int)(a[2] >> 31);
    printf("CPU intel %d family %u model %u hybrid %u hwp %u virtual %d\n", intel, fam, mod, intel ? x[3] >> 15 & 1 : 0, intel ? h[0] >> 7 & 1 : 0, vm); return 0;
}
int main(int ac, char **av)
{
    if (ac == 2 && !strcmp(av[1], "cpu")) return cpu();
    if (ac == 7 && !strcmp(av[1], "dec")) return dec_test(av);
    if (ac == 9 && !strcmp(av[1], "pipe")) return pipe_test(ac, av);
    if (ac == 3 && !strcmp(av[1], "info")) return movie_info(av[2]);
    if (ac != 9) return 64;
    const char *lib = av[1], *entry = av[2]; const int hevc = !strcmp(av[3], "hevc"), bgra = !strcmp(av[4], "bgra"), gpu = !strcmp(av[5], "gpu"), load = atoi(av[6]), ms = atoi(av[7]), mbit = atoi(av[8]);
    const uint32_t codec = hevc ? 0x68766331 : 0x61766331, pf = bgra ? 0x42475241 : 0x34323076; ten = !strcmp(av[4], "x420");
    device = MTLCreateSystemDefaultDevice(); if (!device) { printf("no graphics card\n"); return 3; }
    usleep(300000);
    { const int r = take_library(lib, entry, codec); if (r) return r; }
    for (int k = 0; k < NP; k++) { refY[k] = malloc(W * H * 2); refC[k] = malloc(W * H); }
    enum { NB = 9 }; Ref pb[NB] = { 0 }, none = dict(0, NULL, NULL), attrs = dict(2, (const void *[]){ kCVPixelBufferIOSurfacePropertiesKey, kCVPixelBufferMetalCompatibilityKey }, (const void *[]){ none, kCFBooleanTrue });
    void *src[NP] = { 0 }, *q = NULL; Ref cache = NULL, tex[NB][2] = { { 0 } }; const size_t sy = bgra ? W * 4 : ten ? W * 2 : W, sc = bgra ? 0 : sy;
    if (gpu) {
        q = MSG(void *)(device, S("newCommandQueue")); if (!q || CVMetalTextureCacheCreate(NULL, NULL, device, NULL, &cache)) { printf("no texture cache\n"); return 5; }
        for (int k = 0; k < NP; k++) { src[k] = MSG(void *, unsigned long, unsigned long)(device, S("newBufferWithLength:options:"), sy * H + sc * H / 2, 0ul); if (!src[k]) return 5;
            uint8_t *p = MSG(void *)(src[k], S("contents")); if (bgra) bgra_picture(k, p, sy); else yuv_picture(k, ten, p, sy, p + sy * H, sc); }
    }
    for (int i = 0; i < NB; i++) {
        if (CVPixelBufferCreate(NULL, W, H, ten ? 0x78343230 : pf, attrs, &pb[i])) { printf("no picture buffer\n"); return 5; }
        tag(pb[i]);
        if (gpu) { for (int p = 0; p < (bgra ? 1 : 2); p++) if (CVMetalTextureCacheCreateTextureFromImage(NULL, cache, pb[i], NULL, bgra ? 80 : ten ? (p ? 60 : 20) : (p ? 30 : 10), (size_t)W >> p, (size_t)H >> p, (size_t)p, &tex[i][p])) { printf("no texture\n"); return 5; } continue; }
        CVPixelBufferLockBaseAddress(pb[i], 0);
        if (bgra) bgra_picture(i % NP, CVPixelBufferGetBaseAddress(pb[i]), CVPixelBufferGetBytesPerRow(pb[i]));
        else yuv_picture(i % NP, ten, CVPixelBufferGetBaseAddressOfPlane(pb[i], 0), CVPixelBufferGetBytesPerRowOfPlane(pb[i], 0), CVPixelBufferGetBaseAddressOfPlane(pb[i], 1), CVPixelBufferGetBytesPerRowOfPlane(pb[i], 1));
        CVPixelBufferUnlockBaseAddress(pb[i], 0);
    }
    Ref cs = open_encoder(codec, mbit); if (!cs) return 6;
    int st = 0;
    Th t; if (load) { pthread_create(&t, NULL, copies, NULL); usleep(400000); }
    const CMTime inv = { 0, 0, 0, 0 }; double t0 = now(), gm = 0, em = 0; const long c0 = copied; long k = 0;
    for (; k < 300 && errors < 8 && now() - t0 < ms; k++) {
        dispatch_semaphore_wait(slots, ~0ull); const int i = (int)(k % NB); double a = now();
        if (gpu) {
            void *pool = objc_autoreleasePoolPush(), *cb = MSG(void *)(q, S("commandBuffer")), *e = MSG(void *)(cb, S("blitCommandEncoder"));
            for (unsigned long p = 0; p < (bgra ? 1u : 2u); p++)
                MSG(void, void *, unsigned long, unsigned long, unsigned long, Vec, void *, unsigned long, unsigned long, Vec)(e, S("copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:"),
                    src[k % NP], p * sy * H, sy, sy * H >> p, (Vec){ (unsigned long)W >> p, (unsigned long)H >> p, 1 }, CVMetalTextureGetTexture(tex[i][p]), 0ul, 0ul, (Vec){ 0, 0, 0 });
            MSG(void)(e, S("endEncoding")); MSG(void)(cb, S("commit")); MSG(void)(cb, S("waitUntilCompleted")); objc_autoreleasePoolPop(pool); gm += now() - a; a = now();
        }
        if ((st = VTCompressionSessionEncodeFrame(cs, pb[i], (CMTime){ k, 30, 1, 0 }, inv, NULL, NULL, NULL))) { errors++; if (!firsterr) firsterr = st; dispatch_semaphore_signal(slots); usleep(5000); }
        em += now() - a;
    }
    VTCompressionSessionCompleteFrames(cs, inv); const double el = now() - t0; const long mb = copied - c0; stop = 1;
    char id[96] = "?"; Ref n = NULL; if (!VTSessionCopyProperty(cs, kVTCompressionPropertyKey_EncoderID, NULL, &n) && n) CFStringGetCString(n, id, sizeof id, 0x08000100);
    VTCompressionSessionInvalidate(cs); check();
    printf("ENC %s fps %.1f call %.1f gpu %.1f frames %ld errors %ld %d mbit %.1f copied %.1f\n", id, (double)done * 1000 / el, k ? em / (double)k : 0, k ? gm / (double)k : 0, done, errors, firsterr, done ? (double)bytes * 8 * 30 / (double)done / 1e6 : 0, (double)mb / 1.024 / el);
    results();
    fflush(NULL); usleep(200000); _exit(0); return 0;
}
#endif

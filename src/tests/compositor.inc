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

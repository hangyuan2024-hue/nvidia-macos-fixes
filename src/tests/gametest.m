// A small native Metal game, to measure and check the graphics driver the way a real Mac game uses it.
//   gametest world  SECONDS OUT     a whole frame (shadow map, 2600 objects, bloom, interface), not shown, as fast as it goes
//   gametest stream SECONDS OUT     the same while new textures and buffers arrive in every frame, as in an open world
//   gametest window SECONDS OUT sync|free|self   shown full screen; "self" lets the picture present itself, as MoltenVK does
//   gametest build  SECONDS OUT     how long shaders take that the driver has never seen
//   gametest check  1 OUT           single features with a known answer
//   gametest same   A B             are two saved pictures the same?
#include "mac.h"
#include "shaders.inc"
#ifndef W
#define W 1920
#define H 1200
#endif
#ifndef OBJ
#define OBJ 2600
#endif
#ifndef CASTERS
#define CASTERS 900
#endif
#define TEXN 48
#define MESHN 16
#define FRAMES 3
#define PICTURE 40        // the frame that is saved: every run draws the same one
typedef struct { float m[16], tint[4], par[4]; char pad[256 - 96]; } Obj;
typedef struct { float vp[16], lvp[16], eye[4], sun[4], lp[8][4], lc[8][4]; } Cam;
static id<MTLDevice> dev; static id<MTLCommandQueue> queue; static int fails;
static double now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }
static NSString *str(const char *s) { return [NSString stringWithUTF8String:s]; }
static void stop(const char *what, NSError *e) { printf("STOP %s: %s\n", what, e ? [[e localizedDescription] UTF8String] : "nil"); fflush((FILE *)0); _exit(3); }
static uint32_t seed = 7; static uint32_t rnd(void) { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed; }
static float frnd(void) { return (float)(rnd() & 0xffff) / 65535.0f; }
static int up(const void *a, const void *b) { const double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static int small_core(void)
{
    uint32_t a = 7, b, c = 0, d; __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d)); if (!(d >> 15 & 1)) return 0;
    a = 0x1a; c = 0; __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d)); return a >> 24 == 0x20;
}
// ---------- matrices, column by column
static void mul(float *o, const float *a, const float *b) { float r[16]; for (int c = 0; c < 4; c++) for (int i = 0; i < 4; i++) r[c * 4 + i] = a[i] * b[c * 4] + a[4 + i] * b[c * 4 + 1] + a[8 + i] * b[c * 4 + 2] + a[12 + i] * b[c * 4 + 3]; memcpy(o, r, sizeof r); }
static void look(float *o, float ex, float ey, float ez, float tx, float ty, float tz)
{
    float f[3] = { ex - tx, ey - ty, ez - tz }, l = (float)sqrt(f[0] * f[0] + f[1] * f[1] + f[2] * f[2]); for (int i = 0; i < 3; i++) f[i] /= l;
    float r[3] = { f[2], 0, -f[0] }; l = (float)sqrt(r[0] * r[0] + r[2] * r[2]); r[0] /= l; r[2] /= l; const float u[3] = { f[1] * r[2], f[2] * r[0] - f[0] * r[2], -f[1] * r[0] };
    const float m[16] = { r[0], u[0], f[0], 0, r[1], u[1], f[1], 0, r[2], u[2], f[2], 0, -(r[0] * ex + r[1] * ey + r[2] * ez), -(u[0] * ex + u[1] * ey + u[2] * ez), -(f[0] * ex + f[1] * ey + f[2] * ez), 1 }; memcpy(o, m, sizeof m);
}
static void persp(float *o, float fov, float asp, float n, float f) { const float y = 1 / (float)tan(fov / 2), z = f / (n - f); const float m[16] = { y / asp, 0, 0, 0, 0, y, 0, 0, 0, 0, z, -1, 0, 0, z * n, 0 }; memcpy(o, m, sizeof m); }
static void ortho(float *o, float r, float n, float f) { const float z = 1 / (n - f); const float m[16] = { 1 / r, 0, 0, 0, 0, 1 / r, 0, 0, 0, 0, z, 0, 0, 0, z * n, 1 }; memcpy(o, m, sizeof m); }
// ---------- making things
static id<MTLLibrary> library(const char *src) { NSError *e = nil; id<MTLLibrary> l = [dev newLibraryWithSource:str(src) options:nil error:&e]; if (!l) stop("shader source", e); return l; }
static id<MTLFunction> fn(id<MTLLibrary> l, const char *n) { id<MTLFunction> f = [l newFunctionWithName:str(n)]; if (!f) stop(n, nil); return f; }
static id<MTLRenderPipelineState> pipe(id v, id f, id vd, NSUInteger color, NSUInteger depth, int blend)
{
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new]; NSError *e = nil; [d setVertexFunction:v]; [d setFragmentFunction:f]; if (vd) [d setVertexDescriptor:vd];
    if (color) { MTLColorSlot *c = [[d colorAttachments] objectAtIndexedSubscript:0]; [c setPixelFormat:color]; if (blend) { [c setBlendingEnabled:YES]; [c setSourceRGBBlendFactor:4]; [c setDestinationRGBBlendFactor:5]; [c setSourceAlphaBlendFactor:1]; [c setDestinationAlphaBlendFactor:5]; } }
    if (depth) [d setDepthAttachmentPixelFormat:depth];
    id<MTLRenderPipelineState> p = [dev newRenderPipelineStateWithDescriptor:d error:&e]; if (!p) stop("render pipeline", e); [d release]; return p;
}
static id<MTLComputePipelineState> kern(id<MTLLibrary> l, const char *n) { NSError *e = nil; id f = fn(l, n); id<MTLComputePipelineState> p = [dev newComputePipelineStateWithFunction:f error:&e]; [f release]; return p; }
static id<MTLTexture> tex(NSUInteger fmt, NSUInteger w, NSUInteger h, NSUInteger type, NSUInteger n, NSUInteger mips, NSUInteger usage, NSUInteger store, NSUInteger samples)
{
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:fmt width:w height:h mipmapped:NO]; [d setTextureType:type]; if (type == 7) [d setDepth:n]; else if (n > 1) [d setArrayLength:n];
    if (samples > 1) [d setSampleCount:samples];
    [d setMipmapLevelCount:mips]; [d setUsage:usage]; [d setStorageMode:store]; id<MTLTexture> t = [dev newTextureWithDescriptor:d]; if (!t) stop("texture", nil); return t;
}
static id<MTLBuffer> buf(NSUInteger n, NSUInteger opt) { id<MTLBuffer> b = [dev newBufferWithLength:n options:opt]; if (!b) stop("buffer", nil); return b; }
static MTLRenderPassDescriptor *pass(id color, int load, id depth, int keep)
{
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    if (color) { MTLPassSlot *c = [[d colorAttachments] objectAtIndexedSubscript:0]; [c setTexture:color]; [c setLoadAction:(NSUInteger)load]; [c setStoreAction:1]; const MTLClearColor k = { 0.05, 0.07, 0.1, 1 }; [c setClearColor:k]; }
    if (depth) { MTLPassSlot *c = [d depthAttachment]; [c setTexture:depth]; [c setLoadAction:2]; [c setStoreAction:(NSUInteger)keep]; [c setClearDepth:1]; }
    return d;
}
// ---------- the world
static struct {
    id<MTLRenderPipelineState> obj[8], shadow, bright, blur, tone, ui; id<MTLComputePipelineState> move; id<MTLBuffer> vb[MESHN], ib[MESHN], objs[FRAMES], cams[FRAMES], parts, stage; unsigned ni[MESHN];
    id<MTLTexture> t[TEXN], shadowmap, color, depth, half[2], final; id<MTLSamplerState> smp, cmp, lin; id<MTLDepthStencilState> ds, dsoff; float pos[OBJ][4], spin[OBJ]; id<MTLTexture> fresh[8]; id<MTLBuffer> freshb[8];
} w;
static void pattern(uint8_t *p, int n, int k)
{
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { const int v = (((x >> 5) ^ (y >> 5)) & 1) * 40 + ((x * (k + 3) + y * 7) & 63) + 90; uint8_t *q = p + (y * n + x) * 4; q[0] = (uint8_t)(v + k * 5); q[1] = (uint8_t)(v - k * 2 + 20); q[2] = (uint8_t)(v + 30 - k); q[3] = 255; }
}
static void make_world(NSUInteger out)
{
    id<MTLLibrary> l = library(WORLD); MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
    static const unsigned vf[3] = { 30, 30, 29 }, vo[3] = { 0, 12, 24 };
    for (unsigned i = 0; i < 3; i++) { MTLVertexAttribute *a = [[vd attributes] objectAtIndexedSubscript:i]; [a setFormat:vf[i]]; [a setOffset:vo[i]]; [a setBufferIndex:0]; } [(MTLVertexLayout *)[[vd layouts] objectAtIndexedSubscript:0] setStride:32];
    id v = fn(l, "w_vertex");
    for (int k = 0; k < 8; k++) { MTLFunctionConstantValues *c = [MTLFunctionConstantValues new]; NSError *e = nil; [c setConstantValue:&k type:29 atIndex:0]; id f = [l newFunctionWithName:str("w_fragment") constantValues:c error:&e]; if (!f) stop("function constants", e); w.obj[k] = pipe(v, f, vd, 115, 252, 0); [f release]; [c release]; }
    id fs = fn(l, "p_vertex"); w.shadow = pipe(fn(l, "w_shadow"), nil, nil, 0, 252, 0); w.bright = pipe(fs, fn(l, "p_bright"), nil, 115, 0, 0); w.blur = pipe(fs, fn(l, "p_blur"), nil, 115, 0, 0); w.tone = pipe(fs, fn(l, "p_tone"), nil, out, 0, 0); w.ui = pipe(fn(l, "u_vertex"), fn(l, "u_fragment"), nil, out, 0, 1);
    w.move = kern(l, "k_move"); if (!w.move) stop("compute", nil);
    id<MTLCommandBuffer> c = [queue commandBuffer]; id<MTLBlitCommandEncoder> b = [c blitCommandEncoder];
    uint8_t *px = malloc(512 * 512 * 4);
    for (int i = 0; i < TEXN; i++) { w.t[i] = tex(80, 512, 512, 2, 1, 10, 1, 1, 1); pattern(px, 512, i); const MTLRegion r = { { 0, 0, 0 }, { 512, 512, 1 } }; [w.t[i] replaceRegion:r mipmapLevel:0 withBytes:px bytesPerRow:2048]; [b generateMipmapsForTexture:w.t[i]]; }
    for (int m = 0; m < MESHN; m++) {   // boxes with rounded, bumpy sides: 12 x (6 to 13) squares
        const int u = 12, s = 6 + m / 2, nv = (u + 1) * (s + 1); w.ni[m] = (unsigned)(u * s * 6); w.vb[m] = buf((NSUInteger)nv * 32, 16); w.ib[m] = buf(w.ni[m] * 2, 16); float *p = [w.vb[m] contents]; uint16_t *q = [w.ib[m] contents];
        for (int y = 0; y <= s; y++) for (int x = 0; x <= u; x++) { const double a = x * 6.2831853 / u, e = (y * 3.1415926) / s; const float r = 0.8f + 0.2f * (float)sin(a * (2 + m % 5)); const float n[3] = { (float)(cos(a) * sin(e)), (float)cos(e), (float)(sin(a) * sin(e)) }; for (int i = 0; i < 3; i++) { *p = n[i] * r; p[3] = n[i]; p++; } p[3] = (float)x / (float)u; p[4] = (float)y / (float)s; p += 5; }
        for (int y = 0; y < s; y++) for (int x = 0; x < u; x++) { const uint16_t a = (uint16_t)(y * (u + 1) + x), d = (uint16_t)(a + u + 1); *q++ = a; *q++ = (uint16_t)(a + 1); *q++ = d; *q++ = (uint16_t)(a + 1); *q++ = (uint16_t)(d + 1); *q++ = d; }
        const NSRange rv = { 0, (NSUInteger)nv * 32 }, ri = { 0, w.ni[m] * 2 }; [w.vb[m] didModifyRange:rv]; [w.ib[m] didModifyRange:ri];
    }
    [b endEncoding]; [c commit]; [c waitUntilCompleted]; free(px);
    for (int i = 0; i < FRAMES; i++) { w.objs[i] = buf(OBJ * sizeof(Obj), 1); w.cams[i] = buf(1024, 1); }
    w.parts = buf(65536 * 16, 32); w.stage = buf(8 * 1024 * 1024, 0); { uint8_t *s = [w.stage contents]; for (int i = 0; i < 8; i++) pattern(s + i * 1024 * 1024, 512, i + 60); }
    w.shadowmap = tex(252, 2048, 2048, 2, 1, 1, 5, 2, 1); w.color = tex(115, W, H, 2, 1, 1, 5, 2, 1); w.depth = tex(252, W, H, 2, 1, 1, 4, 2, 1); w.half[0] = tex(115, W / 2, H / 2, 2, 1, 1, 5, 2, 1); w.half[1] = tex(115, W / 2, H / 2, 2, 1, 1, 5, 2, 1); w.final = tex(out, W, H, 2, 1, 1, 5, 2, 1);
    MTLSamplerDescriptor *s = [MTLSamplerDescriptor new]; [s setMinFilter:1]; [s setMagFilter:1]; w.lin = [dev newSamplerStateWithDescriptor:s]; [s setMipFilter:2]; [s setSAddressMode:2]; [s setTAddressMode:2]; [s setMaxAnisotropy:8]; w.smp = [dev newSamplerStateWithDescriptor:s]; [s release];
    s = [MTLSamplerDescriptor new]; [s setMinFilter:1]; [s setMagFilter:1]; [s setCompareFunction:3]; w.cmp = [dev newSamplerStateWithDescriptor:s]; [s release];
    MTLDepthStencilDescriptor *d = [MTLDepthStencilDescriptor new]; [d setDepthCompareFunction:1]; [d setDepthWriteEnabled:YES]; w.ds = [dev newDepthStencilStateWithDescriptor:d]; [d setDepthCompareFunction:7]; [d setDepthWriteEnabled:NO]; w.dsoff = [dev newDepthStencilStateWithDescriptor:d]; [d release];
    for (int i = 0; i < OBJ; i++) { w.pos[i][0] = (frnd() - 0.5f) * 60; w.pos[i][1] = frnd() * 6 - 1; w.pos[i][2] = (frnd() - 0.5f) * 60; w.pos[i][3] = 0.35f + frnd() * 0.9f; w.spin[i] = frnd() * 6.28f; }
    w.pos[0][0] = w.pos[0][2] = 0; w.pos[0][1] = -62; w.pos[0][3] = 60;   // the ground
}
static void write_frame(int slot, int n)
{
    Obj *o = [w.objs[slot] contents]; Cam *c = [w.cams[slot] contents]; const float a = (float)n * 0.01f; float v[16], p[16];
    for (int i = 0; i < OBJ; i++) { const float s = w.pos[i][3], r = w.spin[i] + (i ? a : 0), co = (float)cos(r) * s, si = (float)sin(r) * s; const float m[16] = { co, 0, -si, 0, 0, s, 0, 0, si, 0, co, 0, w.pos[i][0], w.pos[i][1], w.pos[i][2], 1 }; memcpy(o[i].m, m, sizeof m); o[i].tint[0] = 0.6f + (float)(i % 5) * 0.1f; o[i].tint[1] = 0.6f + (float)(i % 3) * 0.15f; o[i].tint[2] = 0.7f; o[i].tint[3] = 1; o[i].par[0] = i ? 1 : 40; o[i].par[1] = 0.35f; o[i].par[2] = 0.5f; o[i].par[3] = 0; }
    const float ex = 26 * (float)sin(a), ez = 26 * (float)cos(a); look(v, ex, 9, ez, 0, 0, 0); persp(p, 1.0f, (float)W / H, 0.2f, 200); mul(c->vp, p, v); look(v, 18, 40, 12, 0, 0, 0.01f); ortho(p, 42, 1, 110); mul(c->lvp, p, v);
    c->eye[0] = ex; c->eye[1] = 9; c->eye[2] = ez; c->eye[3] = 1; const float sl = (float)sqrt(18 * 18 + 40 * 40 + 12 * 12); c->sun[0] = 18 / sl; c->sun[1] = 40 / sl; c->sun[2] = 12 / sl; c->sun[3] = 1.4f;
    for (int i = 0; i < 8; i++) { c->lp[i][0] = 16 * (float)cos(i * 0.785 + a * 2); c->lp[i][1] = 2.5f; c->lp[i][2] = 16 * (float)sin(i * 0.785 + a * 2); c->lp[i][3] = 14; c->lc[i][0] = i & 1 ? 1.0f : 0.3f; c->lc[i][1] = i & 2 ? 0.9f : 0.4f; c->lc[i][2] = i & 4 ? 1.0f : 0.35f; c->lc[i][3] = 1; }
}
static void full(id<MTLCommandBuffer> c, id target, id pl, id t0, id t1, const float *d)
{
    id<MTLRenderCommandEncoder> e = [c renderCommandEncoderWithDescriptor:pass(target, 0, nil, 0)]; [e setRenderPipelineState:pl]; [e setFragmentTexture:t0 atIndex:0]; if (t1) [e setFragmentTexture:t1 atIndex:1]; [e setFragmentSamplerState:w.lin atIndex:0]; if (d) [e setFragmentBytes:d length:8 atIndex:0]; [e drawPrimitives:3 vertexStart:0 vertexCount:3]; [e endEncoding];
}
static void draw_world(id<MTLCommandBuffer> c, int slot, int n, id target, int heavy)
{
    id<MTLComputeCommandEncoder> k = [c computeCommandEncoder]; [k setComputePipelineState:w.move]; [k setBuffer:w.parts offset:0 atIndex:0]; const float kp[4] = { 0.7f, 0.002f, 0, 0 }; [k setBytes:kp length:16 atIndex:1]; const MTLSize g = { 1024, 1, 1 }, one = { 64, 1, 1 }; for (int i = 0; i < 4; i++) [k dispatchThreadgroups:g threadsPerThreadgroup:one]; [k endEncoding];
    id<MTLRenderCommandEncoder> e = [c renderCommandEncoderWithDescriptor:pass(nil, 0, w.shadowmap, 1)]; [e setRenderPipelineState:w.shadow]; [e setDepthStencilState:w.ds]; [e setDepthBias:2 slopeScale:2 clamp:0]; [e setVertexBuffer:w.cams[slot] offset:0 atIndex:2]; [e setVertexBuffer:w.objs[slot] offset:0 atIndex:1];
    for (int i = 0; i < CASTERS; i++) { const int m = i % MESHN; [e setVertexBuffer:w.vb[m] offset:0 atIndex:0]; [e setVertexBufferOffset:(NSUInteger)i * 256 atIndex:1]; [e drawIndexedPrimitives:3 indexCount:w.ni[m] indexType:0 indexBuffer:w.ib[m] indexBufferOffset:0]; }
    [e endEncoding];
    e = [c renderCommandEncoderWithDescriptor:pass(w.color, 2, w.depth, 0)]; [e setDepthStencilState:w.ds]; [e setCullMode:0]; [e setVertexBuffer:w.cams[slot] offset:0 atIndex:2]; [e setFragmentBuffer:w.cams[slot] offset:0 atIndex:2]; [e setVertexBuffer:w.objs[slot] offset:0 atIndex:1]; [e setFragmentBuffer:w.objs[slot] offset:0 atIndex:1]; [e setFragmentTexture:w.shadowmap atIndex:3]; [e setFragmentSamplerState:w.smp atIndex:0]; [e setFragmentSamplerState:w.cmp atIndex:1];
    for (int r = 0; r < heavy; r++) for (int i = 0; i < OBJ; i++) {
        const int m = i % MESHN, t = (i * 7) % TEXN; if (i % 40 == 0) [e setRenderPipelineState:w.obj[(i / 40 + r) & 7]];
        [e setVertexBuffer:w.vb[m] offset:0 atIndex:0]; [e setVertexBufferOffset:(NSUInteger)i * 256 atIndex:1]; [e setFragmentBufferOffset:(NSUInteger)i * 256 atIndex:1]; [e setFragmentTexture:w.t[t] atIndex:0]; [e setFragmentTexture:w.t[(t + 1) % TEXN] atIndex:1]; [e setFragmentTexture:w.fresh[i & 7] ? w.fresh[i & 7] : w.t[(t + 2) % TEXN] atIndex:2];
        [e drawIndexedPrimitives:3 indexCount:w.ni[m] indexType:0 indexBuffer:w.ib[m] indexBufferOffset:0];
    }
    [e endEncoding];
    full(c, w.half[0], w.bright, w.color, nil, 0); for (int i = 0; i < 2; i++) { const float s = (float)(i + 1), h[2] = { s * 2.0f / W, 0 }, v[2] = { 0, s * 2.0f / H }; full(c, w.half[1], w.blur, w.half[0], nil, h); full(c, w.half[0], w.blur, w.half[1], nil, v); }
    e = [c renderCommandEncoderWithDescriptor:pass(target, 0, nil, 0)]; [e setRenderPipelineState:w.tone]; [e setFragmentTexture:w.color atIndex:0]; [e setFragmentTexture:w.half[0] atIndex:1]; [e setFragmentSamplerState:w.lin atIndex:0]; [e drawPrimitives:3 vertexStart:0 vertexCount:3];
    [e setRenderPipelineState:w.ui]; for (int i = 0; i < 160; i++) { const float q[8] = { -0.98f + (float)(i % 40) * 0.049f, -0.97f + (float)(i / 40) * 0.06f, 0.04f, 0.045f * (0.4f + 0.6f * (float)((i * 13 + n) % 32) / 32), 0.9f, 0.5f + (float)(i % 8) * 0.06f, 0.2f, 0.6f }; [e setVertexBytes:q length:32 atIndex:0]; [e drawPrimitives:4 vertexStart:0 vertexCount:4]; }
    [e endEncoding];
}
static void arrive(id<MTLCommandBuffer> c, int n)      // an open world: a texture and a buffer come in with every frame, the oldest leave
{
    const int k = n & 7; [w.fresh[k] release]; [w.freshb[k] release]; w.fresh[k] = tex(80, 512, 512, 2, 1, 10, 1, 2, 1); w.freshb[k] = buf(200000 + (NSUInteger)k * 4096, 32);
    id<MTLBlitCommandEncoder> b = [c blitCommandEncoder]; const MTLSize s = { 512, 512, 1 }; const MTLOrigin z = { 0, 0, 0 }; [b copyFromBuffer:w.stage sourceOffset:(NSUInteger)k * 1024 * 1024 sourceBytesPerRow:2048 sourceBytesPerImage:1024 * 1024 sourceSize:s toTexture:w.fresh[k] destinationSlice:0 destinationLevel:0 destinationOrigin:z]; [b generateMipmapsForTexture:w.fresh[k]]; [b copyFromBuffer:w.stage sourceOffset:0 toBuffer:w.freshb[k] destinationOffset:0 size:200000]; [b endEncoding];
}
static void save(id<MTLTexture> t, const char *path)
{
    id<MTLBuffer> b = buf(W * H * 4, 0); id<MTLCommandBuffer> c = [queue commandBuffer]; id<MTLBlitCommandEncoder> e = [c blitCommandEncoder]; const MTLOrigin z = { 0, 0, 0 }; const MTLSize s = { W, H, 1 };
    [e copyFromTexture:t sourceSlice:0 sourceLevel:0 sourceOrigin:z sourceSize:s toBuffer:b destinationOffset:0 destinationBytesPerRow:W * 4 destinationBytesPerImage:W * H * 4]; [e endEncoding]; [c commit]; [c waitUntilCompleted];
    FILE *f = fopen(path, "wb"); if (f) { fwrite([b contents], 1, W * H * 4, f); fclose(f); } [b release];
}
#define MAXN 60000
static double took[MAXN], gpu[MAXN], cpu[MAXN], shown[MAXN]; static int nshown; static volatile int bad;
static double at(double *v, int n, double q) { qsort(v, (size_t)n, sizeof *v, up); int i = (int)(q * n); return v[i >= n ? n - 1 : i]; }
static double avg(const double *v, int n) { double s = 0; for (int i = 0; i < n; i++) s += v[i]; return n ? s / n : 0; }
static double slowest(double *v, int n) { qsort(v, (size_t)n, sizeof *v, up); int k = n / 100; if (k < 1) k = 1; return avg(v + n - k, k); }   // mean of the slowest 1 %
static void result(const char *what, int n, double ms, int ecore)
{
    double worst = 0; for (int i = 0; i < n; i++) if (took[i] > worst) worst = took[i];
    const double low = slowest(took, n), mid = at(took, n, 0.5); int slow = 0; for (int i = 0; i < n; i++) slow += took[i] > 2 * mid;
    printf("RESULT %s fps %.1f low1 %.1f worst_ms %.1f slow %d frames %d cpu_ms %.2f gpu_ms %.2f ecore %d errors %d", what, n * 1000.0 / ms, 1000 / low, worst, slow, n, avg(cpu, n), avg(gpu, n), n ? 100 * ecore / n : 0, bad);
}
static void run_hidden(const char *what, double seconds, const char *out)
{
    const int stream = !strcmp(what, "stream"); make_world(80); dispatch_semaphore_t sem = dispatch_semaphore_create(FRAMES); int n = 0, small = 0; double t0 = 0, last = 0; char path[1200];
    for (int f = 0; ; f++) {
        @autoreleasepool {
            dispatch_semaphore_wait(sem, ~0ull); const double a = now();
            if (f == 60) { t0 = last = a; n = small = 0; } else if (f > 60) { took[n] = a - last; last = a; small += small_core(); n++; }
            if (f > 60 && (a - t0 > seconds * 1000 || n >= MAXN - 8)) { dispatch_semaphore_signal(sem); break; }
            write_frame(f % FRAMES, f); id<MTLCommandBuffer> c = [queue commandBuffer]; if (stream) arrive(c, f); draw_world(c, f % FRAMES, f, w.final, 1); double *const g = f >= 60 ? &gpu[n] : &gpu[MAXN - 1];
            [c addCompletedHandler:^(id<MTLCommandBuffer> d) { if ([d status] == 5) bad++; *g = ([d GPUEndTime] - [d GPUStartTime]) * 1000; dispatch_semaphore_signal(sem); }];
            [c commit]; if (f >= 60) cpu[n] = now() - a;
            if (f == PICTURE) { [c waitUntilCompleted]; snprintf(path, sizeof path, "%s.bgra", out); save(w.final, path); }
        }
    }
    const double ms = last - t0; for (int i = 0; i < FRAMES; i++) dispatch_semaphore_wait(sem, dispatch_time(0, 5000000000ll));
    result(what, n, ms, small); printf(" memory_mb %lu\n", [dev currentAllocatedSize] >> 20);
}
static void run_window(double seconds, const char *how)
{
    const int sync = !strcmp(how, "sync"), self = !strcmp(how, "self"); make_world(80); NSApplication *app = [NSApplication sharedApplication]; [app setActivationPolicy:0]; [app finishLaunching]; NSScreen *scr = [NSScreen mainScreen]; if (!scr) stop("screen", nil);
    const CGRect r = [scr frame]; int hz = 60; if ([scr respondsToSelector:@selector(maximumFramesPerSecond)]) hz = (int)[scr maximumFramesPerSecond]; if (hz < 30) hz = 60;
    NSWindow *win = [[NSWindow alloc] initWithContentRect:r styleMask:0 backing:2 defer:NO]; [win setLevel:1000]; [win setOpaque:YES]; CAMetalLayer *l = [CAMetalLayer new]; [l setDevice:dev]; [l setPixelFormat:80]; [l setFramebufferOnly:NO]; const CGSize ds = { W, H }; [l setDrawableSize:ds]; [l setDisplaySyncEnabled:sync ? YES : NO]; [l setMaximumDrawableCount:3]; [l setOpaque:YES];
    NSView *v = [win contentView]; [v setLayer:l]; [v setWantsLayer:YES]; [win makeKeyAndOrderFront:nil]; [app activateIgnoringOtherApps:YES]; [NSCursor hide];
    dispatch_semaphore_t sem = dispatch_semaphore_create(FRAMES); int n = 0, small = 0, none = 0; double t0 = 0, last = 0; const int heavy = 1;
    for (int f = 0; ; f++) {
        @autoreleasepool {
            for (NSEvent *e; (e = [app nextEventMatchingMask:~0ull untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]); ) [app sendEvent:e];
            dispatch_semaphore_wait(sem, ~0ull); id<CAMetalDrawable> d = [l nextDrawable]; const double a = now(); if (!d) { dispatch_semaphore_signal(sem); if (++none > 200) stop("no picture to draw into", nil); continue; }
            if (f <= 60) { t0 = last = a; n = small = 0; nshown = 0; } else { took[n] = a - last; last = a; small += small_core(); n++; }
            if (f > 60 && (a - t0 > seconds * 1000 || n >= MAXN - 8)) { dispatch_semaphore_signal(sem); break; }
            write_frame(f % FRAMES, f); id<MTLCommandBuffer> c = [queue commandBuffer]; draw_world(c, f % FRAMES, f, [d texture], heavy); double *const g = f >= 60 ? &gpu[n] : &gpu[MAXN - 1];
            [d addPresentedHandler:^(id p) { const double t = [(id<MTLDrawable>)p presentedTime]; if (t > 0 && nshown < MAXN) shown[__atomic_fetch_add(&nshown, 1, __ATOMIC_RELAXED)] = t * 1000; }];
            [c addCompletedHandler:^(id<MTLCommandBuffer> x) { if ([x status] == 5) bad++; *g = ([x GPUEndTime] - [x GPUStartTime]) * 1000; dispatch_semaphore_signal(sem); }];
            if (self) [c addScheduledHandler:^(id<MTLCommandBuffer> x) { (void)x; [d present]; }]; else [c presentDrawable:d];
            [c commit]; if (f >= 60) cpu[n] = now() - a;
        }
    }
    const double ms = last - t0; for (int i = 0; i < FRAMES; i++) dispatch_semaphore_wait(sem, dispatch_time(0, 5000000000ll)); usleep(100000); [NSCursor unhide]; [win orderOut:nil];
    const int k = nshown; qsort(shown, (size_t)k, sizeof *shown, up); int late = 0; double big = 0; const double beat = 1000.0 / hz; for (int i = 1; i < k; i++) { const double x = shown[i] - shown[i - 1]; if (x > 1.5 * beat) { late++; if (late <= 12) printf("LATE at %.0f ms: %.1f ms\n", shown[i] - shown[0], x); } if (x > big) big = x; }
    result(how, n, ms, small); printf(" hz %d shown %d shown_fps %.1f late %d longest_ms %.1f\n", hz, k, k > 1 ? (k - 1) * 1000.0 / (shown[k - 1] - shown[0]) : 0, late, big);
}
static void run_build(void)                            // shaders nobody has compiled before: a number from the clock is part of each
{
    enum { N = 40 }; char *src = malloc(400000); size_t p = 0; const unsigned salt = (unsigned)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000 % 1000000); id<MTLRenderPipelineState> done[N]; NSError *e = nil;
    p += (size_t)snprintf(src + p, 400000 - p, "#include <metal_stdlib>\nusing namespace metal;\nstruct FS { float4 pos [[position]]; float2 uv; };\nvertex FS bv(uint i [[vertex_id]]) { float2 u = float2((i << 1) & 2, i & 2); FS r; r.pos = float4(u * 2.0 - 1.0, 0.0, 1.0); r.uv = u; return r; }\n");
    for (int i = 0; i < 160; i++) p += (size_t)snprintf(src + p, 400000 - p, "fragment float4 b%d(FS v [[stage_in]], texture2d<float> t [[texture(0)]], texture2d<float> n [[texture(1)]], sampler s [[sampler(0)]], constant float4 *k [[buffer(0)]]) { float4 c = t.sample(s, v.uv); float3 q = n.sample(s, v.uv * %d.5).xyz * 2.0 - 1.0; float a = %u.%03d; for (int i = 0; i < %d; i++) { float3 d = normalize(k[i].xyz - float3(v.uv, a)); c.rgb += pow(max(dot(q, d), 0.0), k[i].w + a) * k[i + 8].rgb; if (c.r > k[i].x) c.gb = mix(c.gb, q.xy, 0.25 + a * 0.001); else c.rb += t.sample(s, v.uv + d.xy * 0.01).gb * 0.1; } return c; }\n", i, i % 7 + 1, salt, i, i % 5 + 3);
    double t = now(); id<MTLLibrary> l = library(src); const double lib = now() - t; id v = fn(l, "bv"); usleep(1500000);    // a moment, as between loading and playing
    double sum = 0, big = 0; int over = 0; for (int i = 0; i < N; i++) { char nm[16]; snprintf(nm, sizeof nm, "b%d", 100 + i); id f = fn(l, nm); MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new]; [d setVertexFunction:v]; [d setFragmentFunction:f]; [(MTLColorSlot *)[[d colorAttachments] objectAtIndexedSubscript:0] setPixelFormat:115]; t = now(); done[i] = [dev newRenderPipelineStateWithDescriptor:d error:&e]; const double x = now() - t; if (!done[i]) bad++; sum += x; if (x > big) big = x; over += x > 16.7; [d release]; [f release]; }
    // "compile this and tell me when it is done": for how long does the caller stand still?
    dispatch_semaphore_t s2 = dispatch_semaphore_create(0); __block int got = 0; for (char *q = src; *q; q++) if (*q == '5') { *q = '4'; break; } snprintf(src + p, 400000 - p, "// %u\n", salt); NSString *text = str(src); t = now();
    [dev newLibraryWithSource:text options:nil completionHandler:^(id x, NSError *er) { (void)er; if (x) got++; dispatch_semaphore_signal(s2); }]; const double ask1 = now() - t; dispatch_semaphore_wait(s2, dispatch_time(0, 30000000000ll));
    id<MTLLibrary> wl = library(WORLD); MTLFunctionConstantValues *cv = [MTLFunctionConstantValues new]; const int kind = (int)salt * 8 + 5; [cv setConstantValue:&kind type:29 atIndex:0]; t = now();
    [wl newFunctionWithName:str("w_fragment") constantValues:cv completionHandler:^(id x, NSError *er) { (void)er; if (x) got++; dispatch_semaphore_signal(s2); }]; const double ask2 = now() - t; dispatch_semaphore_wait(s2, dispatch_time(0, 30000000000ll)); if (got != 2) bad++;
    printf("RESULT build library_ms %.0f each_ms %.1f worst_ms %.1f over_a_frame %d of %d asked_ms %.1f variant_ms %.1f errors %d\n", lib, sum / N, big, over, N, ask1, ask2, bad); free(src);
}
#include "checks.inc"
int main(int argc, char **argv)
{
    if (argc == 4 && !strcmp(argv[1], "same")) {
        enum { Z = W * H * 4 }; uint8_t *a = malloc(Z), *b = malloc(Z); FILE *f = fopen(argv[2], "rb"), *g = fopen(argv[3], "rb"); if (!f || !g || fread(a, 1, Z, f) != Z || fread(b, 1, Z, g) != Z) { printf("SAME missing\n"); return 2; }
        int diff = 0, big = 0, flat = 0; for (int i = 0; i < Z; i++) { const int d = a[i] > b[i] ? a[i] - b[i] : b[i] - a[i]; diff += d > 2; if (d > big) big = d; } for (int i = 4; i < Z; i += 4) flat += !memcmp(a + i, a, 3);
        printf("SAME differing %d largest %d flat_percent %d\n", diff, big, flat / (Z / 400)); return diff > Z / 200000;
    }
    if (argc < 4) return 64;
    @autoreleasepool {
    const double s = atoi(argv[2]); alarm(60 + 2 * (unsigned)s);
    dev = MTLCreateSystemDefaultDevice(); if (!dev) stop("device", nil); queue = [dev newCommandQueue]; printf("device %s\n", [[dev name] UTF8String]); fflush((FILE *)0);
    if (!strcmp(argv[1], "window")) run_window(s, argc > 4 ? argv[4] : "sync"); else if (!strcmp(argv[1], "build")) run_build(); else if (!strcmp(argv[1], "check")) run_checks(); else run_hidden(argv[1], s, argv[3]);
    fflush((FILE *)0); _exit(bad || fails ? 1 : 0);
    }
    return 0;
}

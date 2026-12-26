#include <metal_stdlib>
using namespace metal;
constant int kind [[function_constant(0)]];
struct Cam { float4x4 vp; float4x4 lvp; float4 eye; float4 sun; float4 lp[8]; float4 lc[8]; };
struct Obj { float4x4 m; float4 tint; float4 par; };
struct VIn { float3 p [[attribute(0)]]; float3 n [[attribute(1)]]; float2 uv [[attribute(2)]]; };
struct VOut { float4 pos [[position]]; float3 w; float3 n; float2 uv; float4 sh; };
vertex VOut w_vertex(VIn v [[stage_in]], constant Obj &o [[buffer(1)]], constant Cam &c [[buffer(2)]])
{
    VOut r; float4 w = o.m * float4(v.p, 1.0); r.pos = c.vp * w; r.w = w.xyz; r.n = (o.m * float4(v.n, 0.0)).xyz; r.uv = v.uv * o.par.x; r.sh = c.lvp * w; return r;
}
struct PV { packed_float3 p; packed_float3 n; packed_float2 uv; };
vertex float4 w_shadow(uint i [[vertex_id]], const device PV *v [[buffer(0)]], constant Obj &o [[buffer(1)]], constant Cam &c [[buffer(2)]])
{
    return c.lvp * (o.m * float4(float3(v[i].p), 1.0));
}
fragment float4 w_fragment(VOut v [[stage_in]], constant Obj &o [[buffer(1)]], constant Cam &c [[buffer(2)]], texture2d<float> alb [[texture(0)]], texture2d<float> nrm [[texture(1)]], texture2d<float> rgh [[texture(2)]], depth2d<float> shd [[texture(3)]], sampler s [[sampler(0)]], sampler cs [[sampler(1)]])
{
    float3 a = alb.sample(s, v.uv).rgb * o.tint.rgb, t = nrm.sample(s, v.uv * 1.7).xyz * 2.0 - 1.0; float rough = clamp(rgh.sample(s, v.uv * 0.6).g, 0.15, 1.0);
    float3 n = normalize(normalize(v.n) + t * o.par.y), e = normalize(c.eye.xyz - v.w), sum = a * 0.06;
    float lit = 1.0;
    if (kind & 1) {
        float3 q = v.sh.xyz / v.sh.w; float2 uv = q.xy * float2(0.5, -0.5) + 0.5; lit = 0.0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) lit += shd.sample_compare(cs, uv + float2(x, y) * (1.0 / 2048.0), q.z - 0.002);
        lit /= 9.0;
    }
    float p = mix(96.0, 6.0, rough);
    float3 h = normalize(e + c.sun.xyz); sum += (a * max(dot(n, c.sun.xyz), 0.0) + pow(max(dot(n, h), 0.0), p) * (1.0 - rough)) * lit * c.sun.w;
    int count = (kind & 2) ? 8 : 4;
    for (int i = 0; i < count; i++) {
        float3 d = c.lp[i].xyz - v.w; float k = c.lp[i].w / (1.0 + dot(d, d)); d = normalize(d); float3 g = normalize(e + d);
        sum += (a * max(dot(n, d), 0.0) + pow(max(dot(n, g), 0.0), p) * (1.0 - rough)) * k * c.lc[i].rgb;
    }
    if (kind & 4) sum += a * pow(1.0 - max(dot(n, e), 0.0), 4.0) * o.par.z;
    return float4(sum, 1.0);
}
struct FS { float4 pos [[position]]; float2 uv; };
vertex FS p_vertex(uint i [[vertex_id]]) { float2 u = float2((i << 1) & 2, i & 2); FS r; r.pos = float4(u * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0); r.uv = u; return r; }
fragment float4 p_bright(FS v [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) { float3 c = t.sample(s, v.uv).rgb; return float4(max(c - 0.7, 0.0), 1.0); }
fragment float4 p_blur(FS v [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant float2 &d [[buffer(0)]])
{
    float4 c = t.sample(s, v.uv) * 0.227; const float w[4] = { 0.1945, 0.1216, 0.054, 0.0162 };
    for (int i = 0; i < 4; i++) c += (t.sample(s, v.uv + d * float(i + 1)) + t.sample(s, v.uv - d * float(i + 1))) * w[i];
    return c;
}
fragment float4 p_tone(FS v [[stage_in]], texture2d<float> t [[texture(0)]], texture2d<float> b [[texture(1)]], sampler s [[sampler(0)]])
{
    float3 c = t.sample(s, v.uv).rgb + b.sample(s, v.uv).rgb * 0.6; c = c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14); return float4(clamp(c, 0.0, 1.0), 1.0);
}
struct UI { float4 pos [[position]]; float4 c; };
vertex UI u_vertex(uint i [[vertex_id]], constant float4 *q [[buffer(0)]]) { float2 u = float2(i & 1, i >> 1); UI r; r.pos = float4(q[0].xy + u * q[0].zw, 0.0, 1.0); r.c = q[1]; return r; }
fragment float4 u_fragment(UI v [[stage_in]]) { return v.c; }
kernel void k_move(device float4 *p [[buffer(0)]], constant float4 &k [[buffer(1)]], uint i [[thread_position_in_grid]])
{
    float4 a = p[i]; for (int j = 0; j < 12; j++) a.xyz += sin(a.yzx * k.x + float(j) * 0.37) * k.y; p[i] = a;
}

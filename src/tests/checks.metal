#include <metal_stdlib>
using namespace metal;
kernel void c_layers(texture2d_array<float> t [[texture(0)]], texturecube<float> q [[texture(1)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]])
{
    constexpr sampler s(filter::nearest, mip_filter::nearest);
    if (i < 4) o[i] = t.read(uint2(1, 1), i, 2);
    else { const float3 d[6] = { float3(1, 0, 0), float3(-1, 0, 0), float3(0, 1, 0), float3(0, -1, 0), float3(0, 0, 1), float3(0, 0, -1) }; o[i] = q.sample(s, d[i - 4], level(2.0)); }
}
kernel void c_block(texture2d<float> t [[texture(0)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]])
{
    constexpr sampler s(filter::nearest, mip_filter::nearest); o[i] = t.sample(s, float2(0.5), level(float(i)));
}
kernel void c_shadow(depth2d_array<float> t [[texture(0)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]])
{
    constexpr sampler s(filter::nearest, compare_func::less), g(filter::linear); uint l = i & 1;
    o[i] = i < 2 ? float4(t.sample_compare(s, float2(0.5), l, 0.5), t.sample(g, float2(0.5), l), t.read(uint2(2, 2), l), 0.0) : i < 4 ? t.gather_compare(s, float2(0.5), l, 0.5) : t.gather(g, float2(0.5), l);
}
kernel void c_samples(texture2d_ms<float> t [[texture(0)]], texture2d<float> r [[texture(1)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]])
{
    if (i < 4) o[i] = t.read(uint2(3, 3), i); else o[i] = i == 4 ? r.read(uint2(3, 3)) : float4(float(t.get_num_samples()), float(t.get_width()), 0.0, 0.0);
}
struct Bag { texture2d<float> a [[id(0)]]; depth2d<float> d [[id(1)]]; texture2d_ms<float> m [[id(2)]]; sampler s [[id(3)]]; device float4 *b [[id(4)]]; };
kernel void c_bag(constant Bag &g [[buffer(1)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]])
{
    if (i == 0) o[i] = g.a.sample(g.s, float2(0.5), level(0.0)); else if (i == 1) o[i] = float4(g.d.sample(g.s, float2(0.5), level(0.0)), 0, 0, 1); else if (i == 2) o[i] = g.m.read(uint2(3, 3), 1); else o[i] = g.b[1];
}
kernel void c_atomic(device atomic_uint *a [[buffer(0)]], threadgroup atomic_uint *g [[threadgroup(0)]], uint i [[thread_position_in_grid]], uint l [[thread_index_in_threadgroup]])
{
    atomic_fetch_add_explicit(&a[0], i, memory_order_relaxed); atomic_fetch_sub_explicit(&a[1], 1u, memory_order_relaxed); atomic_fetch_max_explicit(&a[2], i * 7u, memory_order_relaxed);
    atomic_fetch_min_explicit(&a[3], i + 5u, memory_order_relaxed); atomic_fetch_or_explicit(&a[4], 1u << (i & 31u), memory_order_relaxed); atomic_fetch_xor_explicit(&a[5], i, memory_order_relaxed);
    uint e = atomic_load_explicit(&a[6], memory_order_relaxed); for (int k = 0; k < 100000; k++) if (atomic_compare_exchange_weak_explicit(&a[6], &e, e + 2u, memory_order_relaxed, memory_order_relaxed)) break;
    if (l == 0) atomic_store_explicit(g, 0u, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup); atomic_fetch_add_explicit(g, l, memory_order_relaxed); threadgroup_barrier(mem_flags::mem_threadgroup);
    if (l == 0) atomic_fetch_add_explicit(&a[7], atomic_load_explicit(g, memory_order_relaxed), memory_order_relaxed);
}
struct LV { float4 pos [[position]]; float4 c; uint layer [[render_target_array_index]]; };
vertex LV c_layer_vertex(uint i [[vertex_id]], uint k [[instance_id]]) { float2 u = float2((i << 1) & 2, i & 2); LV r; r.pos = float4(u * 2.0 - 1.0, 0.0, 1.0); r.c = float4(float(k + 1) * 0.25, 0.0, 0.0, 1.0); r.layer = k; return r; }
fragment float4 c_layer_fragment(LV v [[stage_in]]) { return v.c; }
struct QV { float4 pos [[position]]; float4 c; };
vertex QV c_quad_vertex(uint i [[vertex_id]], constant float4 *q [[buffer(0)]]) { float2 u = float2(i & 1, i >> 1); QV r; r.pos = float4(q[0].xy + u * q[0].zw, 0.5, 1.0); r.c = q[1]; return r; }
fragment float4 c_quad_fragment(QV v [[stage_in]]) { return v.c; }
struct CP { float2 p [[attribute(0)]]; };
[[patch(quad, 4)]] vertex QV c_patch_vertex(patch_control_point<CP> c [[stage_in]], float2 u [[position_in_patch]]) { QV r; r.pos = float4(mix(mix(c[0].p, c[1].p, u.x), mix(c[3].p, c[2].p, u.x), u.y), 0.5, 1.0); r.c = float4(1.0, 1.0, 0.0, 1.0); return r; }
kernel void c_look(texture2d_array<float> t [[texture(0)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]]) { o[i] = t.read(uint2(8, 8), i); }
kernel void c_count(texture2d<float> t [[texture(0)]], device atomic_uint *o [[buffer(0)]], uint2 i [[thread_position_in_grid]]) { if (i.x < t.get_width() && i.y < t.get_height() && t.read(i).x > 0.5) atomic_fetch_add_explicit(o, 1u, memory_order_relaxed); }
kernel void c_write(texture3d<float, access::write> t [[texture(0)]], uint3 i [[thread_position_in_grid]]) { t.write(float4(float3(i) / 8.0, 1.0), i); }
kernel void c_volume(texture3d<float> t [[texture(0)]], device float4 *o [[buffer(0)]], uint i [[thread_position_in_grid]]) { constexpr sampler s(filter::linear, address::clamp_to_edge); o[i] = t.sample(s, (float3(float(i) + 1.0, 2.0, 5.0) + 0.5) / 8.0); }
kernel void c_fill(device uint *p [[buffer(0)]], constant uint &k [[buffer(1)]], uint i [[thread_position_in_grid]]) { uint v = i; for (uint j = 0; j < 2000u; j++) v = v * 1664525u + k; p[i] = v == 7u ? k + 1u : k; }
kernel void c_sum(device uint *p [[buffer(0)]], device atomic_uint *o [[buffer(1)]], uint i [[thread_position_in_grid]]) { atomic_fetch_add_explicit(o, p[i], memory_order_relaxed); }

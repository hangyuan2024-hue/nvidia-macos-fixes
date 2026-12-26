// a stand-in for metal_stdlib, only to let an ordinary compiler find mistakes in the shaders
#pragma once
typedef unsigned uint; typedef unsigned short ushort; typedef unsigned char uchar;
#define VEC(T, N) typedef T T##2 __attribute__((ext_vector_type(2))); typedef T T##3 __attribute__((ext_vector_type(3))); typedef T T##4 __attribute__((ext_vector_type(4)));
VEC(float,) VEC(uint,) VEC(int,)
struct packed_float3 { float x, y, z; operator float3() const; }; struct packed_float2 { float x, y; operator float2() const; };
struct float4x4 { float4 c[4]; float4 &operator[](int); }; float4 operator*(const float4x4 &, float4);
#define constant const
#define device
#define thread
#define threadgroup
#define kernel
#define vertex
#define fragment
float4 F4(float3, float); float4 F4(float, float, float, float); float4 F4(float2, float, float); float4 F4(float); float3 F3(float, float, float); float3 F3(packed_float3); float3 F3(uint3); float3 F3(float2, float); float2 F2(float, float); float2 F2(float); float2 F2(uint2); uint2 U2(uint, uint); uint2 U2(int, int);
namespace metal {
struct level { explicit level(float); };
namespace filter { enum f { nearest, linear }; } namespace mip_filter { enum m { none, nearest, linear }; } namespace compare_func { enum c { less, less_equal }; } namespace address { enum a { clamp_to_edge, repeat }; }
struct sampler { constexpr sampler() {} template <class... A> constexpr sampler(A...) {} }; namespace access { enum a { sample, read, write, read_write }; }
template <class T, access::a A = access::sample> struct texture2d { float4 sample(sampler, float2) const; float4 sample(sampler, float2, level) const; float4 read(uint2, uint = 0) const; void write(float4, uint2); uint get_width() const; uint get_height() const; };
template <class T, access::a A = access::sample> struct texture3d { float4 sample(sampler, float3) const; void write(float4, uint3); };
template <class T> struct texture2d_array { float4 read(uint2, uint, uint = 0) const; }; template <class T> struct texturecube { float4 sample(sampler, float3, level) const; };
template <class T> struct texture2d_ms { float4 read(uint2, uint) const; uint get_num_samples() const; uint get_width() const; };
template <class T> struct depth2d { float sample(sampler, float2) const; float sample(sampler, float2, level) const; float sample_compare(sampler, float2, float) const; };
template <class T> struct depth2d_array { float sample(sampler, float2, uint) const; float sample_compare(sampler, float2, uint, float) const; float4 gather(sampler, float2, uint) const; float4 gather_compare(sampler, float2, uint, float) const; float read(uint2, uint) const; };
template <class T> struct patch_control_point { const T &operator[](int) const; };
struct atomic_uint { uint v; }; enum memory_order { memory_order_relaxed }; enum class mem_flags { mem_threadgroup }; void threadgroup_barrier(mem_flags);
uint atomic_fetch_add_explicit(atomic_uint *, uint, memory_order); uint atomic_fetch_sub_explicit(atomic_uint *, uint, memory_order); uint atomic_fetch_max_explicit(atomic_uint *, uint, memory_order); uint atomic_fetch_min_explicit(atomic_uint *, uint, memory_order); uint atomic_fetch_or_explicit(atomic_uint *, uint, memory_order); uint atomic_fetch_xor_explicit(atomic_uint *, uint, memory_order);
uint atomic_load_explicit(const atomic_uint *, memory_order); void atomic_store_explicit(atomic_uint *, uint, memory_order); bool atomic_compare_exchange_weak_explicit(atomic_uint *, uint *, uint, memory_order, memory_order);
float dot(float3, float3); float3 normalize(float3); float pow(float, float); float max(float, float); float3 max(float3, float); float clamp(float, float, float); float3 clamp(float3, float, float); float mix(float, float, float); float2 mix(float2, float2, float); float3 sin(float3); float4 mix(float4, float4, float);
}

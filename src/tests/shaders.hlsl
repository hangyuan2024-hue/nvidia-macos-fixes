// the same 256-byte block for every shader; HLSL keeps matrices column-major, so M is sent transposed
cbuffer C : register(b0) { float4 P; float4 Q; float4x4 M; };
Texture2D<float4> T : register(t0);
SamplerState S : register(s0);
struct V { float4 p : SV_Position; float2 t : TEXCOORD0; };
struct G { float4 p : SV_Position; float3 n : TEXCOORD0; };

V vsFull(uint i : SV_VertexID) {
  V o; o.t = float2((i << 1) & 2, i & 2); o.p = float4(o.t * float2(2, -2) + float2(-1, 1), 0, 1); return o;
}
// one small square: P.xy = left top in pixels, P.zw = 2 / target size
V vsCell(uint i : SV_VertexID) {
  static const float2 k[6] = { float2(0,0), float2(1,0), float2(0,1), float2(0,1), float2(1,0), float2(1,1) };
  V o; o.t = k[i]; float2 a = P.xy + k[i] * 8; o.p = float4(a.x * P.z - 1, 1 - a.y * P.w, 0, 1); return o;
}
G vsGeom(float3 p : POSITION, float3 n : NORMAL, float2 t : TEXCOORD) {
  G o; o.p = mul(M, float4(p, 1)); o.n = n; return o;
}
float4 psGeom(G v) : SV_Target { return float4(v.n, 1); }
// x -> 0.5 x + Q ends at 2 Q whatever it started from: 32 multiply-adds a turn
float4 psMath(V v) : SV_Target {
  float4 a = v.t.xyxy, b = a + 1, c = a + 2, d = a + 3, e = a + 4, f = a + 5, g = a + 6, h = a + 7; int n = (int)P.x;
  [loop] for (int i = 0; i < n; i++) {
    a = mad(a, P.y, Q); b = mad(b, P.y, Q); c = mad(c, P.y, Q); d = mad(d, P.y, Q);
    e = mad(e, P.y, Q); f = mad(f, P.y, Q); g = mad(g, P.y, Q); h = mad(h, P.y, Q);
  }
  return (a + b + c + d + e + f + g + h) * 0.125;
}
// neighbouring texels: 64 samples
float4 psTex(V v) : SV_Target {
  float4 s = 0; float2 u = v.p.xy * P.z;
  [loop] for (int i = 0; i < 64; i++) s += T.SampleLevel(S, u + float2(i & 7, i >> 3) * P.w, 0);
  return s / 64;
}
// 8 samples spread over the whole texture
float4 psRand(V v) : SV_Target {
  float4 s = 0; uint r = (uint)v.p.x * 1973 + (uint)v.p.y * 9277 + (uint)P.x * 26699;
  [loop] for (int i = 0; i < 8; i++) { r = r * 1664525 + 1013904223; s += T.SampleLevel(S, float2(r >> 16, r & 65535) / 65536.0, 0); }
  return s / 8;
}
float4 psCell(V v) : SV_Target { return T.SampleLevel(S, v.t, 0) * Q; }
float4 psColor(V v) : SV_Target { return Q; }
float4 psCopy(V v) : SV_Target { return T.SampleLevel(S, v.t, 0); }

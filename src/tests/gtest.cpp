// Draws known pictures through Direct3D 11 or 12, checks the pixels and times the work.
//   gtest d3d11|d3d12 SECONDS-PER-SCENE [scene,scene,...]
// Lines: A name vendor:device MB level | R api scene frames cpu-ms gpu-ms rate unit wrong | P api mode frames fps low1 worst | E what code
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <d3d11_1.h>
#include <d3d12.h>
#include <dxgi1_5.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <vector>
#include "shaders.h"
static const int W = 1920, H = 1200, CELLS = 10000, TEXN = 64, GRID = 1000, BIG = 8192, DYN = 4096;
static double freq, secs = 1.5; static const char *api = "?", *only = nullptr;
static double now() { LARGE_INTEGER t; QueryPerformanceCounter(&t); return t.QuadPart / freq; }
static void die(const char *what, long hr) { printf("E %s 0x%08lx\n", what, (unsigned long)hr); fflush(stdout); ExitProcess(3); }
#define OK(x) do { HRESULT h_ = (x); if (FAILED(h_)) die(#x, h_); } while (0)
struct Const { float p[4], q[4], m[16]; };
struct Vert { float p[3], n[3], t[2]; };
static bool want(const char *n) { if (!only) return true; size_t l = strlen(n); for (const char *s = only; (s = strstr(s, n)); s += l) if ((s == only || s[-1] == ',') && (!s[l] || s[l] == ',')) return true; return false; }
static void result(const char *n, int frames, double cpu, double gpu, double work, const char *unit, long wrong) {   // work per frame
  double t = gpu > 0 ? gpu : cpu; printf("R %s %s %d %.3f %.3f %.2f %s %ld\n", api, n, frames, cpu, gpu, t > 0 ? work / (t / 1000) : 0, unit, wrong); fflush(stdout);
}
static void pace(const char *mode, std::vector<double> &t) {
  if (t.size() < 4) { printf("P %s %s %d 0 0 0\n", api, mode, (int)t.size()); return; }
  std::vector<double> d; for (size_t i = 1; i < t.size(); i++) d.push_back((t[i] - t[i - 1]) * 1000); double sum = 0; for (double x : d) sum += x;
  std::sort(d.begin(), d.end()); double p = d[(size_t)(d.size() * 0.99)]; printf("P %s %s %d %.1f %.1f %.1f\n", api, mode, (int)t.size(), 1000 * d.size() / sum, 1000 / p, d.back()); fflush(stdout);
}
static void texColor(int i, unsigned char *c) { c[0] = 40 + (i & 7) * 30; c[1] = 40 + (i >> 3) * 30; c[2] = 250 - i * 3; c[3] = 255; }
static void cellColor(int i, int f, float *q) { q[0] = ((i * 7 + f) & 15) / 15.f; q[1] = ((i * 3 + f) & 15) / 15.f; q[2] = ((i + f * 5) & 15) / 15.f; q[3] = 1; }
static bool near8(const unsigned char *a, double r, double g, double b) { return fabs(a[0] - r) <= 2.5 && fabs(a[1] - g) <= 2.5 && fabs(a[2] - b) <= 2.5; }
static long checkCells(const unsigned char *p, size_t pitch, int f) {
  long bad = 0; for (int i = 0; i < CELLS; i++) { int x = i % 160 * 12 + 4, y = i / 160 * 12 + 4; unsigned char c[4]; float q[4]; texColor(i % TEXN, c); cellColor(i, f, q); if (!near8(p + y * pitch + x * 4, c[0] * q[0], c[1] * q[1], c[2] * q[2])) bad++; }
  return bad;
}
static long checkFlat(const unsigned char *p, size_t pitch, double r, double g, double b) {
  long bad = 0; for (int y = 5; y < H; y += 25) for (int x = 5; x < W; x += 25) if (!near8(p + y * pitch + x * 4, r, g, b)) bad++;
  return bad;
}
static void patternRow(unsigned *row, int y, int f) { for (int x = 0; x < DYN; x++) row[x] = 0xff000000u | (((x >> 6) * 4 + f) & 255) | ((((y >> 6) * 4 + f * 3) & 255) << 8) | (((f * 11) & 255) << 16); }
static long checkPattern(const unsigned char *p, size_t pitch, int f) {
  long bad = 0; for (int by = 1; by < 64; by += 3) for (int bx = 1; bx < 64; bx += 3) { int x = (int)((bx * 64 + 32.0) / DYN * W), y = (int)((by * 64 + 32.0) / DYN * H); if (!near8(p + y * pitch + x * 4, (bx * 4 + f) & 255, (by * 4 + f * 3) & 255, (f * 11) & 255)) bad++; }
  return bad;
}
static void mesh(std::vector<Vert> &v, std::vector<unsigned> &ix) {
  v.reserve((GRID + 1) * (GRID + 1)); ix.reserve(GRID * GRID * 6);
  for (int y = 0; y <= GRID; y++) for (int x = 0; x <= GRID; x++) v.push_back({{x * 2.f / GRID - 1, y * 2.f / GRID - 1, 0}, {0.2f, 0.6f, 0.4f}, {x * 1.f / GRID, y * 1.f / GRID}});
  for (int y = 0; y < GRID; y++) for (int x = 0; x < GRID; x++) { unsigned a = y * (GRID + 1) + x; for (unsigned k : {a, a + 1, a + GRID + 1, a + GRID + 1, a + 1, a + GRID + 2}) ix.push_back(k); }
}
static void place(Const &c, int k) { c.m[0] = c.m[5] = 0.98f - k * 0.01f; c.m[10] = 1; c.m[14] = 0.8f - k * 0.1f; c.m[15] = 1; }
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) { return DefWindowProcW(h, m, w, l); }
static HWND window(int &w, int &h) {
  SetProcessDPIAware(); w = GetSystemMetrics(SM_CXSCREEN); h = GetSystemMetrics(SM_CYSCREEN); WNDCLASSW c = {}; c.lpfnWndProc = proc; c.hInstance = GetModuleHandleW(0); c.lpszClassName = L"gtest"; c.hCursor = LoadCursorW(0, (LPCWSTR)IDC_ARROW); RegisterClassW(&c);
  HWND x = CreateWindowExW(0, L"gtest", L"GPU test", WS_POPUP | WS_VISIBLE, 0, 0, w, h, 0, 0, c.hInstance, 0); if (!x) die("window", GetLastError()); SetForegroundWindow(x); return x;
}
static void pump() { MSG m; while (PeekMessageW(&m, 0, 0, 0, PM_REMOVE)) { TranslateMessage(&m); DispatchMessageW(&m); } }
static IDXGIFactory2 *factory() { auto f = (HRESULT(WINAPI *)(REFIID, void **))GetProcAddress(LoadLibraryA("dxgi.dll"), "CreateDXGIFactory1"); if (!f) die("dxgi.dll", GetLastError()); IDXGIFactory2 *r = nullptr; OK(f(IID_PPV_ARGS(&r))); return r; }
static bool tearing(IDXGIFactory2 *f) { IDXGIFactory5 *g = nullptr; BOOL t = FALSE; if (SUCCEEDED(f->QueryInterface(IID_PPV_ARGS(&g)))) { g->CheckFeatureSupport(DXGI_FEATURE_PRESENT_ALLOW_TEARING, &t, sizeof t); g->Release(); } return t; }
static void about(IDXGIAdapter1 *a, unsigned level) { DXGI_ADAPTER_DESC1 d; a->GetDesc1(&d); char n[256]; WideCharToMultiByte(CP_UTF8, 0, d.Description, -1, n, sizeof n, 0, 0); printf("A %s | %04x:%04x | %llu MB | level %x\n", n, d.VendorId, d.DeviceId, (unsigned long long)(d.DedicatedVideoMemory >> 20), level); fflush(stdout); }

// ---------------------------------------------------------------- Direct3D 11
static ID3D11Device *D; static ID3D11DeviceContext *C;
struct Rt { ID3D11Texture2D *t; ID3D11RenderTargetView *r; ID3D11ShaderResourceView *s; int w, h; };
static Rt target(int w, int h, DXGI_FORMAT f) { Rt r = {nullptr, nullptr, nullptr, w, h}; D3D11_TEXTURE2D_DESC d = {(UINT)w, (UINT)h, 1, 1, f, {1, 0}, D3D11_USAGE_DEFAULT, D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE, 0, 0}; OK(D->CreateTexture2D(&d, 0, &r.t)); OK(D->CreateRenderTargetView(r.t, 0, &r.r)); OK(D->CreateShaderResourceView(r.t, 0, &r.s)); return r; }
static void bind(const Rt &r, ID3D11DepthStencilView *z = nullptr) { ID3D11ShaderResourceView *none = nullptr; C->PSSetShaderResources(0, 1, &none); D3D11_VIEWPORT v = {0, 0, (float)r.w, (float)r.h, 0, 1}; C->OMSetRenderTargets(1, &r.r, z); C->RSSetViewports(1, &v); }
struct Clock11 {   // GPU time of whole frames, at most three frames ahead of the card
  ID3D11Query *j[4], *a[4], *b[4]; int n = 0, k = 0; double sum = 0;
  Clock11() { D3D11_QUERY_DESC x = {D3D11_QUERY_TIMESTAMP_DISJOINT, 0}, y = {D3D11_QUERY_TIMESTAMP, 0}; for (int i = 0; i < 4; i++) { OK(D->CreateQuery(&x, &j[i])); OK(D->CreateQuery(&y, &a[i])); OK(D->CreateQuery(&y, &b[i])); } }
  void take(int i) { D3D11_QUERY_DATA_TIMESTAMP_DISJOINT x; UINT64 s, e; HRESULT h; double t = now(); while ((h = C->GetData(j[i], &x, sizeof x, 0)) == S_FALSE) { if (now() - t > 20) die("the card does not answer", D->GetDeviceRemovedReason()); Sleep(0); } if (FAILED(h)) die("card lost", D->GetDeviceRemovedReason()); while (C->GetData(a[i], &s, 8, 0) == S_FALSE) Sleep(0); while (C->GetData(b[i], &e, 8, 0) == S_FALSE) Sleep(0); if (!x.Disjoint && x.Frequency) { sum += (e - s) * 1000.0 / x.Frequency; k++; } }
  void begin() { if (n >= 3) take((n - 3) % 4); C->Begin(j[n % 4]); C->End(a[n % 4]); }
  void end() { C->End(b[n % 4]); C->End(j[n % 4]); C->Flush(); n++; }
  void finish() { for (int i = std::max(0, n - 3); i < n; i++) take(i % 4); }
  ~Clock11() { for (int i = 0; i < 4; i++) { j[i]->Release(); a[i]->Release(); b[i]->Release(); } }
};
static ID3D11Buffer *cb; static ID3D11VertexShader *vFull, *vCell, *vGeom; static ID3D11PixelShader *pMath, *pTex, *pRand, *pCell, *pColor, *pCopy, *pGeom; static ID3D11BlendState *over; static ID3D11DepthStencilState *zOff, *zOn; static ID3D11InputLayout *layout;
static void setc(const Const &c) { D3D11_MAPPED_SUBRESOURCE m; OK(C->Map(cb, 0, D3D11_MAP_WRITE_DISCARD, 0, &m)); memcpy(m.pData, &c, sizeof c); C->Unmap(cb, 0); }
static void full(ID3D11PixelShader *p, const Const &c, ID3D11ShaderResourceView *s = nullptr) { setc(c); C->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST); C->VSSetShader(vFull, 0, 0); C->PSSetShader(p, 0, 0); if (s) C->PSSetShaderResources(0, 1, &s); C->Draw(3, 0); }
template <class F> static void read11(const Rt &r, F f) {
  D3D11_TEXTURE2D_DESC d; r.t->GetDesc(&d); d.Usage = D3D11_USAGE_STAGING; d.BindFlags = 0; d.CPUAccessFlags = D3D11_CPU_ACCESS_READ; ID3D11Texture2D *s; OK(D->CreateTexture2D(&d, 0, &s)); C->CopyResource(s, r.t); D3D11_MAPPED_SUBRESOURCE m; OK(C->Map(s, 0, D3D11_MAP_READ, 0, &m)); f((const unsigned char *)m.pData, (size_t)m.RowPitch); C->Unmap(s, 0); s->Release();
}
static void scene11(const char *name, double work, const char *unit, std::function<void(int)> draw, std::function<long(int)> check) {
  if (!want(name)) return;
  for (int i = 0; i < 3; i++) draw(i);
  { Clock11 q; double t = now(); int n = 0; do { q.begin(); draw(n++); q.end(); } while (now() - t < secs || n < 4); q.finish(); double cpu = (now() - t) * 1000 / n; result(name, n, cpu, q.k ? q.sum / q.k : 0, work, unit, check(n - 1)); }
}
static int d3d11() {
  auto make = (PFN_D3D11_CREATE_DEVICE)GetProcAddress(LoadLibraryA("d3d11.dll"), "D3D11CreateDevice"); if (!make) die("d3d11.dll", GetLastError());
  IDXGIFactory2 *fac = factory(); IDXGIAdapter1 *ad = nullptr; OK(fac->EnumAdapters1(0, &ad)); D3D_FEATURE_LEVEL lv[] = {D3D_FEATURE_LEVEL_12_1, D3D_FEATURE_LEVEL_12_0, D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0}, got;
  OK(make(ad, D3D_DRIVER_TYPE_UNKNOWN, 0, 0, lv, 4, D3D11_SDK_VERSION, &D, &got, &C)); about(ad, got);
#define VS(x, y) OK(D->CreateVertexShader(y, sizeof y, 0, &x))
#define PS(x, y) OK(D->CreatePixelShader(y, sizeof y, 0, &x))
  VS(vFull, vsFull); VS(vCell, vsCell); VS(vGeom, vsGeom); PS(pMath, psMath); PS(pTex, psTex); PS(pRand, psRand); PS(pCell, psCell); PS(pColor, psColor); PS(pCopy, psCopy); PS(pGeom, psGeom);
  D3D11_INPUT_ELEMENT_DESC el[] = {{"POSITION", 0, DXGI_FORMAT_R32G32B32_FLOAT, 0, 0, D3D11_INPUT_PER_VERTEX_DATA, 0}, {"NORMAL", 0, DXGI_FORMAT_R32G32B32_FLOAT, 0, 12, D3D11_INPUT_PER_VERTEX_DATA, 0}, {"TEXCOORD", 0, DXGI_FORMAT_R32G32_FLOAT, 0, 24, D3D11_INPUT_PER_VERTEX_DATA, 0}}; OK(D->CreateInputLayout(el, 3, vsGeom, sizeof vsGeom, &layout));
  D3D11_BUFFER_DESC bd = {sizeof(Const), D3D11_USAGE_DYNAMIC, D3D11_BIND_CONSTANT_BUFFER, D3D11_CPU_ACCESS_WRITE, 0, 0}; OK(D->CreateBuffer(&bd, 0, &cb)); C->VSSetConstantBuffers(0, 1, &cb); C->PSSetConstantBuffers(0, 1, &cb);
  D3D11_BLEND_DESC b = {}; b.RenderTarget[0] = {TRUE, D3D11_BLEND_SRC_ALPHA, D3D11_BLEND_INV_SRC_ALPHA, D3D11_BLEND_OP_ADD, D3D11_BLEND_ONE, D3D11_BLEND_ZERO, D3D11_BLEND_OP_ADD, 15}; OK(D->CreateBlendState(&b, &over));
  D3D11_DEPTH_STENCIL_DESC z = {}; OK(D->CreateDepthStencilState(&z, &zOff)); z.DepthEnable = TRUE; z.DepthWriteMask = D3D11_DEPTH_WRITE_MASK_ALL; z.DepthFunc = D3D11_COMPARISON_LESS_EQUAL; OK(D->CreateDepthStencilState(&z, &zOn)); C->OMSetDepthStencilState(zOff, 0);
  D3D11_RASTERIZER_DESC ra = {}; ra.FillMode = D3D11_FILL_SOLID; ra.CullMode = D3D11_CULL_NONE; ra.DepthClipEnable = TRUE; ID3D11RasterizerState *rs; OK(D->CreateRasterizerState(&ra, &rs)); C->RSSetState(rs);
  D3D11_SAMPLER_DESC sd = {}; sd.Filter = D3D11_FILTER_MIN_MAG_MIP_POINT; sd.AddressU = sd.AddressV = sd.AddressW = D3D11_TEXTURE_ADDRESS_WRAP; sd.MaxLOD = D3D11_FLOAT32_MAX; ID3D11SamplerState *ss; OK(D->CreateSamplerState(&sd, &ss)); C->PSSetSamplers(0, 1, &ss);
  Rt rt = target(W, H, DXGI_FORMAT_R8G8B8A8_UNORM); Const k = {}; const float flat[4] = {0.25f, 0.5f, 0.75f, 1};
  auto isFlat = [&](int) { long w = 0; read11(rt, [&](const unsigned char *p, size_t r) { w = checkFlat(p, r, 63.75, 127.5, 191.25); }); return w; };
  k.p[0] = 256; k.p[1] = 0.5f; for (int i = 0; i < 4; i++) k.q[i] = flat[i] / 2; Const kMath = k;
  scene11("math", W * (double)H * 256 * 64 / 1e12, "TFLOPS", [&](int) { bind(rt); full(pMath, kMath); }, isFlat);
  { Rt big = target(3840, 2400, DXGI_FORMAT_R16G16B16A16_FLOAT); Const c = {}; memcpy(c.q, flat, 16); c.q[3] = 0.5f;
    scene11("fill", 3840.0 * 2400 * 12 / 1e9, "Gpix/s", [&](int) { bind(big); C->OMSetBlendState(over, 0, ~0u); for (int i = 0; i < 12; i++) full(pColor, c); C->OMSetBlendState(0, 0, ~0u); }, [&](int) { return 0L; }); big.t->Release(); big.r->Release(); big.s->Release(); }
  ID3D11Texture2D *bt = nullptr; ID3D11ShaderResourceView *bs = nullptr;
  if (want("tex") || want("rand") || want("mix")) { std::vector<unsigned> px((size_t)BIG * 512, 0xffbf8040u); D3D11_TEXTURE2D_DESC d = {(UINT)BIG, (UINT)BIG, 1, 1, DXGI_FORMAT_R8G8B8A8_UNORM, {1, 0}, D3D11_USAGE_DEFAULT, D3D11_BIND_SHADER_RESOURCE, 0, 0}; OK(D->CreateTexture2D(&d, 0, &bt)); for (int y = 0; y < BIG; y += 512) { D3D11_BOX x = {0, (UINT)y, 0, (UINT)BIG, (UINT)y + 512, 1}; C->UpdateSubresource(bt, 0, &x, px.data(), BIG * 4, 0); C->Flush(); } OK(D->CreateShaderResourceView(bt, 0, &bs)); }
  auto is408 = [&](int) { long w = 0; read11(rt, [&](const unsigned char *p, size_t r) { w = checkFlat(p, r, 64, 128, 191); }); return w; };
  Const kTex = {}; kTex.p[2] = 1.f / BIG; kTex.p[3] = 1.f / BIG;
  scene11("tex", W * (double)H * 64 / 1e9, "Gtex/s", [&](int) { bind(rt); full(pTex, kTex, bs); }, is408);
  scene11("rand", W * (double)H * 8 / 1e9, "Gtex/s", [&](int f) { bind(rt); Const c = {}; c.p[0] = (float)(f & 1023); full(pRand, c, bs); }, is408);
  ID3D11ShaderResourceView *ts[TEXN]; for (int i = 0; i < TEXN; i++) { unsigned char px[64]; for (int j = 0; j < 16; j++) texColor(i, px + j * 4); D3D11_TEXTURE2D_DESC d = {4, 4, 1, 1, DXGI_FORMAT_R8G8B8A8_UNORM, {1, 0}, D3D11_USAGE_IMMUTABLE, D3D11_BIND_SHADER_RESOURCE, 0, 0}; D3D11_SUBRESOURCE_DATA s = {px, 16, 0}; ID3D11Texture2D *t; OK(D->CreateTexture2D(&d, &s, &t)); OK(D->CreateShaderResourceView(t, 0, &ts[i])); t->Release(); }
  auto cells = [&](int f, int n) { C->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST); C->VSSetShader(vCell, 0, 0); C->PSSetShader(pCell, 0, 0); Const c = {}; c.p[2] = 2.f / W; c.p[3] = 2.f / H; for (int i = 0; i < n; i++) { c.p[0] = (float)(i % 160 * 12); c.p[1] = (float)(i / 160 * 12); cellColor(i, f, c.q); setc(c); C->PSSetShaderResources(0, 1, &ts[i % TEXN]); C->Draw(6, 0); } };
  scene11("draws", CELLS / 1e6, "Mdraw/s", [&](int f) { bind(rt); const float black[4] = {}; C->ClearRenderTargetView(rt.r, black); cells(f, CELLS); }, [&](int f) { long w = 0; read11(rt, [&](const unsigned char *p, size_t r) { w = checkCells(p, r, f); }); return w; });
  ID3D11Buffer *vb = nullptr, *ib = nullptr; ID3D11DepthStencilView *zv = nullptr;
  if (want("geom") || want("mix")) { std::vector<Vert> v; std::vector<unsigned> ix; mesh(v, ix); D3D11_BUFFER_DESC d = {(UINT)(v.size() * sizeof(Vert)), D3D11_USAGE_DEFAULT, D3D11_BIND_VERTEX_BUFFER, 0, 0, 0}; D3D11_SUBRESOURCE_DATA s = {v.data(), 0, 0}; OK(D->CreateBuffer(&d, &s, &vb)); d.ByteWidth = (UINT)(ix.size() * 4); d.BindFlags = D3D11_BIND_INDEX_BUFFER; s.pSysMem = ix.data(); OK(D->CreateBuffer(&d, &s, &ib));
    D3D11_TEXTURE2D_DESC t = {(UINT)W, (UINT)H, 1, 1, DXGI_FORMAT_D32_FLOAT, {1, 0}, D3D11_USAGE_DEFAULT, D3D11_BIND_DEPTH_STENCIL, 0, 0}; ID3D11Texture2D *zt; OK(D->CreateTexture2D(&t, 0, &zt)); OK(D->CreateDepthStencilView(zt, 0, &zv)); }
  auto geom = [&](int n) { C->ClearDepthStencilView(zv, D3D11_CLEAR_DEPTH, 1, 0); bind(rt, zv); C->OMSetDepthStencilState(zOn, 0); UINT st = sizeof(Vert), of = 0; C->IASetVertexBuffers(0, 1, &vb, &st, &of); C->IASetIndexBuffer(ib, DXGI_FORMAT_R32_UINT, 0); C->IASetInputLayout(layout); C->VSSetShader(vGeom, 0, 0); C->PSSetShader(pGeom, 0, 0); for (int i = 0; i < n; i++) { Const c = {}; place(c, i); setc(c); C->DrawIndexed(GRID * GRID * 6, 0, 0); } C->OMSetDepthStencilState(zOff, 0); C->IASetInputLayout(0); };
  scene11("geom", 4.0 * GRID * GRID * 2 / 1e9, "Gtri/s", [&](int) { const float black[4] = {}; C->ClearRenderTargetView(rt.r, black); geom(4); }, [&](int) { long w = 0; read11(rt, [&](const unsigned char *p, size_t r) { for (int y = 60; y < H - 60; y += 40) for (int x = 60; x < W - 60; x += 40) if (!near8(p + y * r + x * 4, 51, 153, 102)) w++; }); return w; });
  if (want("upload")) { D3D11_TEXTURE2D_DESC d = {(UINT)DYN, (UINT)DYN, 1, 1, DXGI_FORMAT_R8G8B8A8_UNORM, {1, 0}, D3D11_USAGE_DYNAMIC, D3D11_BIND_SHADER_RESOURCE, D3D11_CPU_ACCESS_WRITE, 0}; ID3D11Texture2D *t; OK(D->CreateTexture2D(&d, 0, &t)); ID3D11ShaderResourceView *s; OK(D->CreateShaderResourceView(t, 0, &s)); std::vector<unsigned> row(DYN);
    scene11("upload", DYN * (double)DYN * 4 / 1e9, "GB/s", [&](int f) { D3D11_MAPPED_SUBRESOURCE m; OK(C->Map(t, 0, D3D11_MAP_WRITE_DISCARD, 0, &m)); for (int y = 0; y < DYN; y++) { if (!(y & 63)) patternRow(row.data(), y, f); memcpy((char *)m.pData + y * (size_t)m.RowPitch, row.data(), DYN * 4); } C->Unmap(t, 0); bind(rt); full(pCopy, k, s); }, [&](int f) { long w = 0; read11(rt, [&](const unsigned char *p, size_t r) { w = checkPattern(p, r, f); }); return w; }); s->Release(); t->Release(); }
  Const kLight = kMath, kOver = {}; kLight.p[0] = 64; memcpy(kOver.q, flat, 16); kOver.q[3] = 0.1f;
  auto game = [&](int f) { bind(rt); full(pMath, kLight); full(pTex, kTex, bs); geom(2); bind(rt); cells(f, 2500); C->OMSetBlendState(over, 0, ~0u); for (int i = 0; i < 6; i++) full(pColor, kOver); C->OMSetBlendState(0, 0, ~0u); };
  scene11("mix", 1, "fps", game, [&](int) { return 0L; });
  if (want("window")) {
    int w, h; HWND wnd = window(w, h); bool tear = tearing(fac); DXGI_SWAP_CHAIN_DESC1 s = {}; s.Width = w; s.Height = h; s.Format = DXGI_FORMAT_R8G8B8A8_UNORM; s.SampleDesc.Count = 1; s.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; s.BufferCount = 3; s.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD; s.Flags = tear ? DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING : 0; IDXGISwapChain1 *sc; OK(fac->CreateSwapChainForHwnd(D, wnd, &s, 0, 0, &sc));
    printf("W %d %d tearing %d\n", w, h, tear);
    for (int mode = 0; mode < 3; mode++) {   // 0: empty frames as fast as possible, 1: game-like, as fast as possible, 2: game-like, in step with the screen
      std::vector<double> t; double t0 = now(); for (int f = 0; now() - t0 < secs * 2 || f < 8; f++) {
        pump(); if (mode) game(f); ID3D11Texture2D *bb; OK(sc->GetBuffer(0, IID_PPV_ARGS(&bb))); Rt b2 = {bb, nullptr, nullptr, w, h}; OK(D->CreateRenderTargetView(bb, 0, &b2.r)); bind(b2); full(pCopy, k, rt.s); ID3D11RenderTargetView *no = nullptr; C->OMSetRenderTargets(1, &no, 0); b2.r->Release(); bb->Release(); HRESULT hr = sc->Present(mode == 2, mode < 2 && tear ? DXGI_PRESENT_ALLOW_TEARING : 0); if (FAILED(hr)) die("present", hr); t.push_back(now()); }
      pace(mode == 0 ? "empty" : mode == 1 ? "free" : "sync", t); }
    sc->Release(); DestroyWindow(wnd); }
  HRESULT h = D->GetDeviceRemovedReason(); if (FAILED(h)) die("card lost", h); return 0;
}

// ---------------------------------------------------------------- Direct3D 12
static ID3D12Device *E; static ID3D12CommandQueue *Q; static ID3D12GraphicsCommandList *L; static ID3D12Fence *F; static UINT64 seq; static HANDLE ev; static ID3D12RootSignature *root; static ID3D12DescriptorHeap *srv, *rtv; static UINT srvStep, rtvStep;
static void lost(HRESULT h) { if (FAILED(h)) die("card lost", E->GetDeviceRemovedReason()); }
static void waitFor(UINT64 v) { if (F->GetCompletedValue() < v) { OK(F->SetEventOnCompletion(v, ev)); if (WaitForSingleObject(ev, 20000)) die("the card does not answer", E->GetDeviceRemovedReason()); } if (F->GetCompletedValue() == ~0ull) die("card lost", E->GetDeviceRemovedReason()); }
static ID3D12Resource *buffer(D3D12_HEAP_TYPE t, UINT64 n) { D3D12_HEAP_PROPERTIES p = {t, D3D12_CPU_PAGE_PROPERTY_UNKNOWN, D3D12_MEMORY_POOL_UNKNOWN, 1, 1}; D3D12_RESOURCE_DESC d = {D3D12_RESOURCE_DIMENSION_BUFFER, 0, n, 1, 1, 1, DXGI_FORMAT_UNKNOWN, {1, 0}, D3D12_TEXTURE_LAYOUT_ROW_MAJOR, D3D12_RESOURCE_FLAG_NONE}; ID3D12Resource *r; OK(E->CreateCommittedResource(&p, D3D12_HEAP_FLAG_NONE, &d, t == D3D12_HEAP_TYPE_UPLOAD ? D3D12_RESOURCE_STATE_GENERIC_READ : D3D12_RESOURCE_STATE_COPY_DEST, 0, IID_PPV_ARGS(&r))); return r; }
static ID3D12Resource *image(int w, int h, DXGI_FORMAT f, D3D12_RESOURCE_FLAGS fl, D3D12_RESOURCE_STATES s) { D3D12_HEAP_PROPERTIES p = {D3D12_HEAP_TYPE_DEFAULT, D3D12_CPU_PAGE_PROPERTY_UNKNOWN, D3D12_MEMORY_POOL_UNKNOWN, 1, 1}; D3D12_RESOURCE_DESC d = {D3D12_RESOURCE_DIMENSION_TEXTURE2D, 0, (UINT64)w, (UINT)h, 1, 1, f, {1, 0}, D3D12_TEXTURE_LAYOUT_UNKNOWN, fl}; ID3D12Resource *r; OK(E->CreateCommittedResource(&p, D3D12_HEAP_FLAG_NONE, &d, s, 0, IID_PPV_ARGS(&r))); return r; }
static void move(ID3D12Resource *r, D3D12_RESOURCE_STATES a, D3D12_RESOURCE_STATES b) { D3D12_RESOURCE_BARRIER x = {}; x.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION; x.Transition = {r, D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES, a, b}; L->ResourceBarrier(1, &x); }
struct Frame { ID3D12CommandAllocator *a; UINT64 done; ID3D12Resource *up; char *mem; size_t used; };
static Frame fr[3]; static ID3D12QueryHeap *qh; static ID3D12Resource *qb; static UINT64 *qm; static int turn; static const size_t RING = 8u << 20;
static Frame &begin12() { Frame &f = fr[turn % 3]; waitFor(f.done); lost(f.a->Reset()); lost(L->Reset(f.a, 0)); f.used = 0; L->SetGraphicsRootSignature(root); L->SetDescriptorHeaps(1, &srv); L->IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST); return f; }
static void end12(Frame &f) { lost(L->Close()); ID3D12CommandList *l = L; Q->ExecuteCommandLists(1, &l); f.done = ++seq; lost(Q->Signal(F, seq)); turn++; }
static void idle12() { waitFor(seq); }
static void const12(Frame &f, const Const &c) { if (f.used + 256 > RING) die("ring", 0); memcpy(f.mem + f.used, &c, sizeof c); L->SetGraphicsRootConstantBufferView(0, f.up->GetGPUVirtualAddress() + f.used); f.used += 256; }
static ID3D12PipelineState *pso(const void *v, size_t vn, const void *p, size_t pn, DXGI_FORMAT f) { D3D12_GRAPHICS_PIPELINE_STATE_DESC d = {}; d.pRootSignature = root; d.VS = {v, vn}; d.PS = {p, pn}; d.BlendState.RenderTarget[0].RenderTargetWriteMask = 15; d.SampleMask = ~0u; d.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID; d.RasterizerState.CullMode = D3D12_CULL_MODE_NONE; d.RasterizerState.DepthClipEnable = TRUE; d.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE; d.NumRenderTargets = 1; d.RTVFormats[0] = f; d.SampleDesc.Count = 1; ID3D12PipelineState *r; OK(E->CreateGraphicsPipelineState(&d, IID_PPV_ARGS(&r))); return r; }
static D3D12_GPU_DESCRIPTOR_HANDLE table(int i) { D3D12_GPU_DESCRIPTOR_HANDLE h = srv->GetGPUDescriptorHandleForHeapStart(); h.ptr += (UINT64)i * srvStep; return h; }
static D3D12_CPU_DESCRIPTOR_HANDLE rtvAt(int i) { D3D12_CPU_DESCRIPTOR_HANDLE h = rtv->GetCPUDescriptorHandleForHeapStart(); h.ptr += (SIZE_T)i * rtvStep; return h; }
static void bind12(int i, int w, int h) { D3D12_CPU_DESCRIPTOR_HANDLE t = rtvAt(i); L->OMSetRenderTargets(1, &t, FALSE, 0); D3D12_VIEWPORT v = {0, 0, (float)w, (float)h, 0, 1}; D3D12_RECT r = {0, 0, w, h}; L->RSSetViewports(1, &v); L->RSSetScissorRects(1, &r); }
static void makeSrv(ID3D12Resource *r, int i) { D3D12_CPU_DESCRIPTOR_HANDLE h = srv->GetCPUDescriptorHandleForHeapStart(); h.ptr += (SIZE_T)i * srvStep; E->CreateShaderResourceView(r, 0, h); }
template <class T> static void read12(ID3D12Resource *t, T f) {
  ID3D12Resource *b = buffer(D3D12_HEAP_TYPE_READBACK, (UINT64)W * 4 * H); Frame &x = begin12(); move(t, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_COPY_SOURCE); D3D12_TEXTURE_COPY_LOCATION s = {}, d = {}; s.pResource = t; s.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX; d.pResource = b; d.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT; d.PlacedFootprint.Footprint = {DXGI_FORMAT_R8G8B8A8_UNORM, (UINT)W, (UINT)H, 1, (UINT)W * 4}; L->CopyTextureRegion(&d, 0, 0, 0, &s, 0); move(t, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_RENDER_TARGET); end12(x); idle12(); void *m; OK(b->Map(0, 0, &m)); f((const unsigned char *)m, (size_t)W * 4); D3D12_RANGE none = {0, 0}; b->Unmap(0, &none); b->Release(); }
static void scene12(const char *name, double work, const char *unit, std::function<void(Frame &, int)> draw, std::function<long(int)> check) {
  if (!want(name)) return;
  UINT64 hz = 0; Q->GetTimestampFrequency(&hz); double gpu = 0; int k = 0, n = 0; idle12(); double t = 0; UINT64 last[3] = {};
  for (int i = -3; ; i++) {
    if (i == 0) t = now();
    int s = turn % 3; waitFor(fr[s].done); if (last[s] && hz) { gpu += (qm[s * 2 + 1] - qm[s * 2]) * 1000.0 / hz; k++; } if (i >= 4 && now() - t > secs) break;
    Frame &f = begin12(); L->EndQuery(qh, D3D12_QUERY_TYPE_TIMESTAMP, s * 2); draw(f, i < 0 ? 0 : i); L->EndQuery(qh, D3D12_QUERY_TYPE_TIMESTAMP, s * 2 + 1); L->ResolveQueryData(qh, D3D12_QUERY_TYPE_TIMESTAMP, s * 2, 2, qb, s * 16); end12(f); last[s] = i >= 0; if (i >= 0) n = i + 1; }
  idle12(); result(name, n, (now() - t) * 1000 / n, k ? gpu / k : 0, work, unit, check(n - 1));
}
static int d3d12() {
  HMODULE m = LoadLibraryA("d3d12.dll"); auto make = (PFN_D3D12_CREATE_DEVICE)GetProcAddress(m, "D3D12CreateDevice"); auto ser = (HRESULT(WINAPI *)(const D3D12_ROOT_SIGNATURE_DESC *, D3D_ROOT_SIGNATURE_VERSION, ID3DBlob **, ID3DBlob **))GetProcAddress(m, "D3D12SerializeRootSignature"); if (!make || !ser) die("d3d12.dll", GetLastError());
  IDXGIFactory2 *fac = factory(); IDXGIAdapter1 *ad; OK(fac->EnumAdapters1(0, &ad)); OK(make(ad, D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&E))); D3D_FEATURE_LEVEL lv[] = {(D3D_FEATURE_LEVEL)0xc200, D3D_FEATURE_LEVEL_12_1, D3D_FEATURE_LEVEL_12_0, D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0}; D3D12_FEATURE_DATA_FEATURE_LEVELS fl = {5, lv, D3D_FEATURE_LEVEL_11_0}; E->CheckFeatureSupport(D3D12_FEATURE_FEATURE_LEVELS, &fl, sizeof fl); about(ad, fl.MaxSupportedFeatureLevel);
  D3D12_COMMAND_QUEUE_DESC qd = {}; OK(E->CreateCommandQueue(&qd, IID_PPV_ARGS(&Q))); OK(E->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&F))); ev = CreateEventW(0, 0, 0, 0);
  for (Frame &f : fr) { OK(E->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&f.a))); f.up = buffer(D3D12_HEAP_TYPE_UPLOAD, RING); OK(f.up->Map(0, 0, (void **)&f.mem)); } OK(E->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, fr[0].a, 0, IID_PPV_ARGS(&L))); OK(L->Close());
  D3D12_QUERY_HEAP_DESC hd = {D3D12_QUERY_HEAP_TYPE_TIMESTAMP, 6, 0}; OK(E->CreateQueryHeap(&hd, IID_PPV_ARGS(&qh))); qb = buffer(D3D12_HEAP_TYPE_READBACK, 256); OK(qb->Map(0, 0, (void **)&qm));
  D3D12_DESCRIPTOR_HEAP_DESC dh = {D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, 256, D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, 0}; OK(E->CreateDescriptorHeap(&dh, IID_PPV_ARGS(&srv))); dh = {D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 16, D3D12_DESCRIPTOR_HEAP_FLAG_NONE, 0}; OK(E->CreateDescriptorHeap(&dh, IID_PPV_ARGS(&rtv))); srvStep = E->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV); rtvStep = E->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
  D3D12_DESCRIPTOR_RANGE rg = {D3D12_DESCRIPTOR_RANGE_TYPE_SRV, 1, 0, 0, 0}; D3D12_ROOT_PARAMETER rp[2] = {}; rp[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_CBV; rp[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE; rp[1].DescriptorTable = {1, &rg}; D3D12_STATIC_SAMPLER_DESC sm = {}; sm.Filter = D3D12_FILTER_MIN_MAG_MIP_POINT; sm.AddressU = sm.AddressV = sm.AddressW = D3D12_TEXTURE_ADDRESS_MODE_WRAP; sm.MaxLOD = D3D12_FLOAT32_MAX; sm.ComparisonFunc = D3D12_COMPARISON_FUNC_NEVER;
  D3D12_ROOT_SIGNATURE_DESC rd = {2, rp, 1, &sm, D3D12_ROOT_SIGNATURE_FLAG_NONE}; ID3DBlob *bl = nullptr, *er = nullptr; OK(ser(&rd, D3D_ROOT_SIGNATURE_VERSION_1, &bl, &er)); OK(E->CreateRootSignature(0, bl->GetBufferPointer(), bl->GetBufferSize(), IID_PPV_ARGS(&root)));
  const DXGI_FORMAT R8 = DXGI_FORMAT_R8G8B8A8_UNORM;
#define PSO(v, p) pso(v, sizeof v, p, sizeof p, R8)
  ID3D12PipelineState *sMath = PSO(vsFull, psMath), *sRand = PSO(vsFull, psRand), *sCell = PSO(vsCell, psCell), *sCopy = PSO(vsFull, psCopy);
  ID3D12Resource *rt = image(W, H, R8, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, D3D12_RESOURCE_STATE_RENDER_TARGET); E->CreateRenderTargetView(rt, 0, rtvAt(0)); makeSrv(rt, TEXN + 1);
  ID3D12Resource *big = image(BIG, BIG, R8, D3D12_RESOURCE_FLAG_NONE, D3D12_RESOURCE_STATE_COPY_DEST), *tx[TEXN]; makeSrv(big, TEXN);
  { ID3D12Resource *u = buffer(D3D12_HEAP_TYPE_UPLOAD, (UINT64)BIG * 4 * 512 + TEXN * 1024); char *p; OK(u->Map(0, 0, (void **)&p)); for (size_t i = 0; i < (size_t)BIG * 512; i++) ((unsigned *)p)[i] = 0xffbf8040u; Frame &f = begin12(); D3D12_TEXTURE_COPY_LOCATION s = {}, d = {}; s.pResource = u; s.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT; s.PlacedFootprint.Footprint = {R8, (UINT)BIG, 512, 1, (UINT)BIG * 4}; d.pResource = big; for (int y = 0; y < BIG; y += 512) L->CopyTextureRegion(&d, 0, y, 0, &s, 0); move(big, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE);
    for (int i = 0; i < TEXN; i++) { size_t o = (size_t)BIG * 4 * 512 + i * 1024; for (int y = 0; y < 4; y++) for (int x = 0; x < 4; x++) texColor(i, (unsigned char *)p + o + y * 256 + x * 4); tx[i] = image(4, 4, R8, D3D12_RESOURCE_FLAG_NONE, D3D12_RESOURCE_STATE_COPY_DEST); makeSrv(tx[i], i); s.PlacedFootprint.Offset = o; s.PlacedFootprint.Footprint = {R8, 4, 4, 1, 256}; d.pResource = tx[i]; L->CopyTextureRegion(&d, 0, 0, 0, &s, 0); move(tx[i], D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE); } end12(f); idle12(); u->Release(); }
  Const k = {}; k.p[0] = 256; k.p[1] = 0.5f; k.q[0] = 0.125f; k.q[1] = 0.25f; k.q[2] = 0.375f; k.q[3] = 0.5f;
  auto whole = [&](Frame &f, ID3D12PipelineState *s, const Const &c, int t) { L->SetPipelineState(s); const12(f, c); L->SetGraphicsRootDescriptorTable(1, table(t)); L->DrawInstanced(3, 1, 0, 0); };
  auto flat = [&](double r, double g, double b) { long w = 0; read12(rt, [&](const unsigned char *p, size_t s) { w = checkFlat(p, s, r, g, b); }); return w; };
  scene12("math", W * (double)H * 256 * 64 / 1e12, "TFLOPS", [&](Frame &f, int) { bind12(0, W, H); whole(f, sMath, k, TEXN); }, [&](int) { return flat(63.75, 127.5, 191.25); });
  scene12("rand", W * (double)H * 8 / 1e9, "Gtex/s", [&](Frame &f, int i) { bind12(0, W, H); Const c = {}; c.p[0] = (float)(i & 1023); whole(f, sRand, c, TEXN); }, [&](int) { return flat(64, 128, 191); });
  auto cells = [&](Frame &f, int n, int i0) { L->SetPipelineState(sCell); Const c = {}; c.p[2] = 2.f / W; c.p[3] = 2.f / H; for (int i = 0; i < n; i++) { c.p[0] = (float)(i % 160 * 12); c.p[1] = (float)(i / 160 * 12); cellColor(i, i0, c.q); const12(f, c); L->SetGraphicsRootDescriptorTable(1, table(i % TEXN)); L->DrawInstanced(6, 1, 0, 0); } };
  scene12("draws", CELLS / 1e6, "Mdraw/s", [&](Frame &f, int i) { bind12(0, W, H); const float black[4] = {}; L->ClearRenderTargetView(rtvAt(0), black, 0, 0); cells(f, CELLS, i); }, [&](int i) { long w = 0; read12(rt, [&](const unsigned char *p, size_t s) { w = checkCells(p, s, i); }); return w; });
  if (want("window")) {
    int w, h; HWND wnd = window(w, h); bool tear = tearing(fac); DXGI_SWAP_CHAIN_DESC1 s = {}; s.Width = w; s.Height = h; s.Format = R8; s.SampleDesc.Count = 1; s.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; s.BufferCount = 3; s.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD; s.Flags = tear ? DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING : 0; IDXGISwapChain1 *s1; OK(fac->CreateSwapChainForHwnd(Q, wnd, &s, 0, 0, &s1)); IDXGISwapChain3 *sc; OK(s1->QueryInterface(IID_PPV_ARGS(&sc))); ID3D12Resource *bb[3]; for (int i = 0; i < 3; i++) { OK(sc->GetBuffer(i, IID_PPV_ARGS(&bb[i]))); E->CreateRenderTargetView(bb[i], 0, rtvAt(1 + i)); }
    printf("W %d %d tearing %d\n", w, h, tear); Const light = k; light.p[0] = 64;
    for (int mode = 0; mode < 3; mode++) {
      std::vector<double> t; double t0 = now(); for (int n = 0; now() - t0 < secs * 2 || n < 8; n++) {
        pump(); Frame &f = begin12(); if (mode) { bind12(0, W, H); whole(f, sMath, light, TEXN); whole(f, sRand, light, TEXN); cells(f, 2500, n); } move(rt, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE); int i = (int)sc->GetCurrentBackBufferIndex(); move(bb[i], D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_RENDER_TARGET); bind12(1 + i, w, h); whole(f, sCopy, k, TEXN + 1); move(bb[i], D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_PRESENT); move(rt, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_RENDER_TARGET); end12(f); HRESULT hr = sc->Present(mode == 2, mode < 2 && tear ? DXGI_PRESENT_ALLOW_TEARING : 0); if (FAILED(hr)) die("present", hr); t.push_back(now()); }
      pace(mode == 0 ? "empty" : mode == 1 ? "free" : "sync", t); }
    idle12(); for (auto *x : bb) x->Release(); sc->Release(); s1->Release(); DestroyWindow(wnd); }
  HRESULT h = E->GetDeviceRemovedReason(); if (FAILED(h)) die("card lost", h); return 0;
}
int main(int c, char **v) {
  LARGE_INTEGER f; QueryPerformanceFrequency(&f); freq = (double)f.QuadPart; if (c < 2) return 2; api = v[1]; if (c > 2) secs = atof(v[2]); if (c > 3) only = v[3];
  int r = !strcmp(api, "d3d11") ? d3d11() : !strcmp(api, "d3d12") ? d3d12() : 2; printf("DONE\n"); fflush(stdout); ExitProcess(r);
}

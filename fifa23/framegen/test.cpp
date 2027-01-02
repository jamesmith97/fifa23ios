// The made picture on the CPU, and as Objective-C++ on a Mac on the GPU too. A moving scene with a still sign and a scene cut are checked. Three .ppm files (before, true middle, after) and a fourth name: the quality on real pictures.
#include "shim.h"
#include "framegen.metal"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>
#include "framegen_room.h"
template <class F> static void grid(int w, int h, F f) {
    int n = std::max(1u, std::thread::hardware_concurrency()); std::vector<std::thread> t;
    for (int k = 0; k < n; k++) t.emplace_back([=] { for (int y = k; y < h; y += n) for (int x = 0; x < w; x++) f(uint2(x, y)); });
    for (auto &x : t) x.join();
}
static float g_v[3];   // fg_judge
static Image make(Image &a, Image &b) {
    int fh = 192, fw = (fh * a.w / a.h + 15) / 16 * 16; FgParams u; u.origin = {0, 0}; u.scale = {1, 1};
    Image la(fw, fh), lb(fw, fh), sa(fw / 4, fh / 4), sb(fw / 4, fh / 4), c(fw / 16, fh / 16), cs(fw / 16, fh / 16), f(fw / 4, fh / 4), fs(fw / 4, fh / 4), out(a.w, a.h);
    grid(fw, fh, [&](uint2 i) { fg_down(a, la, u, i); fg_down(b, lb, u, i); });
    grid(fw / 4, fh / 4, [&](uint2 i) { fg_down(la, sa, u, i); fg_down(lb, sb, u, i); });
    grid(c.w, c.h, [&](uint2 i) { fg_coarse(sa, sb, c, i); });
    grid(c.w, c.h, [&](uint2 i) { fg_smooth(c, cs, i); });
    grid(f.w, f.h, [&](uint2 i) { fg_fine(la, lb, f, cs, i); });
    grid(f.w, f.h, [&](uint2 i) { fg_smooth(f, fs, i); });
    fg_judge(cs, g_v, uint2(0, 0));
    grid(a.w, a.h, [&](uint2 i) { fg_warp(a, b, fs, out, g_v, i); });
    return out;
}
static double psnr(const Image &a, const Image &b) { double s = 0; for (size_t i = 0; i < a.p.size(); i++) { float3 d = a.p[i].rgb - b.p[i].rgb; s += dot(d, d); } return -10 * log10(s / (a.p.size() * 3) + 1e-12); }
static Image average(const Image &a, const Image &b) { Image o = a; for (size_t i = 0; i < o.p.size(); i++) o.p[i].rgb = (a.p[i].rgb + b.p[i].rgb) * 0.5f; return o; }
static Image load(const char *n) { FILE *f = fopen(n, "rb"); int w, h; if (!f || fscanf(f, "P6 %d %d 255", &w, &h) != 2) { printf("cannot read %s\n", n); exit(1); } fgetc(f);
    Image m(w, h); for (auto &p : m.p) { unsigned char c[3]; if (fread(c, 1, 3, f) != 3) exit(1); p = {c[0] / 255.f, c[1] / 255.f, c[2] / 255.f, 1}; } fclose(f); return m; }
static void save(const char *n, const Image &m) { FILE *f = fopen(n, "wb"); fprintf(f, "P6\n%d %d\n255\n", m.w, m.h); for (auto &p : m.p) for (float v : {p.x, p.y, p.z}) fputc(int(std::min(std::max(v, 0.f), 1.f) * 255 + 0.5f), f); fclose(f); }
// A pitch-like pattern moved by (x, y), a player that moves on its own, and a sign that stays where it is
static float noise(int x, int y, int s) { unsigned n = unsigned(x) * 374761393u + unsigned(y) * 668265263u + unsigned(s) * 69069u; n = (n ^ (n >> 13)) * 1274126177u; return ((n ^ (n >> 16)) & 255) / 255.f; }
static float smooth(float x, float y, int s) { int i = int(floorf(x)), j = int(floorf(y)); float u = x - i, v = y - j; return mix(mix(noise(i, j, s), noise(i + 1, j, s), u), mix(noise(i, j + 1, s), noise(i + 1, j + 1, s), u), v); }
static Image scene(float x, float y, float px, int seed) { Image m(640, 360);
    for (int j = 0; j < m.h; j++) for (int i = 0; i < m.w; i++) { float g = 0.2f + 0.3f * smooth((i + x) / 23, (j + y) / 23, seed) + 0.15f * smooth((i + x) / 5, (j + y) / 5, seed + 1); float4 c(g * 0.6f, g, g * 0.4f, 1);
        if (fabsf(i - px) < 14 && abs(j - 200) < 34) c = {0.8f * smooth((i - px) / 6, j / 6.f, 7), 0.1f, 0.15f, 1};
        if (j > 20 && j < 44 && i > 40 && i < 180) { float w = ((i / 6 + j / 8) & 1) ? 0.9f : 0.1f; c = {w, w, w, 1}; }
        m.p[size_t(j) * m.w + i] = c; }
    return m; }
// When pictures are made: g ms of GPU time a frame for n frames; returns how many of them had it on
static int room(fgr_t &s, int itv, int up, int try60, double g, int n) { int on = 0; while (n--) on += fgr_step(&s, itv, up, try60, g); return on; }
static int rooms() {
    int bad = 0; auto want = [&](int ok, const char *what) { if (!ok) { printf("FAIL: %s\n", what); bad++; } };
    fgr_t s = {}; want(room(s, 2, 0, 1, 25, 100) == 95, "a replay at 25 ms is filled in after six frames"); want(room(s, 1, 0, 1, 12, 50) == 0, "a match is left alone");
    s = {}; want(room(s, 2, 0, 1, 9, 60) == 0, "a light scene waits for the real 60"); want(room(s, 2, 1, 1, 9, 60) == 0, "nothing is made at a real 60"); want(room(s, 2, 0, 0, 9, 60) == 55, "a light scene when 60 is not tried");
    s = {}; want(room(s, 2, 0, 1, 50, 100) == 0, "no time for it"); s = {}; room(s, 2, 0, 1, 25, 60); want(room(s, 2, 0, 1, 40, 150) < 15, "it stops when the scene gets heavy"); want(room(s, 2, 0, 1, 25, 200) > 60, "and comes back");
    s = {}; room(s, 2, 0, 1, 70, 1); want(room(s, 2, 0, 1, 22, 60) > 25, "one long frame at the start of a scene");
    return bad;
}
#ifdef __OBJC__
#undef kernel
#undef constant
#undef device
#import <Metal/Metal.h>
// The same steps on the GPU, held against the CPU's picture. argv[1]: framegen.metal
static int gpu(const char *path, Image &a, Image &b, const Image &cpu) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice(); if (!dev) { puts("no GPU here: the shaders were not run"); return 0; }
    NSError *e = nil; NSString *src = [@"#include <metal_stdlib>\nusing namespace metal;\n" stringByAppendingString:[NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:nil]];
    id<MTLLibrary> lib = [dev newLibraryWithSource:src options:nil error:&e]; if (!lib) { NSLog(@"%@", e); return 1; }
    auto tex = [&](MTLPixelFormat pf, int w, int h) { MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:pf width:w height:h mipmapped:NO];
        d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite; d.storageMode = dev.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged; return [dev newTextureWithDescriptor:d]; };
    int fh = 192, fw = (fh * a.w / a.h + 15) / 16 * 16; auto R = MTLPixelFormatR16Float, F = MTLPixelFormatRGBA16Float, C = MTLPixelFormatRGBA32Float;
    id<MTLTexture> A = tex(C, a.w, a.h), B = tex(C, a.w, a.h), O = tex(C, a.w, a.h), la = tex(R, fw, fh), lb = tex(R, fw, fh), sa = tex(R, fw / 4, fh / 4), sb = tex(R, fw / 4, fh / 4), c = tex(F, fw / 16, fh / 16), cs = tex(F, fw / 16, fh / 16), f = tex(F, fw / 4, fh / 4), fs = tex(F, fw / 4, fh / 4);
    MTLRegion all = MTLRegionMake2D(0, 0, a.w, a.h); [A replaceRegion:all mipmapLevel:0 withBytes:a.p.data() bytesPerRow:a.w * 16]; [B replaceRegion:all mipmapLevel:0 withBytes:b.p.data() bytesPerRow:a.w * 16];
    float crop[4] = {0, 0, 1, 1}; id<MTLBuffer> u = [dev newBufferWithBytes:crop length:16 options:MTLResourceStorageModeShared], verdict = [dev newBufferWithLength:16 options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> cb = [[dev newCommandQueue] commandBuffer]; id<MTLComputeCommandEncoder> ce = [cb computeCommandEncoder]; int bad = 0;
    auto run = [&](NSString *name, NSArray<id<MTLTexture>> *t, int w, int h) {
        id<MTLComputePipelineState> ps = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:name] error:nil]; if (!ps) { bad = 1; return; }
        [ce setComputePipelineState:ps]; for (NSUInteger i = 0; i < t.count; i++) [ce setTexture:t[i] atIndex:i];
        [ce setBuffer:u offset:0 atIndex:0]; [ce setBuffer:verdict offset:0 atIndex:1]; [ce dispatchThreadgroups:MTLSizeMake((w + 7) / 8, (h + 7) / 8, 1) threadsPerThreadgroup:w == 1 ? MTLSizeMake(1, 1, 1) : MTLSizeMake(8, 8, 1)]; };
    run(@"fg_down", @[A, la], fw, fh); run(@"fg_down", @[B, lb], fw, fh); run(@"fg_down", @[la, sa], fw / 4, fh / 4); run(@"fg_down", @[lb, sb], fw / 4, fh / 4);
    run(@"fg_coarse", @[sa, sb, c], fw / 16, fh / 16); run(@"fg_smooth", @[c, cs], fw / 16, fh / 16); run(@"fg_fine", @[la, lb, f, cs], fw / 4, fh / 4); run(@"fg_smooth", @[f, fs], fw / 4, fh / 4);
    run(@"fg_judge", @[cs], 1, 1); run(@"fg_warp", @[A, B, fs, O], a.w, a.h); [ce endEncoding];
    if (!dev.hasUnifiedMemory) { id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder]; [bl synchronizeResource:O]; [bl endEncoding]; }
    [cb commit]; [cb waitUntilCompleted]; if (bad || cb.error) { NSLog(@"FAIL: %@", cb.error); return 1; }
    Image o(a.w, a.h); [O getBytes:o.p.data() bytesPerRow:a.w * 16 fromRegion:all mipmapLevel:0];
    double q = psnr(o, cpu); printf("GPU against CPU: %.1f dB, %.2f ms on %s\n", q, (cb.GPUEndTime - cb.GPUStartTime) * 1e3, dev.name.UTF8String); if (q < 35) { puts("FAIL: the GPU makes another picture"); return 1; } return 0;
}
#endif
int main(int n, char **v) {
    if (n >= 4) { Image a = load(v[1]), t = load(v[2]), b = load(v[3]), o = make(a, b); printf("made %.2f dB, average %.2f, repeat %.2f, left after the search %.4f of %.4f%s\n", psnr(o, t), psnr(average(a, b), t), psnr(a, t), g_v[1], g_v[2], g_v[0] > 0 ? ", a cut" : ""); if (n > 4) save(v[4], o); return 0; }
    int bad = rooms(); const float moves[][3] = {{0, 0, 0}, {6, 0, 10}, {24, 10, -12}, {-60, 6, 8}, {40, -20, 20}};
    for (auto &m : moves) {
        Image a = scene(0, 0, 320, 1), t = scene(m[0] / 2, m[1] / 2, 320 + m[2] / 2, 1), b = scene(m[0], m[1], 320 + m[2], 1), o = make(a, b);
        double q = psnr(o, t), old = std::max(psnr(average(a, b), t), psnr(a, t)); int ok = m[0] ? q > old + 3 : q > 60;
        printf("moved %.0f,%.0f: made %.1f dB, best without the search %.1f, left %.4f%s\n", m[0], m[1], q, old, g_v[1], ok ? "" : "  FAIL"); bad += !ok;
        if (g_v[0] > 0) { puts("FAIL: taken for a cut"); bad++; }
    }
#ifdef __OBJC__
    if (n > 1) @autoreleasepool { Image a = scene(0, 0, 320, 1), b = scene(24, 10, 308, 1), o = make(a, b); bad += gpu(v[1], a, b, o); }
#endif
    Image a = scene(0, 0, 320, 1), b = scene(0, 0, 100, 50); for (auto &p : b.p) p.rgb = float3(0.9f, 0.9f, 0.9f) - p.rgb; Image o = make(a, b);
    if (psnr(o, a) < 60) { puts("FAIL: a scene cut was blended"); bad++; }
    printf("scene cut: left %.4f\n%s\n", g_v[1], bad ? "FAILED" : "made pictures ok"); return bad != 0;
}

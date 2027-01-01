// The picture settings: the values and the picture's place anywhere (as C), and the shader itself against the CPU's sums on a Mac
#define PIC_STATE
#include "pes_picture.h"
#include <assert.h>
#include <stdio.h>
static void env(const char *k, const char *v) { if (v) setenv(k, v, 1); else unsetenv(k); }
static int near_(double a, double b) { return fabs(a - b) < 0.01; }
static void values(void) {
    float u[8]; pic_load(); pic_uniforms(u, 1280, 720); assert(u[7] == 0 && near_(u[5] * 1280, 1));   // nothing set: untouched
    env("DM_PIC_LOOK", "vivid"); env("DM_PIC_BRIGHT", "0.5"); env("DM_PIC_SHARP", "0.4"); pic_load(); pic_uniforms(u, 1280, 720);
    assert(near_(u[0], 1.03) && near_(u[4], 0.4) && u[7] == 1);   // a look has its own brightness, the sharpness is the player's
    g_pic_off = 1; pic_uniforms(u, 1280, 720); assert(u[7] == 0); g_pic_off = 0;
    env("DM_PIC_LOOK", "custom"); env("DM_PIC_WARM", "-9"); env("DM_PIC_COLOUR", "nan"); pic_load(); assert(near_(g_pic[0], 0.5) && g_pic[3] == -1 && g_pic[2] == 1);
    assert(pic_setting("DM_PIC_LOOK", "extra") && near_(g_pic[1], 1.25) && pic_setting("DM_PIC_CONTRAST", "0.7") && near_(g_pic[1], 1.25));   // in the game: a look's values hold until custom is picked
    assert(pic_setting("DM_PIC_LOOK", "custom") && near_(g_pic[1], 0.7) && near_(g_pic[0], 0.5) && !pic_setting("DM_HUD", "1"));
    double r[4];
    env("DM_PICTURE_FIT", NULL); pic_load(); pic_rect(932, 430, r); assert(near_(r[2], 764.44) && r[3] == 430 && r[0] == 83 && r[1] == 0);
    pic_rect(1180, 820, r); assert(r[2] == 1180 && near_(r[3], 663.75));   // an iPad: bars above and below
    env("DM_PICTURE_FIT", "fill"); pic_load(); pic_rect(932, 430, r); assert(r[2] == 932 && near_(r[3], 524.25) && r[1] == -48);
    pic_rect(1180, 820, r); assert(r[3] == 820 && r[2] > 1400 && r[0] < 0);
    env("DM_PICTURE_FIT", "stretch"); pic_load(); pic_rect(932, 430, r); assert(r[0] == 0 && r[1] == 0 && r[2] == 932 && r[3] == 430);
    env("DM_PICTURE_FIT", "wide"); pic_load(); pic_rect(1180, 820, r); assert(r[0] == 0 && r[1] == 0 && r[2] == 1180 && r[3] == 820);
    for (int i = 0; i < PIC_LOOKS; i++) { float b[3] = {0, 0, 0}, w[3] = {1, 1, 1}, g[8]; memcpy(g, pic_looks[i], 16); pic_colour(g, b); pic_colour(g, w); assert(b[0] == 0 && near_(w[1], 1)); }   // black and white stay
    puts("picture settings: values and places ok");
}
#ifdef __OBJC__
#import <Metal/Metal.h>
static void shader(void) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice(); if (!dev) { puts("no GPU here: the shader was not run"); return; }
    NSError *e = nil; id<MTLLibrary> lib = [dev newLibraryWithSource:@PIC_MSL options:nil error:&e]; if (!lib) { NSLog(@"%@", e); exit(1); }
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new]; pd.vertexFunction = [lib newFunctionWithName:@"vs"]; pd.fragmentFunction = [lib newFunctionWithName:@"fs"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
    id<MTLRenderPipelineState> pso = [dev newRenderPipelineStateWithDescriptor:pd error:&e]; if (!pso) { NSLog(@"%@", e); exit(1); }
    enum { N = 64 }; static uint8_t in[N * N * 4], out[N * N * 4];
    for (int i = 0; i < N * N; i++) { in[4 * i] = i * 37; in[4 * i + 1] = i * 11 + i / N * 5; in[4 * i + 2] = i / N * 4; in[4 * i + 3] = 255; }
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:N height:N mipmapped:NO]; td.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    td.storageMode = MTLStorageModeShared; if (!dev.hasUnifiedMemory) td.storageMode = MTLStorageModeManaged;
    id<MTLTexture> a = [dev newTextureWithDescriptor:td], b = [dev newTextureWithDescriptor:td]; MTLRegion all = MTLRegionMake2D(0, 0, N, N); [a replaceRegion:all mipmapLevel:0 withBytes:in bytesPerRow:N * 4];
    MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new]; sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear; id<MTLSamplerState> samp = [dev newSamplerStateWithDescriptor:sd];
    id<MTLCommandQueue> q = [dev newCommandQueue];
    const float tries[][PIC_N] = {{1, 1, 1, 0, 0}, {1.03f, 1.12f, 1.2f, 0, 0}, {1.06f, 1.25f, 1.4f, 0, 0}, {0.6f, 0.7f, 0, 1, 0}, {1.5f, 1.5f, 2, -1, 0}, {1, 1, 1, 0, 1}};
    for (int t = 0; t < 6; t++) {
        for (int i = 0; i < PIC_N; i++) pic_set(i, tries[t][i]);
        float h = 0.5f / N, u[16] = {0, 0, 1, 1, h, h, 1 - h, 1 - h}; pic_uniforms(u + 8, N, N);
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor]; rp.colorAttachments[0].texture = b; rp.colorAttachments[0].loadAction = MTLLoadActionDontCare; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLCommandBuffer> cb = [q commandBuffer]; id<MTLRenderCommandEncoder> en = [cb renderCommandEncoderWithDescriptor:rp];
        [en setRenderPipelineState:pso]; [en setFragmentTexture:a atIndex:0]; [en setFragmentSamplerState:samp atIndex:0]; [en setFragmentBytes:u length:sizeof u atIndex:0];
        [en drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; [en endEncoding];
        if (td.storageMode == MTLStorageModeManaged) { id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder]; [bl synchronizeResource:b]; [bl endEncoding]; }
        [cb commit]; [cb waitUntilCompleted]; [b getBytes:out bytesPerRow:N * 4 fromRegion:all mipmapLevel:0];
        double worst = 0, moved = 0;
        for (int i = 0; i < N * N; i++) { float x[3] = {in[4 * i] / 255.f, in[4 * i + 1] / 255.f, in[4 * i + 2] / 255.f}; if (t && t < 5) pic_colour(u + 8, x);
            for (int c = 0; c < 3; c++) { double d = fabs(out[4 * i + c] - x[c] * 255); if (d > worst) worst = d; moved += d; } }
        printf("picture shader, try %d: furthest from the CPU %.2f of 255\n", t, worst);
        if (t < 5 ? worst > (t ? 2.6 : 0.01) : moved / (N * N * 3) < 1) { puts("FAIL"); exit(1); }   // the last sharpens, so it has to differ
    }
    puts("picture shader ok");
}
#endif
int main(void) {
    values();
#ifdef __OBJC__
    @autoreleasepool { shader(); }
#endif
    return 0;
}

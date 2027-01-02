// Smooth edges (DM_PIC_AA) and the glow (DM_PIC_GLOW): small passes over the game's finished frame before it goes to the screen, before MetalFX scales it. Included by nvn_mtl.m ahead of present_encode_m4;
// only the present thread runs this. Off while the phone is hot and late (front_ios.m heat_tick)
#pragma once
#include "pes_extra_msl.h"
enum { EX_EDGES, EX_BRIGHT, EX_BLUR, EX_N };
#define EX_UV 256   // bytes of g_present_uv for each pass; the present pass has the first
static struct { id<MTLRenderPipelineState> ps[EX_N]; id<MTLTexture> out, quarter, across, glow; MTLPixelFormat pf; NSUInteger w, h; uint64_t made_at; int made, dead; } g_ex;
static _Atomic int g_ex_hot; void mtl_set_extras_hot(int off) { g_ex_hot = off; }
int mtl_extras_on(void) { return g_pic_aa || g_pic_glow; }
static id<MTLTexture> ex_tex(MTLPixelFormat pf, NSUInteger w, NSUInteger h) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:pf width:MAX(w, (NSUInteger)1) height:MAX(h, (NSUInteger)1) mipmapped:NO];
    d.storageMode = MTLStorageModePrivate; d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    id<MTLTexture> t = [g_dev newTextureWithDescriptor:d]; t.label = @"picture extras"; if (t) res_add(t); return t;
}
static int ex_ready(MTLPixelFormat pf, NSUInteger w, NSUInteger h) {   // 1: the pipelines and textures for frames of this size are there
    if (g_ex.dead) return 0;
    if (g_ex.out && g_ex.pf == pf && g_ex.w == w && g_ex.h == h) return 1;
    if (g_ex.made && g_present_n < g_ex.made_at + FX_REMAKE_PRESENTS) return 0;
    g_ex.made_at = g_present_n; g_ex.made++;
    uint64_t t0 = now_ns(); NSError *e = nil;
    if (!g_ex.ps[0] || g_ex.pf != pf) {
        id<MTLLibrary> lib = [g_dev newLibraryWithSource:@PICX_MSL options:nil error:&e]; NSString *const names[EX_N] = {@"edges", @"bright", @"blur"};
        for (int i = 0; i < EX_N && lib; i++) {
            MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new]; pd.vertexFunction = [lib newFunctionWithName:@"vs"]; pd.fragmentFunction = [lib newFunctionWithName:names[i]];
            pd.colorAttachments[0].pixelFormat = i == EX_EDGES ? pf : MTLPixelFormatRG11B10Float;
            id<MTLRenderPipelineState> old = g_ex.ps[i]; g_ex.ps[i] = [g_dev newRenderPipelineStateWithDescriptor:pd error:&e]; if (old) defer_obj_unref(old);
        }
        if (!g_ex.ps[0] || !g_ex.ps[1] || !g_ex.ps[2]) { g_ex.dead = 1; MLOG("[RED] picture extras: no pipelines for format %lu, left off: %s", (unsigned long)pf, e ? e.localizedDescription.UTF8String : "?"); return 0; }
    }
    pthread_mutex_lock(&g_pq_mu); while (g_pq_inflight) pthread_cond_wait(&g_pq_cv, &g_pq_mu); pthread_mutex_unlock(&g_pq_mu);   // presents still on the GPU may read the old ones
    if (g_ex.out) { res_remove(g_ex.out); res_remove(g_ex.quarter); res_remove(g_ex.across); res_remove(g_ex.glow); }
    g_ex.out = ex_tex(pf, w, h); g_ex.quarter = ex_tex(MTLPixelFormatRG11B10Float, w / 4, h / 4); g_ex.across = ex_tex(MTLPixelFormatRG11B10Float, w / 8, h / 8); g_ex.glow = ex_tex(MTLPixelFormatRG11B10Float, w / 8, h / 8);
    if (!g_ex.out || !g_ex.quarter || !g_ex.across || !g_ex.glow) { g_ex.dead = 1; g_ex.out = nil; MLOG("[RED] picture extras: no memory for %lux%lu, left off", (unsigned long)w, (unsigned long)h); return 0; }
    res_commit(); g_ex.pf = pf; g_ex.w = w; g_ex.h = h;
    MLOG("picture extras: ready for %lux%lu, format %lu (#%d, %.1f ms)", (unsigned long)w, (unsigned long)h, (unsigned long)pf, g_ex.made, (now_ns() - t0) / 1e6);
    return 1;
}
// rect: the part of from that is read (x, y, w, h of 1); dx, dy: see pes_extra_msl.h; slot: 1 on, one for each pass of a present
static int ex_pass(id<MTL4CommandBuffer> cb, int uv_i, int slot, int ps, id<MTLTexture> from, const float rect[4], id<MTLTexture> to, float dx, float dy) {
    MTL4RenderPassDescriptor *rp = [MTL4RenderPassDescriptor new];
    rp.colorAttachments[0].texture = to; rp.colorAttachments[0].loadAction = MTLLoadActionDontCare; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTL4RenderCommandEncoder> en = [cb renderCommandEncoderWithDescriptor:rp]; if (!en) return 0;
    [en barrierAfterQueueStages:MTLStageAll beforeStages:MTLStageAll visibilityOptions:MTL4VisibilityOptionDevice];   // after the frame's work, or the pass before
    float *u = (float *)((char *)g_present_uv[uv_i].contents + slot * EX_UV); memcpy(u, rect, 16); u[4] = dx; u[5] = dy; u[6] = u[7] = 0;
    [en setArgumentTable:g_present_args atStages:MTLRenderStageFragment];
    [g_present_args setTexture:m4_tid(from) atIndex:0]; [g_present_args setTexture:m4_tid(from) atIndex:1]; [g_present_args setSamplerState:m4_sid(g_blit_samp) atIndex:0];
    [g_present_args setAddress:g_present_uv[uv_i].gpuAddress + slot * EX_UV atIndex:0];
    [en setViewport:(MTLViewport){0, 0, to.width, to.height, 0, 1}]; [en setRenderPipelineState:g_ex.ps[ps]];
    [en drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; m4_end(en);
    return 1;
}
// The rectangle r of raw with smooth edges, or nil: as it is. *glow: the light to add in the present pass, or nil
static id<MTLTexture> ex_encode(id<MTL4CommandBuffer> cb, id<MTLTexture> raw, const NSUInteger r[4], int uv_i, id<MTLTexture> __strong *glow) {
    int aa = g_pic_aa, gl = g_pic_glow && g_pic_play; *glow = nil;   // a menu's white boxes are no lamps
    if (!(aa || gl) || g_ex_hot || g_pic_off || !ex_ready(raw.pixelFormat, r[2], r[3])) return nil;
    const float W = raw.width, H = raw.height, part[4] = {r[0] / W, r[1] / H, r[2] / W, r[3] / H}, all[4] = {0, 0, 1, 1};
    if (gl && ex_pass(cb, uv_i, 1, EX_BRIGHT, raw, part, g_ex.quarter, 1 / W, 1 / H) && ex_pass(cb, uv_i, 2, EX_BLUR, g_ex.quarter, all, g_ex.across, 3.0f / g_ex.quarter.width, 0)
        && ex_pass(cb, uv_i, 3, EX_BLUR, g_ex.across, all, g_ex.glow, 0, 1.5f / g_ex.across.height)
        && ex_pass(cb, uv_i, 5, EX_BLUR, g_ex.glow, all, g_ex.across, 3.5f / g_ex.across.width, 0) && ex_pass(cb, uv_i, 6, EX_BLUR, g_ex.across, all, g_ex.glow, 0, 3.5f / g_ex.across.height)) *glow = g_ex.glow;   // again, wider
    return aa && ex_pass(cb, uv_i, 4, EX_EDGES, raw, part, g_ex.out, 1 / W, 1 / H) ? g_ex.out : nil;
}

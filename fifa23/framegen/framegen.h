// Pictures made between the game's own (DM_FRAMEGEN, framegen.metal): scenes the game holds at 30 fps and that are too heavy to run at 60 are shown at 60. Included by nvn_mtl.m after the present pass.
// The display link's thread only, but for the switch and the budget. A frame that comes to the screen is copied, and the picture between it and the one before is shown in its place; the frame itself
// follows one tick later, while the game's present interval holds the next one back anyway. What the player sees is therefore one tick (17 ms) later in those scenes, and in no others.
#define FG_SLOTS 3   // presents of the kept frame that may be on the GPU at a time; they use the present allocators after the game's own three
enum { FG_DOWN, FG_COARSE, FG_FINE, FG_SMOOTH, FG_JUDGE, FG_WARP, FG_KERNELS };
static struct {
    id<MTLComputePipelineState> ps[FG_KERNELS]; _Atomic int ready;   // 0: not asked for, 1: being compiled, 2: ready, -1: failed
    id<MTLTexture> kept[2], made, big[2], small[2], coarse[2], fine[2]; id<MTLBuffer> crop[3], verdict; id<MTL4ArgumentTable> args;
    int cur, have, pend, slot; double last, pend_at; uint64_t n_made;
} g_mf;
static _Atomic int g_mf_on = -1, g_mf_room, g_mf_busy[FG_SLOTS]; static _Atomic uint64_t g_mf_us, g_mf_us_n;
void mtl_set_framegen(int on) { g_mf_on = on; }                 // the player's switch; holds from the next frame
void mtl_framegen_room(int room) { g_mf_room = room; }          // hle_nvn.c, once a frame: whether this scene is one to fill in and the GPU has time for it
static _Atomic int g_mf_hot; void mtl_set_heat(int low) { g_mf_hot = low; }   // the phone is hot: none are made (front_ios.m heat_tick)
static int fg_on(void) { if (g_mf_on < 0) { const char *e = getenv("DM_FRAMEGEN"); g_mf_on = !e || atoi(e); } return g_mf_on && !g_mf_hot; }
static void fg_compile(void) {   // off the display link's thread: takes tens of milliseconds
    g_mf.ready = 1;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        static const char msl[] = "#include <metal_stdlib>\nusing namespace metal;\n"
#include "framegen_msl.inc"
            ;
        static NSString *const names[FG_KERNELS] = {@"fg_down", @"fg_coarse", @"fg_fine", @"fg_smooth", @"fg_judge", @"fg_warp"};
        NSError *e = nil; id<MTLLibrary> lib = [g_dev newLibraryWithSource:@(msl) options:nil error:&e]; int ok = lib != nil;
        for (int i = 0; i < FG_KERNELS && ok; i++) { id<MTLFunction> f = [lib newFunctionWithName:names[i]]; ok = f && (g_mf.ps[i] = [g_dev newComputePipelineStateWithFunction:f error:&e]); }
        if (!ok) MLOG("[RED] made frames: the shaders do not build: %s", e.localizedDescription.UTF8String);
        g_mf.ready = ok ? 2 : -1;
    });
}
static id<MTLTexture> fg_tex(MTLPixelFormat pf, NSUInteger w, NSUInteger h) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:pf width:w height:h mipmapped:NO];
    d.storageMode = MTLStorageModePrivate; d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> t = [g_dev newTextureWithDescriptor:d]; t.label = @"made frames"; if (t) res_add(t); return t;
}
static int fg_size(MTLPixelFormat pf, NSUInteger w, NSUInteger h) {   // the textures for pictures of this size; 1: they are there
    static NSUInteger refused[3];
    if (g_mf.made && g_mf.made.width == w && g_mf.made.height == h && g_mf.made.pixelFormat == pf) return 1;
    if (refused[0] == pf && refused[1] == w && refused[2] == h) return 0;
    pthread_mutex_lock(&g_pq_mu); while (g_pq_inflight) pthread_cond_wait(&g_pq_cv, &g_pq_mu); pthread_mutex_unlock(&g_pq_mu);   // nothing on the GPU reads the old ones
    __strong id<MTLTexture> *all[] = {&g_mf.kept[0], &g_mf.kept[1], &g_mf.made, &g_mf.big[0], &g_mf.big[1], &g_mf.small[0], &g_mf.small[1], &g_mf.coarse[0], &g_mf.coarse[1], &g_mf.fine[0], &g_mf.fine[1]};
    NSUInteger bh = 192, bw = MIN((bh * w / h + 15) / 16 * 16, (NSUInteger)512); int ok = 1;
    for (int i = 0; i < 11; i++) { NSUInteger k = i < 5 ? 1 : i < 7 ? 4 : i < 9 ? 16 : 4;
        if (*all[i]) res_remove(*all[i]);
        *all[i] = i < 3 ? fg_tex(pf, w, h) : fg_tex(i < 7 ? MTLPixelFormatR16Float : MTLPixelFormatRGBA16Float, bw / k, bh / k); ok &= *all[i] != nil; }
    if (!g_mf.args) {
        MTL4ArgumentTableDescriptor *d = [MTL4ArgumentTableDescriptor new]; d.maxTextureBindCount = 4; d.maxBufferBindCount = 2; g_mf.args = m4_table(d, nil);
        g_mf.verdict = [g_dev newBufferWithLength:16 options:MTLResourceStorageModeShared]; ok &= g_mf.args && g_mf.verdict; if (g_mf.verdict) res_add(g_mf.verdict);
        for (int i = 0; i < 3; i++) { g_mf.crop[i] = [g_dev newBufferWithLength:32 options:MTLResourceStorageModeShared]; ok &= g_mf.crop[i] != nil; if (g_mf.crop[i]) { ((float *)g_mf.crop[i].contents)[2] = ((float *)g_mf.crop[i].contents)[3] = 1; res_add(g_mf.crop[i]); } }
    }
    res_commit(); g_mf.have = 0;
    if (!ok) { refused[0] = pf; refused[1] = w; refused[2] = h; g_mf.made = nil; MLOG("[RED] made frames: no textures for %lux%lu", (unsigned long)w, (unsigned long)h); return 0; }
    MLOG("made frames: %lux%lu format %lu, searched at %lux%lu", (unsigned long)w, (unsigned long)h, (unsigned long)pf, (unsigned long)bw, (unsigned long)bh);
    return 1;
}
static void fg_run(id<MTL4ComputeCommandEncoder> ce, int k, int nt, const __strong id<MTLTexture> *t, NSUInteger w, NSUInteger h) {
    for (int i = 0; i < nt; i++) [g_mf.args setTexture:m4_tid(t[i]) atIndex:i];
    [ce setComputePipelineState:g_mf.ps[k]]; [ce dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:k == FG_JUDGE ? MTLSizeMake(1, 1, 1) : MTLSizeMake(8, 8, 1)];
    [ce barrierAfterEncoderStages:MTLStageDispatch beforeEncoderStages:MTLStageDispatch visibilityOptions:MTL4VisibilityOptionDevice];
}
// The frame the present is about to show: kept, and the picture to show now in its place, or nil (the frame itself). i: the present's slot; target: when it will be on screen
static id<MTLTexture> fg_encode(id<MTL4CommandBuffer> cb, id<MTLTexture> src, const int crop[4], int i, double period, double target) {
    g_mf.pend = 0;
    static int was; int want = target > 0 && period > 0.030 && period < 0.037 && g_link_mode == 1 && !(g_link_vperiod > 0) && g_mf_room && fg_on();
    if (want && !g_mf.ready) fg_compile();
    want = want && g_mf.ready == 2;
    if (want != was) { static int n; was = want; g_mf.have = 0; if (n++ < 60) MLOG("made frames: %s (present %llu, %llu made so far)", want ? "on" : "off", (unsigned long long)g_present_n, (unsigned long long)g_mf.n_made); }
    if (!want) return nil;
    id<MTLTexture> raw = present_raw_src(src); MTLPixelFormat pf = raw.pixelFormat;
    if (pf != MTLPixelFormatRGBA8Unorm && pf != MTLPixelFormatBGRA8Unorm && pf != MTLPixelFormatRGB10A2Unorm && pf != MTLPixelFormatRGBA16Float) { static int told; if (!told++) MLOG("[RED] made frames: the game's picture has format %lu, which is not handled", (unsigned long)pf); return nil; }
    NSUInteger x = 0, y = 0, w = raw.width, h = raw.height;
    if (crop && (crop[2] || crop[3])) {
        if (crop[0] < 0 || crop[1] < 0 || crop[2] <= 0 || crop[3] <= 0 || (uint64_t)crop[0] + crop[2] > w || (uint64_t)crop[1] + crop[3] > h) return nil;   // the present pass reports it
        x = crop[0]; y = crop[1]; w = crop[2]; h = crop[3];
    }
    if (w < 64 || h < 64 || !fg_size(pf, w, h)) return nil;
    int follows = g_mf.have && target - g_mf.last < 0.060 && target > g_mf.last; g_mf.last = target;
    int c = g_mf.cur ^= 1, p = c ^ 1; NSUInteger bw = g_mf.big[0].width, bh = g_mf.big[0].height;
    id<MTL4ComputeCommandEncoder> ce = [cb computeCommandEncoder]; if (!ce) { g_mf.have = 0; return nil; }
    [ce setArgumentTable:g_mf.args]; [g_mf.args setAddress:g_mf.crop[i].gpuAddress atIndex:0]; [g_mf.args setAddress:g_mf.verdict.gpuAddress atIndex:1];
    [ce barrierAfterQueueStages:MTLStageAll beforeStages:MTLStageBlit | MTLStageDispatch visibilityOptions:MTL4VisibilityOptionDevice];   // after the frame's rendering, and after earlier presents
    [ce copyFromTexture:raw sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(x, y, 0) sourceSize:MTLSizeMake(w, h, 1) toTexture:g_mf.kept[c] destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
    [ce barrierAfterEncoderStages:MTLStageBlit beforeEncoderStages:MTLStageDispatch visibilityOptions:MTL4VisibilityOptionDevice];
    fg_run(ce, FG_DOWN, 2, (const id<MTLTexture>[]){g_mf.kept[c], g_mf.big[c]}, bw, bh);
    fg_run(ce, FG_DOWN, 2, (const id<MTLTexture>[]){g_mf.big[c], g_mf.small[c]}, bw / 4, bh / 4);
    if (follows) {
        fg_run(ce, FG_COARSE, 3, (const id<MTLTexture>[]){g_mf.small[p], g_mf.small[c], g_mf.coarse[0]}, bw / 16, bh / 16);
        fg_run(ce, FG_SMOOTH, 2, (const id<MTLTexture>[]){g_mf.coarse[0], g_mf.coarse[1]}, bw / 16, bh / 16);
        fg_run(ce, FG_FINE, 4, (const id<MTLTexture>[]){g_mf.big[p], g_mf.big[c], g_mf.fine[0], g_mf.coarse[1]}, bw / 4, bh / 4);
        fg_run(ce, FG_SMOOTH, 2, (const id<MTLTexture>[]){g_mf.fine[0], g_mf.fine[1]}, bw / 4, bh / 4);
        fg_run(ce, FG_JUDGE, 1, (const id<MTLTexture>[]){g_mf.coarse[1]}, 1, 1);
        fg_run(ce, FG_WARP, 4, (const id<MTLTexture>[]){g_mf.kept[p], g_mf.kept[c], g_mf.fine[1], g_mf.made}, w, h);
    }
    [ce barrierAfterStages:MTLStageBlit | MTLStageDispatch beforeQueueStages:MTLStageAll visibilityOptions:MTL4VisibilityOptionDevice];
    [ce endEncoding];
    g_mf.have = 1; if (!follows) return nil;
    g_mf.pend = 1; g_mf.pend_at = target; g_mf.n_made++;
    if (g_mf.n_made % 600 == 0) { uint64_t n = atomic_exchange(&g_mf_us_n, 0), us = atomic_exchange(&g_mf_us, 0); MLOG("made frames: %llu so far, %.2f ms of GPU time each with their present; last search left %.4f of %.4f", (unsigned long long)g_mf.n_made, n ? us / 1e3 / n : 0.0, ((float *)g_mf.verdict.contents)[1], ((float *)g_mf.verdict.contents)[2]); }
    return g_mf.made;
}
// One tick after a made picture: the frame it led to. 1: shown
static int fg_show(id<CAMetalDrawable> dr, double target) {
    int s = g_mf.slot, a = 3 + s; g_mf.pend = 0;
    if (!dr || g_mf_busy[s]) return 0;   // the GPU is far behind: the made picture stays up until the next frame
    g_mf.slot = (s + 1) % FG_SLOTS; g_mf_busy[s] = 1;
    [g_present_alloc4[a] reset]; [g_q4 waitForDrawable:dr];
    id<MTL4CommandBuffer> cb = g_present_cb[a]; [cb beginCommandBufferWithAllocator:g_present_alloc4[a]];
    int ok = present_encode_m4(cb, g_mf.kept[g_mf.cur], dr.texture, NULL, a); [cb endCommandBuffer];
    if (!ok) { [g_q4 signalDrawable:dr]; g_mf_busy[s] = 0; return 0; }
    g_present_n++;
    MTL4CommitOptions *o = m4_options();
    [o addFeedbackHandler:^(id<MTL4CommitFeedback> f) {
        if (f.error) MLOG("[RED] kept frame's command buffer error: %s", f.error.description.UTF8String);
        g_mf_busy[s] = 0; pthread_mutex_lock(&g_pq_mu); g_pq_inflight--; pthread_cond_broadcast(&g_pq_cv); pthread_mutex_unlock(&g_pq_mu);
    }];
    pthread_mutex_lock(&g_pq_mu); g_pq_inflight++; pthread_mutex_unlock(&g_pq_mu);
    id<MTL4CommandBuffer> buffers[] = {cb}; [g_q4 commit:buffers count:1 options:o];
    [g_q4 signalDrawable:dr]; m4_show(dr, cb, 0); (void)target;
    return 1;
}

// The NVN layer on a GPU without Metal 4 (iPhone 11: A13, family Apple6). Included by nvn_mtl.m before anything makes a Metal 4 object.
// The layer speaks Metal 4: argument tables of GPU addresses, one encoder for compute and copies, explicit barriers, a queue that takes finished command buffers. Here are objects that answer to the same
// calls and make them on a Metal 3 queue. The layer's own code does not know the difference: it makes these objects through m4_* below, which give the real Metal 4 ones when the GPU has them.
//   - an address is looked up among the resident buffers (res_add tells of them) and bound as buffer and offset, right before the draw or dispatch, as Metal 4 reads its tables then
//   - what shaders reach through argument buffers is resident through the same residency set, which Apple6 has; Metal cannot see hazards there, so passes are ordered by a fence, where the layer
//     asks for its queue barriers. Work encoded between two barriers of one compute encoder is ordered by a memory barrier
//   - copies need an encoder of their own: a compute encoder is split where the kind of work changes
// DM_METAL3=1 takes this path on any GPU, to test it
static int g_m3;                       // 1: this path
static id<MTLFence> g_m3_fence;        // passed from encoder to encoder in the order of the queue
static pthread_mutex_t g_m3_mu = PTHREAD_MUTEX_INITIALIZER;
static __attribute__((noreturn)) void m3_missing(id o, SEL s) { MDIE("Metal 3 path: %s has no -%s", object_getClassName(o), sel_getName(s)); }

// ---------- Addresses to buffers ----------
typedef struct { uint64_t lo, hi; void *buf; } m3_range;   // buf: retained, until it leaves the residency set
static m3_range *g_m3_r; static int g_m3_nr, g_m3_cap; static uint64_t g_m3_gen = 1;   // sorted by lo, never overlapping
static int m3_at(uint64_t a) { int l = 0, h = g_m3_nr; while (l < h) { int m = (l + h) / 2; if (g_m3_r[m].hi <= a) l = m + 1; else h = m; } return l; }   // the first range that ends after a
static void m3_drop(int i, NSMutableArray *old) { [old addObject:CFBridgingRelease(g_m3_r[i].buf)]; memmove(g_m3_r + i, g_m3_r + i + 1, (size_t)(--g_m3_nr - i) * sizeof *g_m3_r); g_m3_gen++; }
static _Atomic uint64_t g_m3_added;   // resources that joined, counted with g_res_mu held
static void m3_note(id r, int add) {   // a resource joins or leaves the residency set
    if (add) atomic_fetch_add(&g_m3_added, 1);
    if (!g_m3 || ![r conformsToProtocol:@protocol(MTLBuffer)]) return;
    id<MTLBuffer> b = r; uint64_t lo = b.gpuAddress, hi = lo + b.length; NSMutableArray *old = [NSMutableArray array];   // released after the lock
    pthread_mutex_lock(&g_m3_mu);
    int i = m3_at(lo);
    if (add) {
        while (i < g_m3_nr && g_m3_r[i].lo < hi) m3_drop(i, old);
        if (g_m3_nr == g_m3_cap) { g_m3_cap = g_m3_cap ? g_m3_cap * 2 : 1024; g_m3_r = realloc(g_m3_r, (size_t)g_m3_cap * sizeof *g_m3_r); if (!g_m3_r) MDIE("Metal 3 path: out of memory"); }
        memmove(g_m3_r + i + 1, g_m3_r + i, (size_t)(g_m3_nr++ - i) * sizeof *g_m3_r); g_m3_r[i] = (m3_range){lo, hi, (void *)CFBridgingRetain(b)};
    } else if (i < g_m3_nr && g_m3_r[i].buf == (__bridge void *)b) m3_drop(i, old);
    pthread_mutex_unlock(&g_m3_mu);
}
static id<MTLBuffer> m3_buf(uint64_t a, NSUInteger *off) {
    pthread_mutex_lock(&g_m3_mu);
    int i = m3_at(a); id<MTLBuffer> b = i < g_m3_nr && g_m3_r[i].lo <= a ? (__bridge id<MTLBuffer>)g_m3_r[i].buf : nil; if (b) *off = (NSUInteger)(a - g_m3_r[i].lo);
    pthread_mutex_unlock(&g_m3_mu);
    if (!b) { static int n; if (n++ < 20) MLOG("[RED] Metal 3 path: no resident buffer at address %#llx", (unsigned long long)a); }
    return b;
}
// Textures and samplers put into argument tables by their id: the few of the layer's own passes (m4_tid, m4_sid where they are put there)
static NSMapTable *g_m3_ids;
static MTLResourceID m3_id(id o, MTLResourceID r) {
    if (g_m3 && o) { pthread_mutex_lock(&g_m3_mu); if (!g_m3_ids) g_m3_ids = [NSMapTable strongToWeakObjectsMapTable]; [g_m3_ids setObject:o forKey:@(r._impl)]; pthread_mutex_unlock(&g_m3_mu); }
    return r;
}
static id m3_of(uint64_t r) { pthread_mutex_lock(&g_m3_mu); id o = [g_m3_ids objectForKey:@(r)]; pthread_mutex_unlock(&g_m3_mu); return o; }
static inline MTLResourceID m4_tid(id<MTLTexture> t) { return m3_id(t, t.gpuResourceID); }
static inline MTLResourceID m4_sid(id<MTLSamplerState> s) { MTLResourceID r = s.gpuResourceID; r._impl ^= 1ull << 63; m3_id(s, r); r._impl ^= 1ull << 63; return r; }   // samplers have ids of their own: kept apart

// ---------- Argument tables ----------
enum { M3_BUFS = 31, M3_TEXS = 4, M3_SAMPS = 1 };
@interface M3Table : NSObject { @public uint64_t addr[M3_BUFS], tex[M3_TEXS], samp[M3_SAMPS]; } @end
@implementation M3Table
- (void)setAddress:(uint64_t)a atIndex:(NSUInteger)i { if (i < M3_BUFS) addr[i] = a; else MDIE("Metal 3 path: buffer slot %lu", (unsigned long)i); }
- (void)setTexture:(MTLResourceID)t atIndex:(NSUInteger)i { if (i < M3_TEXS) tex[i] = t._impl; else MDIE("Metal 3 path: texture slot %lu", (unsigned long)i); }
- (void)setSamplerState:(MTLResourceID)s atIndex:(NSUInteger)i { if (i < M3_SAMPS) samp[i] = s._impl; else MDIE("Metal 3 path: sampler slot %lu", (unsigned long)i); }
- (id)forwardingTargetForSelector:(SEL)s { m3_missing(self, s); }
@end
typedef struct { uint64_t addr[M3_BUFS], tex[M3_TEXS], samp[M3_SAMPS], lo[M3_BUFS], hi[M3_BUFS], gen; } m3_bound;   // what an encoder's stage holds; lo, hi: the buffer in the slot
typedef enum { M3_V, M3_F, M3_C } m3_stage;
static void m3_bind(id e, m3_stage st, M3Table *t, m3_bound *b) {
    if (!t) return;
    if (b->gen != g_m3_gen) { memset(b->lo, 0, sizeof b->lo); memset(b->hi, 0, sizeof b->hi); b->gen = g_m3_gen; }   // a buffer left: an address range may belong to another now
    if (memcmp(b->addr, t->addr, sizeof b->addr)) for (int i = 0; i < M3_BUFS; i++) {
        uint64_t a = t->addr[i]; if (b->addr[i] == a) continue;
        b->addr[i] = a; if (!a) continue;
        if (a >= b->lo[i] && a < b->hi[i]) { NSUInteger o = (NSUInteger)(a - b->lo[i]);
            if (st == M3_V) [e setVertexBufferOffset:o atIndex:i]; else if (st == M3_F) [e setFragmentBufferOffset:o atIndex:i]; else [e setBufferOffset:o atIndex:i];
            continue; }
        NSUInteger o = 0; id<MTLBuffer> m = m3_buf(a, &o); if (!m) { b->lo[i] = b->hi[i] = 0; continue; }
        b->lo[i] = a - o; b->hi[i] = b->lo[i] + m.length;
        if (st == M3_V) [e setVertexBuffer:m offset:o atIndex:i]; else if (st == M3_F) [e setFragmentBuffer:m offset:o atIndex:i]; else [e setBuffer:m offset:o atIndex:i];
    }
    for (int i = 0; i < M3_TEXS; i++) if (t->tex[i] && b->tex[i] != t->tex[i]) { b->tex[i] = t->tex[i]; id x = m3_of(t->tex[i]);
        if (!x) { static int n; if (n++ < 20) MLOG("[RED] Metal 3 path: the texture for slot %d is not known", i); continue; }
        if (st == M3_V) [e setVertexTexture:x atIndex:i]; else if (st == M3_F) [e setFragmentTexture:x atIndex:i]; else [(id<MTLComputeCommandEncoder>)e setTexture:x atIndex:i]; }
    for (int i = 0; i < M3_SAMPS; i++) if (t->samp[i] && b->samp[i] != t->samp[i]) { b->samp[i] = t->samp[i]; id x = m3_of(t->samp[i] ^ 1ull << 63); if (!x) continue;
        if (st == M3_V) [e setVertexSamplerState:x atIndex:i]; else if (st == M3_F) [e setFragmentSamplerState:x atIndex:i]; else [(id<MTLComputeCommandEncoder>)e setSamplerState:x atIndex:i]; }
}
static NSArray *m3_all_resources(void);   // without residency sets (the GPU of a virtual Mac, for the tests): every resource is named to every encoder
static void m3_use(id e, int render, uint64_t *seen) {   // seen: how many had joined when the encoder last named them; one may join while a pass is open
    if (g_res) return;
    uint64_t now = atomic_load(&g_m3_added); if (now == *seen) return;
    *seen = now;
    NSArray *all = m3_all_resources(); NSUInteger n = all.count; if (!n) return;
    __unsafe_unretained id<MTLResource> *v = (__unsafe_unretained id<MTLResource> *)calloc(n, sizeof(void *)); [all getObjects:(id __unsafe_unretained *)(void *)v range:NSMakeRange(0, n)];
    if (render) [(id<MTLRenderCommandEncoder>)e useResources:v count:n usage:MTLResourceUsageRead stages:MTLRenderStageVertex | MTLRenderStageFragment];
    else [(id<MTLComputeCommandEncoder>)e useResources:v count:n usage:MTLResourceUsageRead | MTLResourceUsageWrite];
    free(v);
}

// ---------- Encoders ----------
@interface M3Render : NSObject { @public uint64_t used; id<MTLRenderCommandEncoder> e; M3Table *vt, *ft; m3_bound vb, fb; int waited, updated; } @end
@implementation M3Render
- (BOOL)conformsToProtocol:(Protocol *)p { return p == @protocol(MTL4CommandEncoder) || p == @protocol(MTL4RenderCommandEncoder) || [super conformsToProtocol:p]; }
- (id)forwardingTargetForSelector:(SEL)s { m3_missing(self, s); }
- (void)barrierAfterQueueStages:(MTLStages)a beforeStages:(MTLStages)b visibilityOptions:(MTL4VisibilityOptions)v { (void)a; (void)b; (void)v; if (!waited) { waited = 1; [e waitForFence:g_m3_fence beforeStages:MTLRenderStageVertex]; } }
- (void)barrierAfterStages:(MTLStages)a beforeQueueStages:(MTLStages)b visibilityOptions:(MTL4VisibilityOptions)v { (void)a; (void)b; (void)v; if (!updated) { updated = 1; [e updateFence:g_m3_fence afterStages:MTLRenderStageFragment]; } }
- (void)endEncoding { [self barrierAfterStages:0 beforeQueueStages:0 visibilityOptions:0]; [e endEncoding]; e = nil; }
- (void)setArgumentTable:(id)t atStages:(MTLRenderStages)s { if (s & MTLRenderStageVertex) vt = t; if (s & MTLRenderStageFragment) ft = t; }
- (void)ready { if (!waited) { waited = 1; [e waitForFence:g_m3_fence beforeStages:MTLRenderStageFragment]; } m3_use(e, 1, &used); m3_bind(e, M3_V, vt, &vb); m3_bind(e, M3_F, ft, &fb); }   // no barrier was asked for: only the fragments wait
- (void)setRenderPipelineState:(id)p { [e setRenderPipelineState:p]; }
- (void)setDepthStencilState:(id)s { [e setDepthStencilState:s]; }
- (void)setViewport:(MTLViewport)v { [e setViewport:v]; }
- (void)setScissorRect:(MTLScissorRect)s { [e setScissorRect:s]; }
- (void)setCullMode:(MTLCullMode)m { [e setCullMode:m]; }
- (void)setFrontFacingWinding:(MTLWinding)w { [e setFrontFacingWinding:w]; }
- (void)setTriangleFillMode:(MTLTriangleFillMode)m { [e setTriangleFillMode:m]; }
- (void)setDepthBias:(float)u slopeScale:(float)s clamp:(float)c { [e setDepthBias:u slopeScale:s clamp:c]; }
- (void)setDepthClipMode:(MTLDepthClipMode)m { [e setDepthClipMode:m]; }
- (void)setStencilReferenceValue:(uint32_t)v { [e setStencilReferenceValue:v]; }
- (void)setBlendColorRed:(float)r green:(float)g blue:(float)b alpha:(float)a { [e setBlendColorRed:r green:g blue:b alpha:a]; }
- (void)setVisibilityResultMode:(MTLVisibilityResultMode)m offset:(NSUInteger)o { [e setVisibilityResultMode:m offset:o]; }
- (void)setColorStoreAction:(MTLStoreAction)a atIndex:(NSUInteger)i { [e setColorStoreAction:a atIndex:i]; }
- (void)setDepthStoreAction:(MTLStoreAction)a { [e setDepthStoreAction:a]; }
- (void)setStencilStoreAction:(MTLStoreAction)a { [e setStencilStoreAction:a]; }
- (void)drawPrimitives:(MTLPrimitiveType)p vertexStart:(NSUInteger)v vertexCount:(NSUInteger)n { [self ready]; [e drawPrimitives:p vertexStart:v vertexCount:n]; }
- (void)drawPrimitives:(MTLPrimitiveType)p vertexStart:(NSUInteger)v vertexCount:(NSUInteger)n instanceCount:(NSUInteger)i baseInstance:(NSUInteger)b { [self ready]; [e drawPrimitives:p vertexStart:v vertexCount:n instanceCount:i baseInstance:b]; }
- (void)drawPrimitives:(MTLPrimitiveType)p indirectBuffer:(uint64_t)g { NSUInteger o; id<MTLBuffer> b = m3_buf(g, &o); if (!b) return; [self ready]; [e drawPrimitives:p indirectBuffer:b indirectBufferOffset:o]; }
- (void)drawIndexedPrimitives:(MTLPrimitiveType)p indexCount:(NSUInteger)n indexType:(MTLIndexType)t indexBuffer:(uint64_t)g indexBufferLength:(NSUInteger)len instanceCount:(NSUInteger)i baseVertex:(NSInteger)bv baseInstance:(NSUInteger)bi {
    NSUInteger o, size = t == MTLIndexTypeUInt32 ? 4 : 2; id<MTLBuffer> b = m3_buf(g, &o); if (!b) return;
    n = MIN(n, MIN(len, b.length - o) / size); if (!n) return;   // Metal 4 reads zeros past the length; here they are not drawn
    [self ready]; [e drawIndexedPrimitives:p indexCount:n indexType:t indexBuffer:b indexBufferOffset:o instanceCount:i baseVertex:bv baseInstance:bi]; }
- (void)drawIndexedPrimitives:(MTLPrimitiveType)p indexType:(MTLIndexType)t indexBuffer:(uint64_t)g indexBufferLength:(NSUInteger)len indirectBuffer:(uint64_t)ind {
    (void)len; NSUInteger o, io; id<MTLBuffer> b = m3_buf(g, &o), ib = m3_buf(ind, &io); if (!b || !ib) return;
    [self ready]; [e drawIndexedPrimitives:p indexType:t indexBuffer:b indexBufferOffset:o indirectBuffer:ib indirectBufferOffset:io]; }
- (void)setLabel:(NSString *)l { e.label = l; }
@end

@interface M3Compute : NSObject { @public id<MTLCommandBuffer> cb; id<MTLComputeCommandEncoder> c; id<MTLBlitCommandEncoder> b; M3Table *t; id<MTLComputePipelineState> ps, ps_set; m3_bound cb_; uint64_t used; NSString *label; } @end
@implementation M3Compute
- (BOOL)conformsToProtocol:(Protocol *)p { return p == @protocol(MTL4CommandEncoder) || p == @protocol(MTL4ComputeCommandEncoder) || [super conformsToProtocol:p]; }
- (id)forwardingTargetForSelector:(SEL)s { m3_missing(self, s); }
- (void)shut { if (c) { [c updateFence:g_m3_fence]; [c endEncoding]; c = nil; ps_set = nil; } if (b) { [b updateFence:g_m3_fence]; [b endEncoding]; b = nil; } }
- (void)endEncoding { [self shut]; cb = nil; }
- (id<MTLBlitCommandEncoder>)blit { if (!b) { [self shut]; b = [cb blitCommandEncoder]; [b waitForFence:g_m3_fence]; if (label) b.label = label; } return b; }
- (id<MTLComputeCommandEncoder>)ready {
    if (!c) { [self shut]; c = [cb computeCommandEncoder]; [c waitForFence:g_m3_fence]; used = 0; memset(&cb_, 0, sizeof cb_); if (label) c.label = label; }
    m3_use(c, 0, &used); if (ps && ps != ps_set) { [c setComputePipelineState:ps]; ps_set = ps; }
    m3_bind(c, M3_C, t, &cb_); return c;
}
- (void)barrierAfterQueueStages:(MTLStages)a beforeStages:(MTLStages)s visibilityOptions:(MTL4VisibilityOptions)v { (void)a; (void)s; (void)v; }   // every encoder made here waits for what came before
- (void)barrierAfterStages:(MTLStages)a beforeQueueStages:(MTLStages)s visibilityOptions:(MTL4VisibilityOptions)v { (void)a; (void)s; (void)v; }
- (void)barrierAfterEncoderStages:(MTLStages)a beforeEncoderStages:(MTLStages)s visibilityOptions:(MTL4VisibilityOptions)v { (void)a; (void)s; (void)v;
    if (c) [c memoryBarrierWithScope:MTLBarrierScopeBuffers | MTLBarrierScopeTextures]; else [self shut]; }   // copies have no barrier inside their encoder
- (void)setArgumentTable:(id)x { t = x; }
- (void)setComputePipelineState:(id)p { ps = p; }
- (void)setLabel:(NSString *)l { label = l; c.label = l; b.label = l; }
- (void)dispatchThreadgroups:(MTLSize)n threadsPerThreadgroup:(MTLSize)g { [[self ready] dispatchThreadgroups:n threadsPerThreadgroup:g]; }
- (void)dispatchThreads:(MTLSize)n threadsPerThreadgroup:(MTLSize)g { [[self ready] dispatchThreads:n threadsPerThreadgroup:g]; }
- (void)dispatchThreadgroupsWithIndirectBuffer:(uint64_t)a threadsPerThreadgroup:(MTLSize)g { NSUInteger o; id<MTLBuffer> i = m3_buf(a, &o); if (i) [[self ready] dispatchThreadgroupsWithIndirectBuffer:i indirectBufferOffset:o threadsPerThreadgroup:g]; }
- (void)copyFromBuffer:(id)s sourceOffset:(NSUInteger)so toBuffer:(id)d destinationOffset:(NSUInteger)o size:(NSUInteger)n { [[self blit] copyFromBuffer:s sourceOffset:so toBuffer:d destinationOffset:o size:n]; }
- (void)copyFromBuffer:(id)s sourceOffset:(NSUInteger)so sourceBytesPerRow:(NSUInteger)row sourceBytesPerImage:(NSUInteger)img sourceSize:(MTLSize)z toTexture:(id)d destinationSlice:(NSUInteger)sl destinationLevel:(NSUInteger)lv destinationOrigin:(MTLOrigin)o {
    [[self blit] copyFromBuffer:s sourceOffset:so sourceBytesPerRow:row sourceBytesPerImage:img sourceSize:z toTexture:d destinationSlice:sl destinationLevel:lv destinationOrigin:o]; }
- (void)copyFromTexture:(id)s sourceSlice:(NSUInteger)sl sourceLevel:(NSUInteger)lv sourceOrigin:(MTLOrigin)o sourceSize:(MTLSize)z toBuffer:(id)d destinationOffset:(NSUInteger)doff destinationBytesPerRow:(NSUInteger)row destinationBytesPerImage:(NSUInteger)img {
    [[self blit] copyFromTexture:s sourceSlice:sl sourceLevel:lv sourceOrigin:o sourceSize:z toBuffer:d destinationOffset:doff destinationBytesPerRow:row destinationBytesPerImage:img]; }
- (void)copyFromTexture:(id)s sourceSlice:(NSUInteger)sl sourceLevel:(NSUInteger)lv sourceOrigin:(MTLOrigin)o sourceSize:(MTLSize)z toTexture:(id)d destinationSlice:(NSUInteger)ds destinationLevel:(NSUInteger)dl destinationOrigin:(MTLOrigin)dor {
    [[self blit] copyFromTexture:s sourceSlice:sl sourceLevel:lv sourceOrigin:o sourceSize:z toTexture:d destinationSlice:ds destinationLevel:dl destinationOrigin:dor]; }
- (void)copyFromTexture:(id)s sourceSlice:(NSUInteger)sl sourceLevel:(NSUInteger)lv sourceOrigin:(MTLOrigin)o sourceSize:(MTLSize)z toBuffer:(id)d destinationOffset:(NSUInteger)doff destinationBytesPerRow:(NSUInteger)row destinationBytesPerImage:(NSUInteger)img options:(MTLBlitOption)op {
    [[self blit] copyFromTexture:s sourceSlice:sl sourceLevel:lv sourceOrigin:o sourceSize:z toBuffer:d destinationOffset:doff destinationBytesPerRow:row destinationBytesPerImage:img options:op]; }
- (void)copyFromBuffer:(id)s sourceOffset:(NSUInteger)so sourceBytesPerRow:(NSUInteger)row sourceBytesPerImage:(NSUInteger)img sourceSize:(MTLSize)z toTexture:(id)d destinationSlice:(NSUInteger)sl destinationLevel:(NSUInteger)lv destinationOrigin:(MTLOrigin)o options:(MTLBlitOption)op {
    [[self blit] copyFromBuffer:s sourceOffset:so sourceBytesPerRow:row sourceBytesPerImage:img sourceSize:z toTexture:d destinationSlice:sl destinationLevel:lv destinationOrigin:o options:op]; }
- (void)fillBuffer:(id)d range:(NSRange)r value:(uint8_t)v { [[self blit] fillBuffer:d range:r value:v]; }
@end

// ---------- Command buffers and the queue ----------
@interface M3Alloc : NSObject @end
@implementation M3Alloc
- (void)reset {}
- (uint64_t)allocatedSize { return 0; }
@end
@interface M3CB : NSObject { @public id<MTLCommandBuffer> cb; } @end
@implementation M3CB
- (id)forwardingTargetForSelector:(SEL)s { m3_missing(self, s); }
- (void)beginCommandBufferWithAllocator:(id)a { (void)a; cb = [g_q commandBuffer]; if (!cb) MDIE("Metal 3 path: no command buffer"); }
- (void)endCommandBuffer {}
- (id)renderCommandEncoderWithDescriptor:(MTL4RenderPassDescriptor *)d {
    MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor renderPassDescriptor];
    for (int i = 0; i < 8; i++) if (d.colorAttachments[i].texture) r.colorAttachments[i] = d.colorAttachments[i];
    if (d.depthAttachment.texture) r.depthAttachment = d.depthAttachment;
    if (d.stencilAttachment.texture) r.stencilAttachment = d.stencilAttachment;
    r.visibilityResultBuffer = d.visibilityResultBuffer; r.renderTargetArrayLength = d.renderTargetArrayLength;
    r.renderTargetWidth = d.renderTargetWidth; r.renderTargetHeight = d.renderTargetHeight; r.defaultRasterSampleCount = d.defaultRasterSampleCount;
    M3Render *e = [M3Render new]; e->e = [cb renderCommandEncoderWithDescriptor:r]; if (!e->e) return nil;
    return e;
}
- (id)computeCommandEncoder { M3Compute *e = [M3Compute new]; e->cb = cb; return e; }
@end
@interface M3Options : NSObject { @public NSMutableArray *handlers; } @end
@implementation M3Options
- (void)addFeedbackHandler:(MTL4CommitFeedbackHandler)h { if (!handlers) handlers = [NSMutableArray array]; [handlers addObject:[h copy]]; }
- (id)forwardingTargetForSelector:(SEL)s { m3_missing(self, s); }
@end
@interface M3Queue : NSObject @end
@implementation M3Queue
- (id)forwardingTargetForSelector:(SEL)s { m3_missing(self, s); }
- (void)commit:(const id<MTL4CommandBuffer> __unsafe_unretained [])v count:(NSUInteger)n options:(id)o {
    for (NSUInteger i = 0; i < n; i++) { id<MTLCommandBuffer> cb = ((M3CB *)v[i])->cb; NSArray *hs = o ? [((M3Options *)o)->handlers copy] : nil;
        if (hs.count) [cb addCompletedHandler:^(id<MTLCommandBuffer> c) { dispatch_async(g_feedback_q, ^{ @autoreleasepool { for (MTL4CommitFeedbackHandler h in hs) h((id<MTL4CommitFeedback>)c); } }); }];   // it has the same error, GPUStartTime and GPUEndTime
        [cb commit]; }
}
- (void)commit:(const id<MTL4CommandBuffer> __unsafe_unretained [])v count:(NSUInteger)n { [self commit:v count:n options:nil]; }
- (void)signalEvent:(id<MTLEvent>)ev value:(uint64_t)x { id<MTLCommandBuffer> cb = [g_q commandBuffer]; [cb encodeSignalEvent:ev value:x]; [cb commit]; }
- (void)waitForEvent:(id<MTLEvent>)ev value:(uint64_t)x { id<MTLCommandBuffer> cb = [g_q commandBuffer]; [cb encodeWaitForEvent:ev value:x]; [cb commit]; }
- (void)addResidencySet:(id)s { (void)s; }        // the layer's own set is on the Metal 3 queue already, and drawables need none here
- (void)waitForDrawable:(id)d { (void)d; }
- (void)signalDrawable:(id)d { (void)d; }
@end

// ---------- What the layer makes its objects through ----------
static void m3_start(void) {
    g_m3 = 1; g_m3_fence = [g_dev newFence]; if (!g_m3_fence) MDIE("Metal 3 path: no fence");
    MLOG("%s: drawing through Metal 3 (family Apple7 %d, argument buffers tier %d, residency set %d)", g_dev.name.UTF8String, (int)[g_dev supportsFamily:MTLGPUFamilyApple7], (int)g_dev.argumentBuffersSupport + 1, g_res != nil);
}
static id m4_queue(MTL4CommandQueueDescriptor *d, NSError **e) { return g_m3 ? [M3Queue new] : [g_dev newMTL4CommandQueueWithDescriptor:d error:e]; }
static id m4_alloc(MTL4CommandAllocatorDescriptor *d, NSError **e) { return g_m3 ? [M3Alloc new] : [g_dev newCommandAllocatorWithDescriptor:d error:e]; }
static id m4_cb(void) { return g_m3 ? [M3CB new] : [g_dev newCommandBuffer]; }
static id m4_table(MTL4ArgumentTableDescriptor *d, NSError **e) { return g_m3 ? [M3Table new] : [g_dev newArgumentTableWithDescriptor:d error:e]; }
static id m4_options(void) { return g_m3 ? [M3Options new] : [MTL4CommitOptions new]; }
// Shows a drawable whose command buffer was just committed: Metal 4 orders it by the queue's signalDrawable, Metal 3 once that command buffer is scheduled
static void m4_show(id<CAMetalDrawable> d, id cb, double least) {
    if (g_m3) [((M3CB *)cb)->cb waitUntilScheduled];
    if (least > 0) [d presentAfterMinimumDuration:least]; else [d present];
}
// Sampler modes that came with family Apple7
static MTLSamplerAddressMode m4_wrap(MTLSamplerAddressMode m, MTLSamplerBorderColor c) {
    static int old = -1; if (old < 0) old = ![g_dev supportsFamily:MTLGPUFamilyApple7] && ![g_dev supportsFamily:MTLGPUFamilyMac2];
    if (!old) return m;
    if (m == MTLSamplerAddressModeClampToBorderColor) return c == MTLSamplerBorderColorOpaqueWhite ? MTLSamplerAddressModeClampToEdge : MTLSamplerAddressModeClampToZero;   // white: the edge of a shadow map, lit as its own edge
    return m == MTLSamplerAddressModeMirrorClampToEdge ? MTLSamplerAddressModeMirrorRepeat : m;   // the same from -1 to 1
}

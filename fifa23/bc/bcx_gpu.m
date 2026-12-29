#import "bcx_gpu.h"
#include <stdio.h>
#include <string.h>
#include <stdatomic.h>
static const char k_src[] =
    "#include <metal_stdlib>\nusing namespace metal;\n"
#include "bcx_msl.inc"
    ;
static id<MTLLibrary> g_lib; static id<MTLDevice> g_bdev; static id<MTLComputePipelineState> g_pso[12];

int bcx_kind(int f) {
    static const uint8_t k[16] = {1, 2, 3, 4, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 10, 11};   // NVN 0x41 RGB_DXT1 ... 0x50 BC6H unsigned
    return f >= 0x41 && f <= 0x50 ? k[f - 0x41] : 0;
}
int bcx_bytes(int kind) { return kind <= 2 || kind == 5 || kind == 6 ? 8 : 16; }
size_t bcx_layout(int kind, size_t w, size_t h, size_t *row, size_t *img) {
    if (kind >= 10) { *row = w * (kind == 11 ? 4 : 8); *img = *row * h; }
    else { *row = (w + 3) / 4 * (kind == 5 || kind == 6 ? 8 : 16); *img = *row * ((h + 3) / 4); }
    return *img;
}
int bcx_init(id<MTLDevice> dev) {
    NSError *e = nil; g_bdev = dev; g_lib = [dev newLibraryWithSource:@(k_src) options:nil error:&e];
    if (!g_lib) fprintf(stderr, "[RED] BC conversion kernel: %s\n", e.localizedDescription.UTF8String);
    return g_lib ? 0 : -1;
}
id<MTLComputePipelineState> bcx_pipeline(int kind) {
    if (kind < 1 || kind > 11 || !g_lib) return nil;
    @synchronized (g_lib) {
        if (!g_pso[kind]) {
            NSError *e = nil; MTLFunctionConstantValues *v = [MTLFunctionConstantValues new]; [v setConstantValue:&kind type:MTLDataTypeInt atIndex:0];
            id<MTLFunction> f = [g_lib newFunctionWithName:@"bcx" constantValues:v error:&e];
            g_pso[kind] = f ? [g_bdev newComputePipelineStateWithFunction:f error:&e] : nil;
            if (!g_pso[kind]) fprintf(stderr, "[RED] BC conversion pipeline %d: %s\n", kind, e.localizedDescription.UTF8String);
        }
        return g_pso[kind];
    }
}
static _Atomic uint64_t g_blocks[12];
void bcx_blocks(uint64_t n[12]) { for (int i = 0; i < 12; i++) n[i] = atomic_load_explicit(&g_blocks[i], memory_order_relaxed); }
void bcx_params(int kind, void *out, uint64_t src, size_t srow, size_t simg, uint64_t dst, size_t drow, size_t dimg, size_t w, size_t h, size_t z) {
    struct { uint64_t src, dst, srow, simg, drow, dimg; uint32_t bw, bh, bz, w, h, pad; } p = {src, dst, srow, simg, drow, dimg, (uint32_t)((w + 3) / 4), (uint32_t)((h + 3) / 4), (uint32_t)z, (uint32_t)w, (uint32_t)h, 0};
    _Static_assert(sizeof p <= BCX_PARAMS, "BCX_PARAMS");
    memcpy(out, &p, sizeof p);
    if (kind > 0 && kind < 12) atomic_fetch_add_explicit(&g_blocks[kind], (uint64_t)p.bw * p.bh * z, memory_order_relaxed);
}
MTLSize bcx_groups(size_t w, size_t h, size_t z) { return MTLSizeMake(((w + 3) / 4 + 7) / 8, ((h + 3) / 4 + 3) / 4, z); }

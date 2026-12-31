// Runs the converter's kernel on this machine's GPU: <folder>/<kind>.in (raw BC blocks) -> <folder>/<kind>.out, block by block as bx_block writes them. bcx_test.cpp judges the result.
#import <Foundation/Foundation.h>
#import "bcx_gpu.h"
int main(int argc, char **argv) { @autoreleasepool {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice(); if (!dev) { puts("no Metal device"); return 2; }
    printf("GPU: %s\n", dev.name.UTF8String); if (bcx_init(dev)) return 1;
    id<MTLCommandQueue> q = [dev newCommandQueue]; int bad = 0;
    for (int kind = 1; kind <= 11; kind++) {
        NSString *dir = @(argv[1]); NSData *in = [NSData dataWithContentsOfFile:[dir stringByAppendingFormat:@"/%d.in", kind]]; if (!in) continue;
        id<MTLComputePipelineState> ps = bcx_pipeline(kind); if (!ps) { bad = 1; continue; }
        enum { W = 40 }; size_t sb = bcx_bytes(kind), nb = in.length / sb, rows = nb / W, row, img; nb = rows * W;
        bcx_layout(kind, W * 4, rows * 4, &row, &img);
        id<MTLBuffer> s = [dev newBufferWithBytes:in.bytes length:in.length options:MTLResourceStorageModeShared], d = [dev newBufferWithLength:img options:MTLResourceStorageModeShared], p = [dev newBufferWithLength:BCX_PARAMS options:MTLResourceStorageModeShared];
        bcx_params(kind, p.contents, s.gpuAddress, W * sb, W * sb * rows, d.gpuAddress, row, img, W * 4, rows * 4, 1);
        id<MTLCommandBuffer> cb = [q commandBuffer]; id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
        [e setComputePipelineState:ps]; [e setBuffer:p offset:0 atIndex:0]; [e useResource:s usage:MTLResourceUsageRead]; [e useResource:d usage:MTLResourceUsageWrite];
        [e dispatchThreadgroups:bcx_groups(W * 4, rows * 4, 1) threadsPerThreadgroup:BCX_TG]; [e endEncoding]; [cb commit]; [cb waitUntilCompleted];
        if (cb.error) { printf("kind %d: %s\n", kind, cb.error.localizedDescription.UTF8String); bad = 1; continue; }
        printf("kind %2d: %zu blocks in %.2f ms, largest threadgroup %lu\n", kind, nb, (cb.GPUEndTime - cb.GPUStartTime) * 1e3, (unsigned long)ps.maxTotalThreadsPerThreadgroup);
        NSMutableData *o = [NSMutableData data]; const uint8_t *r = d.contents; size_t px = kind == 11 ? 4 : 8, ob = kind == 5 || kind == 6 ? 8 : 16;
        for (size_t i = 0; i < nb; i++) { size_t x = i % W, y = i / W;
            if (kind < 10) [o appendBytes:r + y * row + x * ob length:ob]; else for (int k = 0; k < 4; k++) [o appendBytes:r + (y * 4 + k) * row + x * 4 * px length:4 * px]; }
        [o writeToFile:[dir stringByAppendingFormat:@"/%d.out", kind] atomically:YES];
    }
    return bad;
} }

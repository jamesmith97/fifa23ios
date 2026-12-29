#pragma once
// BC textures on a GPU without them (an iPhone before the A17 Pro): the blocks are converted on the GPU on their way into the texture, whose format nvn_fmt_to_mtl gives (nvn_fmt_nobc).
#import <Metal/Metal.h>
#include <stdint.h>
int bcx_kind(int nvn_format);                       // the converter for an NVN format, 0 when it is not BC
int bcx_bytes(int kind);                            // bytes of one BC block
size_t bcx_layout(int kind, size_t w, size_t h, size_t *row, size_t *img);   // the converted level's row and image pitch; returns img
int bcx_init(id<MTLDevice> dev);                    // 0 when the kernel compiled
id<MTLComputePipelineState> bcx_pipeline(int kind);  // made at its first use; nil on failure
enum { BCX_PARAMS = 80 };
void bcx_params(int kind, void *out, uint64_t src, size_t srow, size_t simg, uint64_t dst, size_t drow, size_t dimg, size_t w, size_t h, size_t z);
void bcx_blocks(uint64_t n[12]);                      // blocks handed to the converter so far, by kind (for the log's long-frame lines)
MTLSize bcx_groups(size_t w, size_t h, size_t z);    // threadgroups of BCX_TG threads
#define BCX_TG MTLSizeMake(8, 4, 1)

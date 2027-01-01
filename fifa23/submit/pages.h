// The storage buffers a submission writes, remembered whole (sbw_note in nvn_mtl.m). Every draw and dispatch notes the storage buffers it may write 4 KB page by page, up to 4,096 pages
// each, and a scene binds the same few buffers hundreds of times: a range whose pages are in the set already needs no second walk
#pragma once
#include <stdint.h>
enum { SBM_N = 256 };
typedef struct { uint64_t lo, n; uint32_t gen; uint8_t src; } sbm_ent;   // gen: the submission (g_pend_gen, never 0); src: the SBW_* bits its pages carry
static inline sbm_ent *sbm_slot(sbm_ent *t, uint64_t lo, uint64_t n) { return &t[((lo ^ (n << 20)) * 0x9E3779B97F4A7C15ull) >> 56]; }
static inline int sbm_has(const sbm_ent *e, uint64_t lo, uint64_t n, uint32_t gen, int src) { return e->gen == gen && e->lo == lo && e->n == n && (e->src & src) == src; }
static inline void sbm_put(sbm_ent *e, uint64_t lo, uint64_t n, uint32_t gen, int src) {
    if (e->gen == gen && e->lo == lo && e->n == n) e->src |= (uint8_t)src; else *e = (sbm_ent){lo, n, gen, (uint8_t)src};
}

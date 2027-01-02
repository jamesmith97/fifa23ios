// clang test.c && ./a.out: the kept ranges give the same set of written pages as walking every time
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pages.h"
enum { PAGES = 4096 };
static uint8_t a[PAGES], b[PAGES]; static sbm_ent memo[SBM_N]; static long walked, all;
static void mark(uint8_t *s, uint64_t lo, uint64_t n, int src, long *c) { for (uint64_t p = lo >> 12; p <= (lo + n - 1) >> 12; p++) { s[p] |= (uint8_t)src; ++*c; } }
int main(void) {
    srand(7);
    for (uint32_t gen = 1; gen < 400; gen++) {
        memset(a, 0, sizeof a); memset(b, 0, sizeof b);   // a new submission: an empty set, the kept ranges stay and must not count
        for (int i = 0; i < 500; i++) {
            uint64_t lo = (uint64_t)(rand() % 12) * 0x8800, n = 1 + (uint64_t)(rand() % 3) * 0x31000; int src = 1 + rand() % 2;
            mark(a, lo, n, src, &all);
            sbm_ent *e = sbm_slot(memo, lo, n);
            if (!sbm_has(e, lo, n, gen, src)) { mark(b, lo, n, src, &walked); sbm_put(e, lo, n, gen, src); }
            if (memcmp(a, b, sizeof a)) { printf("FAILED: submission %u, note %d\n", gen, i); return 1; }
        }
    }
    if (walked * 2 > all) { printf("FAILED: %ld of %ld pages walked\n", walked, all); return 1; }
    printf("ok: %ld of %ld pages walked\n", walked, all); return 0;
}

// A mod that changes parts of a large game file without holding a copy of it: <file>.splice next to where the file would be. The game reads its own file with the parts laid over it, and a
// tail after its end when the new size is larger.
// "TLSPLIC1", u64 size of the game's file, u64 size with the changes, u32 parts, u32 0, then per part u64 where in the file, u64 length, u64 where its bytes are in this file; in order, apart.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
typedef struct { uint64_t at, len, src; } splice_part;
typedef struct { int fd; uint64_t base, size; uint32_t n; splice_part p[]; } splice_t;
typedef ssize_t (*splice_base_fn)(void *file, void *buf, size_t n, uint64_t off);
// NULL when fd does not hold a sound splice for a file of `base` bytes; takes fd over otherwise
static splice_t *splice_open(int fd, uint64_t base) {
    struct { char magic[8]; uint64_t base, size; uint32_t n, zero; } h;
    if (pread(fd, &h, sizeof h, 0) != (ssize_t)sizeof h || memcmp(h.magic, "TLSPLIC1", 8) || h.base != base || h.size < base || h.size > INT64_MAX || h.n > 65536) return NULL;
    size_t l = h.n * sizeof(splice_part); splice_t *s = malloc(sizeof *s + l); if (!s) return NULL;
    off_t end = lseek(fd, 0, SEEK_END); uint64_t from = 0, tail = base;
    int ok = end > 0 && pread(fd, s->p, l, sizeof h) == (ssize_t)l;
    for (uint32_t i = 0; ok && i < h.n; i++) {
        splice_part *p = &s->p[i];
        ok = p->at >= from && p->len && p->len <= h.size && p->at <= h.size - p->len && p->src <= (uint64_t)end && p->len <= (uint64_t)end - p->src;
        from = p->at + p->len; if (ok && p->at <= tail && from > tail) tail = from;
    }
    if (!ok || tail != h.size) { free(s); return NULL; }   // past the end of the game's file every byte has to come from here
    s->fd = fd; s->base = base; s->size = h.size; s->n = h.n; return s;
}
static void splice_close(splice_t *s) { if (s) { close(s->fd); free(s); } }
// Like pread: may return fewer bytes than asked for, 0 at the end
static ssize_t splice_read(const splice_t *s, splice_base_fn base, void *file, void *buf, size_t n, uint64_t off) {
    if (off >= s->size || !n) return 0;
    if (n > s->size - off) n = s->size - off;
    uint32_t lo = 0, hi = s->n;   // the first part that ends after off
    while (lo < hi) { uint32_t m = (lo + hi) / 2; if (s->p[m].at + s->p[m].len <= off) lo = m + 1; else hi = m; }
    if (lo < s->n && s->p[lo].at <= off) {
        uint64_t in = off - s->p[lo].at, left = s->p[lo].len - in;
        ssize_t r = pread(s->fd, buf, n < left ? n : left, (off_t)(s->p[lo].src + in));
        if (r == 0) { errno = EIO; return -1; }
        return r;
    }
    if (lo < s->n && n > s->p[lo].at - off) n = s->p[lo].at - off;
    return base(file, buf, n, off);
}

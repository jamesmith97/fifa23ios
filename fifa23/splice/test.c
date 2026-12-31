// cc test.c && ./a.out: reads of every kind through a splice, against the file it stands for
#include <stdio.h>
#include "splice.h"
#define CHECK(c) do { if (!(c)) { printf("line %d: %s\n", __LINE__, #c); return 1; } } while (0)
enum { BASE = 5000, SIZE = 6000 };
static unsigned char orig[BASE], want[SIZE];
static ssize_t base(void *f, void *buf, size_t n, uint64_t off) { (void)f; if (n > 700) n = 700; if (off + n > BASE) return -1; memcpy(buf, orig + off, n); return (ssize_t)n; }
static int make(uint64_t b, uint64_t size, const splice_part *p, uint32_t n, const void *data, size_t len) {
    char name[] = "/tmp/spliceXXXXXX"; int fd = mkstemp(name); unlink(name); uint32_t tail[2] = {n, 0};
    if (write(fd, "TLSPLIC1", 8) < 0 || write(fd, &b, 8) < 0 || write(fd, &size, 8) < 0 || write(fd, tail, 8) < 0 || write(fd, p, n * sizeof *p) < 0 || write(fd, data, len) < 0) exit(1);
    return fd;
}
int main(void) {
    unsigned char data[1200]; for (int i = 0; i < BASE; i++) want[i] = orig[i] = (unsigned char)(i * 7 >> 2); for (int i = 0; i < 1200; i++) data[i] = (unsigned char)(i * 13 + 5);
    uint64_t d = 32 + 4 * sizeof(splice_part);
    splice_part p[4] = {{4, 4, d}, {100, 50, d + 4}, {150, 100, d + 54}, {4990, 1010, d + 154}};
    for (int k = 0; k < 4; k++) memcpy(want + p[k].at, data + (p[k].src - d), p[k].len);
    int fd = make(BASE, SIZE, p, 4, data, sizeof data); splice_t *s = splice_open(fd, BASE); CHECK(s && s->size == SIZE);
    srand(1);
    for (int k = 0; k < 20000; k++) {
        unsigned char buf[SIZE + 64]; size_t off = (size_t)rand() % (SIZE + 20), n = (size_t)rand() % (k & 1 ? 200 : SIZE), got = 0;
        while (got < n) { ssize_t r = splice_read(s, base, NULL, buf + got, n - got, off + got); CHECK(r >= 0); if (!r) break; got += (size_t)r; }
        size_t real = off >= SIZE ? 0 : n < SIZE - off ? n : SIZE - off; CHECK(got == real && !memcmp(buf, want + off, real));
    }
    CHECK(!splice_open(fd, BASE + 1)); splice_close(s);                                        // another version of the game file
    splice_part gap[1] = {{5100, 900, 56}}; fd = make(BASE, SIZE, gap, 1, data, 1000); CHECK(!splice_open(fd, BASE)); close(fd);        // nothing for 5000..5100
    splice_part cross[2] = {{10, 10, 80}, {15, 10, 80}}; fd = make(BASE, BASE, cross, 2, data, 100); CHECK(!splice_open(fd, BASE)); close(fd);
    splice_part past[1] = {{10, 10, 5000}}; fd = make(BASE, BASE, past, 1, data, 100); CHECK(!splice_open(fd, BASE)); close(fd);
    puts("splice ok"); return 0;
}

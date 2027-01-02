// clang test.c && ./a.out [shader_map.tsv]
#include <stdio.h>
#include <stdlib.h>
#include "crowd.h"
static int bad;
#define CHECK(c, what) do { if (!(c)) { printf("FAILED: %s\n", what); bad = 1; } } while (0)
static uint16_t half(float v) { uint32_t b; memcpy(&b, &v, 4); if (!(b << 1)) return 0; return (uint16_t)((b >> 16 & 0x8000) | ((((b >> 23 & 255) - 112) << 10) + (b >> 13 & 1023))); }
enum { ROWS = 30, SEATS = 80, N = ROWS * SEATS };
int main(int argc, char **argv) {
    CHECK(crowd_kind("1fd86291c37715cc_b") == CROWD_BAKE && crowd_kind("f45af2425b1b242b") == CROWD_LIST, "the crowd is known, with a suffix too");
    CHECK(!crowd_kind("") && !crowd_kind("0e8c3739565689bb") && !crowd_kind("b0801a02d3024597"), "seats are not the crowd");
    // A stand, half a metre from seat to seat, in the game's order: along the rows
    static uint8_t people[N][CROWD_PERSON], out[N * CROWD_PERSON], jump[N][CROWD_PERSON]; static uint32_t list[N], left[N];
    for (int i = 0; i < N; i++) { uint16_t w[3] = {half(-20 + 0.5f * (float)(i % SEATS)), half(3 + 0.4f * (float)(i / SEATS)), half(40 + 0.8f * (float)(i / SEATS))}; memcpy(people[i], w, 6); people[i][20] = (uint8_t)i; list[i] = (uint32_t)(N - 1 - i); }
    memcpy(jump, people, sizeof jump); for (int i = 0; i < N; i++) jump[i][2] ^= 0x55;
    for (int level = 1; level < 4; level++) {
        int n = crowd_pick(level, (uint8_t *)list, people[0], N, N, out); memcpy(left, out, 4 * (size_t)n);
        static const double share[] = {0, 0.25, 0.5, 0.75};
        if (level < 3) CHECK(abs(n - (int)(share[level] * N)) < N / 20, "the share of the level");
        for (int b = 0; level < 3 && b < 6; b++) { int in = 0; for (int i = 0; i < n; i++) if ((int)(left[i] % SEATS) * 6 / SEATS == b) in++; CHECK(abs(in - n / 6) < n / 6 / 3, "every part of the stand keeps its share"); }
        for (int b = 0; level < 3 && b < 6; b++) { int in = 0; for (int i = 0; i < n; i++) if ((int)(left[i] / SEATS) * 6 / ROWS == b) in++; CHECK(abs(in - n / 6) < n / 6 / 3, "and every height of it"); }
        CHECK(crowd_pick(level, (uint8_t *)list, jump[0], N, N, out) == n && !memcmp(out, left, 4 * (size_t)n), "the same people when they jump");
        int m = crowd_pick(level, NULL, people[0], N, N, out); CHECK(m == n, "as many shadows as people");
        for (int i = 0; i < m; i++) CHECK(out[i * CROWD_PERSON + 20] == (uint8_t)left[n - 1 - i], "a shadow for each who is left");
    }
    list[5] = N; CHECK(crowd_pick(2, (uint8_t *)list, people[0], N, N, out) < 0, "a number past the people");
    if (argc > 1) {   // every crowd vertex shader of the game's list is either cut or left on purpose
        FILE *f = fopen(argv[1], "r"); char l[1024]; int cut = 0, kept = 0; if (!f) { puts("FAILED: no shader map"); return 1; }
        while (fgets(l, sizeof l, f)) { char file[64], stage[16], key[32], src[200]; int i; if (sscanf(l, "%63s %d %15s %31s %199s", file, &i, stage, key, src) != 5 || strcmp(stage, "vertex") || strncmp(src, "shader#crowd", 12)) continue;
            int keep = strstr(src, "chair") || strstr(src, "light") || strstr(src, "seatdepth");
            CHECK(keep == !crowd_kind(key), src); if (keep) kept++; else cut++; }
        fclose(f); CHECK(cut == 10 && kept == 6, "ten cut, six kept");
    }
    puts(bad ? "crowd: FAILED" : "crowd: ok"); return bad;
}

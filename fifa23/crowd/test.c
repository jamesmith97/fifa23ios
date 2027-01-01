// clang test.c && ./a.out
#include <stdio.h>
#include "crowd.h"
static int bad;
#define CHECK(c, what) do { if (!(c)) { printf("FAILED: %s\n", what); bad = 1; } } while (0)
int main(int argc, char **argv) {
    int32_t n, k;
    CHECK(crowd_kind("1fd86291c37715cc_b") == CROWD_FLAT && crowd_kind("f45af2425b1b242b") == CROWD_3D, "the crowd is known, with a suffix too");
    CHECK(!crowd_kind("") && !crowd_kind("0e8c3739565689bb") && !crowd_kind("b0801a02d3024597"), "seats are not the crowd");
    n = 600; k = 40; CHECK(crowd_cut(3, CROWD_FLAT, 0, &n, &k) && n == 600 && k == 40, "all: untouched");
    CHECK(!crowd_cut(0, CROWD_3D, 1, &n, &k) && crowd_cut(0, CROWD_NOT, 0, &n, &k), "none: only the crowd goes");
    CHECK(crowd_cut(2, CROWD_3D, 0, &n, &k) && n == 600 && k == 20, "half the instances, whole people");
    k = 1; CHECK(crowd_cut(1, CROWD_3D, 0, &n, &k) && n == 600, "one 3D person stays whole");
    n = 606; k = 0; CHECK(crowd_cut(2, CROWD_FLAT, 0, &n, &k) && n == 300 && k == 0, "half a flat batch, in whole quads");
    n = 606; CHECK(crowd_cut(1, CROWD_FLAT, 0, &n, &k) && n == 144, "few: a quarter, in whole quads");
    k = 40; CHECK(crowd_cut(1, CROWD_3D, 0, &n, &k) && k == 10, "few: a quarter of the instances"); k = 1;
    n = 24; CHECK(crowd_cut(1, CROWD_FLAT, 0, &n, &k) && n == 12, "never an empty draw");
    n = 6; CHECK(crowd_cut(1, CROWD_FLAT, 0, &n, &k) && n == 6, "a single flat person stays");
    if (argc > 1) {   // every crowd vertex shader of the game's list is either cut or left on purpose
        FILE *f = fopen(argv[1], "r"); char l[1024]; int cut = 0, kept = 0; if (!f) { puts("FAILED: no shader map"); return 1; }
        while (fgets(l, sizeof l, f)) { char file[64], stage[16], key[32], src[200]; int i; if (sscanf(l, "%63s %d %15s %31s %199s", file, &i, stage, key, src) != 5 || strcmp(stage, "vertex") || strncmp(src, "shader#crowd", 12)) continue;
            int keep = strstr(src, "chair") || strstr(src, "light") || strstr(src, "seatdepth");
            CHECK(keep == !crowd_kind(key), src); if (keep) kept++; else cut++; }
        fclose(f); CHECK(cut == 10 && kept == 6, "ten cut, six kept");
    }
    puts(bad ? "crowd: FAILED" : "crowd: ok"); return bad;
}

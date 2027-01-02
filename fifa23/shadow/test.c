// clang test.c && ./a.out [shader_map.tsv]
#include <stdio.h>
#include "shadow.h"
static int bad;
#define CHECK(c, what) do { if (!(c)) { printf("FAILED: %s\n", what); bad = 1; } } while (0)
int main(int argc, char **argv) {
    CHECK(!shadow_kind("") && !shadow_kind("8cf29f1b210865a2") && shadow_stays(0, SHADOW_NOT), "the crowd's shadow is the crowd setting's");
    CHECK(!shadow_stays(0, SHADOW_GROUND) && !shadow_stays(0, SHADOW_SELF), "off: none");
    CHECK(shadow_stays(1, SHADOW_GROUND) && !shadow_stays(1, SHADOW_SELF), "on the ground only");
    CHECK(shadow_stays(2, SHADOW_GROUND) && shadow_stays(2, SHADOW_SELF), "all");
    if (argc > 1) {   // the keys are the game's shaders of these names
        FILE *f = fopen(argv[1], "r"); char l[1024]; int ground = 0, self = 0; if (!f) { puts("FAILED: no shader map"); return 1; }
        while (fgets(l, sizeof l, f)) { char file[64], stage[16], key[32], src[200]; int i; if (sscanf(l, "%63s %d %15s %31s %199s", file, &i, stage, key, src) != 5 || strcmp(stage, "vertex")) continue;
            int want = strstr(src, "#fs_bindless") || strstr(src, "#character_shadow") || strstr(src, "#goalnet_shadow") ? SHADOW_GROUND : strstr(src, "#shadowmap") ? SHADOW_SELF : SHADOW_NOT;
            CHECK(shadow_kind(key) == want, src); ground += want == SHADOW_GROUND; self += want == SHADOW_SELF; }
        fclose(f); CHECK(ground == 6 && self == 3, "six on the ground, three on themselves");
    }
    puts(bad ? "shadow: FAILED" : "shadow: ok"); return bad;
}

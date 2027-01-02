#include <stdio.h>
#include <stdlib.h>
#include "wet.h"
#define OK(x) do { if (!(x)) { printf("wrong: %s (line %d)\n", #x, __LINE__); exit(1); } } while (0)
int main(void) {
    uint64_t s = 1000000000ull, at = 5 * s;
    OK(wet_after(0, at) == 0);
    wet_weather(1, at); OK(g_wet_since == at);
    wet_weather(1, at + 9 * s); OK(g_wet_since == at);   // said again: it goes on
    OK(wet_after(at, at) > .44f && wet_after(at, at) < .46f && wet_after(at, at - 1) < .46f && wet_after(at, at + 75 * s) > .7f && wet_after(at, at + 75 * s) < .75f && wet_after(at, at + 900 * s) == 1);
    for (unsigned w = 0; w < 5; w++) { wet_weather(1, at); wet_weather(w, at); OK((g_wet_since != 0) == (w == 1)); }
    _Alignas(16) uint8_t c[64] = {0}; c[0] = 7;
    OK(!wet_place(c, 64) && !wet_place(c, 0) && !wet_place(0, 64));
    memcpy(c + 60, "WET1", 4); OK(wet_place(c, 64) == (float *)(void *)(c + 48) && !c[60] && !c[63] && c[0] == 7 && !wet_place(c, 64));
    puts("wet players: ok"); return 0;
}

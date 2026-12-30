// cc test.c && ./a.out: the 30 to 60 decision on made-up scenes
#include <stdio.h>
#include <stdlib.h>
#include "nvn_f60.h"
#define CHECK(c) do { if (!(c)) { printf("line %d: %s\n", __LINE__, #c); exit(1); } } while (0)
static int changes; static int run(f60_t *s, int frames, int itv, double gpu30, double gpu60) {
    int up = 0; for (int i = 0; i < frames; i++) { int was = s->up; up += f60_step(s, itv, s->up ? gpu60 : gpu30, s->up ? (gpu60 > 16.7 ? 33.3 : 16.7) : 33.3); changes += s->up != was; } return up;
}
int main(void) {
    f60_t s = {0};
    CHECK(run(&s, 1000, 1, 12, 12) == 0);                       // a match: the game's own 60
    CHECK(run(&s, 600, 2, 13.8, 12) > 500 && s.up);             // choosing a team: raised after about a second
    run(&s, 1, 1, 12, 12); CHECK(!s.up);                        // back to a match
    CHECK(run(&s, 1000, 2, 28, 28) == 0);                       // a heavy replay: never tried
    s = (f60_t){0}; changes = 0; run(&s, 3600, 2, 14, 20); CHECK(changes <= 14);   // light only at 30: tried ever more rarely, not back and forth
    s = (f60_t){0}; run(&s, 100, 2, 10, 10); CHECK(s.up); run(&s, 30, 2, 28, 28); CHECK(!s.up);   // a scene that turns heavy goes back to 30 within a second
    puts("f60 ok"); return 0;
}

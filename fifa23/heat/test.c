// clang test.c && ./a.out
#include <stdio.h>
#include "heat.h"
static int bad;
#define CHECK(c, what) do { if (!(c)) { printf("FAILED: %s\n", what); bad = 1; } } while (0)
static int have = 3;
static int go(heat_t *s, int heat, int at, int late, double secs) { int r = s->low; for (double t = 0; t < secs; t += 5) r = heat_step(s, 1, heat, at, late, have, 5); return r; }
int main(void) {
    heat_t s = {0};
    CHECK(!go(&s, 0, 2, 1, 600), "a cool phone keeps its picture");
    CHECK(!go(&s, 2, 2, 0, 600), "a hot one that keeps up does too");
    CHECK(go(&s, 1, 2, 1, 5) == 1, "warm and late: the scaler goes");
    CHECK(go(&s, 1, 2, 0, 60) == 1, "on time again: no further");
    CHECK(go(&s, 2, 2, 1, 5) == 2, "late once more: the extras");
    CHECK(go(&s, 2, 2, 1, 5) == 2 && go(&s, 2, 2, 0, 5) == 2 && go(&s, 2, 2, 1, 5) == 2, "one late stretch more is not enough");
    CHECK(go(&s, 2, 2, 1, 5) == 3, "ten seconds more: 720p");
    CHECK(go(&s, 2, 2, 1, 10) == 3 && go(&s, 2, 2, 1, 5) == 4, "still late: the shadows");
    CHECK(go(&s, 3, 2, 1, 60) == 4, "no step after the fourth");
    CHECK(go(&s, 1, 2, 0, 115) == 4, "less than two minutes cooler: still lowered");
    CHECK(go(&s, 2, 2, 0, 5) && go(&s, 1, 2, 0, 115), "heat in between starts the wait again");
    CHECK(!go(&s, 1, 2, 0, 5), "two minutes cooler: raised");
    CHECK(go(&s, 3, 2, 0, 5) == 3, "critical: lowered to 720p at once");
    CHECK(go(&s, 1, 2, 0, 235) && !go(&s, 1, 2, 0, 5), "the second time it waits four minutes");
    for (int i = 0; i < 6; i++) { go(&s, 3, 2, 0, 5); go(&s, 1, 2, 0, 960); }
    CHECK(!s.low && s.need == 960, "never more than sixteen minutes");
    go(&s, 1, 2, 0, 1200); CHECK(s.need == 120, "a long cool time starts anew");
    heat_t o = {0}; CHECK(go(&o, 1, 1, 0, 5) == 3, "an older phone is lowered when warm");
    CHECK(!heat_step(&o, 0, 3, 1, 0, 3, 5) && !o.low, "switched off: raised at once");
    CHECK(heat_step(&o, 1, 3, 1, 0, 3, 5), "switched on again");
    heat_t c = {0}; CHECK(go(&c, 2, 2, HEAT_SCENE_LATE, 600) == 2, "a late scene costs the scaler and the extras, not the picture");
    have = 0; heat_t d = {0}; CHECK(!go(&d, 2, 2, HEAT_SCENE_LATE, 600), "nothing to turn off for a scene"); CHECK(go(&d, 2, 2, 1, 10) == 3, "nothing to turn off before 720p: no time is lost on it");
    have = 2; heat_t f = {0}; CHECK(go(&f, 1, 2, 1, 5) == 2, "no scaler: the extras first");
    puts(bad ? "heat: failed" : "heat: passed"); return bad;
}

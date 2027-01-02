// clang test.c && ./a.out
#include <stdio.h>
#include "heat.h"
static int bad;
#define CHECK(c, what) do { if (!(c)) { printf("FAILED: %s\n", what); bad = 1; } } while (0)
static int go(heat_t *s, int heat, int at, int late, double secs) { int r = s->low; for (double t = 0; t < secs; t += 5) r = heat_step(s, 1, heat, at, late, 5); return r; }
int main(void) {
    heat_t s = {0};
    CHECK(!go(&s, 0, 2, 1, 600), "a cool phone keeps its picture");
    CHECK(!go(&s, 2, 2, 0, 600), "a hot one that keeps up does too");
    CHECK(go(&s, 1, 2, 1, 5) == 1, "warm and late: the scaler goes");
    CHECK(go(&s, 1, 2, 0, 60) == 1, "on time again: no further");
    CHECK(go(&s, 2, 2, 1, 5) == 1 && go(&s, 2, 2, 0, 5) == 1 && go(&s, 2, 2, 1, 5) == 1, "one late stretch more is not enough");
    CHECK(go(&s, 2, 2, 1, 5) == 2, "ten seconds more: 720p");
    CHECK(go(&s, 2, 2, 1, 10) == 2 && go(&s, 2, 2, 1, 5) == 3, "still late: the shadows");
    CHECK(go(&s, 3, 2, 1, 60) == 3, "no step after the third");
    CHECK(go(&s, 1, 2, 0, 115) == 3, "less than two minutes cooler: still lowered");
    CHECK(go(&s, 2, 2, 0, 5) && go(&s, 1, 2, 0, 115), "heat in between starts the wait again");
    CHECK(!go(&s, 1, 2, 0, 5), "two minutes cooler: raised");
    CHECK(go(&s, 3, 2, 0, 5) == 2, "critical: lowered to 720p at once");
    CHECK(go(&s, 1, 2, 0, 235) && !go(&s, 1, 2, 0, 5), "the second time it waits four minutes");
    for (int i = 0; i < 6; i++) { go(&s, 3, 2, 0, 5); go(&s, 1, 2, 0, 960); }
    CHECK(!s.low && s.need == 960, "never more than sixteen minutes");
    go(&s, 1, 2, 0, 1200); CHECK(s.need == 120, "a long cool time starts anew");
    heat_t o = {0}; CHECK(go(&o, 1, 1, 0, 5) == 2, "an older phone is lowered when warm");
    CHECK(!heat_step(&o, 0, 3, 1, 0, 5) && !o.low, "switched off: raised at once");
    CHECK(heat_step(&o, 1, 3, 1, 0, 5), "switched on again");
    puts(bad ? "heat: failed" : "heat: passed"); return bad;
}

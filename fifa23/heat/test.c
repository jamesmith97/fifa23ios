// clang test.c && ./a.out
#include <stdio.h>
#include "heat.h"
static int bad;
#define CHECK(c, what) do { if (!(c)) { printf("FAILED: %s\n", what); bad = 1; } } while (0)
static int run(heat_t *s, int heat, int at, double secs) { int r = s->low; for (double t = 0; t < secs; t += 5) r = heat_step(s, 1, heat, at, 5); return r; }
int main(void) {
    heat_t s = {0};
    CHECK(!run(&s, 1, 2, 600), "a warm phone keeps its picture");
    CHECK(heat_step(&s, 1, 2, 2, 5), "a hot one is lowered at once");
    CHECK(run(&s, 3, 2, 60), "and stays so while hotter");
    CHECK(run(&s, 1, 2, 115), "less than two minutes cooler: still lowered");
    CHECK(heat_step(&s, 1, 2, 2, 5) && run(&s, 1, 2, 115), "heat in between starts the wait again");
    CHECK(!run(&s, 1, 2, 5), "two minutes cooler: raised");
    CHECK(run(&s, 2, 2, 5) && run(&s, 1, 2, 235) && !run(&s, 1, 2, 5), "the second time it waits four minutes");
    for (int i = 0; i < 6; i++) { run(&s, 2, 2, 5); run(&s, 1, 2, 960); }
    CHECK(!s.low && s.need == 960, "never more than sixteen minutes");
    run(&s, 1, 2, 1200); CHECK(s.need == 120, "a long cool time starts anew");
    heat_t o = {0}; CHECK(run(&o, 1, 1, 5), "an older phone is lowered when warm");
    CHECK(!heat_step(&o, 0, 3, 1, 5) && !o.low, "switched off: raised at once");
    CHECK(heat_step(&o, 1, 3, 1, 5), "switched on again");
    puts(bad ? "heat: failed" : "heat: passed"); return bad;
}

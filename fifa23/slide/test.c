// The marks of a slide: where they lie, and when there are none
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
enum { OBS_F23_SLIDE };
static uint64_t clock_ns = 1000000000; static uint64_t now_ns(void) { return clock_ns; }
#define MLOG(...) (printf(__VA_ARGS__), puts(""))
static void (*gate)(const uint64_t *); static void gate_obs_set(int i, void (*f)(const uint64_t *)) { (void)i; gate = f; }
#include "slide.h"
static _Alignas(16) char wear[0x92e0], pose[0x430 + 64 * 64], *bones = pose + 0x430; static slide_print list[SLIDE_ROOM];
static uint32_t *count(void) { return (uint32_t *)(wear + 0x9284); }
static unsigned bone = 32;   // the right foot
static uint32_t run(float speed, float hips, float height, int frames, int player) {   // cm a second along z, 60 frames a second
    uint32_t n0 = *count();
    for (int f = 0; f < frames; f++) {
        uint64_t r[32] = {0}; r[0] = (uint64_t)(uintptr_t)(wear + 0x20); r[1] = (uint64_t)(uintptr_t)pose; r[2] = (uint64_t)player; r[3] = 0xabcd00000000ull | bone;
        float q[3] = {500, height, speed * f / 60}; memcpy(bones + bone * 64 + 0x30, q, sizeof q); if (player < SLIDE_PLAYERS) memcpy(wear + 0x8c44 + player * 0x30, &hips, sizeof hips);
        gate(r); clock_ns += 16666667;
    }
    clock_ns += 1000000000; return *count() - n0;
}
int main(void) {
    *(slide_print **)(wear + 0x9260) = list;
    assert(!run(600, 95, 5, 60, 1));    // running
    assert(!run(600, 30, 40, 60, 2));   // that part is in the air
    assert(!run(0, 20, 5, 60, 3) && !run(20, 20, 5, 120, 3));   // lying, rolling slowly
    assert(!run(20000, 20, 5, 10, 4)); // the picture jumps
    assert(!run(600, 20, 5, 30, 40));  // nobody
    assert(!*count());
    static _Alignas(16) char far_bones[64 * 64]; bones = far_bones; pose[0x424] = 1; *(char **)(pose + 8) = far_bones;   // the other place where a pose can have its bones
    uint32_t n = run(600, 25, 5, 30, 5); printf("%u prints for 2.9 m\n", n); assert(n > 100 && n < 400);
    float lo = 1e9, hi = -1e9, far = 0; int loose = 0, torn = 0;
    for (uint32_t i = 0; i < n; i++) {
        float side = fabsf(list[i].x - 500); lo = fminf(lo, list[i].z); hi = fmaxf(hi, list[i].z); far = fmaxf(far, side); loose += side > 16; torn += list[i].wear > .5f;
        assert(list[i].turn >= 0 && list[i].turn <= 1 && list[i].wear > 0 && list[i].wear <= 1);
    }
    assert(lo >= -4 && lo < 20 && hi > 270 && hi < 380 && far <= 70 && loose > 0 && loose < (int)n / 6 && torn > 5 && torn < (int)n / 2);
    assert(run(150, 25, 5, 60, 6) > 50);   // the slow end of a slide, a few millimetres a frame
    for (int i = 0; i < 200; i++) run(900, 25, 5, 30, i % 33);
    assert(*count() <= SLIDE_KEEP);        // room is left for the game
    *count() = 0; bone = 0x3f; n = run(600, 25, 5, 30, 8); for (uint32_t i = 0; i < n; i++) assert(list[i].wear < .2f);   // an arm bends the grass and tears nothing
    bone = 32; *count() = 0; n = run(150, 25, 5, 60, 9); for (uint32_t i = 0; i < n; i++) assert(list[i].wear < .5f);   // slow: no furrow
    puts("marks of slides: ok"); return 0;
}

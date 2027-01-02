// Torn grass where a player slides or falls. The game keeps a picture of the wear of the whole pitch (PitchWear's WearMap: 1024x2048 over 73 x 113.6 m) and stamps it during play: one small print
// per foot, and for a player who is down one per knee, leg and arm, most of them only bent blades. A gate of the rewriter (OBS in heat/patches.py) stands in the function that looks at one such part of
// one player, in every frame; here the parts that slide over the ground bend the blades along their way, and the feet tear a furrow with loose bits beside it. The game draws the prints itself and keeps them until the next match.
// FIFA 23 1.0.3. Included by nvn_mtl.m after dm.h
#pragma once
#include <math.h>
#include <string.h>
typedef struct { float x, z, turn, wear; } slide_print;   // the game's own: where on the pitch in cm, which way the blades lie (0..1 is once round), 1: bare earth. One covers 6 x 16 cm
enum { SLIDE_ROOM = 8192, SLIDE_KEEP = 7000, SLIDE_PLAYERS = 33, SLIDE_PARTS = 10 };   // of 8192 prints in a frame some stay free for the game's
typedef struct { float x, z, run; uint64_t at; uint32_t seed; uint16_t bone; } slide_part;   // run: how far it has slid, in cm
static slide_part g_slide[SLIDE_PLAYERS][SLIDE_PARTS];
static uint32_t g_slide_seed = 2463534242u;
static float slide_random(void) { g_slide_seed ^= g_slide_seed << 13; g_slide_seed ^= g_slide_seed >> 17; g_slide_seed ^= g_slide_seed << 5; return (float)(g_slide_seed >> 8) / 16777216.f; }
static float slide_mix(float a, float b, float t) { t = t < 0 ? 0 : t > 1 ? 1 : t; return a + (b - a) * t * t * (3 - 2 * t); }
static float slide_hash(uint32_t n) { n = (n ^ 61) ^ (n >> 16); n *= 9; n ^= n >> 4; n *= 0x27d4eb2d; n ^= n >> 15; return (float)(n >> 8) / 16777216.f; }
static float slide_wave(uint32_t seed, float at) { float k = floorf(at); uint32_t n = seed + (uint32_t)(int)k * 7919u; return slide_mix(slide_hash(n), slide_hash(n + 7919u), at - k); }   // 0..1, soft hills one apart
static void slide_add(char *wear, float x, float z, float turn, float worn) {
    slide_print *list = *(slide_print **)(wear + 0x9260); uint32_t *n = (uint32_t *)(wear + 0x9284);
    if (list && worn > .02f && *n < SLIDE_KEEP) list[(*n)++] = (slide_print){ x, z, turn - floorf(turn), worn };
}
// What a part of the body does to the turf. The game asks about ten: feet, shins, thighs, arms and hands, by the bone at the near end
typedef struct { float wide, bent, torn; } slide_kind;   // half the width it covers in cm, how much it bends the blades, how much it tears
static slide_kind slide_of(unsigned bone) {
    switch (bone) {
        case 0x05: case 0x20: return (slide_kind){ 7, .13f, 1 };       // foot: the studs cut
        case 0x03: case 0x1e: return (slide_kind){ 9, .09f, .45f };    // shin and knee
        case 0x67: case 0x3d: return (slide_kind){ 12, .06f, .2f };   // thigh: wide and light
        default: return (slide_kind){ 5, .05f, 0 };                    // arm, hand
    }
}
// From one place to the next, about one frame on. Blades lie down along the way, softly at the sides; under a foot a narrow furrow opens, wanders a little, breaks off and comes back, and ends as the slide
// slows down. quick: 0..1. One dot of the game's picture is 7 x 5.5 cm, so nothing here is finer than that
static void slide_streak(char *wear, const slide_part *p, float x1, float z1, float length, float quick) {
    float dx = (x1 - p->x) / length, dz = (z1 - p->z) / length, turn = atan2f(dx, dz) * .15915494f + .5f; slide_kind k = slide_of(p->bone);
    #define SLIDE_AT(along, side, t, w) slide_add(wear, p->x + dx * (along) + dz * (side), p->z + dz * (along) - dx * (side), t, w)
    for (float s = 0; s < length; s += 7) {
        float run = p->run + s, in = slide_mix(0, 1, run / 45), sway = (slide_wave(p->seed, run / 60) - .5f) * 15;
        for (float side = -k.wide; side <= k.wide + .1f; side += 5) {
            float soft = 1 - .6f * fabsf(side) / (k.wide + 1);
            SLIDE_AT(s + (slide_random() - .5f) * 6, side + sway + (slide_random() - .5f) * 2, turn + (slide_random() - .5f) * .04f, k.bent * soft * in * (.7f + .6f * slide_random()) * (.5f + .5f * quick));
        }
        float cut = k.torn * in * quick * (.55f + .45f * slide_hash(p->seed + 9)), deep = slide_wave(p->seed + 1, run / 38) * .65f + slide_wave(p->seed + 2, run / 13) * .35f, furrow = (deep - (1 - .76f * cut)) * 3.6f;
        if (cut > .05f && furrow > 0) {
            furrow = furrow > 1 ? 1 : furrow; float w = .28f + .64f * furrow, other = slide_wave(p->seed + 3, run / 50) < .5f ? 5.5f : -5.5f;
            SLIDE_AT(s, sway * 1.2f, turn + (slide_random() - .5f) * .06f, w);
            if (furrow > .4f) SLIDE_AT(s + 3, sway * 1.2f + other, turn + (slide_random() - .5f) * .1f, w * .8f);
            if (furrow > .75f) SLIDE_AT(s - 2, sway * 1.2f - other, turn + (slide_random() - .5f) * .2f, w * .6f);   // here a whole piece of turf is gone
        }
        if (k.torn == 1 && slide_random() < .4f * cut) {   // turf that flew off, ahead and to the sides
            float side = (slide_random() + slide_random() - 1) * 55; side += side < 0 ? -9 : 9;
            SLIDE_AT(s + 15 + 60 * slide_random() * slide_random(), side, slide_random(), .35f + .45f * slide_random());
        }
    }
    #undef SLIDE_AT
}
// A part of a player in this frame: the two ends of a bone. hips: how high the player's middle is; under half a metre the player is down. True if it left a streak
static int slide_part_moved(char *wear, unsigned player, unsigned bone, const float *end, float hips, uint64_t now) {
    if (player >= SLIDE_PLAYERS || !(hips < 50) || !(end[1] < 14) || !isfinite(end[0]) || !isfinite(end[2])) return 0;
    slide_part *p = 0;
    for (int i = 0; i < SLIDE_PARTS && !p; i++) if (g_slide[player][i].bone == bone || !g_slide[player][i].at) p = &g_slide[player][i];
    if (!p) return 0;
    float dx = end[0] - p->x, dz = end[2] - p->z, d = sqrtf(dx * dx + dz * dz); int fresh = p->at && now - p->at < 100000000;
    if (fresh && d < 8) return 0;   // not far enough yet: wait for the next frame, and see below for who lies still
    slide_part was = *p; *p = (slide_part){ end[0], end[2], 0, now, (uint32_t)(slide_random() * 16777216.f), (uint16_t)bone };
    if (!fresh || d > 80) return 0;   // just came down, or the picture jumped
    p->run = was.run + d; p->seed = was.seed; float speed = d * 1e9f / (float)(now - was.at);   // cm a second, at least 80
    slide_streak(wear, &was, end[0], end[2], d, slide_mix(0, 1, (speed - 90) / 380)); return 1;
}
// The start of PitchWearImpl's function for one part of one player: x0 the traces (PitchWearImpl + 0x20), x1 the player's pose, w2 the player, w3 the bone at the part's near end. What the function itself
// reads first is read here in the same way: the bones are 64 bytes each with the place at 0x30, and a player's record of 48 bytes holds how high the middle is
static void slide_gate(const uint64_t *r) {
    char *wear = (char *)(uintptr_t)r[0] - 0x20; const char *pose = (const char *)(uintptr_t)r[1]; unsigned player = (uint32_t)r[2], bone = (uint16_t)r[3]; static _Atomic int told;
    if (player >= SLIDE_PLAYERS) return;
    const char *bones = pose[0x424] || *(const uint64_t *)(pose + 0x20) ? *(const char *const *)(pose + 8) : pose + 0x430; if (!bones) return;
    float end[3], hips; memcpy(end, bones + bone * 64 + 0x30, sizeof end); memcpy(&hips, wear + 0x8c44 + player * 0x30, sizeof hips);
    if (slide_part_moved(wear, player, bone, end, hips, now_ns()) && !told) { told = 1; MLOG("slide: first streak on the pitch at %.0f %.0f cm, %u prints", end[0], end[2], *(uint32_t *)(wear + 0x9284)); }
}
__attribute__((constructor)) static void slide_gates(void) { gate_obs_set(OBS_F23_SLIDE, slide_gate); }

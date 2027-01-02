// Torn grass where a player slides or falls. The game keeps a picture of the wear of the whole pitch (PitchWear's WearMap: 1024x2048 over 73 x 113.6 m) and stamps it during play: one small print
// per foot, and for a player who is down one per knee, leg and arm, most of them only bent blades. A gate of the rewriter (OBS in heat/patches.py) stands in the function that looks at one such part of
// one player, in every frame; here the parts that slide over the ground leave a streak of worn prints, with loose bits beside it. The game draws the prints itself and keeps them until the next match.
// FIFA 23 1.0.3. Included by nvn_mtl.m after dm.h
#pragma once
#include <math.h>
#include <string.h>
typedef struct { float x, z, turn, wear; } slide_print;   // the game's own: where on the pitch in cm, which way the blades lie (0..1 is once round), 1: bare earth. One covers 6 x 16 cm
enum { SLIDE_ROOM = 8192, SLIDE_KEEP = 7000, SLIDE_PLAYERS = 33, SLIDE_PARTS = 10 };   // of 8192 prints in a frame some stay free for the game's
typedef struct { float x, z; uint64_t at; uint16_t bone; } slide_part;
static slide_part g_slide[SLIDE_PLAYERS][SLIDE_PARTS];
static uint32_t g_slide_seed = 2463534242u;
static float slide_random(void) { g_slide_seed ^= g_slide_seed << 13; g_slide_seed ^= g_slide_seed >> 17; g_slide_seed ^= g_slide_seed << 5; return (float)(g_slide_seed >> 8) / 16777216.f; }
static void slide_add(char *wear, float x, float z, float turn, float worn) {
    slide_print *list = *(slide_print **)(wear + 0x9260); uint32_t *n = (uint32_t *)(wear + 0x9284);
    if (list && *n < SLIDE_KEEP) list[(*n)++] = (slide_print){ x, z, turn - floorf(turn), worn };
}
// From one place to the next, about one frame on: prints side by side over 40 cm, thin at the edges, and now and then a bit of turf that flew off
static void slide_streak(char *wear, float x0, float z0, float x1, float z1, float length) {
    float dx = (x1 - x0) / length, dz = (z1 - z0) / length, turn = atan2f(dx, dz) * .15915494f + .5f;
    for (float s = 0; s < length; s += 8) {
        for (int i = -3; i <= 3; i++) {
            float side = i * 6.f + (slide_random() - .5f) * 4, edge = 1 - fabsf(side) / 22;
            if (edge <= 0 || slide_random() > .35f + edge) continue;
            float along = s + (slide_random() - .5f) * 8;
            slide_add(wear, x0 + dx * along + dz * side, z0 + dz * along - dx * side, turn + (slide_random() - .5f) * .12f, .45f + .55f * edge * slide_random());
        }
        if (slide_random() < .3f) {
            float side = (20 + 30 * slide_random()) * (slide_random() < .5f ? -1 : 1);
            slide_add(wear, x0 + dx * s + dz * side, z0 + dz * s - dx * side, slide_random(), .6f + .4f * slide_random());
        }
    }
}
// A part of a player in this frame: the two ends of a bone. hips: how high the player's middle is; under half a metre the player is down. True if it left a streak
static int slide_part_moved(char *wear, unsigned player, unsigned bone, const float *end, float hips, uint64_t now) {
    if (player >= SLIDE_PLAYERS || !(hips < 50) || !(end[1] < 14) || !isfinite(end[0]) || !isfinite(end[2])) return 0;
    slide_part *p = 0;
    for (int i = 0; i < SLIDE_PARTS && !p; i++) if (g_slide[player][i].bone == bone || !g_slide[player][i].at) p = &g_slide[player][i];
    if (!p) return 0;
    float dx = end[0] - p->x, dz = end[2] - p->z, d = sqrtf(dx * dx + dz * dz); int fresh = p->at && now - p->at < 100000000;
    if (fresh && d < 8) return 0;   // not far enough yet: wait for the next frame, and see below for who lies still
    slide_part was = *p; *p = (slide_part){ end[0], end[2], now, (uint16_t)bone };
    if (!fresh || d > 80) return 0;   // just came down, or the picture jumped
    slide_streak(wear, was.x, was.z, end[0], end[2], d); return 1;   // at least 8 cm in a tenth of a second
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

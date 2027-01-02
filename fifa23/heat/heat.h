// When the app lowers its own load because the phone is hot (DM_HEAT). Fed every few seconds; pure, so test.c runs it anywhere.
// Step 1: the picture goes to the screen without MetalFX's scaler, which alone is often enough: a warm phone misses 60 fps by a millisecond (ToTo's log, 2027-01-02: play 12.3 ms of GPU, the way to the screen 5.6)
// Step 2: the game is told it left the dock (it draws 720p in place of 1080p, scaled by MetalFX again), and scenes the game holds at 30 fps stay at 30
// Step 3: the shadows players throw on themselves go as well
// A hot phone that still keeps up keeps its picture
#pragma once
typedef struct { int low; double cool, need, behind; } heat_t;   // low: the step, 0 as set; cool: seconds without heat; need: how many of those raise it again; behind: seconds of late frames in a row
// seconds of late frames before step 1, 2 and 3
static const double heat_wait[3] = {5, 10, 15};
// on: the player's switch; heat: NSProcessInfo's thermal state (0 nominal, 1 fair, 2 serious, 3 critical); at: what counts as hot (1: an older phone, lowered to step 2 whether late or not, it gets
// hot too fast to wait); late: the game's frames did not fit 60 fps since the last call; dt: seconds since then. Returns the step
static inline int heat_step(heat_t *s, int on, int heat, int at, int late, double dt) {
    if (!on) { *s = (heat_t){0}; return 0; }
    if (s->need < 120) s->need = 120;
    late = late && heat >= 1;   // "fair" is enough: the chips are slower by then
    s->behind = late ? s->behind + dt : 0;
    if (s->low < 2 && heat >= at && (at == 1 || heat >= 3)) { s->low = 2; s->behind = 0; }
    else if (s->low < 3 && late && s->behind >= heat_wait[s->low]) { s->low++; s->behind = 0; s->cool = 0; }
    if (heat >= at || late) s->cool = 0; else s->cool += dt;
    if (!s->low) { if (s->cool >= 1200) s->need = 120; return 0; }   // twenty cool minutes: a new start
    if (s->cool >= s->need) { s->low = 0; s->cool = 0; s->need = s->need < 960 ? s->need * 2 : 960; }   // the picture may not go back and forth: each time it waits longer
    return s->low;
}

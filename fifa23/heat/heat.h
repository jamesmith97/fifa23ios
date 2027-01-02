// When the app lowers its own load because the phone is hot (DM_HEAT). Fed every few seconds; pure, so test.c runs it anywhere.
// Lowered: the game is told it left the dock (it draws 720p in place of 1080p), no pictures are made between frames, and scenes the game holds at 30 fps stay at 30.
#pragma once
typedef struct { int low; double cool, need, since; } heat_t;   // low: 1 while lowered; cool: seconds without heat; need: how many of those raise it again; since: seconds lowered
// on: the player's switch; heat: NSProcessInfo's thermal state (0 nominal, 1 fair, 2 serious, 3 critical); at: the state that lowers it; dt: seconds since the last call. Returns 1 while lowered
static inline int heat_step(heat_t *s, int on, int heat, int at, double dt) {
    if (!on) { *s = (heat_t){0}; return 0; }
    if (s->need < 120) s->need = 120;
    if (heat >= at) { if (!s->low) { s->low = 1; s->since = 0; } s->cool = 0; }
    else s->cool += dt;
    if (!s->low) { if (s->cool >= 1200) s->need = 120; return 0; }   // twenty cool minutes: a new start
    s->since += dt;
    if (s->cool >= s->need) { s->low = 0; s->cool = 0; s->need = s->need < 960 ? s->need * 2 : 960; }   // the picture may not go back and forth: each time it waits longer
    return s->low;
}

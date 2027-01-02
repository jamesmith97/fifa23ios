// When the app lowers its own load because the phone is hot (DM_HEAT). Fed every few seconds; pure, so test.c runs it anywhere.
// Lowered: the game is told it left the dock (it draws 720p in place of 1080p), no pictures are made between frames, and scenes the game holds at 30 fps stay at 30.
// A hot phone that still keeps up keeps its picture: a match ran 60 fps for two minutes at "serious" before it fell to 45 (ToTo, 2027-01-02). If frames stay late at 720p too, the shadows players
// throw on themselves go as well
#pragma once
typedef struct { int low; double cool, need, since, behind; } heat_t;   // low: 1 while lowered, 2 without those shadows as well; cool: seconds without heat; need: how many of those raise it again; since: seconds lowered; behind: seconds of late frames in a row
enum { HEAT_BEHIND = 10, HEAT_BEHIND_MORE = 15 };
// on: the player's switch; heat: NSProcessInfo's thermal state (0 nominal, 1 fair, 2 serious, 3 critical); at: the state from which it may be lowered (1: an older phone, lowered whether late or not, it gets
// hot too fast to wait); late: the game's frames did not fit 60 fps since the last call; dt: seconds since then. Returns low
static inline int heat_step(heat_t *s, int on, int heat, int at, int late, double dt) {
    if (!on) { *s = (heat_t){0}; return 0; }
    if (s->need < 120) s->need = 120;
    s->behind = late && heat >= at ? s->behind + dt : 0;
    if (heat >= at) {
        if (!s->low && (at == 1 || heat >= 3 || s->behind >= HEAT_BEHIND)) { s->low = 1; s->since = s->behind = 0; }
        else if (s->low == 1 && s->behind >= HEAT_BEHIND_MORE) s->low = 2;
        s->cool = 0;
    }
    else s->cool += dt;
    if (!s->low) { if (s->cool >= 1200) s->need = 120; return 0; }   // twenty cool minutes: a new start
    s->since += dt;
    if (s->cool >= s->need) { s->low = 0; s->cool = 0; s->need = s->need < 960 ? s->need * 2 : 960; }   // the picture may not go back and forth: each time it waits longer
    return s->low;
}

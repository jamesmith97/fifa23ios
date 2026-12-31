// Whether pictures are to be made between the frames of a scene the game holds at 30 fps. Fed once a frame; pure, so test.cpp runs it anywhere.
#pragma once
typedef struct { int on, n, wait; double avg; } fgr_t;
// itv: the interval the game asks for; up: the scene runs at a real 60 already (nvn_f60.h); try60: that is tried in this run; gpu: one frame's GPU time in ms, of 33 there are
static inline int fgr_step(fgr_t *s, int itv, int up, int try60, double gpu) {
    if (itv != 2) { s->on = s->n = 0; s->wait = 0; return 0; }
    if (up) { s->on = s->n = 0; return 0; }
    if (gpu > 60) gpu = 60;                       // one long frame, at a scene's start, is not the scene
    s->avg = s->n++ ? s->avg + (gpu - s->avg) * 0.1 : gpu;
    if (s->wait) { s->wait--; return 0; }
    if (s->on) { if (s->avg > 31.5) { s->on = 0; s->wait = 150; } }   // the made pictures would cost the game its 30
    else if (s->n >= 6 && s->avg < 28 && (s->avg > 14.5 || !try60 || s->n > 90)) s->on = 1;   // a light scene goes to a real 60 in a second
    return s->on;
}

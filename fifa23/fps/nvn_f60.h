// Whether a scene the game holds at 30 fps (present interval 2) is shown at 60. Fed once a frame; pure, so test.c runs it anywhere.
#pragma once
typedef struct { int up, n, heavy, skip, need, held; } f60_t;
// itv: the interval the game asks for; gpu, frame: one frame's GPU time and length in ms. Returns 1 to present at 60
static int f60_step(f60_t *s, int itv, double gpu, double frame) {
    if (itv != 2) { *s = (f60_t){0}; return 0; }   // the game's own 60, or slower than 30: left alone
    if (!s->need) s->need = 1;
    if (s->skip) { s->skip--; return s->up; }      // the times arrive 8 frames late: those of the other rate are not counted
    s->n++; s->heavy += s->up ? gpu > 16.2 || frame > 25 : gpu > 15.5;
    if (s->heavy > 5) {   // does not fit
        if (s->up) { s->up = 0; s->skip = 12; s->need = s->need < 32 ? s->need * 2 : 32; }
        s->n = s->heavy = s->held = 0;
    } else if (s->n == 30) {   // 30 frames with room
        s->n = s->heavy = 0; s->held++;
        if (!s->up && s->held >= s->need) { s->up = 1; s->held = 0; s->skip = 12; }
        else if (s->up && s->held >= 20) s->need = 1;   // ten seconds at 60: the next try need not wait
    }
    return s->up;
}

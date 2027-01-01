// The picture in the screen's own shape: a ball is round and the menus have the size of "fit" on an iPhone, iPads and a TV, for a match that goes through the gates as the game does
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#define PIC_STATE
#include "../picture/pes_picture.h"
enum { OBS_F23_CAMERA, OBS_F23_WINDOW, OBS_F23_MENUS, OBS_F23_MENUS_SET, OBS_F23_PLAY };
#define WIDE_LOG(...) (void)snprintf(NULL, 0, __VA_ARGS__)
static void (*gate[12])(const uint64_t *); static void gate_obs_set(int i, void (*f)(const uint64_t *)) { gate[i] = f; }
#include "wide.h"
static int near_(double a, double b) { return fabs(a - b) < 1e-3 * fabs(b) + 1e-6; }
int main(void) {
    static const struct { double w, h; } screens[] = {{932, 430}, {896, 414}, {667, 375}, {1194, 834}, {1024, 768}, {1920, 1080}};
    static const char *const fits[] = {"fit", "fill", "stretch", "wide"};
    // the present pass covers the place of the picture with wide in play, not in menus, and as ever otherwise; the game draws for 16:9 while it does not
    pic_screen(932, 430); pic_setting("DM_PICTURE_FIT", "wide"); float a, b;
    assert(!pic_over()); pic_wide(&a, &b); assert(a == 1 && b == 1);
    static const int play[8] = {1, 1, 1, 0, 0, 0, 0, 0};
    for (int i = 0; i < 8; i++) for (int was = 0; was < 2; was++) { g_pic_play = was; gate[4 + i](NULL); assert(g_pic_play == play[i] && pic_over() == play[i]); pic_wide(&a, &b); assert((a > 1.2f) == play[i]); }
    for (int i = 0; i < 2; i++) { g_pic_play = i; pic_setting("DM_PICTURE_FIT", "stretch"); assert(pic_over()); pic_setting("DM_PICTURE_FIT", "fit"); assert(!pic_over()); }
    gate[4](NULL);
    for (unsigned i = 0; i < sizeof screens / sizeof *screens; i++) for (int f = 0; f < 4; f++) {
        double w = screens[i].w, h = screens[i].h, r[4], fit[4]; pic_screen(w, h);
        pic_setting("DM_PICTURE_FIT", "fit"); pic_rect(w, h, fit); pic_setting("DM_PICTURE_FIT", fits[f]); pic_rect(w, h, r);
        struct { uint64_t x[32]; float q[32][4]; } g = {0}; float frame[0x140 / 4] = {0}, *m = frame + 0x100 / 4 - 0x90 / 4;
        g.x[0] = g.x[20] = 7; g.q[9][0] = 0.8f; g.q[8][0] = 0.45f;
        if (f == 3) { gate[1](g.x); assert(g.q[9][0] == 0.8f); }   // a stadium screen's camera: as it was
        gate[0](g.x); gate[1](g.x);
        double ball_w = r[2] / g.q[9][0], ball_h = r[3] / g.q[8][0];   // points on the screen for one unit of the game
        if (f == 3) {
            assert(r[0] == 0 && r[1] == 0 && r[2] == w && r[3] == h && near_(ball_w, ball_h) && near_(ball_w, fit[2] / 0.8));   // round, and as large as with bars: nothing is cut off
            gate[1](g.x); assert(near_(ball_w, r[2] / g.q[9][0]));   // one camera, one change
        } else assert(g.q[9][0] == 0.8f && g.q[8][0] == 0.45f);
        g.x[29] = (uint64_t)(uintptr_t)frame + 0x100; g.x[21] = 1; m[0] = 2; m[5] = 3.5f; gate[2](g.x); assert(m[0] == 2 && m[5] == 3.5f); gate[3](g.x);   // menus in a texture
        g.x[21] = g.x[29] - 0x100; gate[2](g.x);
        if (f == 3) assert(near_(m[0] * r[2], 2 * fit[2]) && near_(m[5] * r[3], 3.5 * fit[3]));   // the menus' place and shape are those of fit
        else assert(m[0] == 2 && m[5] == 3.5f);
        gate[3](g.x); assert(m[0] == 2 && m[5] == 3.5f);
    }
    float x, y; pic_screen(0, 0); pic_wide(&x, &y); assert(x == 1 && y == 1);
    puts("the screen's own shape: ok"); return 0;
}

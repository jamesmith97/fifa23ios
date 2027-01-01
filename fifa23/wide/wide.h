// The picture in the screen's own shape ("wide"): no bars, nothing cut off and nothing stretched. The game draws 1920x1080 for a 16:9 screen; with this setting the picture is laid over the whole
// screen (pic_rect, as "stretch") and the game is made to draw for that: its camera sees more at the sides (iPhone) or above and below (iPad), and its menus are drawn narrower (lower) by as
// much, so that on the screen they have the size and shape of "fit". FIFA 23 1.0.3 passes the numbers through four places; gates of the rewriter (OBS in patches.py) stop there.
// What the game draws in plain pixels (the radar, the marks over the players) stays stretched. Included by nvn_mtl.m after dm.h and pes_picture.h
#pragma once
#ifndef WIDE_LOG
#define WIDE_LOG MLOG
#endif
static float *wide_q(const uint64_t *regs, int n) { return (float *)((char *)(uintptr_t)regs + 256 + 16 * n); }   // entry.S dm_gate: q0-q31 lie behind x0-x30 and are read back
static _Thread_local uint64_t g_wide_cam, g_wide_frame; static _Thread_local float g_wide_m[2];
static void wide_cam(const uint64_t *r) { g_wide_cam = r[0]; }   // GameSceneManager::SetCamera, of the picture itself: the stadium screens' cameras do not pass here
static void wide_window(const uint64_t *r) {   // the same function, further on, for every camera: q9 and q8 are half the width and height of what it sees at distance 1
    if (r[20] != g_wide_cam) return;
    g_wide_cam = 0; float x, y; pic_wide(&x, &y); *wide_q(r, 9) *= x; *wide_q(r, 8) *= y;
}
static void wide_menus(const uint64_t *r) {    // RnaManager::SetupCameraTransform: the projection matrix at x29 - 0x90 is about to be set
    g_wide_frame = 0; if (r[21] != r[29] - 0x100) return;   // a caller's own parameters: drawn into a texture, not the screen
    float x, y, *m = (float *)(uintptr_t)(r[29] - 0x90); pic_wide(&x, &y); if (x == 1 && y == 1) return;
    g_wide_frame = r[29]; g_wide_m[0] = m[0]; g_wide_m[1] = m[5]; m[0] /= x; m[5] /= y;
}
static void wide_menus_set(const uint64_t *r) {   // it is set. The function goes on to work out how large letters are drawn into their texture: from the whole width, or they would be blurred
    if (!g_wide_frame || g_wide_frame != r[29]) return;
    float *m = (float *)(uintptr_t)(r[29] - 0x90); m[0] = g_wide_m[0]; m[5] = g_wide_m[1]; g_wide_frame = 0;
}
// Only in play: the backdrops of the menus end where a 16:9 screen does, and beside them the stadium behind stuck out. The game tells its match presentation of these moments; the gates stand at the start
// of the functions that take the messages. A touch of the ball puts right whatever was missed, and happens in play alone
enum { WIDE_MOMENTS = 8 };
static const struct { int play; const char *name; } g_wide_moment[WIDE_MOMENTS] = {
    {1, "ball touched"}, {1, "pause menu closed"}, {1, "walk-out over"}, {0, "pause menu opened"}, {0, "match over"}, {0, "kit select"}, {0, "side select"}, {0, "team select"}};
static void wide_moment(int i) {
    if (g_pic_play == g_wide_moment[i].play) return;
    g_pic_play = g_wide_moment[i].play; WIDE_LOG("picture: %s, %s", g_wide_moment[i].name, g_pic_play ? "play" : "menus");
}
#define WIDE_MOMENT(i) static void wide_moment##i(const uint64_t *r) { (void)r; wide_moment(i); }
WIDE_MOMENT(0) WIDE_MOMENT(1) WIDE_MOMENT(2) WIDE_MOMENT(3) WIDE_MOMENT(4) WIDE_MOMENT(5) WIDE_MOMENT(6) WIDE_MOMENT(7)
__attribute__((constructor)) static void wide_gates(void) {
    void (*const at[WIDE_MOMENTS])(const uint64_t *) = {wide_moment0, wide_moment1, wide_moment2, wide_moment3, wide_moment4, wide_moment5, wide_moment6, wide_moment7};
    for (int i = 0; i < WIDE_MOMENTS; i++) gate_obs_set(OBS_F23_PLAY + i, at[i]);
    gate_obs_set(OBS_F23_CAMERA, wide_cam); gate_obs_set(OBS_F23_WINDOW, wide_window); gate_obs_set(OBS_F23_MENUS, wide_menus); gate_obs_set(OBS_F23_MENUS_SET, wide_menus_set);
}

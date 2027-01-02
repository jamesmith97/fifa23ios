// The picture over the whole screen ("wide", the launcher's "full screen"): no bars, nothing cut off, and the match is not stretched. The game draws 1920x1080 for a 16:9 screen; with this setting the
// picture is laid over the whole screen (pic_rect) and the game is made to draw for that: its camera sees more at the sides (iPhone) or above and below (iPad), and what it lays over a match (score,
// names) is drawn narrower (lower) by as much. Menus are left as they are and so cover the screen with their backdrops, a little wide: drawn narrower they have bars,
// which builds 51 to 53 gave the main menu because the game says "walk-out over" once while it starts. FIFA 23 1.0.3 passes the numbers through four places; gates of the rewriter (OBS in patches.py) stop there.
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
    if (!g_pic_play) return;
    float x, y, *m = (float *)(uintptr_t)(r[29] - 0x90); pic_wide(&x, &y); if (x == 1 && y == 1) return;
    g_wide_frame = r[29]; g_wide_m[0] = m[0]; g_wide_m[1] = m[5]; m[0] /= x; m[5] /= y;
}
static void wide_menus_set(const uint64_t *r) {   // it is set. The function goes on to work out how large letters are drawn into their texture: from the whole width, or they would be blurred
    if (!g_wide_frame || g_wide_frame != r[29]) return;
    float *m = (float *)(uintptr_t)(r[29] - 0x90); m[0] = g_wide_m[0]; m[5] = g_wide_m[1]; g_wide_frame = 0;
}
// Flow::GameFlow::Render, on its way without a stadium to show (main menu, loading): whatever was said before, this is no match. Every such frame passes here before its menus are drawn
static void wide_moment(int play, const char *name);
static void wide_front(const uint64_t *r) { (void)r; wide_moment(0, "no stadium"); }
// What is laid over a match is told from menus by the moments of which the game tells its match presentation; the gates stand at the start of the functions that take the messages. A touch of the ball puts
// right whatever was missed, and happens in play alone
#define WIDE_MOMENTS(M) M(0, 1, "ball touched") M(1, 1, "pause menu closed") M(2, 1, "walk-out over") M(3, 0, "pause menu opened") M(4, 0, "match over") M(5, 0, "kit select") \
    M(6, 0, "side select") M(7, 0, "team select") M(8, 0, "kit select closed") M(9, 1, "practice without menu") M(10, 1, "kick-off") \
    M(11, 0, "match left") M(12, 0, "match ended")
static void wide_moment(int play, const char *name) { if (g_pic_play != play) { g_pic_play = play; WIDE_LOG("picture: %s, %s", name, play ? "play" : "menus"); } }
#define WIDE_MOMENT(i, play, name) static void wide_moment##i(const uint64_t *r) { (void)r; wide_moment(play, name); }
#define WIDE_MOMENT_SET(i, play, name) gate_obs_set(OBS_F23_PLAY + i, wide_moment##i);
WIDE_MOMENTS(WIDE_MOMENT)
__attribute__((constructor)) static void wide_gates(void) {
    WIDE_MOMENTS(WIDE_MOMENT_SET)
    gate_obs_set(OBS_F23_FRONT, wide_front); gate_obs_set(OBS_F23_CAMERA, wide_cam); gate_obs_set(OBS_F23_WINDOW, wide_window); gate_obs_set(OBS_F23_MENUS, wide_menus); gate_obs_set(OBS_F23_MENUS_SET, wide_menus_set);
}

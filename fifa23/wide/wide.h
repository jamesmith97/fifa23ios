// The picture over the whole screen ("wide", the launcher's "full screen"): no bars, nothing cut off, and the match is not stretched. The game draws 1920x1080 for a 16:9 screen; with this setting the
// picture is laid over the whole screen (pic_rect) and the game's camera sees more at the sides (iPhone) or above and below (iPad). Menus and what is laid over a match (score, names, radar) are left as
// the game draws them, and so cover the screen, a little wide. Up to build 54 they were drawn narrower during a match, told from menus by the moments below; the game gives those for its menus too, and the
// main menu had bars. The moments are only written to the log now, to find out which of them mean a match.
// FIFA 23 1.0.3; gates of the rewriter (OBS in patches.py) stop there. Included by nvn_mtl.m after dm.h and pes_picture.h
#pragma once
#ifndef WIDE_LOG
#define WIDE_LOG MLOG
#endif
static float *wide_q(const uint64_t *regs, int n) { return (float *)((char *)(uintptr_t)regs + 256 + 16 * n); }   // entry.S dm_gate: q0-q31 lie behind x0-x30 and are read back
static _Thread_local uint64_t g_wide_cam;
static void wide_cam(const uint64_t *r) { g_wide_cam = r[0]; }   // GameSceneManager::SetCamera, of the picture itself: the stadium screens' cameras do not pass here
static void wide_window(const uint64_t *r) {   // the same function, further on, for every camera: q9 and q8 are half the width and height of what it sees at distance 1
    if (r[20] != g_wide_cam) return;
    g_wide_cam = 0; float x, y; pic_wide(&x, &y); *wide_q(r, 9) *= x; *wide_q(r, 8) *= y;
}
// Flow::GameFlow::Render, on its way without a stadium to show (main menu, loading): whatever was said before, this is no match. Every such frame passes here before its menus are drawn
static void wide_moment(int play, const char *name);
static void wide_front(const uint64_t *r) { (void)r; wide_moment(0, "no stadium"); }
// The moments of a match of which the game tells its presentation; the gates stand at the start of the functions that take the messages
#define WIDE_MOMENTS(M) M(0, 1, "ball touched") M(1, 1, "pause menu closed") M(2, 1, "walk-out over") M(3, 0, "pause menu opened") M(4, 0, "match over") M(5, 0, "kit select") \
    M(6, 0, "side select") M(7, 0, "team select") M(8, 0, "kit select closed") M(9, 1, "practice without menu") M(10, 1, "kick-off") \
    M(11, 0, "match left") M(12, 0, "match ended")
static void wide_moment(int play, const char *name) { if (g_pic_play != play) { g_pic_play = play; WIDE_LOG("picture: %s, %s", name, play ? "play" : "menus"); } }
#define WIDE_MOMENT(i, play, name) static void wide_moment##i(const uint64_t *r) { (void)r; static _Atomic int n; if (n < 4) { n++; WIDE_LOG("picture: moment: %s", name); } wide_moment(play, name); }   // each is logged a few times, also when it changes nothing
#define WIDE_MOMENT_SET(i, play, name) gate_obs_set(OBS_F23_PLAY + i, wide_moment##i);
WIDE_MOMENTS(WIDE_MOMENT)
__attribute__((constructor)) static void wide_gates(void) {
    WIDE_MOMENTS(WIDE_MOMENT_SET)
    gate_obs_set(OBS_F23_FRONT, wide_front); gate_obs_set(OBS_F23_CAMERA, wide_cam); gate_obs_set(OBS_F23_WINDOW, wide_window);
}

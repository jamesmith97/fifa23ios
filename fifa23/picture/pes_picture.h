// The player's picture settings, applied where the finished frame is drawn to the screen (nvn_mtl.m, the present pass): sharpness, warmth, brightness, contrast, colour, and how the 16:9 picture sits
// on a longer screen. The settings page writes DM_PIC_* and DM_PICTURE_FIT before the game starts; the same settings behind the gear in the game (pic_setting) change them while it runs.
// The file that defines PIC_STATE holds the values; everything else shares them.
#pragma once
#include <math.h>
#include <stdlib.h>
#include <string.h>
enum { PIC_BRIGHT, PIC_CONTRAST, PIC_COLOUR, PIC_WARM, PIC_SHARP, PIC_N };
enum { PIC_FIT, PIC_WIDE, PIC_FITS };   // fit: 16:9 with bars; wide: over the whole screen, and the game draws for that shape (fifa23/wide)
static const char *const pic_env[PIC_N] = {"DM_PIC_BRIGHT", "DM_PIC_CONTRAST", "DM_PIC_COLOUR", "DM_PIC_WARM", "DM_PIC_SHARP"};
static const float pic_low[PIC_N] = {0.5f, 0.5f, 0, -1, 0}, pic_high[PIC_N] = {1.5f, 1.5f, 2, 1, 1}, pic_plain[PIC_N] = {1, 1, 1, 0, 0};
// The looks: brightness, contrast, colour, warmth. Sharpness is the player's own in each. The last, custom, has no values here
enum { PIC_LOOKS = 5 };
static const char *const pic_look[PIC_LOOKS + 1] = {"natural", "vivid", "extra", "tv", "cinema", "custom"};
static const float pic_looks[PIC_LOOKS][4] = {{1, 1, 1, 0}, {1.03f, 1.12f, 1.2f, 0}, {1.06f, 1.25f, 1.4f, 0},
    {1.04f, 1.10f, 1.08f, -0.15f}, {0.97f, 1.20f, 0.86f, 0.25f}};   // tv: bright and a little cool; cinema: deep shadows, pale and warm
static const char *const pic_fits[PIC_FITS] = {"fit", "wide"};
#ifdef PIC_STATE
_Atomic float g_pic[PIC_N] = {1, 1, 1, 0, 0}; _Atomic int g_pic_fit, g_pic_off, g_pic_play; _Atomic float g_pic_shape = 16.0f / 9; _Atomic int g_pic_aa, g_pic_glow; int g_pic_look; float g_pic_own[4] = {1, 1, 1, 0};
#else
extern _Atomic float g_pic[PIC_N]; extern _Atomic float g_pic_shape; extern _Atomic int g_pic_fit, g_pic_off, g_pic_play;   // off: the untouched picture, while the player compares; play: a match is being played, no menu is open (fifa23/wide)
extern _Atomic int g_pic_aa, g_pic_glow;   // smooth edges (0, 1) and the glow round bright things (0 to 2), pes_extra.h
extern int g_pic_look; extern float g_pic_own[4];   // main thread only: the look, and the custom look's values
#endif
static inline int pic_index(const char *v, const char *const *names, int n) { for (int i = 0; v && i < n; i++) if (!strcmp(v, names[i])) return i; return 0; }
static inline void pic_set(int i, float v) { g_pic[i] = isfinite(v) ? fminf(fmaxf(v, pic_low[i]), pic_high[i]) : pic_plain[i]; }
// One setting by its variable, as the settings page writes it; 1: it was one of these, and holds from the next frame. The main thread only
static inline int pic_setting(const char *env, const char *v) {
    if (!strcmp(env, "DM_PICTURE_FIT")) { g_pic_fit = v && (!strcmp(v, "fill") || !strcmp(v, "stretch")) ? PIC_WIDE : pic_index(v, pic_fits, PIC_FITS); return 1; }   // fill, stretch: the two other ways to cover the screen up to build 50
    if (!strcmp(env, "DM_PIC_AA")) { g_pic_aa = v && atoi(v) > 0; return 1; }
    if (!strcmp(env, "DM_PIC_GLOW")) { int x = v ? atoi(v) : 0; g_pic_glow = x < 0 ? 0 : x > 2 ? 2 : x; return 1; }
    if (!strcmp(env, "DM_PIC_LOOK")) g_pic_look = pic_index(v, pic_look, PIC_LOOKS + 1);
    else {
        int i = pic_index(env, pic_env, PIC_N); if (strcmp(env, pic_env[i])) return 0;
        float x = v && *v ? strtof(v, NULL) : pic_plain[i];
        if (i == PIC_SHARP) { pic_set(i, x); return 1; }
        g_pic_own[i] = x;
    }
    for (int i = 0; i < 4; i++) pic_set(i, g_pic_look < PIC_LOOKS ? pic_looks[g_pic_look][i] : g_pic_own[i]);
    return 1;
}
static inline void pic_load(void) {   // from the environment, when the game starts
    for (int i = 0; i < PIC_N; i++) pic_setting(pic_env[i], getenv(pic_env[i]));
    pic_setting("DM_PIC_LOOK", getenv("DM_PIC_LOOK")); pic_setting("DM_PICTURE_FIT", getenv("DM_PICTURE_FIT"));
    pic_setting("DM_PIC_AA", getenv("DM_PIC_AA")); pic_setting("DM_PIC_GLOW", getenv("DM_PIC_GLOW"));
}
// Where the picture lies on a screen of w x h: x, y, width, height
static inline void pic_rect(double w, double h, double r[4]) {
    int fit = g_pic_fit; double pw = w, ph = h;
    if (fit == PIC_FIT) { if (w / h > 16.0 / 9.0) pw = h * 16.0 / 9.0; else ph = w * 9.0 / 16.0; }
    r[0] = floor((w - pw) / 2); r[1] = floor((h - ph) / 2); r[2] = pw; r[3] = ph;
}
// Whether the game's picture covers that place whatever its shape (the present pass), or stands in it with bars
static inline int pic_over(void) { return g_pic_fit == PIC_WIDE; }
// The screen the picture is on (front_ios.m, pes_tv.h), and how much more than 16:9 the game has to show on it: times the width, times the height
static inline void pic_screen(double w, double h) { if (w > 0 && h > 0) g_pic_shape = (float)(w / h); }
static inline void pic_wide(float *x, float *y) {
    float k = g_pic_fit == PIC_WIDE ? g_pic_shape * 9 / 16 : 1; *x = k > 1 ? k : 1; *y = k < 1 ? 1 / k : 1;
}
// What the shader is given after the crop's eight numbers; w and h are the source texture's
static inline void pic_uniforms(float u[12], double w, double h) {
    int on = 0; for (int i = 0; i < PIC_N; i++) { float v = g_pic[i]; if (fabsf(v - pic_plain[i]) > 0.001f) on = 1; u[i] = v; }
    u[5] = (float)(1 / w); u[6] = (float)(1 / h); u[7] = on && !g_pic_off;
    u[8] = u[9] = u[10] = u[11] = 0;   // the glow: whoever drew one sets it (and u[7])
}
// The present pass. Plain settings return the game's own pixel. The values are the stored, gamma-coded ones, as the screen gets them
#define PIC_MSL \
"#include <metal_stdlib>\nusing namespace metal;\n" \
"struct V { float4 p [[position]]; float2 uv; };\n" \
"vertex V vs(uint id [[vertex_id]]) { float2 uv = float2((id << 1) & 2, id & 2); V o; o.p = float4(uv * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = uv; return o; }\n" \
"struct Crop { float4 rect, edge; float bright, contrast, colour, warm, sharp, dx, dy, on, glow, p0, p1, p2; };\n" \
"fragment half4 fs(V in [[stage_in]], texture2d<half> t [[texture(0)]], texture2d<half> g [[texture(1)]], sampler s [[sampler(0)]], constant Crop& c [[buffer(0)]]) {\n" \
"  float2 uv = in.uv * c.rect.zw + c.rect.xy; half4 o = t.sample(s, clamp(uv, c.edge.xy, c.edge.zw));\n" \
"  if (c.on == 0) return o;\n" \
"  half3 x = o.rgb;\n"   /* half: a shader for every dot of the screen, 60 times a second, on a phone that gets hot; the screen has 8 bits a colour */ \
"  if (c.sharp > 0) {\n"   /* contrast-adaptive sharpening (after AMD's CAS): less where the neighbours already span the range, so edges get no halo */ \
"    half3 a = t.sample(s, clamp(uv - float2(c.dx, 0), c.edge.xy, c.edge.zw)).rgb, b = t.sample(s, clamp(uv + float2(c.dx, 0), c.edge.xy, c.edge.zw)).rgb;\n" \
"    half3 d = t.sample(s, clamp(uv - float2(0, c.dy), c.edge.xy, c.edge.zw)).rgb, e = t.sample(s, clamp(uv + float2(0, c.dy), c.edge.xy, c.edge.zw)).rgb;\n" \
"    half3 lo = min(x, min(min(a, b), min(d, e))), hi = max(x, max(max(a, b), max(d, e)));\n" \
"    half3 k = half(-0.2 * c.sharp) * sqrt(saturate(min(lo, 1.0h - hi) / max(hi, half3(1e-3h))));\n" \
"    x = (x + (a + b + d + e) * k) / (1.0h + 4.0h * k);\n" \
"  }\n" \
"  if (c.glow > 0) x += g.sample(s, float2(in.uv.x, c.rect.w < 0 ? 1 - in.uv.y : in.uv.y)).rgb * half(c.glow) * (1.0h - x);\n"   /* light added as on film: it never burns out */ \
"  x = saturate(x * half3(float3(1 + 0.12 * c.warm, 1 + 0.02 * c.warm, 1 - 0.12 * c.warm)));\n" \
"  if (c.bright != 1) x = pow(x, half3(half(1 / c.bright)));\n" \
"  half k = half(c.contrast - 1); x = k > 0.0h ? mix(x, x * x * (3.0h - 2.0h * x), half3(2.0h * k)) : mix(x, half3(0.5h), half3(-k));\n" \
"  half l = dot(x, half3(0.2126h, 0.7152h, 0.0722h));\n" \
"  return half4(saturate(l + (x - l) * half(c.colour)), o.a);\n" \
"}\n"
// The same colour steps on the CPU, for the tests
static inline void pic_colour(const float u[8], float x[3]) {
    const float w[3] = {1 + 0.12f * u[3], 1 + 0.02f * u[3], 1 - 0.12f * u[3]}; float k = u[1] - 1;
    for (int i = 0; i < 3; i++) {
        float v = powf(fminf(fmaxf(x[i] * w[i], 0), 1), 1 / u[0]);
        x[i] = k > 0 ? v + (v * v * (3 - 2 * v) - v) * 2 * k : v + (0.5f - v) * -k;
    }
    float l = 0.2126f * x[0] + 0.7152f * x[1] + 0.0722f * x[2];
    for (int i = 0; i < 3; i++) x[i] = fminf(fmaxf(l + (x[i] - l) * u[2], 0), 1);
}

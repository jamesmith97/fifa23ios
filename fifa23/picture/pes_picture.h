// The player's picture settings, applied where the finished frame is drawn to the screen (nvn_mtl.m, the present pass): sharpness, warmth, brightness, contrast, colour, and how the 16:9 picture sits
// on a longer screen. The settings page writes DM_PIC_* and DM_PICTURE_FIT before the game starts; the same settings behind the gear in the game (pic_setting) change them while it runs.
// The file that defines PIC_STATE holds the values; everything else shares them.
#pragma once
#include <math.h>
#include <stdlib.h>
#include <string.h>
enum { PIC_BRIGHT, PIC_CONTRAST, PIC_COLOUR, PIC_WARM, PIC_SHARP, PIC_N };
enum { PIC_FIT, PIC_FILL, PIC_STRETCH, PIC_WIDE, PIC_FITS };   // wide: over the whole screen as stretch, and the game draws for that shape (fifa23/wide)
static const char *const pic_env[PIC_N] = {"DM_PIC_BRIGHT", "DM_PIC_CONTRAST", "DM_PIC_COLOUR", "DM_PIC_WARM", "DM_PIC_SHARP"};
static const float pic_low[PIC_N] = {0.5f, 0.5f, 0, -1, 0}, pic_high[PIC_N] = {1.5f, 1.5f, 2, 1, 1}, pic_plain[PIC_N] = {1, 1, 1, 0, 0};
// The looks: brightness, contrast, colour, warmth. Sharpness is the player's own in each. The last, custom, has no values here
enum { PIC_LOOKS = 3 };
static const char *const pic_look[PIC_LOOKS + 1] = {"natural", "vivid", "extra", "custom"};
static const float pic_looks[PIC_LOOKS][4] = {{1, 1, 1, 0}, {1.03f, 1.12f, 1.2f, 0}, {1.06f, 1.25f, 1.4f, 0}};
static const char *const pic_fits[PIC_FITS] = {"fit", "fill", "stretch", "wide"};
#ifdef PIC_STATE
_Atomic float g_pic[PIC_N] = {1, 1, 1, 0, 0}; _Atomic int g_pic_fit, g_pic_off, g_pic_play; _Atomic float g_pic_shape = 16.0f / 9; int g_pic_look; float g_pic_own[4] = {1, 1, 1, 0};
#else
extern _Atomic float g_pic[PIC_N]; extern _Atomic float g_pic_shape; extern _Atomic int g_pic_fit, g_pic_off, g_pic_play;   // off: the untouched picture, while the player compares; play: a match is being played, no menu is open (fifa23/wide)
extern int g_pic_look; extern float g_pic_own[4];   // main thread only: the look, and the custom look's values
#endif
static inline int pic_index(const char *v, const char *const *names, int n) { for (int i = 0; v && i < n; i++) if (!strcmp(v, names[i])) return i; return 0; }
static inline void pic_set(int i, float v) { g_pic[i] = isfinite(v) ? fminf(fmaxf(v, pic_low[i]), pic_high[i]) : pic_plain[i]; }
// One setting by its variable, as the settings page writes it; 1: it was one of these, and holds from the next frame. The main thread only
static inline int pic_setting(const char *env, const char *v) {
    if (!strcmp(env, "DM_PICTURE_FIT")) { g_pic_fit = pic_index(v, pic_fits, PIC_FITS); return 1; }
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
}
// Where the picture lies on a screen of w x h: x, y, width, height
static inline void pic_rect(double w, double h, double r[4]) {
    int fit = g_pic_fit; double pw = w, ph = h;
    if (fit < PIC_STRETCH) { if ((w / h > 16.0 / 9.0) == (fit == PIC_FIT)) pw = h * 16.0 / 9.0; else ph = w * 9.0 / 16.0; }
    r[0] = floor((w - pw) / 2); r[1] = floor((h - ph) / 2); r[2] = pw; r[3] = ph;
}
// Whether the game's picture covers that place whatever its shape (the present pass), or stands in it with bars. "wide" covers it in play only: menus have a 16:9 backdrop, and stand as with "fit"
static inline int pic_over(void) { int fit = g_pic_fit; return fit == PIC_STRETCH || (fit == PIC_WIDE && g_pic_play); }
// The screen the picture is on (front_ios.m, pes_tv.h), and how much more than 16:9 the game has to show on it: times the width, times the height
static inline void pic_screen(double w, double h) { if (w > 0 && h > 0) g_pic_shape = (float)(w / h); }
static inline void pic_wide(float *x, float *y) {
    float k = g_pic_fit == PIC_WIDE && g_pic_play ? g_pic_shape * 9 / 16 : 1; *x = k > 1 ? k : 1; *y = k < 1 ? 1 / k : 1;
}
// What the shader is given after the crop's eight numbers; w and h are the source texture's
static inline void pic_uniforms(float u[8], double w, double h) {
    int on = 0; for (int i = 0; i < PIC_N; i++) { float v = g_pic[i]; if (fabsf(v - pic_plain[i]) > 0.001f) on = 1; u[i] = v; }
    u[5] = (float)(1 / w); u[6] = (float)(1 / h); u[7] = on && !g_pic_off;
}
// The present pass. Plain settings return the game's own pixel. The values are the stored, gamma-coded ones, as the screen gets them
#define PIC_MSL \
"#include <metal_stdlib>\nusing namespace metal;\n" \
"struct V { float4 p [[position]]; float2 uv; };\n" \
"vertex V vs(uint id [[vertex_id]]) { float2 uv = float2((id << 1) & 2, id & 2); V o; o.p = float4(uv * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = uv; return o; }\n" \
"struct Crop { float4 rect, edge; float bright, contrast, colour, warm, sharp, dx, dy, on; };\n" \
"fragment float4 fs(V in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Crop& c [[buffer(0)]]) {\n" \
"  float2 uv = in.uv * c.rect.zw + c.rect.xy; float4 o = t.sample(s, clamp(uv, c.edge.xy, c.edge.zw));\n" \
"  if (c.on == 0) return o;\n" \
"  float3 x = o.rgb;\n" \
"  if (c.sharp > 0) {\n"   /* contrast-adaptive sharpening (after AMD's CAS): less where the neighbours already span the range, so edges get no halo */ \
"    float3 a = t.sample(s, clamp(uv - float2(c.dx, 0), c.edge.xy, c.edge.zw)).rgb, b = t.sample(s, clamp(uv + float2(c.dx, 0), c.edge.xy, c.edge.zw)).rgb;\n" \
"    float3 d = t.sample(s, clamp(uv - float2(0, c.dy), c.edge.xy, c.edge.zw)).rgb, e = t.sample(s, clamp(uv + float2(0, c.dy), c.edge.xy, c.edge.zw)).rgb;\n" \
"    float3 lo = min(x, min(min(a, b), min(d, e))), hi = max(x, max(max(a, b), max(d, e)));\n" \
"    float3 k = -0.2 * c.sharp * sqrt(saturate(min(lo, 1 - hi) / max(hi, 1e-4)));\n" \
"    x = (x + (a + b + d + e) * k) / (1 + 4 * k);\n" \
"  }\n" \
"  x = saturate(x * float3(1 + 0.12 * c.warm, 1 + 0.02 * c.warm, 1 - 0.12 * c.warm));\n" \
"  x = pow(x, float3(1 / c.bright));\n" \
"  float k = c.contrast - 1; x = k > 0 ? mix(x, x * x * (3 - 2 * x), 2 * k) : mix(x, float3(0.5), -k);\n" \
"  float l = dot(x, float3(0.2126, 0.7152, 0.0722));\n" \
"  return float4(saturate(l + (x - l) * c.colour), o.a);\n" \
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

// A picture between two pictures of the game: where each block moved from the one to the other, then both brought halfway along that and joined.
// Only what C++ with shim.h also reads, so that test.cpp runs the same code on any computer.
struct FgParams { float2 origin, scale; };   // the picture's place in the game's image (0..1)

// Grey picture for the search: every pixel stands for a square of the source, read with four smoothed samples
kernel void fg_down(texture2d<float, access::sample> src [[texture(0)]], texture2d<float, access::write> dst [[texture(1)]], constant FgParams& u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 px = 1.0f / float2(dst.get_width(), dst.get_height()), at = (float2(id.x, id.y) + 0.5f) * px;
    float l = 0;
    for (int i = 0; i < 4; i++) { float2 o = float2((i & 1) ? 0.25f : -0.25f, (i & 2) ? 0.25f : -0.25f);
        l += dot(src.sample(s, u.origin + (at + o * px) * u.scale).rgb, float3(0.299f, 0.587f, 0.114f)); }
    dst.write(float4(l * 0.25f, 0, 0, 1), id);
}
static float fg_lum(texture2d<float, access::read> t, int2 p) { return t.read(uint2(clamp(p, int2(0, 0), int2(t.get_width() - 1, t.get_height() - 1)))).r; }
// How unlike the 8x8 squares around c are, half of v back in the earlier picture and half of v on in the later one. v is in whole pixels; an odd one is split unevenly
static float fg_cost(texture2d<float, access::read> a, texture2d<float, access::read> b, int2 c, int2 v) {
    int2 h = v >> 1, k = v - h; float s = 0;
    for (int y = -3; y < 5; y++) for (int x = -3; x < 5; x++) s += abs(fg_lum(a, c + int2(x, y) - h) - fg_lum(b, c + int2(x, y) + k));
    return s / 64;
}
// The small pictures: one block for each 4x4, everything within 14 pixels
kernel void fg_coarse(texture2d<float, access::read> a [[texture(0)]], texture2d<float, access::read> b [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
    int2 c = int2(id) * 4 + 1; float best = 1e9f, still = fg_cost(a, b, c, int2(0, 0)); int2 v = int2(0, 0);
    for (int y = -8; y <= 8; y++) for (int x = -14; x <= 14; x++) {
        float e = fg_cost(a, b, c, int2(x, y)) + 0.0006f * (abs(x) + abs(y));   // a short way before a long one that is no better
        if (e < best) { best = e; v = int2(x, y); }
    }
    out.write(float4(v.x, v.y, best, still), id);
}
// The larger pictures, four times the small ones: the small ones' answers nearby, then two pixels around the best
kernel void fg_fine(texture2d<float, access::read> a [[texture(0)]], texture2d<float, access::read> b [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], texture2d<float, access::read> coarse [[texture(3)]], uint2 id [[thread_position_in_grid]]) {
    int2 c = int2(id) * 4 + 1, n = int2(coarse.get_width() - 1, coarse.get_height() - 1), at = int2(id) >> 2;
    float still = fg_cost(a, b, c, int2(0, 0)), best = still + 0.004f; int2 v = int2(0, 0), from = v;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        float4 g = coarse.read(uint2(clamp(at + int2(x, y), int2(0, 0), n))); int2 w = int2(int(g.x) * 4, int(g.y) * 4);
        float e = fg_cost(a, b, c, w) + ((x | y) ? 0.003f : 0.0f);
        if (e < best) { best = e; from = w; }
    }
    v = from;
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) if (x | y) {
        float e = fg_cost(a, b, c, from + int2(x, y)) + 0.0012f * (abs(x) + abs(y));
        if (e < best) { best = e; v = from + int2(x, y); }
    }
    out.write(float4(v.x, v.y, best, still), id);
}
// The middle one of nine neighbours, by the sum of its distances to the others: drops single wrong blocks and keeps the edges of what moves
kernel void fg_smooth(texture2d<float, access::read> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(in.get_width() - 1, in.get_height() - 1); float4 g[9];
    for (int i = 0; i < 9; i++) g[i] = in.read(uint2(clamp(int2(id) + int2(i % 3 - 1, i / 3 - 1), int2(0, 0), n)));
    float best = 1e9f; int k = 4;
    for (int i = 0; i < 9; i++) { float d = i == 4 ? -0.5f : 0.0f; for (int j = 0; j < 9; j++) d += abs(g[i].x - g[j].x) + abs(g[i].y - g[j].y); if (d < best) { best = d; k = i; } }
    out.write(float4(g[k].x, g[k].y, g[4].z, g[4].w), id);
}
// Whether the scene was cut between the pictures: much is left after the search, and the search did not help much either. verdict: 1 for a cut, what is left, what there was with nothing moved
kernel void fg_judge(texture2d<float, access::read> in [[texture(0)]], device float* verdict [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float s = 0, t = 0; int w = in.get_width(), h = in.get_height();
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { float4 g = in.read(uint2(x, y)); s += g.z; t += g.w; }
    s /= w * h; t /= w * h;
    verdict[id.x] = s > 0.05f || (s > 0.01f && s > 0.7f * t) ? 1.0f : 0.0f; verdict[id.x + 1] = s; verdict[id.x + 2] = t;
}
kernel void fg_warp(texture2d<float, access::sample> a [[texture(0)]], texture2d<float, access::sample> b [[texture(1)]], texture2d<float, access::sample> field [[texture(2)]], texture2d<float, access::write> out [[texture(3)]],
                    device const float* verdict [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 size = float2(out.get_width(), out.get_height()), at = (float2(id.x, id.y) + 0.5f) / size;
    float3 a0 = a.sample(s, at).rgb, b0 = b.sample(s, at).rgb;
    if (verdict[0] > 0) { out.write(float4(a0, 1), id); return; }
    float2 v = field.sample(s, at).xy / (float2(field.get_width(), field.get_height()) * 4.0f);
    float2 pa = at - v * 0.5f, pb = at + v * 0.5f;
    float3 am = a.sample(s, pa).rgb, bm = b.sample(s, pb).rgb;
    float moved = dot(abs(am - bm), float3(0.333f)), still = dot(abs(a0 - b0), float3(0.333f));
    float3 way = mix(am, bm, 0.5f);
    way = mix(way, a0, smoothstep(0.10f, 0.22f, moved));                                       // the two ends are not the same thing: the earlier picture, whole
    float keep = 0;
    if (still < 0.03f && moved > still) {   // what stands still over a moving pitch: the score, the names. The pixels around have to stand still too, or it is one plain thing sliding over itself
        float most = still;
        for (int i = 0; i < 8; i++) { float2 o = float2((i & 1) ? 1.0f : -1.0f, (i & 2) ? 1.0f : -1.0f) * ((i & 4) ? 5.0f : 2.0f) / size;
            most = max(most, dot(abs(a.sample(s, at + o).rgb - b.sample(s, at + o).rgb), float3(0.333f))); }
        keep = smoothstep(0.0f, 0.03f, moved - most);
    }
    out.write(float4(mix(way, mix(a0, b0, 0.5f), keep), 1), id);
}

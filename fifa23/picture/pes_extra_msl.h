// The two extras of the picture (pes_extra.h): smooth edges, and a glow round what is bright. Drawn with the same triangle as the present pass; source: the game's finished frame, gamma-coded
#pragma once
#define PICX_MSL \
"#include <metal_stdlib>\nusing namespace metal;\n" \
"struct V { float4 p [[position]]; float2 uv; };\n" \
"vertex V vs(uint id [[vertex_id]]) { float2 uv = float2((id << 1) & 2, id & 2); V o; o.p = float4(uv * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = uv; return o; }\n" \
"struct Px { float4 rect; float2 d, w; };\n"   /* the part of the source that is read; d: one of its dots, or a step of the blur */ \
/* Smooth edges, after FXAA 3.11 (T. Lottes): how far a dot is along its step of the staircase says how much of the dot across the edge it takes. Green stands for brightness. Flat places leave after five reads */ \
"fragment half4 edges(V in [[stage_in]], texture2d<half> t [[texture(0)]], sampler s [[sampler(0)]], constant Px& c [[buffer(0)]]) {\n" \
"  float2 p = in.uv * c.rect.zw + c.rect.xy, d = c.d;\n" \
"  half4 o = t.sample(s, p); half m = o.g;\n" \
"  half n = t.sample(s, p - float2(0, d.y)).g, u = t.sample(s, p + float2(0, d.y)).g, w = t.sample(s, p - float2(d.x, 0)).g, e = t.sample(s, p + float2(d.x, 0)).g;\n" \
"  half hi = max(m, max(max(n, u), max(w, e))), lo = min(m, min(min(n, u), min(w, e))), range = hi - lo;\n" \
"  if (range < max(0.06h, hi * 0.15h)) return o;\n" \
"  half nw = t.sample(s, p - d).g, se = t.sample(s, p + d).g, ne = t.sample(s, p + float2(d.x, -d.y)).g, sw = t.sample(s, p + float2(-d.x, d.y)).g;\n" \
"  half eh = abs(nw + sw - 2.0h * w) + 2.0h * abs(n + u - 2.0h * m) + abs(ne + se - 2.0h * e);\n" \
"  half ev = abs(nw + ne - 2.0h * n) + 2.0h * abs(w + e - 2.0h * m) + abs(sw + se - 2.0h * u);\n" \
"  bool flat_ = eh >= ev; half a = flat_ ? n : w, b = flat_ ? u : e, ga = abs(a - m), gb = abs(b - m);\n" \
"  float2 across = flat_ ? float2(0, d.y) : float2(d.x, 0), along = flat_ ? float2(d.x, 0) : float2(0, d.y);\n" \
"  if (ga >= gb) across = -across;\n" \
"  half mid = 0.5h * ((ga >= gb ? a : b) + m), stop = 0.25h * max(ga, gb);\n" \
"  float2 q = p + across * 0.5; float r1 = 1.0, r2 = 1.0;\n" \
"  half l1 = t.sample(s, q - along).g - mid, l2 = t.sample(s, q + along).g - mid;\n" \
"  for (int i = 0; i < 8; i++) {\n"   /* to where the step ends, at most 22 dots each way */ \
"    bool go1 = abs(l1) < stop, go2 = abs(l2) < stop; if (!go1 && !go2) break;\n" \
"    float k = i < 3 ? 1.5 : i < 6 ? 2.0 : 5.0;\n" \
"    if (go1) { r1 += k; l1 = t.sample(s, q - along * r1).g - mid; }\n" \
"    if (go2) { r2 += k; l2 = t.sample(s, q + along * r2).g - mid; }\n" \
"  }\n" \
"  bool near1 = r1 < r2; float off = 0.5 - (near1 ? r1 : r2) / (r1 + r2);\n" \
"  if (((near1 ? l1 : l2) < 0.0h) == (m < mid)) off = 0.0;\n" \
"  half soft = clamp(abs((2.0h * (n + u + w + e) + nw + ne + sw + se) / 12.0h - m) / range, 0.0h, 1.0h); soft = soft * soft * (3.0h - 2.0h * soft);\n"   /* single dots and thin threads, such as the net */ \
"  off = max(off, float(soft * soft) * 0.45);\n" \
"  return half4(t.sample(s, p + across * off).rgb, o.a);\n" \
"}\n" \
/* What is bright, at a quarter of the size: four reads between dots take in all sixteen, so nothing small flickers */ \
"fragment half4 bright(V in [[stage_in]], texture2d<half> t [[texture(0)]], sampler s [[sampler(0)]], constant Px& c [[buffer(0)]]) {\n" \
"  float2 p = in.uv * c.rect.zw + c.rect.xy, d = c.d;\n" \
"  half3 x = (t.sample(s, p - d).rgb + t.sample(s, p + d).rgb + t.sample(s, p + float2(d.x, -d.y)).rgb + t.sample(s, p + float2(-d.x, d.y)).rgb) * 0.25h;\n" \
"  half k = clamp((max(x.r, max(x.g, x.b)) - 0.72h) / 0.28h, 0.0h, 1.0h);\n" \
"  return half4(x * k * k * (3.0h - 2.0h * k), 1.0h);\n" \
"}\n" \
/* One direction of a soft blur */ \
"fragment half4 blur(V in [[stage_in]], texture2d<half> t [[texture(0)]], sampler s [[sampler(0)]], constant Px& c [[buffer(0)]]) {\n" \
"  float2 p = in.uv * c.rect.zw + c.rect.xy, a = c.d * 1.3846154, b = c.d * 3.2307692, e = c.d * 5.1764706;\n" \
"  half3 x = t.sample(s, p).rgb * 0.1964826h + (t.sample(s, p - a).rgb + t.sample(s, p + a).rgb) * 0.2969069h + (t.sample(s, p - b).rgb + t.sample(s, p + b).rgb) * 0.0944704h + (t.sample(s, p - e).rgb + t.sample(s, p + e).rgb) * 0.0103814h;\n" \
"  return half4(x, 1.0h);\n" \
"}\n"

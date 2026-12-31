// BC1-7 blocks into formats an iPhone before the A17 Pro can sample: one 4x4 block at a time, in the part of the Metal language that is also C++ (bcx_test.cpp runs it on a CPU).
// BC1/2/3/7 -> ASTC 4x4 (16 bytes a block), BC4 -> EAC R11 (8), BC5 -> EAC RG11 (16), BC6H unsigned -> RGB9E5 and signed -> RGBA16F (16 pixels).
// A BC block already is a few colours on a line, so its own values are fitted instead of searching as an encoder of photographs does. Needs bcx_tables.h before it.

// ---------- bits ----------
static inline uint bx_get(thread const uint *b, thread uint &pos, uint n) {
    if (!n) return 0u;
    uint w = pos >> 5, s = pos & 31u, v = b[w] >> s;
    if (s + n > 32u && w < 3u) v |= b[w + 1u] << (32u - s);
    pos += n; return n == 32u ? v : v & ((1u << n) - 1u);
}
static inline void bx_put(thread uint *b, thread uint &pos, uint n, uint v) {
    if (!n) return;
    uint w = pos >> 5, s = pos & 31u;
    b[w] |= v << s;
    if (s + n > 32u && w < 3u) b[w + 1u] |= v >> (32u - s);
    pos += n;
}

// ---------- decoding: px[texel * 4 + channel], 0..255 ----------
static inline void bx_bc1_ends(uint c, thread int *e) {
    int r = int(c >> 11), g = int(c >> 5 & 63u), b = int(c & 31u);
    e[0] = r << 3 | r >> 2; e[1] = g << 2 | g >> 4; e[2] = b << 3 | b >> 2;
}
// The colour half of BC1-3. Returns 1 when a texel is the punch-through black
static inline int bx_colour(uint lo, uint idx, int four, thread int *px) {
    int p[16]; uint c0 = lo & 0xffffu, c1 = lo >> 16; int hole = 0;
    bx_bc1_ends(c0, p); bx_bc1_ends(c1, p + 4);
    four |= int(c0 > c1);
    for (int c = 0; c < 3; c++) {
        p[8 + c] = four ? (2 * p[c] + p[4 + c] + 1) / 3 : (p[c] + p[4 + c] + 1) / 2;
        p[12 + c] = four ? (p[c] + 2 * p[4 + c] + 1) / 3 : 0;
    }
    for (int i = 0; i < 16; i++) {
        int k = int(idx >> (2 * i) & 3u);
        for (int c = 0; c < 3; c++) px[i * 4 + c] = p[k * 4 + c];
        int h = int(!four && k == 3); px[i * 4 + 3] = h ? 0 : 255; hole |= h;
    }
    return hole;
}
// The eight values of a BC4 block times 7 * 5 = 35, so that nothing is rounded; sgn: -127..127, else 0..255
static inline void bx_bc4_pal(uint lo, int sgn, thread int *p) {
    int a = int(lo & 255u), b = int(lo >> 8 & 255u);
    if (sgn) { a = max(a > 127 ? a - 256 : a, -127); b = max(b > 127 ? b - 256 : b, -127); }
    p[0] = a * 35; p[1] = b * 35;
    if (a > b) for (int i = 1; i < 7; i++) p[i + 1] = ((7 - i) * a + i * b) * 5;
    else { for (int i = 1; i < 5; i++) p[i + 1] = ((5 - i) * a + i * b) * 7; p[6] = sgn ? -127 * 35 : 0; p[7] = sgn ? 127 * 35 : 255 * 35; }
}
static inline uint bx_bc4_idx(uint lo, uint hi, int i) {
    uint s = 16u + 3u * uint(i);
    return (s >= 32u ? hi >> (s - 32u) : s > 29u ? (lo >> s | hi << (32u - s)) : lo >> s) & 7u;
}
static inline int bx_lerp(int a, int b, int w) { return (a * (64 - w) + b * w + 32) >> 6; }
static inline int bx_w(uint bits, uint i) {   // BC6H / BC7 interpolation weights
    return bits == 2u ? int((i * 64u + 1u) / 3u) : bits == 3u ? int((i * 64u + 3u) / 7u) : int((i * 64u + 7u) / 15u);
}
// Returns the block's mode (8 for an invalid block, all zero). rot: the channel mode 4/5 interpolates apart (3 alpha); part: the partition number; e: the two ends of each subset
static inline int bx_bc7(thread const uint *b, thread int *px, thread int *e, thread int &rot, thread uint &part) {
    uint pos = 0u; int m = 0; rot = 3; part = 0u;
    while (m < 8 && !(b[0] >> m & 1u)) m++;
    if (m > 7) { for (int i = 0; i < 64; i++) px[i] = 0; return 8; }
    pos = uint(m) + 1u;
    int ns = m == 0 || m == 2 ? 3 : m == 1 || m == 3 || m == 7 ? 2 : 1;
    part = bx_get(b, pos, m == 0 ? 4u : ns > 1 ? 6u : 0u);
    uint ro = bx_get(b, pos, m == 4 || m == 5 ? 2u : 0u), isel = bx_get(b, pos, m == 4 ? 1u : 0u);
    uint cb = m == 0 ? 4u : m == 1 ? 6u : m == 2 || m == 4 || m == 7 ? 5u : 7u, ab = m == 4 ? 6u : m == 5 ? 8u : m == 6 ? 7u : m == 7 ? 5u : 0u;
    int ne = ns * 2;
    for (int c = 0; c < 4; c++) for (int i = 0; i < ne; i++) e[i * 4 + c] = c < 3 ? int(bx_get(b, pos, cb)) : ab ? int(bx_get(b, pos, ab)) : 255;
    int pb = m == 0 || m == 3 || m == 6 || m == 7 ? 2 : m == 1 ? 1 : 0;   // p-bits per subset
    if (pb) {
        uint p = bx_get(b, pos, uint(ns * pb));
        for (int i = 0; i < ne; i++) { int q = int(p >> (pb == 2 ? i : i >> 1) & 1u); for (int c = 0; c < (ab ? 4 : 3); c++) e[i * 4 + c] = e[i * 4 + c] << 1 | q; }
        cb++; if (ab) ab++;
    }
    for (int i = 0; i < ne; i++) for (int c = 0; c < 4; c++) {
        uint n = c < 3 ? cb : ab; if (!n) continue;
        int v = e[i * 4 + c] << (8u - n); e[i * 4 + c] = v | v >> n;
    }
    uint ib = m < 2 ? 3u : m == 6 ? 4u : 2u, ib2 = m == 4 ? 3u : m == 5 ? 2u : 0u, i1[16];
    for (int i = 0; i < 16; i++) {
        int anchor = i == 0 || (ns == 2 && (k_p2[part] >> (16 + i) & 1u)) || (ns == 3 && (uint(k_a3[part]) >> i & 1u));
        i1[i] = bx_get(b, pos, ib - uint(anchor));
    }
    for (int i = 0; i < 16; i++) {
        int s = ns == 1 ? 0 : ns == 2 ? int(k_p2[part] >> i & 1u) : int(k_p3[part] >> (2 * i) & 3u);
        int wc = bx_w(ib, i1[i]), wa = wc;
        if (ib2) { int w2 = bx_w(ib2, bx_get(b, pos, i ? ib2 : ib2 - 1u)); if (isel) wc = w2; else wa = w2; }
        for (int c = 0; c < 4; c++) px[i * 4 + c] = bx_lerp(e[s * 8 + c], e[s * 8 + 4 + c], c < 3 ? wc : wa);
        if (ro) { int t = px[i * 4 + 3]; px[i * 4 + 3] = px[i * 4 + int(ro) - 1]; px[i * 4 + int(ro) - 1] = t; }
    }
    if (ro) { rot = int(ro) - 1; for (int k = 0; k < 2; k++) { int t = e[k * 4 + 3]; e[k * 4 + 3] = e[k * 4 + rot]; e[k * 4 + rot] = t; } }
    return m;
}
static inline int bx_sext(int v, int n) { return (v << (32 - n)) >> (32 - n); }
// BC6H: hf[texel * 3 + channel], half-float bits
static inline void bx_bc6(thread const uint *b, int sgn, thread uint *hf) {
    int m = int(k_6m[b[0] & 31u]); for (int i = 0; i < 48; i++) hf[i] = 0u;
    if (m > 13) return;
    uint pos = m < 2 ? 2u : 5u; int e[12]; for (int i = 0; i < 12; i++) e[i] = 0;
    for (int i = 0; i < 75; i++) { uint k = k_6b[m * 75 + i]; if (k == 255u) break; e[k >> 4] |= int(bx_get(b, pos, 1u)) << (k & 15u); }
    int two = m < 10, n0 = int(k_6n[m]), ne = two ? 4 : 2; uint part = bx_get(b, pos, two ? 5u : 0u);
    for (int i = 0; i < ne; i++) for (int c = 0; c < 3; c++) {
        int v = e[i * 3 + c];
        if (sgn && !i) v = bx_sext(v, n0);
        if (i) {
            if (m != 9 && m != 10) { v = (bx_sext(v, int(k_6n[(c + 1) * 14 + m])) + e[c]) & ((1 << n0) - 1); if (sgn) v = bx_sext(v, n0); }
            else if (sgn) v = bx_sext(v, n0);
        }
        e[i * 3 + c] = v;
    }
    for (int i = 0; i < ne * 3; i++) {
        int v = e[i];
        if (!sgn) v = n0 >= 15 || v == 0 ? v : v == (1 << n0) - 1 ? 0xffff : ((v << 16) + 0x8000) >> n0;
        else if (n0 < 16) { int a = v < 0 ? -v : v; a = a == 0 ? 0 : a >= (1 << (n0 - 1)) - 1 ? 0x7fff : ((a << 15) + 0x4000) >> (n0 - 1); v = v < 0 ? -a : a; }
        e[i] = v;
    }
    for (int i = 0; i < 16; i++) {
        int s = two ? int(k_p2[part] >> i & 1u) : 0, anchor = i == 0 || (two && (k_p2[part] >> (16 + i) & 1u)); uint ib = two ? 3u : 4u;
        int w = bx_w(ib, bx_get(b, pos, ib - uint(anchor)));
        for (int c = 0; c < 3; c++) {
            int v = bx_lerp(e[s * 6 + c], e[s * 6 + 3 + c], w);
            if (!sgn) hf[i * 3 + c] = uint((v * 31) >> 6);
            else { int a = ((v < 0 ? -v : v) * 31) >> 5; hf[i * 3 + c] = uint(a) | (v < 0 ? 0x8000u : 0u); }
        }
    }
}
// Three half floats (not negative) into Metal's RGB9E5Float
static inline uint bx_rgb9e5(thread const uint *h) {
    int e = 0, m[3], x[3];
    for (int c = 0; c < 3; c++) { int q = int(h[c] >> 10 & 31u); x[c] = q ? q : 1; m[c] = int(h[c] & 1023u) | (q ? 1024 : 0); if (m[c]) e = max(e, x[c]); }
    if (!e) return 0u;
    // value = m * 2^(x - 25); stored = M * 2^(E - 24), M below 512: M = m >> (E - x + 1)
    int top = 0; for (int c = 0; c < 3; c++) top = max(top, (m[c] + (1 << (e + 1 - x[c]))) >> (e + 2 - x[c]));
    int E = top > 511 ? e + 2 : e + 1; uint r = 0u;
    if (E > 31) E = 31;
    for (int c = 0; c < 3; c++) { int s = E - x[c] + 1, v = s > 15 ? 0 : (m[c] + (1 << (s - 1))) >> s; r |= uint(min(v, 511)) << (9 * c); }
    return r | uint(E) << 27;
}

// ---------- EAC ----------
// One BC4 block into one EAC block, two words. EAC has a base, a step and one of 16 rows of eight offsets
static inline void bx_eac(uint lo, uint hi, int sgn, thread uint *o) {
    int p[8], n[8]; float t[8]; float vmin = 1e9f, vmax = -1e9f;
    bx_bc4_pal(lo, sgn, p); for (int i = 0; i < 8; i++) n[i] = 0;
    for (int i = 0; i < 16; i++) n[bx_bc4_idx(lo, hi, i)]++;
    for (int i = 0; i < 8; i++) { t[i] = float(p[i]) * (sgn ? 1023.0f / (127.0f * 35.0f) : 2047.0f / (255.0f * 35.0f)); if (n[i]) { vmin = min(vmin, t[i]); vmax = max(vmax, t[i]); } }
    float best = 1e30f, half8 = sgn ? 0.0f : 4.0f, cmin = sgn ? -1023.0f : 0.0f, cmax = sgn ? 1023.0f : 2047.0f; int bb = 0, bm = 0, bt = 13, br = 13;
    for (int j = 0; j < 24; j++) {   // each row once at the step and base its range asks for, then the best row's eight neighbours
        int r = j < 16 ? j : br, k9 = j < 16 ? 4 : j - 16 + int(j >= 20), dm = k9 / 3 - 1, db = k9 % 3 - 1;
        int span = k_eac[r * 8 + 7] - k_eac[r * 8 + 3], m0 = int((vmax - vmin) / float(span * 8) + 0.5f), mu = clamp(m0 + dm, 0, 15);
        float st = mu ? float(mu * 8) : 1.0f;
        float mid = ((vmin + vmax) - st * float(k_eac[r * 8 + 7] + k_eac[r * 8 + 3])) * 0.5f - half8;
        int ba = clamp(int(floor(mid / 8.0f + 0.5f)) + db, sgn ? -127 : 0, sgn ? 127 : 255); float er = 0.0f, bv = float(ba * 8) + half8;
        for (int i = 0; i < 8; i++) if (n[i]) {
            float d = 1e9f; for (int k = 0; k < 8; k++) d = min(d, abs(clamp(bv + st * float(k_eac[r * 8 + k]), cmin, cmax) - t[i]));
            er += d * d * float(n[i]);
        }
        if (er < best) { best = er; bb = ba; bm = mu; bt = r; }
        if (j == 15) br = bt;
    }
    uint code[8]; float st = bm ? float(bm * 8) : 1.0f, bv = float(bb * 8) + half8;
    for (int i = 0; i < 8; i++) { float d = 1e9f; code[i] = 0u; for (int k = 0; k < 8; k++) { float q = abs(clamp(bv + st * float(k_eac[bt * 8 + k]), cmin, cmax) - t[i]); if (q < d) { d = q; code[i] = uint(k); } } }
    // Big-endian: base, step and row, then 3 bits a texel, column by column
    uint h = uint(bb & 255) << 24 | uint(bm) << 20 | uint(bt) << 16, l = 0u;
    for (int i = 0; i < 16; i++) {
        uint c = code[bx_bc4_idx(lo, hi, (i & 3) * 4 + (i >> 2))]; int s = 45 - 3 * i;
        if (s >= 32) h |= c << (s - 32); else { l |= c << s; if (s > 29) h |= c >> (32 - s); }
    }
    o[0] = h >> 24 | (h >> 8 & 0xff00u) | (h << 8 & 0xff0000u) | h << 24; o[1] = l >> 24 | (l >> 8 & 0xff00u) | (l << 8 & 0xff0000u) | l << 24;
}

// ---------- ASTC ----------
// Writes count digits of m bits and a trit (three) or a quint, v = digit << m | bits. rev: from the top of the block down, as weights are stored
static inline void bx_ise(thread uint *o, thread uint &pos, thread const uint *v, uint count, uint m, int three) {
    uint group = three ? 5u : 3u, mask = (1u << m) - 1u;
    for (uint i = 0; i < count; i += group) {
        uint d = 0u, mul = 1u, left = min(group, count - i);
        for (uint k = 0; k < left; k++) { d += (v[i + k] >> m) * mul; mul *= three ? 3u : 5u; }
        uint t = three ? uint(k_trit[d]) : uint(k_quint[d]);
        for (uint k = 0; k < left; k++) {
            bx_put(o, pos, m, v[i + k] & mask);
            uint n = three ? (k == 2u || k == 4u ? 1u : 2u) : (k == 0u ? 3u : 2u);
            bx_put(o, pos, n, t & ((1u << n) - 1u)); t >>= n;
        }
    }
}
static inline int bx_cq(int r, int v) { return r < 0 ? v : int(k_cqe[r * 256 + v]); }
static inline int bx_cd(int r, int q) { return r < 0 ? q : int(k_cqd[r * 192 + q]); }
static inline int bx_aw(int lv, int i) {   // ASTC weight i of lv levels, 0..64
    if (lv == 3) return i * 32;
    if (lv == 4) return i * 21 + (i > 1 ? 1 : 0);
    int w = lv == 8 ? i * 9 : i << 2 | i >> 2; return w > 32 ? w + 1 : w;
}
typedef struct { float err; uint q[16], w[32]; int lv, cr, nc, dual; uint seed; } bx_best;   // the best way found so far, packed once at the end

// Ends of the line through the texels in sel, over channels c0..c1-1
static inline void bx_fit(thread const int *px, uint sel, int c0, int c1, thread float *a, thread float *b) {
    float mean[4], v[4], cov[16], n = 0.0f;
    for (int c = 0; c < 4; c++) { mean[c] = 0.0f; v[c] = 0.0f; }
    for (int i = 0; i < 16; i++) if (sel >> i & 1u) { n += 1.0f; for (int c = c0; c < c1; c++) mean[c] += float(px[i * 4 + c]); }
    for (int c = c0; c < c1; c++) mean[c] /= max(n, 1.0f);
    for (int j = c0; j < c1; j++) for (int k = c0; k < c1; k++) {
        float s = 0.0f; for (int i = 0; i < 16; i++) if (sel >> i & 1u) s += (float(px[i * 4 + j]) - mean[j]) * (float(px[i * 4 + k]) - mean[k]);
        cov[j * 4 + k] = s;
    }
    int big = c0; for (int c = c0; c < c1; c++) if (cov[c * 5] > cov[big * 5]) big = c;
    for (int c = c0; c < c1; c++) v[c] = cov[big * 4 + c];
    for (int it = 0; it < 3; it++) {
        float w[4], m = 0.0f;
        for (int j = c0; j < c1; j++) { w[j] = 0.0f; for (int k = c0; k < c1; k++) w[j] += cov[j * 4 + k] * v[k]; m = max(m, abs(w[j])); }
        if (m < 1e-6f) break;
        for (int j = c0; j < c1; j++) v[j] = w[j] / m;
    }
    float dd = 0.0f, lo = 0.0f, hi = 0.0f; for (int c = c0; c < c1; c++) dd += v[c] * v[c];
    if (dd > 1e-12f) for (int i = 0; i < 16; i++) if (sel >> i & 1u) {
        float t = 0.0f; for (int c = c0; c < c1; c++) t += (float(px[i * 4 + c]) - mean[c]) * v[c];
        t /= dd; lo = min(lo, t); hi = max(hi, t);
    }
    for (int c = c0; c < c1; c++) { a[c] = clamp(mean[c] + lo * v[c], 0.0f, 255.0f); b[c] = clamp(mean[c] + hi * v[c], 0.0f, 255.0f); }
}
// One way to write the block; kept in best when better than what is there.
// lv: weight levels (3, 4, 8, 16). cr: colour range (-1 for 0..255, else a row of k_cqe). nc: 3 or 4 channels written. dual: the channel with weights of its own, or -1.
// seed: a two-part pattern (seed | mask << 16), or 0. ends: the starting line, a then b, for each part. skip: texels whose colour does not matter, only their alpha
static inline void bx_try(thread const int *px, thread const float *ends, int lv, int cr, int nc, int dual, uint seed, uint skip, int refine, thread bx_best &best) {
    float e[16]; for (int i = 0; i < 16; i++) e[i] = ends[i];
    int parts = seed ? 2 : 1, planes = dual >= 0 ? 2 : 1; uint mask = seed >> 16;
    for (int round = 0; round <= refine; round++) {
        uint q[16]; int d[16], wi[32]; float err = 0.0f; for (int i = 0; i < 16; i++) { q[i] = 0u; wi[i] = 0; wi[16 + i] = 0; }
        for (int p = 0; p < parts; p++) {
            int s0 = 0, s1 = 0;
            for (int k = 0; k < 2; k++) for (int c = 0; c < nc; c++) {
                int v = bx_cq(cr, int(e[p * 8 + k * 4 + c] + 0.5f)); q[(p * nc + c) * 2 + k] = uint(v); d[p * 8 + k * 4 + c] = bx_cd(cr, v);
                if (c < 3) { if (k) s1 += d[p * 8 + 4 + c]; else s0 += d[p * 8 + c]; }
            }
            if (s1 < s0) for (int c = 0; c < nc; c++) {   // the brighter end is second, or the decoder takes the colours another way
                uint t = q[(p * nc + c) * 2]; q[(p * nc + c) * 2] = q[(p * nc + c) * 2 + 1]; q[(p * nc + c) * 2 + 1] = t;
                int u = d[p * 8 + c]; d[p * 8 + c] = d[p * 8 + 4 + c]; d[p * 8 + 4 + c] = u;
                float f = e[p * 8 + c]; e[p * 8 + c] = e[p * 8 + 4 + c]; e[p * 8 + 4 + c] = f;
            }
        }
        for (int i = 0; i < 16; i++) {
            int p = int(mask >> i & 1u);
            for (int pl = 0; pl < planes; pl++) {
                float num = 0.0f, den = 0.0f;
                for (int c = 0; c < nc; c++) {
                    if ((dual >= 0 && (c == dual) != (pl == 1)) || (c < 3 && (skip >> i & 1u))) continue;
                    float x = float(d[p * 8 + 4 + c] - d[p * 8 + c]); num += (float(px[i * 4 + c]) - float(d[p * 8 + c])) * x; den += x * x;
                }
                int g = den > 0.0f ? int(clamp(num / den, 0.0f, 1.0f) * float(lv - 1) + 0.5f) : 0; wi[i * planes + pl] = g; float w = float(bx_aw(lv, g)) / 64.0f;
                for (int c = 0; c < nc; c++) {
                    if ((dual >= 0 && (c == dual) != (pl == 1)) || (c < 3 && (skip >> i & 1u))) continue;
                    float x = float(d[p * 8 + c]) + w * float(d[p * 8 + 4 + c] - d[p * 8 + c]) - float(px[i * 4 + c]); err += x * x;
                }
            }
        }
        if (nc == 3) for (int i = 0; i < 16; i++) { float x = float(255 - px[i * 4 + 3]); err += x * x; }
        if (err < best.err) {
            for (int i = 0; i < 16; i++) best.q[i] = q[i];
            for (int i = 0; i < 32; i++) best.w[i] = uint(wi[i]);
            best.lv = lv; best.cr = cr; best.nc = nc; best.dual = dual; best.seed = seed;
            best.err = err;
        }
        if (round == refine || err == 0.0f) break;
        for (int p = 0; p < parts; p++) for (int pl = 0; pl < planes; pl++) {   // least squares: the ends that suit these weights best
            float aa = 0.0f, ab = 0.0f, bb = 0.0f, xa[4], xb[4]; for (int c = 0; c < 4; c++) { xa[c] = 0.0f; xb[c] = 0.0f; }
            for (int i = 0; i < 16; i++) if (int(mask >> i & 1u) == p && !((skip >> i & 1u) && !(planes == 2 && pl == 1 && dual == 3))) {
                float w = float(bx_aw(lv, wi[i * planes + pl])) / 64.0f, u = 1.0f - w; aa += u * u; ab += u * w; bb += w * w;
                for (int c = 0; c < nc; c++) { xa[c] += u * float(px[i * 4 + c]); xb[c] += w * float(px[i * 4 + c]); }
            }
            float det = aa * bb - ab * ab; if (det < 1e-4f) continue;
            for (int c = 0; c < nc; c++) if (dual < 0 || (c == dual) == (pl == 1)) {
                e[p * 8 + c] = clamp((xa[c] * bb - xb[c] * ab) / det, 0.0f, 255.0f); e[p * 8 + 4 + c] = clamp((xb[c] * aa - xa[c] * ab) / det, 0.0f, 255.0f);
            }
        }
    }
}
static inline void bx_pack(thread const bx_best &best, thread uint *o) {
    int lv = best.lv, cr = best.cr, nc = best.nc, dual = best.dual, parts = best.seed ? 2 : 1, planes = dual >= 0 ? 2 : 1; uint seed = best.seed;
    uint w[4]; for (int i = 0; i < 4; i++) { o[i] = 0u; w[i] = 0u; }
    uint r = lv == 3 ? 3u : lv == 8 ? 7u : 4u, pos = 0u, wp = 0u, wb = lv == 4 ? 2u : lv == 8 ? 3u : 4u, nw = 16u * uint(planes);
    bx_put(o, pos, 11u, (r & 1u) << 4 | (r >> 2 & 1u) << 1 | (r >> 1 & 1u) | 2u << 5 | (lv == 16 ? 1u << 9 : 0u) | (dual >= 0 ? 1u << 10 : 0u));
    uint cem = nc == 3 ? 8u : 12u;
    if (seed) { bx_put(o, pos, 2u, 1u); bx_put(o, pos, 10u, seed & 1023u); bx_put(o, pos, 6u, cem << 2); }
    else { bx_put(o, pos, 2u, 0u); bx_put(o, pos, 4u, cem); }
    uint nq = uint(parts * nc * 2);
    if (cr == 0) bx_ise(o, pos, best.q, nq, 6u, 1); else if (cr == 3) bx_ise(o, pos, best.q, nq, 4u, 1); else if (cr == 4) bx_ise(o, pos, best.q, nq, 3u, 0);
    else { uint cb = cr < 0 ? 8u : cr == 1 ? 7u : cr == 2 ? 6u : 4u; for (uint i = 0; i < nq; i++) bx_put(o, pos, cb, best.q[i]); }
    if (lv == 3) bx_ise(w, wp, best.w, nw, 0u, 1); else for (uint i = 0; i < nw; i++) bx_put(w, wp, wb, best.w[i]);
    if (dual >= 0) { pos = 128u - wp - 2u; bx_put(o, pos, 2u, uint(dual)); }
    for (int i = 0; i < 4; i++) {   // weights run from the top bit down
        uint x = w[3 - i]; x = (x >> 1 & 0x55555555u) | (x & 0x55555555u) << 1; x = (x >> 2 & 0x33333333u) | (x & 0x33333333u) << 2; x = (x >> 4 & 0x0f0f0f0fu) | (x & 0x0f0f0f0fu) << 4;
        x = (x >> 8 & 0x00ff00ffu) | (x & 0x00ff00ffu) << 8; o[i] |= x >> 16 | x << 16;
    }
}
static inline void bx_solid(thread const int *px, thread uint *o) {   // one colour: ASTC's void-extent block, 16 bits a channel
    o[0] = 0xfffffdfcu; o[1] = 0xffffffffu; o[2] = uint(px[0] * 257) | uint(px[1] * 257) << 16; o[3] = uint(px[2] * 257) | uint(px[3] * 257) << 16;
}

// ---------- one block ----------
// kind: 1 BC1 without alpha, 2 BC1, 3 BC2, 4 BC3, 5 / 6 BC4 / signed, 7 / 8 BC5 / signed, 9 BC7, 10 BC6H signed, 11 BC6H unsigned.
// Returns the words written to o: 2 or 4 for a block, 16 or 32 for sixteen pixels
static inline int bx_block(int kind, thread const uint *b, thread uint *o) {
    if (kind == 5 || kind == 6) { bx_eac(b[0], b[1], int(kind == 6), o); return 2; }
    if (kind == 7 || kind == 8) { bx_eac(b[0], b[1], int(kind == 8), o); bx_eac(b[2], b[3], int(kind == 8), o + 2); return 4; }
    if (kind >= 10) {
        uint hf[48]; bx_bc6(b, int(kind == 10), hf);
        if (kind == 11) { for (int i = 0; i < 16; i++) o[i] = bx_rgb9e5(hf + i * 3); return 16; }
        for (int i = 0; i < 16; i++) { o[i * 2] = hf[i * 3] | hf[i * 3 + 1] << 16; o[i * 2 + 1] = hf[i * 3 + 2] | 0x3c00u << 16; }
        return 32;
    }
    int px[64], be[24], rot = -1, hole = 0; uint part = 0u, skip = 0u; int mode = -1;
    if (kind <= 2) hole = bx_colour(b[0], b[1], 0, px);
    else if (kind <= 4) {
        bx_colour(b[2], b[3], 1, px);
        if (kind == 3) for (int i = 0; i < 16; i++) px[i * 4 + 3] = int(b[i >> 3] >> (4 * (i & 7)) & 15u) * 17;
        else { int p[8]; bx_bc4_pal(b[0], 0, p); for (int i = 0; i < 16; i++) px[i * 4 + 3] = (p[bx_bc4_idx(b[0], b[1], i)] + 17) / 35; }
    } else mode = bx_bc7(b, px, be, rot, part);
    if (kind == 1) for (int i = 0; i < 16; i++) px[i * 4 + 3] = 255;
    if (kind == 2 && hole) for (int i = 0; i < 16; i++) if (!px[i * 4 + 3]) skip |= 1u << i;
    int solid = 1, opaque = 1, flata = 1;
    for (int i = 0; i < 16; i++) { opaque &= int(px[i * 4 + 3] == 255); flata &= int(px[i * 4 + 3] == px[3]); for (int c = 0; c < 4; c++) solid &= int(px[i * 4 + c] == px[c]); }
    if (solid) { bx_solid(px, o); return 4; }
    bx_best best; best.err = 1e30f; best.lv = 4; best.cr = -1; best.nc = 3; best.dual = -1; best.seed = 0u; for (int i = 0; i < 16; i++) best.q[i] = 0u; for (int i = 0; i < 32; i++) best.w[i] = 0u;
    float e[16]; for (int i = 0; i < 16; i++) e[i] = 255.0f;
    int bc1 = int(kind <= 2);
    if (bc1 && !(kind == 1 && hole)) {   // the block's own two ends and three or four even steps are an ASTC block as they are
        int four = int((b[0] & 0xffffu) > (b[0] >> 16)), c[8]; bx_bc1_ends(b[0] & 0xffffu, c); bx_bc1_ends(b[0] >> 16, c + 4);
        for (int i = 0; i < 3; i++) { e[i] = float(c[i]); e[4 + i] = float(c[4 + i]); }
        if (!hole) bx_try(px, e, four ? 4 : 3, -1, 3, -1, 0u, 0u, 0, best);
        else { e[3] = 0.0f; e[7] = 255.0f; bx_try(px, e, 3, 1, 4, 3, 0u, skip, 0, best); }
        bx_pack(best, o);
        return 4;
    }
    // BC2, BC3 and BC7: two layouts a block, chosen by how the block was written and starting from the ends it holds. Every block of a SIMD group makes the same two calls, whatever
    // its mode: trying each layout on each block (up to 14 calls) kept an A16 busy for seconds while a menu streamed its textures in
    int nc = opaque ? 3 : 4, dc = rot >= 0 && rot < 3 ? rot : !opaque && !flata && (kind <= 4 || mode == 4 || mode == 5) ? 3 : -1;
    int two = int(mode == 1 || mode == 3 || mode == 7), three = int(mode == 0 || mode == 2); uint seed = 0u;
    if (kind <= 4) { bx_bc1_ends(b[2] & 0xffffu, be); bx_bc1_ends(b[2] >> 16, be + 4); be[3] = px[3]; be[7] = px[3]; }
    if (three) {   // the two subsets whose colours are nearest share a part
        int bd = 1 << 30, k = 0;
        for (int i = 0; i < 3; i++) {
            int x = (i + 1) % 3, y = (i + 2) % 3, d = 0; for (int c = 0; c < 3; c++) { int t = be[x * 8 + c] + be[x * 8 + 4 + c] - be[y * 8 + c] - be[y * 8 + 4 + c]; d += t * t; }
            if (d < bd) { bd = d; k = i; }
        }
        seed = k_s3[part * 3u + uint(k)];
    } else if (two) seed = k_s2[part];
    if (dc >= 0) {   // a channel with weights of its own: its ends are its range
        nc = 4; int lo = 255, hi = 0; for (int i = 0; i < 16; i++) { lo = min(lo, px[i * 4 + dc]); hi = max(hi, px[i * 4 + dc]); }
        be[dc] = lo; be[4 + dc] = hi;
    }
    for (int i = 0; i < 8; i++) e[i] = float(be[i]);
    if (kind == 1) bx_fit(px, 0xffffu, 0, 3, e, e + 4);   // black for its fourth colour: off the line of its ends
    if (seed) for (int p = 0; p < 2; p++) bx_fit(px, p ? seed >> 16 : ~(seed >> 16) & 0xffffu, 0, nc, e + p * 8, e + p * 8 + 4);
    int fine = int(mode == 6 || mode == 4);
    for (int t = 0; t < 2 && best.err > 0.0f; t++) {
        int lv = dc >= 0 ? (t ? 3 : 4) : seed ? (nc == 4 ? 4 : t ? 8 : 4) : fine ? (t ? 16 : 8) : t ? 8 : 4;
        int cr = dc >= 0 ? (t ? 1 : 3) : seed ? (nc == 4 ? 5 : t ? 5 : 4) : nc == 4 ? (lv == 4 ? -1 : lv == 8 ? 0 : 3) : lv == 16 ? 0 : -1;
        if (t && seed && nc == 4) { bx_fit(px, 0xffffu, 0, nc, e, e + 4); seed = 0u; lv = 8; cr = 0; }
        bx_try(px, e, lv, cr, nc, dc, seed, 0u, 1, best);
    }
    bx_pack(best, o);
    return 4;
}

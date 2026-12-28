// Checks bcx_core.h on a CPU: each block is converted, decoded by the reference decoders (bcdec, astcenc) and compared with the BC block's own decode.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <algorithm>
#include <vector>
#include <random>
#define BCDEC_IMPLEMENTATION
#define BCDEC_STATIC
#define BCDEC_BC4BC5_PRECISE
#include "bcdec.h"
#include "astcenc.h"
typedef unsigned uint; typedef unsigned char uchar; typedef unsigned short ushort;
#define thread
#define constant static const
template <class T> static T clamp(T v, T a, T b) { return std::min(std::max(v, a), b); }
using std::min; using std::max; using std::abs; using std::floor;
#include "bcx_tables.h"
#include "bcx_core.h"
static const char *nm[] = {"", "BC1 rgb", "BC1", "BC2", "BC3", "BC4", "BC4 signed", "BC5", "BC5 signed", "BC7", "BC6H signed", "BC6H"};
static double half(unsigned h) { int e = h >> 10 & 31, m = h & 1023; double v = e ? ldexp(1024 + m, e - 25) : ldexp(m, -24); return h & 0x8000 ? -v : v; }
static void eac(const uchar *b, int sgn, float *o) {
    int base = sgn ? (signed char)b[0] : b[0], mu = b[1] >> 4, t = b[1] & 15; unsigned long long w = 0; for (int i = 2; i < 8; i++) w = w << 8 | b[i];
    for (int i = 0; i < 16; i++) { int k = w >> (45 - 3 * i) & 7, v = base * 8 + (sgn ? 0 : 4) + k_eac[t * 8 + k] * (mu ? mu * 8 : 1); o[(i & 3) * 4 + (i >> 2)] = sgn ? clamp(v, -1023, 1023) / 1023.f : clamp(v, 0, 2047) / 2047.f; }
}
int main(int argc, char **argv) {
    int bad = 0; std::mt19937 rng(7);
    astcenc_config cf; astcenc_context *cx; astcenc_config_init(ASTCENC_PRF_LDR, 4, 4, 1, ASTCENC_PRE_FASTEST, ASTCENC_FLG_DECOMPRESS_ONLY, &cf); if (astcenc_context_alloc(&cf, 1, &cx, nullptr)) return 1;
    // Arguments, in threes: kind, file of raw blocks ("-" for random ones), least PSNR accepted. With BCX_GPU=<folder>, the converted blocks come from bcx_gpu_test.m's <folder>/<kind>.out,
    // made from the <folder>/<kind>.in that BCX_SAVE=<folder> writes here
    const char *gpu = getenv("BCX_GPU"), *save = getenv("BCX_SAVE"); char path[1024];
    for (int a = 1; a + 2 < argc; a += 3) {
        int kind = atoi(argv[a]); double want = atof(argv[a + 2]); int in = kind <= 2 || kind == 5 || kind == 6 ? 8 : 16; std::vector<uchar> d;
        if (!strcmp(argv[a + 1], "-")) { d.resize(4000 * in); for (auto &x : d) x = rng(); }
        else { FILE *f = fopen(argv[a + 1], "rb"); if (!f) return 1; uchar t[4096]; size_t n; while ((n = fread(t, 1, sizeof t, f))) d.insert(d.end(), t, t + n); fclose(f); }
        size_t nb = d.size() / in; std::vector<uint> conv;
        if (save) { snprintf(path, sizeof path, "%s/%d.in", save, kind); FILE *f = fopen(path, "wb"); if (!f) return 1; fwrite(d.data(), 1, d.size(), f); fclose(f); }
        if (gpu) { snprintf(path, sizeof path, "%s/%d.out", gpu, kind); FILE *f = fopen(path, "rb"); if (!f) { printf("FAIL no %s\n", path); bad = 1; continue; } uint t[1024]; size_t n; while ((n = fread(t, 4, 1024, f))) conv.insert(conv.end(), t, t + n); fclose(f); }
        size_t same = 0; double se = 0, sn = 0, worst = 0; int invalid = 0;
        for (size_t i = 0; i < nb; i++) {
            uint w[4] = {0}, o[32] = {0}; memcpy(w, &d[i * in], in); int nw = bx_block(kind, w, o); if (gpu) { if (conv.size() < (i + 1) * nw) { bad = 1; break; } same += !memcmp(o, &conv[i * nw], nw * 4); memcpy(o, &conv[i * nw], nw * 4); } double be = 0; int bn = 0;
            if (kind <= 4 || kind == 9) {
                uchar ref[64], got[64]; if (kind <= 2) bcdec_bc1(w, ref, 16); else if (kind == 3) bcdec_bc2(w, ref, 16); else if (kind == 4) bcdec_bc3(w, ref, 16); else bcdec_bc7(w, ref, 16);
                void *sl[1] = {got}; astcenc_image im = {4, 4, 1, ASTCENC_TYPE_U8, sl}; astcenc_swizzle sw = {ASTCENC_SWZ_R, ASTCENC_SWZ_G, ASTCENC_SWZ_B, ASTCENC_SWZ_A};
                astcenc_decompress_reset(cx); astcenc_decompress_image(cx, (uchar *)o, 16, &im, &sw, 0);
                astcenc_block_info bi; astcenc_get_block_info(cx, (uchar *)o, &bi); invalid += bi.is_error_block;
                for (int p = 0; p < 16; p++) for (int c = 0; c < 4; c++) { if ((kind == 1 && c == 3) || (kind == 2 && c < 3 && !ref[p * 4 + 3])) continue; double x = ref[p * 4 + c] - got[p * 4 + c]; be += x * x; bn++; }
            } else if (kind <= 8) {
                int s = kind == 6 || kind == 8, ch = kind >= 7 ? 2 : 1; float ref[32], got[16];
                if (ch == 1) bcdec_bc4_float(w, ref, 4, s); else bcdec_bc5_float(w, ref, 8, s);
                for (int c = 0; c < ch; c++) { eac((uchar *)(o + 2 * c), s, got); for (int p = 0; p < 16; p++) { double x = (ref[p * ch + c] - got[p]) * (s ? 127.5 : 255); be += x * x; bn++; } }
            } else {
                unsigned short ref[48]; bcdec_bc6h_half(w, ref, 12, kind == 10);
                for (int p = 0; p < 16; p++) { double big = 1e-30; for (int c = 0; c < 3; c++) big = max(big, fabs(half(ref[p * 3 + c])));
                    for (int c = 0; c < 3; c++) { double g = kind == 11 ? ldexp(o[p] >> 9 * c & 511, int(o[p] >> 27) - 24) : half(o[p * 2 + c / 2] >> 16 * (c & 1) & 0xffff);
                        double x = (half(ref[p * 3 + c]) - g) / max(big, 6e-5) * 255; be += x * x; bn++; } }
            }
            se += be; sn += bn; if (bn) worst = max(worst, sqrt(be / bn)); 
        }
        double ps = se ? 10 * log10(255. * 255 / (se / sn)) : 99; int ok = ps >= want && !invalid; bad |= !ok;
        printf("%s %-12s %-24s %8zu blocks  %.1f dB  worst block rms %.1f  invalid %d\n", ok ? "ok  " : "FAIL", nm[kind], argv[a + 1], nb, ps, worst, invalid); if (gpu) printf("     %zu of %zu blocks the same as on the CPU\n", same, nb);
    }
    return bad;
}

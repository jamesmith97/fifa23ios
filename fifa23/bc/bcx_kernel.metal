// The compute kernel around bcx_core.h: one thread a block. KIND is a function constant, so each pipeline keeps only its own format's code.
constant int KIND [[function_constant(0)]];
struct BcxP { device const uchar *src; device uchar *dst; ulong srow, simg, drow, dimg; uint bw, bh, bz, w, h, pad; };
kernel void bcx(constant BcxP &p [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    if (id.x >= p.bw || id.y >= p.bh || id.z >= p.bz) return;
    uint sb = KIND <= 2 || KIND == 5 || KIND == 6 ? 8u : 16u;
    device const uint *s = (device const uint *)(p.src + ulong(id.z) * p.simg + ulong(id.y) * p.srow + ulong(id.x) * sb);
    uint b[4] = {s[0], s[1], 0u, 0u}; if (sb == 16u) { b[2] = s[2]; b[3] = s[3]; }
    uint o[32]; int n = bx_block(KIND, b, o);
    device uchar *d = p.dst + ulong(id.z) * p.dimg;
    if (n <= 4) { device uint *q = (device uint *)(d + ulong(id.y) * p.drow + ulong(id.x) * uint(n) * 4u); for (int i = 0; i < n; i++) q[i] = o[i]; return; }
    uint words = uint(n) >> 4;   // sixteen pixels; those past the edge of the level are left out
    for (uint y = 0; y < 4u; y++) for (uint x = 0; x < 4u; x++) {
        uint px = id.x * 4u + x, py = id.y * 4u + y; if (px >= p.w || py >= p.h) continue;
        device uint *q = (device uint *)(d + ulong(py) * p.drow + ulong(px) * words * 4u); for (uint k = 0; k < words; k++) q[k] = o[(y * 4u + x) * words + k];
    }
}

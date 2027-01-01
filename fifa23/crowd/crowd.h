// Fewer spectators (DM_CROWD: 0 none, 1 few = a quarter, 2 half, 3 all). The crowd is drawn by vertex shaders of its own (shader_map.tsv, crowd*.fxo), in the colour, depth and shadow passes alike, so the
// setting holds in all of them. Seats, and the passes that work out the stands' light, stay as they are. Pure, so test.c runs it anywhere
#pragma once
#include <string.h>
#include <stdint.h>
enum { CROWD_NOT, CROWD_FLAT, CROWD_3D };   // not the crowd / its flat people, many to a draw / its 3D people
static inline int crowd_kind(const char *vs_key) {
    static const struct { const char *key; int kind; } t[] = {
        {"1fd86291c37715cc", CROWD_FLAT},  // crowd_body
        {"ca740c49952d51b8", CROWD_FLAT},  // crowd_accs
        {"9bfe271262bc9ffc", CROWD_FLAT},  // crowd_cards
        {"8ece6e1cd0edd176", CROWD_FLAT},  // crowd_billboard_dynamic
        {"f45af2425b1b242b", CROWD_3D},    // crowd3d_body
        {"42485260a36e79af", CROWD_3D},    // crowd3d_jersey
        {"6ea9e024f4d68f9f", CROWD_3D},    // crowd3d_jersey_lod
        {"c7afb49e2563004f", CROWD_3D},    // crowd3d_accs
        {"e8cb756f626ebe39", CROWD_3D},    // crowd3d_accs_lod
        {"8cf29f1b210865a2", CROWD_3D},    // crowd3d_shadow
    };
    for (unsigned i = 0; i < sizeof t / sizeof *t; i++) if (!strncmp(vs_key, t[i].key, 16)) return t[i].kind;
    return CROWD_NOT;
}
// What is left of a draw: 0 = drop it, else its count and instances are set. An instanced draw keeps its share of the instances; flat people without instances that of their index or vertex count, in
// whole quads (12 is also whole triangles); a 3D person without instances is left whole, a part of the count would be a part of a body. Indirect draws (counts on the GPU) stay whole unless all go
static inline int crowd_cut(int level, int kind, int indirect, int32_t *count, int32_t *instances) {
    if (kind == CROWD_NOT || level >= 3) return 1;
    if (level <= 0) return 0;
    if (indirect) return 1;
    if (*instances > 1) *instances = (int32_t)(((int64_t)*instances * level + 3) / 4);
    else if (kind == CROWD_FLAT && *count >= 24) { int64_t n = (int64_t)*count * level / 48 * 12; *count = n < 12 ? 12 : (int32_t)n; }
    return 1;
}

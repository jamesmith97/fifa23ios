// Fewer spectators (DM_CROWD: 0 none, 1 few = a quarter, 2 half, 3 all). The crowd is drawn by vertex shaders of its own (shader_map.tsv, crowd*.fxo), in the colour, depth and shadow passes alike, so the
// setting holds in all of them. Seats, and the passes that work out the stands' light, stay as they are. Pure, so test.c runs it anywhere.
// Who stays is told by the person's seat: the game's lists run along the stands, and the first half of a list (up to build 49) was one side of the stadium, full, and the other empty. The seat is the same
// in every frame and every pass, so nobody flickers and a shirt does not stay behind without its body
#pragma once
#include <string.h>
#include <stdint.h>
// How a shader finds its people. LIST: storage buffer 1 has the number of each instance's person, buffer 0 the people, 24 bytes each: where they sit as half floats x, y, z, then pose, size and colours.
// PEOPLE: buffer 0, one after another. MOVING: the same, from the number in uniform buffer 0 on. BAKE: draws the flat people into the texture that MOVING shows; a part of it would leave empty pictures
enum { CROWD_NOT, CROWD_BAKE, CROWD_LIST, CROWD_PEOPLE, CROWD_MOVING };
enum { CROWD_PERSON = 24, CROWD_MOVING_FIRST = 12 * 16 };   // bytes of a person; where MOVING's first number is in its uniform buffer
static inline int crowd_kind(const char *vs_key) {
    static const struct { const char *key; int kind; } t[] = {
        {"1fd86291c37715cc", CROWD_BAKE},    // crowd_body
        {"ca740c49952d51b8", CROWD_BAKE},    // crowd_accs
        {"9bfe271262bc9ffc", CROWD_LIST},    // crowd_cards
        {"8ece6e1cd0edd176", CROWD_MOVING},  // crowd_billboard_dynamic
        {"f45af2425b1b242b", CROWD_LIST},    // crowd3d_body
        {"42485260a36e79af", CROWD_LIST},    // crowd3d_jersey
        {"6ea9e024f4d68f9f", CROWD_LIST},    // crowd3d_jersey_lod
        {"c7afb49e2563004f", CROWD_LIST},    // crowd3d_accs
        {"e8cb756f626ebe39", CROWD_LIST},    // crowd3d_accs_lod
        {"8cf29f1b210865a2", CROWD_PEOPLE},  // crowd3d_shadow
    };
    for (unsigned i = 0; i < sizeof t / sizeof *t; i++) if (!strncmp(vs_key, t[i].key, 16)) return t[i].kind;
    return CROWD_NOT;
}
static inline int crowd_stays(int level, const uint8_t *person) {   // by x and z: people who jump do not change it
    uint16_t x, z; memcpy(&x, person, 2); memcpy(&z, person + 4, 2);
    uint32_t h = x | (uint32_t)z << 16; h ^= h >> 16; h *= 0x85ebca6bu; h ^= h >> 13; h *= 0xc2b2ae35u; h ^= h >> 16;
    return (int)(h >> 30) < level;
}
// The n instances of a draw without those who go, into out (room for all n): the list's numbers, or the people themselves when list is NULL. Returns how many are left, -1 = a number is past the people there are
static inline int crowd_pick(int level, const uint8_t *list, const uint8_t *people, uint64_t have, int n, uint8_t *out) {
    int left = 0;
    for (int i = 0; i < n; i++) {
        uint32_t k = (uint32_t)i; if (list) memcpy(&k, list + 4 * (size_t)i, 4);
        if (k >= have) return -1;
        const uint8_t *p = people + (size_t)k * CROWD_PERSON; if (!crowd_stays(level, p)) continue;
        if (list) memcpy(out + 4 * (size_t)left, &k, 4); else memcpy(out + (size_t)left * CROWD_PERSON, p, CROWD_PERSON);
        left++;
    }
    return left;
}

// The shadows setting (DM_SHADOW: 0 none, 1 on the ground, 2 all). The game draws the shadows of moving things in two places, each with vertex shaders of its own (shader_map.tsv): flat on the pitch
// (character_shadow, goalnet_shadow), and as depth seen from the light, for what a player's arm throws on their shirt (shadowmap). Without those draws both pictures stay as they were cleared: no shadow.
// The stadium's shadow on the pitch is baked and stays. Pure, so test.c runs it anywhere
#pragma once
#include <string.h>
enum { SHADOW_NOT, SHADOW_GROUND, SHADOW_SELF };
static inline int shadow_kind(const char *vs_key) {
    static const struct { const char *key; int kind; } t[] = {
        {"65bb2d1047fdd22e", SHADOW_GROUND},   // character_shadow
        {"c542bb1ba8f4d0e5", SHADOW_GROUND},   // character_shadow_static
        {"d344baa2190cf3ed", SHADOW_GROUND},   // goalnet_shadow
        {"e72fb46f4cbe1dc8", SHADOW_SELF},     // shadowmap
        {"31e19c55d8c7fa48", SHADOW_SELF},     // shadowmap_hair
        {"3fd1912347f20a25", SHADOW_SELF},     // shadowmap_static
    };
    for (unsigned i = 0; i < sizeof t / sizeof *t; i++) if (!strncmp(vs_key, t[i].key, 16)) return t[i].kind;
    return SHADOW_NOT;
}
static inline int shadow_stays(int level, int kind) { return kind == SHADOW_NOT || level >= (kind == SHADOW_GROUND ? 1 : 2); }

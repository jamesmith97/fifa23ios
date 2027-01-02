// Players wet in the rain. The game has dirt on its players but no water, and draws them the same in any weather. wet.py adds water to the shaders that draw shirts, shorts, socks, boots, skin and hair: darker
// cloth, and a film that shines. They take how wet from the last four numbers of their constants (c1), which the game's own shaders leave unused; wet.py marks those shaders with a number there.
// A gate of the rewriter stands where the game sets a stadium's light and weather (SportsRNA::SetAttribulatorLookupStadium, OBS in heat/patches.py).
// FIFA 23 1.0.3. Included by nvn_mtl.m before NvShader's constants are stored
#pragma once
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <stddef.h>
#define WET_MARK 0x31544557u   // "WET1", also in wet.py
static _Atomic uint64_t g_wet_since;   // when the rain began, 0: dry
// 0 dry .. 1 soaked: they walk out damp and are soaked about two minutes later
static float wet_after(uint64_t since, uint64_t now) {
    if (!since) return 0;
    float t = now > since ? (float)(now - since) / 150e9f : 0; return t >= 1 ? 1 : .45f + .55f * t;
}
static void wet_weather(unsigned weather, uint64_t now) {   // the game's: 0 dry, 1 rain, 2 snow, 3 overcast
    uint64_t dry = 0; if (weather == 1) atomic_compare_exchange_strong(&g_wet_since, &dry, now ? now : 1); else atomic_store(&g_wet_since, 0);
}
// Where a marked shader keeps how wet, NULL for all others. The mark goes: it is no constant
static float *wet_place(uint8_t *c1, size_t len) {
    uint32_t mark; if (!c1 || len < 16) return NULL;
    memcpy(&mark, c1 + len - 4, 4); if (mark != WET_MARK) return NULL;
    memset(c1 + len - 4, 0, 4); return (float *)(void *)(c1 + len - 16);
}

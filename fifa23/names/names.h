// The manager's names out of a career's save. The save's table has 32 bytes for each of them and cuts without looking, and a Thai letter takes three: half a letter was left at the end of a long
// name, and every text with the name in it (the manager's emails) stopped there, with whatever lay in memory behind it. FIFA 23 1.0.3 reads them in DataController::FillUserInfo; a gate of the
// rewriter (OBS in heat/patches.py) stops there and takes the rest of a letter away, so careers saved with such a name are well again. Included by nvn_mtl.m after dm.h
#pragma once
#include <string.h>
static void name_whole(char *s, size_t room) {
    size_t n = strnlen(s, room), at = n; if (!n || n == room) return;
    while (at && (s[at - 1] & 0xc0) == 0x80) at--;            // back over the letter's further bytes, to its first
    if (!at) { s[0] = 0; return; }
    unsigned char c = (unsigned char)s[--at]; size_t want = c < 0x80 ? 1 : c >= 0xf0 ? 4 : c >= 0xe0 ? 3 : c >= 0xc0 ? 2 : 1;
    if (n - at < want) s[n = at] = 0;
    while (n >= 3 && !memcmp(s + n - 3, "\xe2\x80\x8b", 3)) s[n -= 3] = 0;   // and the mark for a line break before it
}
static void names_read(const uint64_t *r) {   // x19: DataUserInfo with the first name, the surname and the agent's name, 0x60 bytes each, just filled in
    char *info = (char *)(uintptr_t)r[19];
    name_whole(info + 4, 0x60); name_whole(info + 0x64, 0x60); name_whole(info + 0xc4, 0x60);
}
__attribute__((constructor)) static void names_gate(void) { gate_obs_set(OBS_F23_NAMES, names_read); }

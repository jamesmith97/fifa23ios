// A manager's name as a career's save gives it back: whole letters only
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
enum { OBS_F23_NAMES };
static void (*gate)(const uint64_t *); static void gate_obs_set(int i, void (*f)(const uint64_t *)) { (void)i; gate = f; }
#include "names.h"
static const char *saved(const char *name, int bytes) {
    static char info[0x160]; uint64_t r[32] = {0}; memset(info, 0, sizeof info); r[19] = (uint64_t)(uintptr_t)info;
    for (int at = 4; at <= 0xc4; at += 0x60) snprintf(info + at, 0x60, "%.*s", bytes, name);
    gate(r); assert(!strcmp(info + 4, info + 0x64) && !strcmp(info + 4, info + 0xc4)); return info + 4;
}
int main(void) {
    const char *manager = "ผู้จัดการ\xe2\x80\x8bทีม";   // the Thai for "Manager" with its break mark, 39 bytes
    assert(strlen(manager) == 39);
    for (int cut = 28; cut <= 32; cut++) assert(!strcmp(saved(manager, cut), "ผู้จัดการ"));
    assert(!strcmp(saved(manager, 33), "ผู้จัดการ\xe2\x80\x8bท") && !strcmp(saved(manager, 64), manager));
    for (int cut = 0; cut <= 39; cut++) assert(strlen(saved(manager, cut)) % 3 == 0);
    assert(!strcmp(saved("Manager", 31), "Manager") && !strcmp(saved("Müller", 2), "M") && !strcmp(saved("Müller", 3), "Mü") && !strcmp(saved("", 31), "") && !strcmp(saved("\x80\x80", 31), ""));
    puts("names from a save: ok"); return 0;
}

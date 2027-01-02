// Where the submit thread spends its time, in the log: crowd scenes cost it several times the instructions of a menu and nothing else says in which function.
// One second in every ten, each 2 ms, the thread is stopped for the few µs it takes to read its program counter, and only while it is inside a submission.
// Nothing that can take a lock runs while it is stopped. Addresses are offsets in the app's program, for code without a name
#pragma once
#include <unistd.h>
#include <pthread.h>
#include <dlfcn.h>
#include <mach/mach.h>
enum { WH_N = 600, WH_TOP = 8 };
static _Atomic mach_port_t g_wh_port; static _Atomic int g_wh_in;
static int wh_cmp(const void *a, const void *b) { uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b; return x < y ? -1 : x > y; }
static void *wh_main(void *u) {
    (void)u; pthread_setname_np("dm-where"); static uint64_t pc[WH_N];
    Dl_info me = {0}; dladdr((void *)wh_main, &me);
    for (;;) {
        sleep(9); int n = 0;
        for (int i = 0; i < 500 && n < WH_N; i++) {
            usleep(2000); mach_port_t p = atomic_load(&g_wh_port);
            if (!p || !atomic_load(&g_wh_in) || thread_suspend(p) != KERN_SUCCESS) continue;
            arm_thread_state64_t st; mach_msg_type_number_t c = ARM_THREAD_STATE64_COUNT;
            int ok = atomic_load(&g_wh_in) && thread_get_state(p, ARM_THREAD_STATE64, (thread_state_t)&st, &c) == KERN_SUCCESS;
            thread_resume(p);
            if (ok) pc[n++] = (uint64_t)__darwin_arm_thread_state64_get_pc(st) & ~63ull;   // code of one 64-byte line counts as one place
        }
        if (n < 20) continue;
        qsort(pc, (size_t)n, sizeof *pc, wh_cmp);
        uint64_t top[WH_TOP] = {0}; int cnt[WH_TOP] = {0};
        for (int i = 0, j; i < n; i = j) { for (j = i; j < n && pc[j] == pc[i]; j++) {} int k = WH_TOP;
            while (k > 0 && cnt[k - 1] < j - i) k--;
            if (k < WH_TOP) { for (int m = WH_TOP - 1; m > k; m--) { top[m] = top[m - 1]; cnt[m] = cnt[m - 1]; } top[k] = pc[i]; cnt[k] = j - i; } }
        char line[1000]; size_t o = 0;
        for (int k = 0; k < WH_TOP && cnt[k] && o < sizeof line - 200; k++) { Dl_info d = {0}; dladdr((void *)top[k], &d);
            const char *f = d.dli_fname ? strrchr(d.dli_fname, '/') : NULL; int own = d.dli_fbase && d.dli_fbase == me.dli_fbase;
            o += (size_t)snprintf(line + o, sizeof line - o, " %.0f%% %.40s %s+%#llx;", 100.0 * cnt[k] / n, d.dli_sname ? d.dli_sname : "?", own ? "app" : f ? f + 1 : "?", (unsigned long long)(top[k] - (uint64_t)d.dli_fbase)); }
        MLOG("submit thread, where (%d readings):%s", n, line);
    }
    return NULL;
}
static void wh_begin(void) {
    static pthread_t last; static int started;
    if (!started || !pthread_equal(last, pthread_self())) { last = pthread_self(); atomic_store(&g_wh_port, pthread_mach_thread_np(last)); }
    if (!started) { started = 1; pthread_t t; if (!pthread_create(&t, NULL, wh_main, NULL)) pthread_detach(t); }
    atomic_store(&g_wh_in, 1);
}
static void wh_end(void) { atomic_store(&g_wh_in, 0); }

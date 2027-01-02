// The guest's memory in files, cut down from nxnative's hle_svc.c (MIT, Copyright (c) 2026 seedds; see LICENSE-nxnative). Included by hle_svc.c.
// iOS ends an app by its phys_footprint, which counts every anonymous page the game has touched. Pages of a file mapped shared stay out of it, and the kernel can write them out when it needs the
// room. The files are sparse, unlinked as soon as they are made (nothing is left behind after a crash) and mapped at the same addresses. The cost is disk: up to what the game has touched.
// DM_GUEST_FILE=1 / 0 forces them on / off; unset, they are on when the game's memory pool and half of it again (for the host's own memory) do not fit the room iOS gives the app.
// Any failure leaves the guest in anonymous memory, as before, with a [RED] line.
#include <fcntl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/param.h>
#include <mach/mach.h>
#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#include <os/proc.h>
#endif
#define GF_CHUNK ((size_t)1 << 30)       // a file each: the stall when the system flushes a file grows with its size
#define GF_STOP_FREE ((double)(1ull << 30))   // the game is stopped before the disk has less than this left
#define GF_START_FREE (2.5 * (1ull << 30))    // and needs this much to start in files (Launcher.swift lowDisk says so first). The files are sparse: FIFA 23 takes 0.6-0.8 GB of its 3.2 GB pool.
                                              // It was the whole pool and 2 GB more: an iPhone 11 with less fell back to anonymous memory and was ended by iOS while a match loaded
static int g_gf[8], g_gf_n; static size_t g_gf_size; static uint8_t *g_gf_base; static size_t g_heap_seen;
int dm_guest_file_active(void) { return g_gf_n != 0; }
static int guest_file_wanted(const char *e, uint64_t pool, uint64_t room) { return e && *e ? atoi(e) > 0 : room && pool + pool / 2 > room; }
static double guest_file_free(int fd) { struct statfs fs; return fstatfs(fd, &fs) ? -1 : (double)fs.f_bavail * fs.f_bsize; }
static int guest_file_enough(double avail) { return avail < 0 || avail >= GF_START_FREE; }   // below 0: unknown
static int guest_file_open(const char *path) {
    unlink(path);   // left by a dead process with the same number
#if TARGET_OS_IPHONE
    int fd = open_dprotected_np(path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 3, 0, 0600);   // class C: still readable and writable when the phone locks
    if (fd < 0) fd = open(path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd >= 0) { int c = fcntl(fd, F_GETPROTECTIONCLASS); if (c != 3 && c != 4) { close(fd); unlink(path); errno = EACCES; return -1; } }
    return fd;
#else
    return open(path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
#endif
}
// Every 10 s: what the files take on disk, the footprint and the room left; the game is stopped before the disk is full, when its memory could not be written out any more
static void *guest_file_thread(void *arg) {
    (void)arg; const double G = 1073741824.0;
    for (;;) {
        sleep(10);
        double held = 0, avail = guest_file_free(g_gf[0]); struct stat st;
        for (int i = 0; i < g_gf_n; i++) if (!fstat(g_gf[i], &st)) held += st.st_blocks * 512.0;
        task_vm_info_data_t vi; mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
        if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vi, &n) != KERN_SUCCESS) memset(&vi, 0, sizeof vi);
        LOG("[mem] guest files: %.2f GB on disk, %.1f GB free there; footprint %.2f GB, file pages in memory %.2f GB", held / G, avail / G, vi.phys_footprint / G, vi.external / G);
        if (avail >= 0 && avail < GF_STOP_FREE) { LOG("[RED] [mem] guest files: %.1f GB free on the disk, stopping the game before it is full", avail / G); _exit(87); }
    }
    return NULL;
}
static void guest_file_init(uint8_t *base, size_t size, uint64_t pool) {
    const double G = 1073741824.0; const char *e = getenv("DM_GUEST_FILE"), *d = getenv("DM_GUEST_FILE_DIR"); uint64_t room = 0;
#if TARGET_OS_IPHONE
    room = os_proc_available_memory();
#endif
    int want = guest_file_wanted(e, pool, room);
    LOG("[mem] guest memory: pool %.2f GB, room to the memory limit %.2f GB, DM_GUEST_FILE %s: %s", pool / G, room / G, e && *e ? e : "unset", want ? "in files" : "anonymous");
    if (!want) return;
    char dir[900], path[1024]; int n = (int)((size + GF_CHUNK - 1) / GF_CHUNK), made = 0; const char *why = NULL;
    if (d && *d) snprintf(dir, sizeof dir, "%s", d); else if (!confstr(_CS_DARWIN_USER_TEMP_DIR, dir, sizeof dir)) why = "no temporary folder";
    if (n > (int)(sizeof g_gf / sizeof *g_gf)) why = "the block is too large";
    for (int k = 0; !why && k < n; k++) {
        snprintf(path, sizeof path, "%s/guest-%d-%d.mem", dir, (int)getpid(), k);
        if ((g_gf[k] = guest_file_open(path)) < 0) { why = "a file could not be made"; break; }
        made++;
        if (unlink(path)) why = "a file could not be unlinked";
        else if (!k && !guest_file_enough(guest_file_free(g_gf[0]))) why = "the disk has too little room";
    }
    int mapped = 0;
    for (int k = 0; !why && k < n; k++) {
        size_t at = (size_t)k * GF_CHUNK, sz = size - at < GF_CHUNK ? size - at : GF_CHUNK;
        if (ftruncate(g_gf[k], (off_t)sz)) why = "a file could not be sized";
        else if (mmap(base + at, sz, PROT_NONE, MAP_SHARED | MAP_FIXED, g_gf[k], 0) != base + at) why = "a file could not be mapped";
        else mapped = 1;
    }
    if (why) {
        LOG("[RED] [mem] guest memory: anonymous after all: %s (errno %d)", why, errno);
        for (int k = 0; k < made; k++) close(g_gf[k]);
        if (mapped && mmap(base, size, PROT_NONE, MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0) != base) die("guest memory: anonymous pages could not be mapped back, errno %d", errno);
        return;
    }
    g_gf_base = base; g_gf_size = size; g_gf_n = n;
    LOG("[mem] guest memory: %d files, %.1f GB free on their disk", n, guest_file_free(g_gf[0]) / G);
    pthread_t th; if (!pthread_create(&th, NULL, guest_file_thread, NULL)) pthread_detach(th);
}
// Memory the game gives back ([lo, hi), whole host pages): its blocks go back to the disk. A page the GPU still holds keeps its bytes, hence guest_file_zero when the heap grows back over it
static void guest_file_punch(uint8_t *lo, uint8_t *hi) {
    while (g_gf_n && lo < hi) {
        size_t off = (size_t)(lo - g_gf_base), k = off / GF_CHUNK, in = off % GF_CHUNK, end = (k + 1) * GF_CHUNK < g_gf_size ? (k + 1) * GF_CHUNK : g_gf_size;
        size_t len = (size_t)(hi - lo) < end - off ? (size_t)(hi - lo) : end - off;
        fpunchhole_t ph = {0}; ph.fp_offset = (off_t)in; ph.fp_length = (off_t)len;
        if (fcntl(g_gf[k], F_PUNCHHOLE, &ph)) { static int once; if (!once++) LOG("[RED] [mem] guest files: F_PUNCHHOLE failed (errno %d)", errno); }
        lo += len;
    }
}
// A range opened again reads 0; pages that already do are not written to, which would make them dirty
static void guest_file_zero(uint8_t *a, size_t n) {
    if (!g_gf_n) return;
    for (uint8_t *e = a + n; a < e; a += 4096) { static const uint8_t zero[4096]; if (memcmp(a, zero, 4096)) memset(a, 0, 4096); }
}

// Tests guest_file.h on a Mac: the pages stay out of the footprint, read back, survive as a Metal no-copy buffer, and read 0 once given back.
// Build: clang -fobjc-arc test.m -framework Foundation -framework Metal; run with DM_GUEST_FILE=1
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <errno.h>
#include <pthread.h>
#include <sys/mman.h>
#define LOG(...) (fprintf(stderr, __VA_ARGS__), fputc('\n', stderr))
#define die(...) (LOG(__VA_ARGS__), exit(1))
#include "guest_file.h"
static double footprint(void) { task_vm_info_data_t vi; mach_msg_type_number_t n = TASK_VM_INFO_COUNT; task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vi, &n); return vi.phys_footprint / 1048576.0; }
static int bad; static void check(const char *what, int ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); bad |= !ok; }
int main(void) { @autoreleasepool {
    const size_t M = 1 << 20, size = 5ull << 30, n = 300 * M;
    check("3 GB free on the disk is enough, 2 GB is not", guest_file_enough(3.0 * (1ull << 30)) && !guest_file_enough(2.0 * (1ull << 30)));
    check("a 3.21 GB pool goes in files with 4 GB of room, not with 6 or an unknown limit", guest_file_wanted(NULL, 3285ull << 20, 4ull << 30) && !guest_file_wanted(NULL, 3285ull << 20, 6ull << 30) && !guest_file_wanted(NULL, 3285ull << 20, 0));
    uint8_t *b = mmap(NULL, size, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0), *a = b + GF_CHUNK - n / 2;   // across two files
    guest_file_init(b, size, 256 * M); check("the files are in use", dm_guest_file_active() && g_gf_n == 5);
    check("mprotect opens them", !mprotect(a, n, PROT_READ | PROT_WRITE) && !a[0] && !a[n - 1]);
    double f0 = footprint(); for (size_t i = 0; i < n; i += 4096) *(uint64_t *)(a + i) = i + 1; double f1 = footprint();
    printf("     footprint %.0f MB, then %.0f MB with %zu MB written\n", f0, f1, n / M); check("written pages stay out of the footprint", f1 - f0 < 30);
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if (dev) {
        check("they can be wired", !mlock(a, n));
        id<MTLBuffer> g = [dev newBufferWithBytesNoCopy:a length:n options:MTLResourceStorageModeShared deallocator:nil], o = [dev newBufferWithLength:n options:MTLResourceStorageModeShared];
        munlock(a, n); check("one Metal buffer covers two files", g != nil);
        id<MTLCommandBuffer> cb = [[dev newCommandQueue] commandBuffer]; id<MTLBlitCommandEncoder> e = [cb blitCommandEncoder];
        [e copyFromBuffer:g sourceOffset:0 toBuffer:o destinationOffset:0 size:n]; [e fillBuffer:g range:NSMakeRange(0, 4 * M) value:7]; [e endEncoding]; [cb commit]; [cb waitUntilCompleted];
        int same = !cb.error; for (size_t i = 0; same && i < n; i += 4096) same = *(uint64_t *)((uint8_t *)o.contents + i) == i + 1;
        check("the GPU reads them", same); check("and writes them", a[0] == 7 && a[4 * M - 1] == 7);
    } else puts("     no Metal device");
    guest_file_punch(a, a + n); guest_file_zero(a, n);
    int zero = 1; for (size_t i = 0; zero && i < n; i += 4096) zero = !*(uint64_t *)(a + i); check("memory given back reads 0", zero);
    *(uint64_t *)a = 5; check("and can be written again", *(uint64_t *)a == 5);
    return bad;
} }

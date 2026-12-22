/* Windows x64 CUDA Driver API, one primary inference stream. The host ring
 * stays valid even on a CUDA failure, so CPU fallback needs no recomputation. */
#include "k31_cuda.h"
#include "k3.h"
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <omp.h>

typedef unsigned long long DevicePtr;
static int (*Init)(unsigned);
static int (*DeviceGet)(int *, int);
static int (*Primary)(void **, int);
static int (*SetContext)(void *);
static int (*Release)(int);
static int (*MemInfo)(size_t *, size_t *);
static int (*Alloc)(DevicePtr *, size_t);
static int (*Free)(DevicePtr);
static int (*Upload)(DevicePtr, const void *, size_t);
static int (*Download)(void *, DevicePtr, size_t);
static int (*Load)(void **, const void *);
static int (*Unload)(void *);
static int (*Function)(void **, void *, const char *);
static int (*Launch)(void *, unsigned, unsigned, unsigned, unsigned, unsigned,
                     unsigned, unsigned, void *, void **, void **);
static const unsigned char ptx[] = {
#include "k31_ptx.inc"
};

enum { MAX_ROWS = 163840, MAX_LAYERS = 93 };
typedef struct {
    DevicePtr ptr;
    size_t size;
} Cached;
static struct {
    const void *owner;
    int device, disabled;
    void *ctx, *module, *kernel;
    DevicePtr input, output;
    size_t budget, used, hits, calls;
    Cached layers[MAX_LAYERS], active;
    uintptr_t host;
} gpu;
static SRWLOCK lock = SRWLOCK_INIT;

K31CudaStats k31_cuda_stats(const void *owner)
{
    K31CudaStats stats = {0};
    AcquireSRWLockShared(&lock);
    if (owner && owner == gpu.owner)
        stats = (K31CudaStats){gpu.used, gpu.hits, gpu.calls, gpu.disabled};
    ReleaseSRWLockShared(&lock);
    return stats;
}

void k31_cuda_stop(const void *owner)
{
    /* Only after joining the reader thread. */
    if (!owner || gpu.owner != owner) return;
    fprintf(stderr, "CUDA: %.2f GB cached, %zu layer restores, %zu GEMV\n",
            gpu.used / 1e9, gpu.hits, gpu.calls);
    if (gpu.ctx) {
        SetContext(gpu.ctx);
        for (int i = 0; i < MAX_LAYERS; ++i)
            if (gpu.layers[i].ptr) Free(gpu.layers[i].ptr);
        if (gpu.input) Free(gpu.input);
        if (gpu.output) Free(gpu.output);
        if (gpu.module) Unload(gpu.module);
        Release(gpu.device);
    }
    memset(&gpu, 0, sizeof gpu);
}

int k31_cuda_start(const void *owner, size_t limit)
{
    if (!owner || gpu.owner) return 0;
    static HMODULE driver;
    if (!driver) driver = LoadLibraryExW(L"nvcuda.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!driver) return 0;
/* Windows x64 exports use a single calling convention. Copy the address into
 * our typed slot and fail before any calls if this driver lacks the export. */
#define API(f, name) do { \
        FARPROC symbol = GetProcAddress(driver, "cu" name); \
        if (!symbol || sizeof symbol != sizeof f) return 0; \
        memcpy(&f, &symbol, sizeof f); \
    } while (0)
    API(Init,"Init");
    API(DeviceGet,"DeviceGet");
    API(Primary,"DevicePrimaryCtxRetain");
    API(SetContext,"CtxSetCurrent");
    API(Release,"DevicePrimaryCtxRelease_v2");
    API(MemInfo,"MemGetInfo_v2");
    API(Alloc,"MemAlloc_v2");
    API(Free,"MemFree_v2");
    API(Upload,"MemcpyHtoD_v2");
    API(Download,"MemcpyDtoH_v2");
    API(Load,"ModuleLoadData");
    API(Unload,"ModuleUnload");
    API(Function,"ModuleGetFunction");
    API(Launch,"LaunchKernel");
#undef API
    gpu.owner = owner;
    size_t available, total;
    const size_t reserve = 1536ULL << 20;
    if (Init(0) || DeviceGet(&gpu.device, 0) || Primary(&gpu.ctx, gpu.device) ||
        SetContext(gpu.ctx) || Load(&gpu.module, ptx) ||
        Function(&gpu.kernel, gpu.module, "k31_bf16") ||
        Alloc(&gpu.input, MAX_ROWS * sizeof(float)) ||
        Alloc(&gpu.output, MAX_ROWS * sizeof(float)) ||
        MemInfo(&available, &total) || available <= reserve) {
        k31_cuda_stop(owner);
        return 0;
    }
    gpu.budget = available - reserve;
    if (gpu.budget > limit) gpu.budget = limit;
    fprintf(stderr, "CUDA sm_86: %.2f GB available, cache limit %.2f GB\n",
            available / 1e9, gpu.budget / 1e9);
    return 1;
}

/* Called by either the prefetcher or the main reader. Serialize driver calls
 * so a failed copy can never expose a half-loaded cache entry. */
int k31_cuda_restore(const void *owner, int layer, void *data, size_t bytes)
{
    if (gpu.owner != owner || (unsigned)layer >= MAX_LAYERS) return 0;
    AcquireSRWLockExclusive(&lock);
    Cached entry = gpu.layers[layer];
    int ok = 0;
    if (!gpu.disabled && entry.ptr && entry.size == bytes) {
        if (SetContext(gpu.ctx) || Download(data, entry.ptr, bytes)) {
            gpu.disabled = 1;
            fprintf(stderr, "CUDA restore failed, using disk and CPU\n");
        } else {
            ++gpu.hits;
            ok = 1;
        }
    }
    ReleaseSRWLockExclusive(&lock);
    return ok;
}

void k31_cuda_bind(const void *owner, int layer, const void *data, size_t bytes, int pinned)
{
    gpu.active = (Cached){0};
    if (owner != gpu.owner || pinned || (unsigned)layer >= MAX_LAYERS) return;
    AcquireSRWLockExclusive(&lock);
    Cached *entry = &gpu.layers[layer];
    if (!gpu.disabled && !entry->ptr && bytes && bytes <= gpu.budget - gpu.used) {
        DevicePtr ptr = 0;
        if (Alloc(&ptr, bytes) || Upload(ptr, data, bytes)) {
            if (ptr) Free(ptr);
            gpu.budget = gpu.used;
            fprintf(stderr, "CUDA cache full, remaining layers on CPU\n");
        } else {
            *entry = (Cached){ptr, bytes};
            gpu.used += bytes;
        }
    }
    if (!gpu.disabled && entry->size == bytes) {
        gpu.host = (uintptr_t)data;
        gpu.active = *entry;
    }
    ReleaseSRWLockExclusive(&lock);
}

int k31_cuda_multiply(float *out, const float *input, const uint16_t *weights, int n, int rows)
{
    if (!gpu.active.ptr || n <= 0 || rows <= 0 || n % 16 || n > MAX_ROWS || rows > MAX_ROWS)
        return 0;
    size_t offset = (uintptr_t)weights - gpu.host;
    size_t length = (size_t)n * rows * sizeof *weights;
    if (offset > gpu.active.size || length > gpu.active.size - offset) return 0;
    DevicePtr matrix = gpu.active.ptr + offset;
    void *params[] = {&gpu.output, &gpu.input, &matrix, &n, &rows};
    AcquireSRWLockExclusive(&lock);
    int ok = !gpu.disabled && !Upload(gpu.input, input, n * sizeof *input) &&
        !Launch(gpu.kernel, (rows + 15) / 16, 1, 1, 256, 1, 1, 0, NULL, params, NULL) &&
        !Download(out, gpu.output, rows * sizeof *out);
    if (ok) ++gpu.calls;
    else {
        fprintf(stderr, "CUDA GEMV failed, switching to CPU\n");
        gpu.disabled = 1;
        gpu.active = (Cached){0};
    }
    ReleaseSRWLockExclusive(&lock);
    return ok;
}

int k31_cuda_test(void)
{
    const int n = 7168, rows = 12288;
    size_t bytes = (size_t)n * rows * sizeof(uint16_t);
    uint16_t *w = malloc(bytes);
    float *x = malloc(n * sizeof(float)), *cpu = malloc(rows * sizeof(float));
    float *cuda = malloc(rows * sizeof(float));
    int owner = 1, rc = 1;
    if (!w || !x || !cpu || !cuda || !k31_cuda_start(&owner, 512ULL << 20)) goto done;
    unsigned seed = 13;
    for (size_t i = 0; i < bytes / 2; ++i) {
        seed = seed * 1664525u + 1013904223u;
        w[i] = (uint16_t)(0x3800u + (seed >> 21) + ((seed & 1024u) << 5));
    }
    for (int i = 0; i < n; ++i) x[i] = ((i * 263 % 557) - 278) / 299.f;
    omp_set_num_threads(12);
    double t = omp_get_wtime();
    for (int i = 0; i < 5; ++i) k3_matmul_bf16(cpu, x, w, n, rows);
    double cpu_ms = (omp_get_wtime() - t) * 200;
    k31_cuda_bind(&owner, 3, w, bytes, 0);
    memset(w, 0, bytes);
    if (!k31_cuda_restore(&owner, 3, w, bytes)) goto done;
    t = omp_get_wtime();
    for (int i = 0; i < 5; ++i) k3_matmul_bf16(cuda, x, w, n, rows);
    double gpu_ms = (omp_get_wtime() - t) * 200;
    if (gpu.calls != 5 || memcmp(cpu, cuda, rows * sizeof(float))) goto done;
    k31_cuda_bind(&owner, 4, w, bytes, 1);
    k3_matmul_bf16(cuda, x, w, n, rows);
    if (gpu.calls != 5 || memcmp(cpu, cuda, rows * sizeof(float))) goto done;
    printf("PASS BF16 12288 x 7168: CPU %.3f ms, resident CUDA %.3f ms, 12288 bitwise matches\n", cpu_ms, gpu_ms);
    rc = 0;
done:
    k31_cuda_stop(&owner);
    free(w); free(x); free(cpu); free(cuda);
    return rc;
}

/* Stable per-layer KV addresses for Windows x64 chat. Reserve address space
 * once. Only the rows up to capacity consume Windows commit charge. */
#ifndef K31_PAGES_H
#define K31_PAGES_H
#if defined(_WIN64)
#include <windows.h>
#include <stdint.h>
#include "k3.h"

typedef struct {
    float *base;
    size_t row[2], stride[2], page;
    int layers, capacity;
} K31Pages;

static size_t k31_committed(const K31Pages *p, int part, int count)
{
    size_t bytes = (size_t)count * p->row[part] * sizeof(float);
    return (bytes + p->page - 1) / p->page * p->page;
}

static float *k31_page_ptr(const K31Pages *p, int part, int layer)
{
    size_t start = part ? p->stride[0] * p->layers : 0;
    return p->base + start + p->stride[part] * layer;
}

static void k31_pages_free(K31Pages *p)
{
    if (p->base) VirtualFree(p->base, 0, MEM_RELEASE);
    *p = (K31Pages){0};
}

static int k31_pages_init(K31Pages *p, int layers, size_t kv, size_t rp)
{
    SYSTEM_INFO sys;
    GetSystemInfo(&sys);
    if (layers < 1 || !kv || !rp || !sys.dwPageSize) return 0;
    *p = (K31Pages){.layers=layers, .row={kv, rp}, .page=sys.dwPageSize};
    const size_t limit = K3_MAX_PROMPT + K3_MAX_GEN;
    for (int i = 0; i < 2; ++i) {
        if (p->row[i] > (SIZE_MAX / layers / 2 - p->page) / sizeof(float) / limit)
            return 0;
        p->stride[i] = k31_committed(p, i, (int)limit) / sizeof(float);
    }
    size_t bytes = (p->stride[0] + p->stride[1]) * sizeof(float) * layers;
    p->base = VirtualAlloc(NULL, bytes, MEM_RESERVE, PAGE_READWRITE);
    return p->base != NULL;
}

static size_t k31_pages_bytes(const K31Pages *p, int count)
{
    return (k31_committed(p, 0, count) + k31_committed(p, 1, count)) * p->layers;
}

/* A failed growth leaves the prefix intact. The caller ends the session and
 * releases the reservation, including any partially committed new pages. */
static int k31_pages_resize(K31Pages *p, int count)
{
    if (!p->base || count < 0 || count > K3_MAX_PROMPT + K3_MAX_GEN) return 0;
    for (int part = 0; part < 2; part++) {
        size_t from = k31_committed(p, part, p->capacity);
        size_t to = k31_committed(p, part, count);
        if (from == to) continue;
        for (int i = 0; i < p->layers; i++) {
            unsigned char *addr = (unsigned char *)k31_page_ptr(p, part, i);
            if (to > from) {
                if (!VirtualAlloc(addr + from, to - from, MEM_COMMIT, PAGE_READWRITE)) return 0;
            } else if (!VirtualFree(addr + to, from - to, MEM_DECOMMIT)) return 0;
        }
    }
    p->capacity = count;
    return 1;
}
#endif
#endif

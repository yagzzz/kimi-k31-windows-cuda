#pragma once
#include <stdint.h>
#include <stddef.h>
typedef struct {
    size_t bytes, restores, calls;
    int disabled;
} K31CudaStats;
K31CudaStats k31_cuda_stats(const void *owner);
int k31_cuda_start(const void *owner, size_t limit);
void k31_cuda_stop(const void *owner);
void k31_cuda_bind(const void *owner, int layer, const void *data, size_t bytes, int pinned);
int k31_cuda_restore(const void *owner, int layer, void *data, size_t bytes);
int k31_cuda_multiply(float *out, const float *input, const uint16_t *weights, int n, int rows);
int k31_cuda_test(void);

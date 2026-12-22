// One 16-lane group per row. Match the CPU's double-precision reduction tree.
extern "C" __global__ void k31_bf16(float *y, const float *x,
                                    const unsigned short *w, int n, int rows)
{
    int row = (blockIdx.x * blockDim.x + threadIdx.x) / 16;
    int lane = threadIdx.x & 15;
    double sum = 0;
    if (row < rows) {
        for (int i = lane; i < n; i += 16) {
            float a = __uint_as_float((unsigned)w[(long long)row * n + i] << 16);
            sum = __fma_rn((double)a, (double)x[i], sum);
        }
    }
    sum += __shfl_down_sync(0xffffffff, sum, 4, 16);
    sum += __shfl_down_sync(0xffffffff, sum, 8, 16);
    sum += __shfl_down_sync(0xffffffff, sum, 1, 16);
    sum += __shfl_down_sync(0xffffffff, sum, 2, 16);
    if (row < rows && lane == 0) y[row] = (float)sum;
}

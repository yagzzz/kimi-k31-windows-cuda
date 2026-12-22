/* Separate test executable only. Capture the real model scores before
 * substituting a valid XTML suffix so random weights can drive three turns.
 * Never linked into the user executable. */
#include "k3_sampler.h"
#include <math.h>
#include <stdio.h>

int __wrap_k3_sampler_next(K3Sampler *s, const float *logits, int n, int greedy, int *tok)
{
    (void)s; (void)greedy;
    static int step = 0;
    /* OK, </response>, </message>, EOM with the official vocabulary. */
    static const int suffix[] = {8145, 163588, 12092, 163589, 163588, 2778, 163589, 163586};
    if (n != 163840) return -1;
    for (int i = 0; i < n; ++i) if (!isfinite(logits[i])) return -1;
    FILE *f = fopen("turns.bin", step ? "ab" : "wb");
    if (!f) return -1;
    size_t count = fwrite(logits, sizeof(float), n, f);
    if (fclose(f) || count != (size_t)n) return -1;
    *tok = suffix[step++ % 8];
    return 0;
}

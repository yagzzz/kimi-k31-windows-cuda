/* Kimi K3.1 Pro lightning indexer. Keys follow the unrotated part of each
 * attention cache row. The same selection is shared by all attention heads. */
typedef struct { float score; int pos; } K31Rank;

static int k31_compare(const void *left, const void *right)
{
    const K31Rank *a = left, *b = right;
    if (a->score > b->score) return -1;
    if (a->score < b->score) return 1;
    return a->pos - b->pos;
}

static void k31_key(float *key, const float *x, const K3MlaW *w, int hidden)
{
    k3_mmw(key, x, w->index_k, w->wdt, hidden, 128);
    double mean = 0, variance = 0;
    for (int i = 0; i < 128; ++i) mean += key[i];
    mean /= 128;
    for (int i = 0; i < 128; ++i) {
        double delta = key[i] - mean;
        variance += delta * delta;
    }
    double inv = 1.0 / sqrt(variance / 128 + 1e-5);
    for (int i = 0; i < 128; ++i)
        key[i] = (float)((key[i] - mean) * inv) * w->index_norm[i] + w->index_bias[i];
}

static void k31_select(unsigned char *mask, K31Rank *rank, const float *keys,
                       int count, const float *latent, const float *x,
                       const K3Cfg *c, const K3MlaW *w)
{
    float query[32 * 128], weight[32];
    k3_mmw(query, latent, w->index_q, w->wdt, c->q_lora, 32 * 128);
    k3_mmw(weight, x, w->index_proj, w->wdt, c->hidden, 32);
#ifdef _OPENMP
#pragma omp parallel for schedule(static)
#endif
    for (int s = 0; s < count; ++s) {
        const float *key = keys + (size_t)s * k3_rp_width(c);
        double score = 0;
        for (int h = 0; h < 32; ++h) {
            double dot = 0;
            for (int i = 0; i < 128; ++i)
                dot += (double)query[h * 128 + i] * key[i];
            if (dot > 0) score += dot * weight[h] / 64.0;
        }
        rank[s] = (K31Rank){(float)score, s};
    }
    qsort(rank, (size_t)count, sizeof *rank, k31_compare);
    memset(mask, 0, (size_t)count);
    for (int i = 0; i < c->dsa_topk; ++i) mask[rank[i].pos] = 1;
}

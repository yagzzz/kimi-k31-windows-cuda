#include "k3.h"
#include "k3_cfg.h"
#include "k3_load.h"
#include "k3_trunk.h"
#include "k31_cuda.h"
#include "k31_pages.h"
#include <assert.h>
#include <math.h>
#include <omp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The queries look along the positive first axis. The indexer must choose
 * the two positive keys and exclude the negative one, even at decode. */
static void test_selection(void)
{
    K3Cfg c = {.hidden=2,.q_lora=1,.kv_lora=2,.qk_nope=1,.qk_rope=1,
               .v_head=1,.n_heads=1,.rms_eps=1e-5f,.dsa_topk=2};
    float one[2] = {1,1}, zero[2] = {0}, kv_a[6] = {1,0,0,1,0,0};
    float kv_b[4] = {0,0,1,0}, ka[256] = {1,0}, norm[128], bias[128] = {0};
    float query[4096] = {1}, proj[64] = {0,1}, qa[2] = {0,1};
    for (int i = 0; i < 128; i++) norm[i] = 1;
    K3MlaW w = {.q_a=qa,.q_b=zero,.kv_a=kv_a,.kv_b=kv_b,.o=one,
                .q_a_norm=one,.kv_a_norm=one,.index_q=query,.index_k=ka,
                .index_proj=proj,.index_norm=norm,.index_bias=bias};
    float x[6] = {1,1,-1,1,1,1}, whole[6], inc[6], kv[6], rp[3 * 129];
    float *scratch = calloc(k3_mla_scratch(&c, 3), sizeof(float));
    assert(scratch);
    k3_mla(whole, x, &w, &c, 3, scratch);
    for (int i = 0; i < 3; i++)
        k3_mla_cached(inc+2*i, x+2*i, &w, &c, 1, scratch, kv, rp, i, 3);
    assert(fabsf(whole[2]) < 1e-6f && fabsf(whole[4] - 1.f) < 1e-4f);
    assert(!memcmp(whole, inc, sizeof inc));
    free(scratch);
    c.dsa_topk = 2048;
    float *long_kv = calloc(2049 * 2, sizeof(float));
    float *long_rp = calloc(2049 * 129, sizeof(float));
    scratch = calloc(k3_mla_scratch_cached(&c, 1, 2049, 1), sizeof(float));
    assert(long_kv && long_rp && scratch);
    for (int i = 0; i < 2048; i++) {
        long_rp[i * 129 + 1] = i ? 1 : -1;
        long_kv[i * 2 + 1] = i ? 1 : -100000;
    }
    k3_mla_cached(inc, x, &w, &c, 1, scratch, long_kv, long_rp, 2048, 2049);
    assert(fabsf(inc[0] - 1.f) < 1e-4f);
    free(long_kv); free(long_rp); free(scratch);
    puts("PASS DSA selection, causal prefill and incremental decode");
}

/* Optional input: a safetensors subset of layer 3, including expert zero.
 * Compare separate CPU binding with the actual ring and CUDA path. */
static void real_slice(const char *config, const char *dir)
{
    K3Cfg c;
    int fa[128];
    assert(k3_cfg_load_file(&c, fa, 128, config) && c.dsa_topk == 2048);
    K3St st;
    assert(k3_st_open(&st, dir) == 0);
    K3LayerBind cpu, gpu;
    assert(k3_bind_layer(&st, &c, 3, &cpu) == 0);
    K3ExpertRef expert;
    assert(!k3_expert_ref(&st, 3, 0, &expert));
    assert(!k3_expert_check_shape(&expert, c.latent, c.moe_inter));
    unsigned char *packed = malloc(expert.nbytes);
    assert(packed && k3_expert_load(&st, &expert, packed) == expert.nbytes);
    float *x = malloc(3 * c.hidden * sizeof(float));
    float *a = malloc(3 * c.hidden * sizeof(float));
    float *b = malloc(3 * c.hidden * sizeof(float));
    float *scratch = malloc(k3_layer_scratch(&c, 3) * sizeof(float));
    assert(x && a && b && scratch);
    for (int i = 0; i < 3 * c.hidden; ++i) x[i] = (float)sin(i * .37);
    k3_matmul_mxfp4(a, x, packed + expert.m[0].p_off, packed + expert.m[0].s_off,
                    c.latent, c.moe_inter, 32);
    double norm = 0;
    for (int i = 0; i < c.moe_inter; i++) norm += a[i] * a[i];
    assert(isfinite(norm) && norm > 0);
    free(packed);
    c.dsa_topk = 2; /* force sparse selection at position 3 */
    k3_mla(a, x, &cpu.mla, &c, 3, scratch);
    K3St slice = st;
    slice.t = calloc(st.nt + 3, sizeof *slice.t);
    assert(slice.t);
    memcpy(slice.t, st.t, st.nt * sizeof *st.t);
    char names[3][64];
    for (int i = 0; i < 3; ++i) {
        snprintf(names[i], sizeof names[i], "language_model.model.layers.%d.placeholder", i);
        slice.t[slice.nt++] = (K3Tensor){.name=names[i],.dtype=K3_DT_U8,.nbytes=1};
    }
    c.n_layers = 4;
    K3Trunk tr;
    assert(!k31_open_shards(&tr, &slice, &c, 900000000, 1));
    assert(tr.pin_of[3] < 0 && k31_cuda_start(&tr, 1000000000));
    assert(!k3_trunk_bind(&tr, &c, 3, &gpu));
    k3_mla(b, x, &gpu.mla, &c, 3, scratch);
    assert(!memcmp(a, b, 3 * c.hidden * sizeof(float)));
    for (int i = 0; i < 3 * c.hidden; i++) assert(isfinite(b[i]));
    printf("PASS layer 3 attention, %d bitwise matches, MXFP4 squared norm %.6f\n", c.hidden * 3, norm);
    k3_trunk_close(&tr);
    k3_bind_free(&cpu);
    k3_st_close(&st);
    free(slice.t); free(scratch); free(x); free(a); free(b);
}

/* Validate the bindings and every routed expert without loading tensor data. */
static int check_layout(const char *config, const char *dir)
{
    K3Cfg c;
    int fa[128];
    K3St st;
    if (!k3_cfg_load_file(&c, fa, 128, config)) {
        fprintf(stderr, "Cannot read K3.1 configuration from %s\n", config);
        return 2;
    }
    if (c.dsa_topk != 2048 || c.n_layers != 93 || c.n_experts != 896) {
        fprintf(stderr, "%s: expected K3.1 Pro with 93 layers, 896 experts and DSA top-k 2048. "
                "Found %d layers, %d experts and top-k %d.\n",
                config, c.n_layers, c.n_experts, c.dsa_topk);
        return 2;
    }
    if (k3_st_open(&st, dir) != 0) {
        fprintf(stderr, "Cannot read safetensors headers in %s. Check files and permissions.\n", dir);
        return 2;
    }
    if (st.nshard != 96) {
        fprintf(stderr, "Expected 96 K3.1 weight shards in %s, found %d.\n", dir, st.nshard);
        goto invalid;
    }
    int count = 0;
    int64_t total = 0, expert_bytes = 0;
    for (int l = 0; l < c.n_layers; ++l) {
        int64_t bytes = k3_bind_layer_bytes(&st, &c, l);
        if (bytes <= 0) {
            fprintf(stderr, "Missing or invalid weights in layer %d.\n", l);
            goto invalid;
        }
        total += bytes;
        if (k3_is_dense(&c, l)) continue;
        for (int e = 0; e < c.n_experts; ++e) {
            K3ExpertRef ref;
            if (k3_expert_ref(&st, l, e, &ref) != 0 ||
                k3_expert_check_shape(&ref, c.latent, c.moe_inter) != 0) {
                fprintf(stderr, "Invalid expert tensor in layer %d, expert %d.\n", l, e);
                goto invalid;
            }
            expert_bytes += ref.nbytes;
            ++count;
        }
    }
    if (count != 82432) {
        fprintf(stderr, "Expected 82432 routed experts, found %d.\n", count);
        goto invalid;
    }
    K3Trunk tr;
    if (k31_open_shards(&tr, &st, &c, 2500000000LL, 1) != 0) {
        fprintf(stderr, "Could not open the K3.1 weight stream. Check SSD access and available RAM.\n");
        goto invalid;
    }
    printf("PASS %d headers, %d tensors, %d layers (%.3f GB bound), %d experts (%.3f GB)\n",
           st.nshard, st.nt, c.n_layers, total / 1e9, count, expert_bytes / 1e9);
    k3_trunk_close(&tr);
    k3_st_close(&st);
    return 0;
invalid:
    k3_st_close(&st);
    return 2;
}

#ifdef _WIN64
static void test_windows_kv(int before, int after)
{
    K31Pages p = {0};
    assert(k31_pages_init(&p, 24, 96 * 256, 64 + 128));
    assert(k31_pages_resize(&p, before));
    assert(!k31_pages_resize(&p, K3_MAX_PROMPT + K3_MAX_GEN + 1));
    assert(p.capacity == before);
    size_t previous = k31_pages_bytes(&p, before);
    float *first = p.base;
    for (int part = 0; part < 2; ++part)
        for (int layer = 0; layer < 24; ++layer) {
            float *row = k31_page_ptr(&p, part, layer);
            for (int i = 0; i < before; i++)
                row[(i+1)*p.row[part]-1] = (float)(part * 1000000 + layer * 10000 + i);
        }
    assert(k31_pages_resize(&p, after) && p.base == first);
    MEMORY_BASIC_INFORMATION info;
    size_t total = 0;
    for (int part = 0; part < 2; ++part)
        for (int layer = 0; layer < 24; ++layer) {
            float *row = k31_page_ptr(&p, part, layer);
            assert(VirtualQuery(row, &info, sizeof info) && info.State == MEM_COMMIT);
            total += info.RegionSize;
            for (int i = 0; i < before; i++)
                assert(row[(i+1)*p.row[part]-1] == (float)(part * 1000000 + layer * 10000 + i));
            row[after*p.row[part]-1] = 9;
        }
    assert(total == k31_pages_bytes(&p, after));
    assert(k31_pages_resize(&p, 0));
    assert(VirtualQuery(first, &info, sizeof info) && info.State == MEM_RESERVE);
    assert(k31_pages_resize(&p, after));
    for (int part = 0; part < 2; ++part)
        for (int layer = 0; layer < 24; ++layer)
            assert(k31_page_ptr(&p, part, layer)[after*p.row[part]-1] == 0);
    k31_pages_free(&p);
    assert(!p.base);
    printf("PASS Windows KV %d -> %d positions, %.2f MB initial, %.2f MB additional, 24 layers intact\n",
           before, after, previous / 1e6, (total - previous) / 1e6);
}
#endif

int main(int argc, char **argv)
{
    omp_set_num_threads(12);
    if (argc == 4 && !strcmp(argv[3], "--layout")) return check_layout(argv[1], argv[2]);
    test_selection();
#ifdef _WIN64
    if (argc == 2 && !strcmp(argv[1], "--kv-stress")) {
        test_windows_kv(768, 896);
        return 0;
    }
    test_windows_kv(13, 37);
#endif
    if (argc == 3) real_slice(argv[1], argv[2]);
    else if (argc != 1) return 2;
    return 0;
}

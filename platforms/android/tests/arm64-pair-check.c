// SPDX-License-Identifier: MIT
// Host-only checks against this decoder's pinned ggml objects. Run on baseline
// AArch64 NEON. Do not compile this file into the Android library.
#include "ggml-cpu.h"
#include "quants.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern __typeof__(ggml_vec_dot_q5_1_q8_1) vey_q5_pair;
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Failure at line %d\n", __LINE__); exit(1); } } while (0)

static uint32_t seed = 35;
static uint32_t next(void) {
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    return seed;
}

static uint16_t half_value(void) {
    // Finite FP16 patterns including negative values, zeros and subnormals.
    const uint32_t sign = next() & 0x8000u;
    return (uint16_t)(sign | (next() % 0x7c00u));
}

static void weights(block_q5_1 * x) {
    x->d = half_value();
    x->m = half_value();
    for (int i = 0; i < 4; ++i) x->qh[i] = (uint8_t) next();
    for (int i = 0; i < 16; ++i) x->qs[i] = (uint8_t) next();
}

static int blocks_test(void) {
    const int sizes[] = {1, 2, 3, 4, 8, 10, 11, 12, 16, 24, 32, 47, 48, 64};
    int compared = 0;
    for (size_t j = 0; j < sizeof(sizes)/sizeof(*sizes); ++j) {
        for (int k = 0; k < 1024; ++k) {
            const int nb = sizes[j], sx = nb + k%3, sy = nb + k%5;
            block_q5_1 x[140];
            block_q8_1 y[140];
            for (int i = 0; i < 2*nb; ++i) {
                block_q5_1 * a = x + i%nb + (i/nb)*sx;
                block_q8_1 * b = y + i%nb + (i/nb)*sy;
                weights(a);
                b->d = half_value();
                b->s = half_value();
                for (int q = 0; q < 32; ++q) b->qs[q] = (int8_t) next();
                if (k < 32) {
                    const uint32_t flag = (uint32_t) 1 << k;
                    memcpy(a->qh, &flag, sizeof(flag));
                } else if (k < 34) {
                    memset(a->qh, 0xff, sizeof(a->qh));
                    memset(a->qs, 0xff, sizeof(a->qs));
                    memset(b->qs, k == 32 ? 0x80 : 0x7f, sizeof(b->qs));
                }
            }
            for (int nrc = 1; nrc <= 2; ++nrc) {
                float ref[48], got[48];
                memset(ref, 0x5a, sizeof(ref));
                memcpy(got, ref, sizeof(got));
                const size_t bs = nrc == 1 ? 0 : k%2 == 0 ? 16 : 19;
                for (int c = 0; c < nrc; ++c) {
                    for (int r = 0; r < nrc; ++r) {
                        ggml_vec_dot_q5_1_q8_1(nb*32, ref+1+c*bs+r, 0, x+r*sx, 0, y+c*sy, 0, 1);
                        ++compared;
                    }
                }
                vey_q5_pair(nb*32, got+1, bs, x, sx*sizeof(*x), y, sy*sizeof(*y), nrc);
                if (memcmp(ref, got, sizeof(ref))) {
                    fprintf(stderr, "Direct mismatch at blocks=%d trial=%d nrc=%d\n", nb, k, nrc);
                    exit(1);
                }
            }
        }
    }
    return compared;
}

static int matrix_test(int n, int rows, int cols, int batches, int workers) {
    struct ggml_context * ctx = ggml_init((struct ggml_init_params) { .mem_size = 4*1024*1024 });
    CHECK(ctx != NULL);
    struct ggml_tensor * x = ggml_new_tensor_4d(ctx, GGML_TYPE_Q5_1, n, rows, 1, 1);
    struct ggml_tensor * y = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, n, cols, batches, 1);
    struct ggml_tensor * out = ggml_mul_mat(ctx, x, y);
    for (int i = 0; i < rows*n/32; ++i) weights((block_q5_1 *) x->data + i);
    for (int i = 0; i < n*cols*batches; ++i) {
        ((float *) y->data)[i] = ((int)(next()%65536)-32768)/4096.0f;
    }
    struct ggml_cgraph * graph = ggml_new_graph_custom(ctx, 32, false);
    ggml_build_forward_expand(graph, out);
    CHECK(ggml_graph_compute_with_ctx(ctx, graph, workers) == GGML_STATUS_SUCCESS);
    for (int c = 0; c < cols*batches; ++c) {
        block_q8_1 converted[48];
        CHECK(n <= 1536);
        quantize_row_q8_1((const float *) y->data + c*n, converted, n);
        for (int r = 0; r < rows; ++r) {
            float ref;
            ggml_vec_dot_q5_1_q8_1(n, &ref, 0, (char *) x->data + r*x->nb[1], 0, converted, 0, 1);
            if (memcmp(&ref, (float *) out->data + c*rows+r, sizeof(ref))) {
                fprintf(stderr, "Graph mismatch at n=%d rows=%d cols=%d batches=%d workers=%d row=%d column=%d\n",
                        n, rows, cols, batches, workers, r, c);
                exit(1);
            }
        }
    }
    ggml_free(ctx);
    return rows*cols*batches;
}

int main(void) {
    ggml_cpu_init();
    const struct ggml_type_traits_cpu * t = ggml_get_type_traits_cpu(GGML_TYPE_Q5_1);
    CHECK(t->vec_dot == vey_q5_pair && t->vec_dot_type == GGML_TYPE_Q8_1 && t->nrows == 2);
    int vectors = blocks_test(), cells = 0, graphs = 0;
    const int dims[][4] = {
        {32,2,2,1}, {64,2,2,1}, {96,16,16,1}, {128,18,14,3},
        {384,17,6,1}, {384,32,1,1}, {384,32,3,1}, {384,32,1500,1},
        {384,384,32,1}, {384,1536,4,1}, {1536,384,8,1}, {1536,33,17,2},
        {384,64,88,2}, {384,34,66,1}, {384,46,14,3}, {384,16,30,1}
    };
    for (int threads = 1; threads <= 2; ++threads) {
        for (size_t i = 0; i < sizeof(dims)/sizeof(*dims); ++i) {
            cells += matrix_test(dims[i][0], dims[i][1], dims[i][2], dims[i][3], threads);
            ++graphs;
        }
    }
    printf("direct_results=%d graph_results=%d graphs=%d mismatches=0\n", vectors, cells, graphs);
    return 0;
}

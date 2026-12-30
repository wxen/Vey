// SPDX-License-Identifier: MIT
// Keep this specialization local to the pinned, baseline Arm64 CPU decoder.
// Only integer partial sums are reordered. Each output follows the same
// lane grouping and floating point operation order as the original kernel.
#include "quants.h"
#include "simd-mappings.h"
#include <string.h>

#if !defined(__aarch64__) || !defined(__ARM_NEON) || defined(__ARM_BIG_ENDIAN) || defined(__ARM_FEATURE_DOTPROD)
#error Requires baseline little-endian AArch64
#endif

_Static_assert(QK5_1 == 32 && QK8_1 == 32, "Check quantization block widths");
_Static_assert(offsetof(block_q5_1, qh) == 4 && offsetof(block_q8_1, qs) == 4, "Check block headers");

typedef struct {
    int8x16_t a, b;
} vey_pair;

static inline vey_pair vey_expand(const block_q5_1 * x) {
    // Expand each nibble pair with the matching bit from the four flag bytes.
    const uint8x16_t bits = {1,2,4,8,16,32,64,128,1,2,4,8,16,32,64,128};
    const uint8x16_t read_lo = {0,0,0,0,0,0,0,0,1,1,1,1,1,1,1,1};
    const uint8x16_t read_hi = {2,2,2,2,2,2,2,2,3,3,3,3,3,3,3,3};
    uint32_t high;
    memcpy(&high, x->qh, sizeof(high));
    const uint8x16_t flags = vreinterpretq_u8_u32(vdupq_n_u32(high));
    const uint8x16_t a = vtstq_u8(vqtbl1q_u8(flags, read_lo), bits);
    const uint8x16_t b = vtstq_u8(vqtbl1q_u8(flags, read_hi), bits);
    const uint8x16_t packed = vld1q_u8(x->qs);
    const uint8x16_t low = vandq_u8(packed, vdupq_n_u8(15));
    const int8x16_t lo = vreinterpretq_s8_u8(vorrq_u8(low, vandq_u8(a, vdupq_n_u8(16))));
    const int8x16_t hi = vreinterpretq_s8_u8(vorrq_u8(vshrq_n_u8(packed, 4), vandq_u8(b, vdupq_n_u8(16))));
    return (vey_pair){lo,hi};
}

static inline float32x4_t vey_dot_block(vey_pair w, const block_q8_1 * y) {
    const int8x16_t u = vld1q_s8(y->qs);
    const int8x16_t v = vld1q_s8(y->qs+16);
    // The original non-DOTPROD kernel combines lanes j and j+8, then
    // adjacent pairs. The 16-bit subtotal is bounded by 4*31*128=15872.
    int16x8_t p = vmull_s8(vget_low_s8(w.a),vget_low_s8(u));
    int16x8_t q = vmull_s8(vget_low_s8(w.b),vget_low_s8(v));
    p = vmlal_high_s8(p,w.a,u);
    q = vmlal_high_s8(q,w.b,v);
    return vcvtq_f32_s32(vpaddlq_s16(vaddq_s16(p,q)));
}

static inline float32x4_t vey_meta(const void * a, const void * b) {
    // Each header contains two little-endian FP16 fields, scale then offset.
    uint32_t v[2];
    memcpy(v,a,4);
    memcpy(v+1,b,4);
    return vcvt_f32_f16(vreinterpret_f16_u32(vld1_u32(v)));
}

static inline float32x4_t vey_reduce(const float32x4_t s[4]) {
    return vpaddq_f32(vpaddq_f32(s[0],s[1]),vpaddq_f32(s[2],s[3]));
}

void vey_q5_pair(int n, float * restrict out, size_t bs, const void * restrict vx,
                 size_t bx, const void * restrict vy, size_t by, int nrc) {
    // GGML passes byte strides for x/y and a float stride for the output.
    // Use the pinned implementation for single outputs and odd block counts.
    if (nrc == 1) {
        ggml_vec_dot_q5_1_q8_1(n,out,bs,vx,bx,vy,by,1);
        return;
    }
    GGML_ASSERT(nrc == 2);
    if (n <= 0 || n % 64 != 0) {
        for (int col=0;col<nrc;++col) for(int row=0;row<nrc;++row) {
            ggml_vec_dot_q5_1_q8_1(n,out+row+col*bs,0,
                (const char*)vx+row*bx,0,(const char*)vy+col*by,0,1);
        }
        return;
    }
    const block_q5_1 * x0 = vx;
    const block_q5_1 * x1 = (const block_q5_1 *)((const char *)vx+bx);
    const block_q8_1 * y0 = vy;
    const block_q8_1 * y1 = (const block_q8_1 *)((const char *)vy+by);
    // Two independent sums for even and odd blocks. Output lanes are in
    // column order, (x0,y0), (x1,y0), (x0,y1), (x1,y1).
    float32x4_t s[2][4]={0}, m[2]={0};
    for (int k=0; k<n/QK5_1; k+=2) {
        for (int t=0; t<2; ++t) {
            const int i=k+t;
            const float32x4_t x=vey_meta(x0+i,x1+i);
            const float32x4_t y=vey_meta(y0+i,y1+i);
            const float32x4_t scale=vmulq_f32(vuzp1q_f32(x,x),vtrn1q_f32(y,y));
            m[t]=vmlaq_f32(m[t],vuzp2q_f32(x,x),vtrn2q_f32(y,y));
            const vey_pair a=vey_expand(x0+i), b=vey_expand(x1+i);
            s[t][0]=vmlaq_laneq_f32(s[t][0],vey_dot_block(a,y0+i),scale,0);
            s[t][1]=vmlaq_laneq_f32(s[t][1],vey_dot_block(b,y0+i),scale,1);
            s[t][2]=vmlaq_laneq_f32(s[t][2],vey_dot_block(a,y1+i),scale,2);
            s[t][3]=vmlaq_laneq_f32(s[t][3],vey_dot_block(b,y1+i),scale,3);
        }
    }
    float32x4_t result=vaddq_f32(vaddq_f32(vaddq_f32(vey_reduce(s[0]),vey_reduce(s[1])),m[0]),m[1]);
    vst1_f32(out,vget_low_f32(result));
    vst1_f32(out+bs,vget_high_f32(result));
}

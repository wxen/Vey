// SPDX-License-Identifier: MIT
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct Mem {
    uint64_t rss;
    uint64_t footprint;
    uint64_t live;
    uint64_t peakRSS;
    uint64_t peakPhysical;
    uint64_t peakLive;
    uint64_t samples;
} Mem;
Mem nowMem(void);
void beginSampler(void);
void endSampler(void);
void drainPressure(void);
#ifdef __cplusplus
}
#endif

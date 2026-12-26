// SPDX-License-Identifier: MIT
#include "Stats.h"
#include <algorithm>
#include <atomic>
#include <cassert>
#include <chrono>
#include <libproc.h>
#include <mach/mach.h>
#include <malloc/malloc.h>
#include <sys/resource.h>
#include <thread>
#include <unistd.h>
namespace {
std::atomic<bool> active{false};
std::atomic<uint64_t> peakRSS{0}, peakPhysical{0}, peakLive{0}, samples{0};
std::thread worker;
uint64_t peak(std::atomic<uint64_t> &m, uint64_t v) {
    uint64_t old = m.load();
    while (v > old && !m.compare_exchange_weak(old, v)) {
    }
    return std::max(v, old);
}
} // namespace
extern "C" Mem nowMem(void) {
    rusage_info_v4 x{};
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&x) != 0)
        std::abort();
    malloc_statistics_t m{};
    malloc_zone_statistics(nullptr, &m);
    return {x.ri_resident_size,
            x.ri_phys_footprint,
            m.size_in_use,
            peak(peakRSS, x.ri_resident_size),
            peak(peakPhysical, x.ri_phys_footprint),
            peak(peakLive, m.size_in_use),
            ++samples};
}
extern "C" void beginSampler(void) {
    assert(!active.exchange(true));
    nowMem();
    worker = std::thread([] {
        while (active) {
            std::this_thread::sleep_for(std::chrono::milliseconds(6));
            nowMem();
        }
    });
}
extern "C" void endSampler(void) {
    active = false;
    if (worker.joinable())
        worker.join();
}
extern "C" void drainPressure(void) { malloc_zone_pressure_relief(nullptr, 0); }

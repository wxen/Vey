// SPDX-License-Identifier: MIT
// Measure the real SDK, including parsing, serialization and release. The host
// process, terminal I/O, model transport and the synthetic generator are excluded.
#include <vey/agents.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <sys/resource.h>
#include <vector>

using Clock = std::chrono::steady_clock;

static long long cpuMicros(const rusage &sample) {
    return 1000000LL * (sample.ru_utime.tv_sec + sample.ru_stime.tv_sec)
           + sample.ru_utime.tv_usec + sample.ru_stime.tv_usec;
}

int main(int argc,char **argv) {
    const int repeats = argc == 2 ? std::atoi(argv[1]) : 1;
    if (repeats < 1 || repeats > 2000) return 2;
    std::string line;
    if(!std::getline(std::cin,line) || line.size() > 9 * 1024 * 1024) return 2;
    const int warmups = repeats == 1 ? 0 : 3;
    for(int i=0;i<warmups;++i){
        char *r = vey_agents(line.c_str());
        if(!r) return 3;
        vey_agents_free(r);
    }
    std::vector<long long> times;
    times.reserve(repeats);
    rusage before{},after{};
    if (getrusage(RUSAGE_SELF,&before)) return 4;
    for(int i=0;i<repeats;++i) {
        const auto start = Clock::now();
        char *ptr = vey_agents(line.c_str());
        if(!ptr) return 3;
        vey_agents_free(ptr);
        times.push_back(std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count());
    }
    if (getrusage(RUSAGE_SELF,&after)) return 4;
    std::sort(times.begin(),times.end());
    auto quantile = [&](double fraction) {
        return times[static_cast<size_t>(std::ceil(repeats*fraction))-1];
    };
    const auto peak = static_cast<long long>(after.ru_maxrss)
#if !defined(__APPLE__)
        * 1024
#endif
        ;
    // Recompute the returned result outside the timed interval.
    auto *answer = vey_agents(line.c_str());
    if(!answer) return 3;
    std::cout << "{\"metrics\":{\"samples\":" << repeats
        << ",\"inputBytes\":" << line.size()
        << ",\"outputBytes\":" << std::strlen(answer)
        << ",\"p50us\":" << quantile(.5)
        << ",\"p95us\":" << quantile(.95)
        << ",\"averageCpuUs\":" << (cpuMicros(after)-cpuMicros(before))/repeats
        << ",\"peakRSS\":" << peak
        << "},\"result\":" << answer << "}\n";
    vey_agents_free(answer);
}

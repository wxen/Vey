// SPDX-License-Identifier: MIT
#pragma once
#include "engine.h"
#include <ctime>

namespace vey::client {

// Format one device-local snapshot. Keep locale-specific numerals and
// zone names out of the model result, including on non-English Windows.
inline Json clockFields(const std::tm& local) {
    constexpr const char* days[]={"Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"};
    if(local.tm_year < -1899 || local.tm_year > 8099 || local.tm_mon<0 || local.tm_mon>11 ||
       local.tm_mday<1 || local.tm_mday>31 || local.tm_wday<0 || local.tm_wday>6 ||
       local.tm_hour<0 || local.tm_hour>23 || local.tm_min<0 || local.tm_min>59 ||
       local.tm_sec<0 || local.tm_sec>60)return nullptr;
    const int year=local.tm_year+1900;
    const auto two=[](int n){return std::string{char('0'+n/10),char('0'+n%10)};};
    return {{"date",two(year/100)+two(year%100)+"-"+two(local.tm_mon+1)+"-"+two(local.tm_mday)},
            {"weekday",days[local.tm_wday]},
            {"time",two(local.tm_hour)+":"+two(local.tm_min)+":"+two(local.tm_sec)}};
}

} // namespace vey::client

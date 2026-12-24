// SPDX-License-Identifier: MIT
#include "vey_catalog.h"
#include "../../platforms/shared/native/catalog.h"

extern "C" int vey_catalog_valid(const uint8_t *buffer, size_t count) {
    if (!buffer || !count || count > vey::catalog::maxBytes) return 0;
    try {
        const std::string_view bytes(reinterpret_cast<const char *>(buffer), count);
        return vey::catalog::parse(bytes).is_array() ? 1 : 0;
    } catch (...) {
        // No C++ exceptions cross the C boundary.
        return 0;
    }
}

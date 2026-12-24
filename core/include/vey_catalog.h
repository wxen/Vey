// SPDX-License-Identifier: MIT
#ifndef VEY_CATALOG_H
#define VEY_CATALOG_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// Returns one for an unambiguous, well-formed Vey profile-1 catalog.
int vey_catalog_valid(const uint8_t *buffer, size_t count);
#ifdef __cplusplus
}
#endif
#endif

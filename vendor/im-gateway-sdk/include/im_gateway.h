/* SPDX-License-Identifier: MIT
 * Local message queue, channel adapters and request plans. No network access.
 * See docs/integration.md for the JSON protocol and lease semantics. */
#ifndef VEY_IM_GATEWAY_H
#define VEY_IM_GATEWAY_H

#if defined(_WIN32) && defined(VEY_IM_SHARED)
#ifdef VEY_IM_BUILD
#define VEY_IM_API __declspec(dllexport)
#else
#define VEY_IM_API __declspec(dllimport)
#endif
#elif defined(__GNUC__) && defined(VEY_IM_SHARED)
#define VEY_IM_API __attribute__((visibility("default")))
#else
#define VEY_IM_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define VEY_IM_API_VERSION 1
typedef struct vey_im vey_im;

/* Supply a private, application-owned SQLite path or ":memory:". Opening an
 * unrelated or newer database fails. A null pointer indicates open failure. */
VEY_IM_API vey_im *vey_im_open(const char *path);

/* UTF-8 JSON. Calls on one handle are serialized. Request plans may contain
 * credentials in headers or a URL and must be kept out of logs and storage. */
VEY_IM_API char *vey_im_call(vey_im *gateway, const char *json);
VEY_IM_API void vey_im_free(char *json);

/* Complete all concurrent calls before closing. NULL is allowed. */
VEY_IM_API void vey_im_close(vey_im *gateway);

#ifdef __cplusplus
}
#endif
#endif

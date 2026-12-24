// SPDX-License-Identifier: MIT
#pragma once
#ifdef __cplusplus
extern "C" {
#endif
typedef struct vey_store vey_store;
/* A handle serializes operations, including batches. Never close a live handle in use. */
vey_store *vey_store_open(const char *path);
char *vey_store_call(vey_store *store,const char *request);
void vey_store_release(char *reply);
void vey_store_close(vey_store *store);
#ifdef __cplusplus
}
#endif

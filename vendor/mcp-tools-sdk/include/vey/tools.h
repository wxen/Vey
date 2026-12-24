#ifndef VEY_TOOLS_H
#define VEY_TOOLS_H
#ifdef __cplusplus
extern "C" {
#endif

/* UTF-8 JSON. The caller frees each returned string with vey_tools_free. */
char *vey_tools(const char *request_json);
void vey_tools_free(char *reply);

/* Keep a single writer per stream. Calls are never executed by this library. */
typedef struct vey_tool_stream vey_tool_stream;
vey_tool_stream *vey_tool_stream_open(const char *options_json);
char *vey_tool_stream_push(vey_tool_stream *stream, const char *event_json);
void vey_tool_stream_close(vey_tool_stream *stream);

#ifdef __cplusplus
}
#endif
#endif

// SPDX-License-Identifier: MIT
#ifndef VEY_REPLY_LINKS_H
#define VEY_REPLY_LINKS_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

// Local display only. Return byte ranges into the *reply*, never addresses
// taken from a tool, and never turn a detected address into a request.
typedef struct {
    size_t offset;
    size_t length;
} vey_reply_link;

static inline int vey_link_punctuation(const uint8_t *p, size_t n) {
    if (n < 3) return 0;
    // Ideographic punctuation and fullwidth punctuation next to CJK text.
    if (p[0] == 0xe3 && p[1] == 0x80)
        return p[2] == 0x81 || p[2] == 0x82 || (p[2] >= 0x88 && p[2] <= 0x91);
    if (p[0] == 0xef && p[1] == 0xbc)
        return p[2] == 0x81 || p[2] == 0x88 || p[2] == 0x89 || p[2] == 0x8c ||
               p[2] == 0x9a || p[2] == 0x9b || p[2] == 0x9f;
    return p[0] == 0xe2 && p[1] == 0x80 && p[2] >= 0x98 && p[2] <= 0x9d;
}

// A bounded subset of bare URLs and Markdown destinations. Do not infer
// equivalence by stripping a query, fragment, port, escape or trailing slash.
// Skip code spans, code fences and link labels (which can name another site).
// An optional omission bit lets the sheet explain a partial list without
// returning skipped addresses or making them eligible for a network request.
static inline size_t vey_reply_link_ranges(const uint8_t *s, size_t n, vey_reply_link *out,
                                           size_t capacity, int *omitted) {
    if (omitted) *omitted = 0;
    if (!s || !out || !capacity || n > 65536) return 0;
    size_t used = 0, ticks = 0;
    int label = 0;
    for (size_t i = 0; i < n; ) {
        if ((used >= capacity || used >= 16) && (!omitted || *omitted)) break;
        if (s[i] == 96 || (s[i] == '~' && n-i >= 3 && s[i+1] == '~' && s[i+2] == '~')) {
            size_t start = i;
            while (i < n && s[i] == s[start]) ++i;
            size_t run = i-start;
            if (s[start] == '~') run += 65536;
            if (!ticks) ticks = run;
            else if (ticks == run) ticks = 0;
            continue;
        }
        if (ticks) { ++i; continue; }
        if (s[i] == '[') label = 1;
        if (s[i] == ']' || s[i] == '\n' || s[i] == '\r') label = 0;
        if (label || n-i < 9 || s[i] != 'h' || memcmp(s+i, "https://", 8) ||
            (i && s[i-1] > 32 && !strchr("(<\"'", s[i-1]) &&
             !(i >= 3 && vey_link_punctuation(s+i-3, 3)))) { ++i; continue; }

        size_t end = i+8;
        for (; end < n; ++end) {
            uint8_t c = s[end];
            if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                  (c >= '0' && c <= '9') || c == '/' || c == '.' || c == '-' ||
                  c == '_' || c == '~')) break;
        }
        const int destination = i >= 2 && s[i-1] == '(' && s[i-2] == ']';
        int closed = destination ? end < n && s[end] == ')' :
            end == n || (s[end] && (s[end] <= 32 || strchr(")>\"'", s[end]))) ||
            vey_link_punctuation(s+end, n-end);
        if (!destination && end < n && s[end] && strchr(",;!", s[end]))
            closed = end+1 == n || s[end+1] <= 32;
        size_t length = end-i;
        if (!destination && length > 8 && s[end-1] == '.') --length;
        if (closed && length > 8 && length <= 512) {
            size_t k = 0;
            while (k < used && (out[k].length != length || memcmp(s+out[k].offset, s+i, length))) ++k;
            if (k == used) {
                if (used >= capacity || used >= 16) {
                    if (omitted) *omitted = 1;
                    break;
                }
                out[used].offset = i;
                out[used++].length = length;
            }
        } else if (omitted && length > 8) {
            *omitted = 1;
        }
        i = end;
    }
    return used;
}
static inline size_t vey_reply_links(const uint8_t *s, size_t n, vey_reply_link *out, size_t capacity) {
    return vey_reply_link_ranges(s, n, out, capacity, NULL);
}
// A result omitted from the answer needs stricter checks before display.
// The caller must also require the platform's public-read eligibility.
static inline int vey_public_result_path(const uint8_t *s, size_t n) {
    if (n <= 8 || n > 512) return 0;
    vey_reply_link entry;
    if (vey_reply_links(s, n, &entry, 1) != 1 || entry.offset || entry.length != n) return 0;
    char word[33];
    size_t size = 0;
    for (size_t i = 8; i <= n; ++i) {
        uint8_t c = i < n ? s[i] : 0;
        if (c >= 'A' && c <= 'Z') c = (uint8_t)(c + 32);
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
            if (size >= 31) return 0;
            word[size++] = (char)c;
        } else if (size) {
            word[size] = 0;
            static const char *const privateWords[] = {
                "user","users","members","member","account","accounts","profile","private","inbox",
                "auth","login","session","settings","password","token","admin","api","key","invite",
                "checkout","share","callback","tracking","redirect","mail","email","personal","uid",
                "intranet","local","internal","localhost","onion","invalid","test"
            };
            for (size_t j = 0; j < sizeof(privateWords) / sizeof(privateWords[0]); ++j)
                if (!strcmp(word, privateWords[j])) return 0;
            size = 0;
        }
    }
    return 1;
}
#endif

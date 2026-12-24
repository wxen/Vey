// SPDX-License-Identifier: MIT
// An optional offline, same-process display conversion for a confirmed zh-Hans
// profile. The caller retains the original UTF-8 bytes and owns both buffers.
#import <Foundation/Foundation.h>
#include <cstddef>
#include <cstring>

extern "C" __attribute__((visibility("default")))
std::size_t vey_simplified_utf8(const char* input, std::size_t count, char* output,
                                std::size_t capacity) noexcept {
    constexpr std::size_t limit = 8192;
    if (!input || !output || !count || !capacity || count > limit || std::memchr(input, 0, count)) return 0;
    @autoreleasepool {
        @try {
            NSString* raw = [[NSString alloc] initWithBytes:input length:count encoding:NSUTF8StringEncoding];
            if (!raw) return 0;
            NSStringTransform name = @"Traditional-Simplified";
            NSString* value = [raw stringByApplyingTransform:name reverse:NO];
            if (!value) {
                NSMutableString* buffer = [raw mutableCopy];
                if (![buffer applyTransform:name reverse:NO range:NSMakeRange(0, buffer.length)
                               updatedRange:nullptr]) return 0;
                value = buffer;
            }
            NSData* encoded = [value dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
            const std::size_t size = encoded.length;
            if (!size || size > capacity || size > limit || std::memchr(encoded.bytes, 0, size)) return 0;
            std::memcpy(output, encoded.bytes, size);
            return size;
        } @catch (NSException*) {
            // Return no data if the system cannot apply the requested transform.
            return 0;
        }
    }
}

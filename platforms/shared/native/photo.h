// SPDX-License-Identifier: MIT
#pragma once
#include "engine.h"
#include <algorithm>
#include <memory>
#include <mutex>
#include <stdexcept>

namespace vey::client::photo {

constexpr size_t maxInput = 12 * 1024 * 1024;
constexpr size_t maxOutput = 2 * 1024 * 1024;
constexpr size_t maxPreview = 128 * 1024;
constexpr size_t maxSide = 1536;
constexpr size_t previewSide = 192;

struct JPEG {
    Bytes pixels;
    size_t width = 0;
    size_t height = 0;
};

inline std::string base64(std::string_view bytes) {
    constexpr auto alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve((bytes.size()+2)/3*4);
    uint32_t value = 0;
    int bits = 0;
    for (unsigned char c : bytes) {
        value = (value << 8) | c;
        bits += 8;
        while (bits >= 6) {
            bits -= 6;
            out += alphabet[(value >> bits) & 63];
        }
    }
    if (bits) out += alphabet[(value << (6-bits)) & 63];
    while (out.size()%4) out += '=';
    return out;
}

// Accept only the bounded, single-scan baseline JPEGs created by our native
// encoders. Rebuild the stream without APP records, comments or trailing data.
// Never use this parser as a substitute for decoding untrusted image files.
inline JPEG strip(const Bytes& encoded, size_t limit, size_t maxDimension) {
    auto require=[](bool condition) {
        if (!condition) throw std::invalid_argument("image");
    };
    require(encoded.size()>=24 && encoded.size()<=limit);
    auto byte=[&](size_t n){return static_cast<unsigned char>(encoded.at(n));};
    auto word=[&](size_t n){return (static_cast<size_t>(byte(n))<<8)|byte(n+1);};
    require(word(0)==0xffd8);
    JPEG clean;
    clean.pixels.reserve(encoded.size());
    clean.pixels.append(encoded,0,2);
    for (size_t i=2;i+4<=encoded.size();) {
        require(byte(i)==0xff);
        unsigned marker=byte(i+1);
        auto size=word(i+2);
        require(size>=2 && size+2<=encoded.size()-i);
        auto end=i+2+size;
        if ((marker>=0xe0 && marker<=0xef) || marker==0xfe) {
            i=end;
            continue;
        }
        require(marker==0xc0 || marker==0xc4 || marker==0xdb || marker==0xdd || marker==0xda);
        if (marker==0xc0) {
            require(!clean.width && size>=11 && byte(i+4)==8);
            clean.height=word(i+5);
            clean.width=word(i+7);
            require(clean.width && clean.height && std::max(clean.width,clean.height)<=maxDimension);
        }
        clean.pixels.append(encoded,i,end-i);
        if (marker==0xda) {
            require(clean.width!=0 && size>=6);
            for (size_t n=end;n+1<encoded.size();n++) {
                if (byte(n)!=0xff) continue;
                unsigned code=byte(++n);
                if (code==0 || (code>=0xd0 && code<=0xd7)) continue;
                require(code==0xd9 && n>end+1);
                clean.pixels.append(encoded,end,n+1-end);
                return clean;
            }
            break;
        }
        i=end;
    }
    throw std::invalid_argument("image");
}

struct Pending {
    std::string token;
    std::string data;
};
inline std::mutex mutex;
inline std::unique_ptr<Pending> attachment;

inline Json stage(const std::string& token,const Bytes& encoded,const Bytes& preview) {
    if (token.empty() || token.size()>64 || token.find_first_not_of(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")!=std::string::npos)
        throw std::invalid_argument("image");
    auto image=strip(encoded,maxOutput,maxSide);
    auto thumb=strip(preview,maxPreview,previewSide);
    auto pending=std::make_unique<Pending>();
    pending->token=token;
    pending->data=base64(image.pixels);
    // Only a small thumbnail and non-sensitive dimensions enter the WebView.
    Json receipt{{"token",token},{"preview",base64(thumb.pixels)},{"width",image.width},
                 {"height",image.height},{"bytes",image.pixels.size()}};
    std::lock_guard<std::mutex> guard(mutex);
    attachment=std::move(pending);
    return receipt;
}

inline std::string take(const std::string& token) {
    std::lock_guard<std::mutex> guard(mutex);
    if (!attachment || attachment->token!=token) return {};
    auto data=std::move(attachment->data);
    attachment.reset();
    return data;
}

inline void discard(const std::string& token = {}) {
    std::lock_guard<std::mutex> guard(mutex);
    if (attachment && (token.empty() || attachment->token==token)) attachment.reset();
}
} // namespace vey::client::photo

// SPDX-License-Identifier: MIT
// A bounded stdin/stdout adapter for AAC recorded by Vey on Apple devices.
// Core Audio reads directly from memory. It receives no path or external URL.
#include <AudioToolbox/AudioToolbox.h>
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <unistd.h>
#include <vector>

namespace {
constexpr std::size_t input_limit = 2 * 1024 * 1024;
using Bytes = std::vector<uint8_t>;

OSStatus read_at(void *context, SInt64 offset, UInt32 count, void *dst, UInt32 *actual) {
    if (!actual || !context || !dst || offset < 0) return kAudio_ParamError;
    const auto& bytes = *static_cast<const Bytes *>(context);
    *actual = 0;
    const auto pos = static_cast<uint64_t>(offset);
    if (pos >= bytes.size()) return noErr;
    *actual = static_cast<UInt32>(std::min<std::size_t>(count, bytes.size() - pos));
    std::memcpy(dst, bytes.data() + pos, *actual);
    return noErr;
}

SInt64 size_of(void *context) {
    return static_cast<SInt64>(static_cast<const Bytes *>(context)->size());
}

struct Source {
    AudioFileID file = nullptr;
    ExtAudioFileRef extended = nullptr;
    ~Source() {
        if (extended) ExtAudioFileDispose(extended);
        if (file) AudioFileClose(file);
    }
};

int convert(std::size_t frame_limit) {
    if (isatty(STDIN_FILENO) || isatty(STDOUT_FILENO)) return 2;
    Bytes data(input_limit + 1);
    const auto count = std::fread(data.data(), 1, data.size(), stdin);
    if (count > input_limit || count < 12 || std::ferror(stdin)) return 2;
    data.resize(count);
    if (std::memcmp(data.data() + 4, "ftyp", 4) != 0) return 2;
    Source source;
    if (AudioFileOpenWithCallbacks(&data, read_at, nullptr, size_of, nullptr, kAudioFileM4AType,
                                   &source.file) != noErr || !source.file) return 2;
    if (ExtAudioFileWrapAudioFileID(source.file, false, &source.extended) != noErr) return 2;
    AudioStreamBasicDescription input{};
    UInt32 length = sizeof(input);
    if (ExtAudioFileGetProperty(source.extended, kExtAudioFileProperty_FileDataFormat, &length, &input) ||
        input.mFormatID != kAudioFormatMPEG4AAC || input.mChannelsPerFrame != 1 ||
        input.mSampleRate != 24000.0) return 2;
    AudioStreamBasicDescription output{};
    output.mSampleRate = 16000;
    output.mFormatID = kAudioFormatLinearPCM;
    output.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
    output.mChannelsPerFrame = output.mFramesPerPacket = 1;
    output.mBitsPerChannel = 16;
    output.mBytesPerPacket = output.mBytesPerFrame = 2;
    if (ExtAudioFileSetProperty(source.extended, kExtAudioFileProperty_ClientDataFormat,
                                sizeof(output), &output)) return 2;
    std::vector<int16_t> decoded;
    std::array<int16_t, 4096> block{};
    while (true) {
        AudioBufferList buffers{};
        buffers.mNumberBuffers = 1;
        buffers.mBuffers[0] = {1, static_cast<UInt32>(sizeof(block)), block.data()};
        UInt32 frames = static_cast<UInt32>(block.size());
        if (ExtAudioFileRead(source.extended, &frames, &buffers) || frames > block.size() ||
            decoded.size() + frames > frame_limit) return 2;
        if (!frames) break;
        decoded.insert(decoded.end(), block.begin(), block.begin() + frames);
    }
    if (decoded.empty()) return 2;
    return std::fwrite(decoded.data(), sizeof(int16_t), decoded.size(), stdout) == decoded.size() ? 0 : 2;
}
} // namespace

int main(int argc, char **argv) {
    // A same-machine recording may span two ordinary recognition windows.
    // No argument keeps the 30-second HTTPS adapter contract.
    const bool local = argc == 2 && std::strcmp(argv[1], "--local-file") == 0;
    if (argc != 1 && !local) return 2;
    try { return convert((local ? 60U : 30U) * 16000U); } catch (...) { return 2; }
}

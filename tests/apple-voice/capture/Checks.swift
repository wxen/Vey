// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
}

private func check(_ condition: Bool, line: Int = #line) throws {
    if !condition { throw Failure(description: "Capture check failed at line \(line)") }
}

private func decoded(_ url: URL, rate: Double, frames: Int) throws -> Data {
    let header = try Data(contentsOf: url).prefix(12)
    try check(header.starts(with: "RIFF".utf8) && header.suffix(4).elementsEqual("WAVE".utf8))
    let audio = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
    let format = audio.fileFormat.streamDescription.pointee
    try check(format.mFormatID == kAudioFormatLinearPCM && format.mBitsPerChannel == 16)
    try check(format.mSampleRate == rate && format.mChannelsPerFrame == 1)
    try check(audio.length == frames)
    let output = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096)!
    var data = Data()
    while data.count < frames * 2 {
        try audio.read(into: output, frameCount: output.frameCapacity)
        try check(output.frameLength > 0)
        data.append(Data(bytes: output.int16ChannelData![0], count: Int(output.frameLength) * 2))
    }
    try check(data.count == frames * 2)
    return data
}

@main
private struct Checks {
    static func stream(_ root: URL) async throws {
        let longer = DictationTake(url: root.appendingPathComponent("multiple-reads.wav"))
        longer.preparePCM(sampleRate: 16_000)
        var expected = Data()
        for index in 0..<61 {
            let packet = Data(repeating: UInt8(index + 1), count: index == 60 ? 1408 : 2560)
            expected.append(packet)
            longer.appendPCM16(packet)
            if index.isMultiple(of: 4) { try await Task.sleep(for: .milliseconds(5)) }
        }
        await longer.finalize()
        try check(!longer.writeFailed)
        let restored = try decoded(longer.url, rate: 16_000, frames: expected.count / 2)
        try check(restored == expected)
        let take = DictationTake(url: root.appendingPathComponent("stream.wav"))
        try check(take.meter.seconds == 0 && !take.writeFailed)
        take.preparePCM(sampleRate: 16_000)
        let silence = Data(repeating: 0, count: 3_200)
        take.appendPCM16(silence)
        try check(take.meter.seconds == 0.1 && take.meter.level == 0 && take.meter.peak == 0)

        // Half-scale steps, an unaligned slice and a single negative full-scale frame.
        var samples = Data(repeating: 0, count: 3_201)
        for index in stride(from: 2, through: 3_200, by: 2) { samples[index] = 0x40 }
        let half = samples.dropFirst()
        take.appendPCM16(half)
        try check((0.89...0.91).contains(take.meter.level))
        let impulse = Data([0, 0x80])
        take.appendPCM16(impulse)
        try check(take.meter.peak == 1)
        take.appendPCM16(silence)
        try check(take.meter.level == 0 && take.meter.peak == 1)
        try check(take.meter.seconds == 4_801.0 / 16_000)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { await take.finalize() } }
        }
        take.appendPCM16(silence)
        await take.finalize()
        try check(!take.writeFailed && take.meter.seconds == 4_801.0 / 16_000)
        let bytes = try decoded(take.url, rate: 16_000, frames: 4_801)
        try check(bytes == silence + half + impulse + silence)
    }

    static func local(_ root: URL) async throws {
        let take = DictationTake(url: root.appendingPathComponent("local.wav"))
        take.preparePCM(sampleRate: 48_000)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
        buffer.frameLength = 4_800
        let samples = buffer.floatChannelData!
        for index in 0..<4_800 {
            samples[0][index] = 0
            samples[1][index] = 0.5
        }
        take.append(buffer, at: AVAudioTime(sampleTime: 12_000, atRate: 48_000))
        try check((0.79...0.81).contains(take.meter.level))
        samples[0][0] = 4
        samples[1][1] = -3
        take.append(buffer, at: AVAudioTime(sampleTime: 16_800, atRate: 48_000))
        try check(take.meter.peak == 1 && take.meter.seconds == 0.2)
        await take.finalize()
        try check(!take.writeFailed)
        let bytes = try decoded(take.url, rate: 48_000, frames: 9_600)
        try check(bytes.prefix(2).elementsEqual([0, 0x20]))
        try check(bytes.dropFirst(9_600).prefix(4).elementsEqual([0xff, 0x7f, 0, 0x80]))

        let interleaved = DictationTake(url: root.appendingPathComponent("interleaved.wav"))
        interleaved.preparePCM(sampleRate: 44_100)
        let integers = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 2, interleaved: true)!
        let packet = AVAudioPCMBuffer(pcmFormat: integers, frameCapacity: 256)!
        packet.frameLength = 256
        for frame in 0..<256 {
            packet.int16ChannelData![0][frame * 2] = -8_192
            packet.int16ChannelData![0][frame * 2 + 1] = 16_384
        }
        interleaved.append(packet)
        await interleaved.finalize()
        try check(!interleaved.writeFailed)
        let mixed = try decoded(interleaved.url, rate: 44_100, frames: 256)
        try check(mixed.prefix(4).elementsEqual([0, 0x10, 0, 0x10]))

        let gap = DictationTake(url: root.appendingPathComponent("gap.wav"))
        gap.preparePCM(sampleRate: 48_000)
        gap.append(buffer, at: AVAudioTime(sampleTime: 0, atRate: 48_000))
        gap.append(buffer, at: AVAudioTime(sampleTime: 9_600, atRate: 48_000))
        await gap.finalize()
        try check(gap.writeFailed)
        _ = try decoded(gap.url, rate: 48_000, frames: 9_600)
    }

    static func failures(_ root: URL) async throws {
        let untouched = DictationTake(url: root.appendingPathComponent("never-started.wav"))
        await untouched.finalize()
        try check(!untouched.writeFailed && !FileManager.default.fileExists(atPath: untouched.url.path))
        for rate in [Double.nan, .infinity, 7_999, 192_001, 16_000.5] {
            let invalid = DictationTake(url: root.appendingPathComponent("invalid.wav"))
            invalid.preparePCM(sampleRate: rate)
            await invalid.finalize()
            try check(invalid.writeFailed && invalid.meter.seconds == 0)
            try check(!FileManager.default.fileExists(atPath: invalid.url.path))
        }
        for count in [3, 32_002] {
            let invalid = DictationTake(url: root.appendingPathComponent("rejected-\(count).wav"))
            invalid.preparePCM(sampleRate: 16_000)
            invalid.appendPCM16(Data(repeating: 0, count: count))
            await invalid.finalize()
            try check(invalid.writeFailed && invalid.meter.seconds == 0)
        }
        let unavailable = DictationTake(url: root.appendingPathComponent("missing/subfolder.wav"))
        unavailable.preparePCM(sampleRate: 16_000)
        unavailable.appendPCM16(Data(repeating: 1, count: 3_200))
        await unavailable.finalize()
        try check(unavailable.writeFailed && unavailable.meter.seconds == 0.1)
        let occupied = DictationTake(url: root.appendingPathComponent("existing.wav"))
        let original = Data("existing".utf8)
        try original.write(to: occupied.url)
        occupied.preparePCM(sampleRate: 16_000)
        await occupied.finalize()
        try check(occupied.writeFailed && (try Data(contentsOf: occupied.url)) == original)
    }

    static func recorder(_ root: URL) async throws {
        let take = DictationTake(url: root.appendingPathComponent("synthetic.m4a"))
        // Encode silence offline. No AVAudioRecorder, AVAudioSession or real input.
        try autoreleasepool {
            let file = try AVAudioFile(
                forWriting: take.url,
                settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 24_000.0, AVNumberOfChannelsKey: 1,
                    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                ])
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 6_000)!
            buffer.frameLength = 6_000
            buffer.floatChannelData![0].update(repeating: 0, count: 6_000)
            try file.write(from: buffer)
        }
        take.beginRecorder()
        take.observeRecorder(seconds: 0.1, averageDB: -30, peakDB: -6)
        try check(take.meter.level == 0.5 && take.meter.peak == 0.9)
        take.observeRecorder(seconds: 0.25, averageDB: -160, peakDB: -120)
        take.observeRecorder(seconds: 0, averageDB: 0, peakDB: 0)
        try check(take.meter.seconds == 0.25 && take.meter.level == 0 && take.meter.peak == 0.9)
        await take.finalize()
        try check(!take.writeFailed)
        try check(try AVAudioFile(forReading: take.url).length > 0)

        let interrupted = DictationTake(url: root.appendingPathComponent("interrupted.m4a"))
        try FileManager.default.copyItem(at: take.url, to: interrupted.url)
        interrupted.beginRecorder()
        interrupted.markIncomplete()
        await interrupted.finalize()
        try check(interrupted.writeFailed && interrupted.meter.seconds > 0)
        try check(interrupted.meter.level == 0 && interrupted.meter.peak == 0)

        let truncated = DictationTake(url: root.appendingPathComponent("truncated.m4a"))
        try FileManager.default.copyItem(at: take.url, to: truncated.url)
        truncated.beginRecorder()
        truncated.observeRecorder(seconds: 3, averageDB: -60, peakDB: -40)
        await truncated.finalize()
        try check(truncated.writeFailed)
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try await stream(root)
        try await local(root)
        try await failures(root)
        try await recorder(root)
        print("Synthetic speech capture, meter, WAV integrity, AAC, bounds and finalization checks passed.")
    }
}

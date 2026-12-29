// SPDX-License-Identifier: MIT
import AVFoundation
import AudioToolbox
import Foundation
import os

/// One press owns one destination. Only the caller can archive or discard it.
/// The tap and the Flux pump each have a single producer, stopped before finalize().
final class DictationTake: @unchecked Sendable {
    // The connection can fail while the microphone is still receiving audio.
    // This lock is separate from the audio writer and meter snapshots.
    enum LiveState: Sendable, Equatable { case connecting, streaming, disconnected }
    private let link = OSAllocatedUnfairLock<LiveState?>(initialState: nil)
    var liveState: LiveState? { link.withLock { $0 } }
    func setLiveState(_ state: LiveState) {
        link.withLock { current in
            if current != .disconnected { current = state }
        }
    }


    struct Meter: Sendable {
        /// Actual input frames / sample rate, or the AAC recorder's current time.
        let seconds: Double
        /// Recent RMS and the highest peak of the take, mapped from −60…0 dBFS to 0…1.
        let level: Double
        let peak: Double
    }

    let url: URL
    init(url: URL) { self.url = url }

    private struct Snapshot: Sendable {
        var meter = Meter(seconds: 0, level: 0, peak: 0)
        var failed = false
    }

    // Readers never contend with audio writes or disk flushes. If the UI is
    // sampling, only this meter refresh can be skipped, never the audio.
    private let published = OSAllocatedUnfairLock(initialState: Snapshot())
    var meter: Meter { published.withLock { $0.meter } }
    var writeFailed: Bool { published.withLock { $0.failed } }

    private let writer = NSLock()
    private var current = Snapshot()
    private var finished = false
    private var file: ExtAudioFileRef?
    private var canWrite = false
    private var mono: AVAudioPCMBuffer?
    private var rate = 0.0
    private var frames: Int64 = 0
    private var nextSample: AVAudioFramePosition?
    private var recording = false

    private func publish() {
        _ = published.withLockIfAvailable { $0 = current }
    }

    private func observe(seconds: Double, averageDB: Double, peakDB: Double) {
        func level(_ db: Double) -> Double {
            db.isFinite ? min(1, max(0, (db + 60) / 60)) : 0
        }
        guard seconds.isFinite, seconds >= current.meter.seconds else { return }
        current.meter = Meter(
            seconds: seconds, level: level(averageDB), peak: max(current.meter.peak, level(peakDB)))
        publish()
    }

    func beginRecorder() {
        writer.withLock {
            guard !finished, rate == 0 else { return }
            recording = true
        }
    }

    func observeRecorder(seconds: Double, averageDB: Float, peakDB: Float) {
        writer.withLock {
            guard !finished, recording, seconds > 0 else { return }
            observe(seconds: seconds, averageDB: Double(averageDB), peakDB: Double(peakDB))
        }
    }

    func markIncomplete() {
        writer.withLock {
            guard !finished else { return }
            current.failed = true
            published.withLock { $0 = current }
        }
    }

    /// Prewarm Audio Toolbox's bounded asynchronous ring before installing the
    /// tap. It copies the borrowed samples and reports overflow to the producer.
    func preparePCM(sampleRate: Double) {
        writer.withLock {
            guard !finished, !recording, rate == 0 else { return }
            guard (8_000...192_000).contains(sampleRate), sampleRate.rounded() == sampleRate,
                let output = AVAudioFormat(
                    commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true),
                let scratch = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(sampleRate))
            else {
                current.failed = true
                publish()
                return
            }
            rate = sampleRate
            mono = scratch
            var description = output.streamDescription.pointee
            guard url.isFileURL, url.pathExtension.lowercased() == "wav",
                ExtAudioFileCreateWithURL(url as CFURL, kAudioFileWAVEType, &description, nil, 0, &file) == noErr,
                let file, ExtAudioFileWriteAsync(file, 0, nil) == noErr
            else {
                current.failed = true
                publish()
                return
            }
            canWrite = true
        }
    }

    /// Keep the engine's sample rate. AVAudioEngine normally supplies Float32,
    /// with separate channels. External inputs may use interleaved integer PCM.
    func append(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime? = nil) {
        guard buffer.frameLength > 0, writer.try() else { return }
        defer { writer.unlock() }
        guard !finished else { return }
        guard let mono, let output = mono.int16ChannelData?[0],
            buffer.frameLength <= mono.frameCapacity, buffer.format.sampleRate == rate,
            (1...32).contains(buffer.format.channelCount), pack(buffer, into: output)
        else {
            current.failed = true
            publish()
            return
        }
        if let time, time.isSampleTimeValid, time.sampleRate == rate {
            // Mark a discontinuity without discarding subsequent good samples.
            if let nextSample, time.sampleTime != nextSample { current.failed = true }
            nextSample = time.sampleTime &+ AVAudioFramePosition(buffer.frameLength)
        } else {
            nextSample = nil
        }
        submit(UnsafeRawBufferPointer(start: output, count: Int(buffer.frameLength) * 2))
    }

    private func pack(_ buffer: AVAudioPCMBuffer, into output: UnsafeMutablePointer<Int16>) -> Bool {
        let channels = Int(buffer.format.channelCount)
        let stride = buffer.stride
        func mix(_ sample: (Int, Int) -> Float) -> Bool {
            for frame in 0..<Int(buffer.frameLength) {
                var value: Float = 0
                for channel in 0..<channels { value += sample(channel, frame * stride) }
                guard value.isFinite else { return false }
                output[frame] = Int16(min(32_767, max(-32_768, value / Float(channels))).rounded())
            }
            return true
        }
        if let samples = buffer.floatChannelData { return mix { samples[$0][$1] * 32_768 } }
        if let samples = buffer.int16ChannelData { return mix { Float(samples[$0][$1]) } }
        if let samples = buffer.int32ChannelData { return mix { Float(samples[$0][$1]) / 65_536 } }
        return false
    }

    /// Flux has already converted this exact packet to little-endian mono PCM16.
    func appendPCM16(_ packet: Data) {
        guard !packet.isEmpty, writer.try() else { return }
        defer { writer.unlock() }
        guard !finished else { return }
        guard rate > 0, packet.count.isMultiple(of: 2), packet.count <= Int(rate) * 2 else {
            current.failed = true
            publish()
            return
        }
        packet.withUnsafeBytes { submit($0) }
    }

    private func submit(_ bytes: UnsafeRawBufferPointer) {
        let count = bytes.count / 2
        var energy = 0.0
        var peak = 0.0
        for index in 0..<count {
            let raw = bytes.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
            let sample = Double(Int16(littleEndian: raw)) / 32_768
            energy += sample * sample
            peak = max(peak, abs(sample))
        }
        frames += Int64(count)
        if let file, canWrite {
            var list = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 1, mDataByteSize: UInt32(bytes.count),
                    mData: UnsafeMutableRawPointer(mutating: bytes.baseAddress)))
            // Stay within the media client's 24 MiB upload limit, including WAV headers.
            if frames * 2 > 24 * 1_048_576 - 65_536 || ExtAudioFileWriteAsync(file, UInt32(count), &list) != noErr {
                current.failed = true
                canWrite = false
            }
        }
        observe(
            seconds: Double(frames) / rate, averageDB: 10 * log10(energy / Double(count)),
            peakDB: 20 * log10(peak))
    }

    /// Dispose drains all queued writes. Verify the resulting frame count too,
    /// since a late disk error can occur after the final asynchronous write.
    func finalize() async {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                writer.withLock {
                    guard !finished else { return }
                    finished = true
                    let created = file != nil || recording
                    if let file {
                        if ExtAudioFileDispose(file) != noErr { current.failed = true }
                        self.file = nil
                    }
                    mono = nil
                    if created {
                        do { try verifyFile() } catch { current.failed = true }
                    }
                    published.withLock { $0 = current }
                }
                done.resume()
            }
        }
    }

    private func verifyFile() throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.synchronize()
        let saved = try AVAudioFile(forReading: url)
        let format = saved.fileFormat.streamDescription.pointee
        guard saved.length > 0, format.mChannelsPerFrame == 1, format.mSampleRate > 0 else {
            current.failed = true
            return
        }
        if recording {
            let duration = Double(saved.length) / format.mSampleRate
            if format.mFormatID != kAudioFormatMPEG4AAC || duration + 0.1 < current.meter.seconds {
                current.failed = true
            }
            // An interruption can stop the recorder before the first meter poll.
            if current.meter.seconds == 0 {
                current.meter = Meter(seconds: duration, level: 0, peak: 0)
            }
        } else if format.mFormatID != kAudioFormatLinearPCM || format.mBitsPerChannel != 16
            || format.mSampleRate != rate || saved.length != frames
        {
            current.failed = true
        }
    }

    deinit {
        if let file { ExtAudioFileDispose(file) }
    }
}

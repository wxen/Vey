// SPDX-License-Identifier: MIT
import Foundation

@MainActor
private final class Press {
    let library: RecordingLibrary
    let mic = Dictation()
    let audio = Audio()
    let socket: Socket
    var reply = [String]()
    var owner: DictationTake?

    init(_ root: URL, _ mode: Socket.Mode) {
        library = RecordingLibrary(root: root.appendingPathComponent(UUID().uuidString, isDirectory: true))
        socket = Socket(mode)
    }

    func begin(hold: Bool = true, limit: Duration = .seconds(55)) async throws -> DictationTake {
        mic.open(
            library: library, mode: "nova", language: "en-US", temporary: false, waitForRelease: hold,
            limit: limit, boundary: nil,
            make: { [self] take in
                owner = take
                return NovaSpeech(route: route(), locale: "en-US", take: take, device: audio, transport: socket)
            }
        ) { [weak self] in self?.reply.append($0) }
        try await eventually { self.mic.recording }
        guard let owner else { throw VeyFault.invalidFile }
        await socket.watch(owner.url)
        try await eventually { await self.socket.attempts == 1 }
        try check(await audio.starts == 1)
        return owner
    }
}

@MainActor
enum ComposerCases {
    private static func newTake(_ root: URL) -> DictationTake {
        DictationTake(url: root.appendingPathComponent(UUID().uuidString + ".wav"))
    }

    private static func invalidSetup(_ root: URL) async throws {
        var missing = route()
        missing.proxyURL = nil
        var bad = route()
        bad.proxyURL = "http://proxy.invalid"
        let invalid = [missing, bad, route(url: "https://other.example"), route(model: "nova-2"), route(key: "")]
        for selected in invalid {
            let take = newTake(root)
            let rig = Rig(selected, take: take)
            try await expectError { try await rig.start() }
            try check(take.liveState == nil)
            try check(await rig.audio.authorizations == 0)
            try check(await rig.socket.attempts == 0)
        }
        let unavailable = DictationTake(url: root.appendingPathComponent("not-a-wav.m4a"))
        let noFile = Rig(take: unavailable)
        try await expectError { try await noFile.start() }
        try check(unavailable.liveState == nil && unavailable.writeFailed)
        try check(await noFile.audio.starts == 0)
        try check(await noFile.socket.attempts == 0)
        for mode in [Audio.Mode.denied, .failed] {
            let take = newTake(root)
            let rig = Rig(take: take, audioMode: mode, socketMode: .stallOpen)
            try await expectError { try await rig.start() }
            try check(take.liveState == nil && take.meter.seconds == 0)
            if mode == .denied { try check(await rig.socket.attempts == 0) }
            try check(await rig.socket.audioWrites == 0)
        }
    }

    private static func delayedOpen(_ root: URL) async throws {
        let press = Press(root, .stallOpen)
        let take = try await press.begin()
        try check(take.liveState == .connecting)
        // 900 ms in small, distinct 20 ms packets. The first words must be
        // retained even when the user releases before the connection opens.
        let packets = (1...45).map { Data(repeating: UInt8($0), count: 640) }
        let bytes = packets.reduce(Data(), +)
        await press.audio.flood(packets)
        try await eventually { take.meter.seconds == 0.9 }
        try await eventually { press.mic.meter.liveState == .connecting }
        try check(await press.socket.audioWrites == 0)
        press.mic.finish()
        let sidecar = take.url.appendingPathExtension("json")
        try await eventually { FileManager.default.fileExists(atPath: sidecar.path) }
        try check(await press.audio.stops == 1)
        try checkWAV(take.url, bytes)
        try check(await press.socket.actions.isEmpty)
        try check(await press.socket.audioWrites == 0)
        await press.socket.resume()
        try await eventually { await press.socket.actions == [closeStream] }
        try check(take.liveState == .streaming)
        try check(await press.socket.published)
        try check(await press.socket.bytes == bytes)
        try check(await press.socket.audioWrites == packets.count)
        try check(await press.socket.earlyWrite == false)
        await press.socket.feed(result("first words", final: true))
        await press.socket.feed(receipt(0.9))
        try await eventually { press.mic.recent != nil }
        try check(press.reply == ["first words"] && press.mic.recoveryMessage == nil)
        try check(await press.socket.attempts == 1)
        try check(await press.socket.closes == 1)

        let cancelled = Press(root, .stallOpen)
        let discarded = try await cancelled.begin(hold: false)
        await cancelled.audio.feed()
        try await eventually { discarded.meter.seconds == 0.1 }
        cancelled.mic.cancel()
        await cancelled.socket.resume()
        await cancelled.socket.feed(result("ignored", final: true))
        try await eventually { await cancelled.socket.closes == 1 }
        try await eventually { !FileManager.default.fileExists(atPath: discarded.url.path) }
        try check(await cancelled.socket.audioWrites == 0)
        try check(await cancelled.socket.actions.isEmpty)
        try check(cancelled.mic.recent == nil && cancelled.reply.isEmpty && cancelled.mic.partial.isEmpty)
    }

    private static func shortPress(_ root: URL) async throws {
        for opened in [false, true] {
            let take = newTake(root)
            let rig = Rig(route(timeout: opened ? 5 : 0.2), take: take, socketMode: .stallOpen)
            try await rig.start()
            try await eventually { await rig.socket.attempts == 1 }
            let sample = Data([0x41, 0x23])
            await rig.audio.feed(sample)
            await rig.source.pauseCapture()
            try checkWAV(take.url, sample)
            let ending = Task { try await rig.source.finish() }
            if opened {
                await rig.socket.resume()
                try await eventually { await rig.socket.actions == [closeStream] }
                try check(await rig.socket.bytes == sample)
                await rig.socket.feed(receipt(1.0 / 16_000))
                try check(try await ending.value == "")
            } else {
                do {
                    _ = try await ending.value
                    throw CheckFailure(description: "Timed-out connection produced a transcript")
                } catch let error as URLError { try check(error.code == .timedOut) }
                try check(take.liveState == .disconnected)
                try check(await rig.socket.audioWrites == 0)
                try check(await rig.socket.actions.isEmpty)
            }
            try check(await rig.socket.attempts == 1)
            try check(!take.writeFailed)
            try await rig.close(failed: !opened)
        }
    }

    private static func refusedProxy(_ root: URL) async throws {
        for held in [true, false] {
            let press = Press(root, .reject)
            let take = try await press.begin(hold: held)
            try await eventually { press.mic.meter.liveState == .disconnected }
            try check(take.liveState == .disconnected)
            try check(press.mic.recording && !press.mic.releasePending && press.mic.failure == nil)
            try check(await press.audio.stops == 0)
            try check(await press.socket.closes == 1)
            let tail = Data([1, 0])
            await press.audio.feed()
            await press.audio.feed(tail)
            press.mic.finish()
            try await eventually { press.mic.recent != nil && press.mic.recoveryMessage != nil }
            try check(press.reply.isEmpty && press.mic.recoveryText.isEmpty)
            try check(press.mic.recent?.partial == false && !take.writeFailed)
            try checkWAV(take.url, pcm + tail)
            try check(await press.socket.attempts == 1)
            try check(await press.socket.audioWrites == 0)
            try check(await press.socket.actions.isEmpty)
            try check(await press.audio.stops == 1)
        }
    }

    private static func radioFailure(_ root: URL) async throws {
        for mode in [Socket.Mode.stallPCM, .stallOpen, .rejectPCM, .lateReply, .normal] {
            let take = newTake(root)
            let rig = Rig(take: take, socketMode: mode)
            try await rig.start()
            try await eventually { await rig.socket.attempts == 1 }
            if mode == .lateReply { try await eventually { await rig.socket.waitingForReply } }
            var bytes = pcm
            await rig.audio.feed()
            if mode != .stallOpen { try await eventually { await rig.socket.audioWrites == 1 } }
            if mode == .stallPCM || mode == .stallOpen {
                try check(take.liveState == .connecting)
                let flood = (1...66).map { Data(repeating: UInt8($0), count: 320) }
                await rig.audio.flood(flood)
                bytes = flood.reduce(bytes, +)
            } else if mode == .normal {
                try await eventually { take.liveState == .streaming }
                await rig.socket.feed(result("draft"))
                try await eventually { rig.words == ["draft"] }
                await rig.socket.disconnect()
            }
            try await eventually { take.liveState == .disconnected }
            try await eventually { await rig.socket.closes == 1 }
            if mode == .lateReply { try await eventually { await rig.socket.returnedLateReply } }
            try check(await rig.audio.stops == 0)
            try check(rig.errors.isEmpty && rig.completions.isEmpty)
            // Even a full relay or an uncooperative late receive must not
            // truncate the local recording or restart the original request.
            let more = Data(repeating: 99, count: 6_400)
            await rig.audio.feed(more)
            bytes.append(more)
            let seconds = Double(bytes.count) / 32_000
            try await eventually { take.meter.seconds == seconds }
            await rig.source.pauseCapture()
            try checkWAV(take.url, bytes)
            try check(!take.writeFailed && take.liveState == .disconnected)
            try await expectError { _ = try await rig.source.finish() }
            try await rig.close(failed: true)
            try check(await rig.socket.actions.isEmpty)
            try check(await rig.socket.attempts == 1)
            try check(await rig.socket.audioWrites == (mode == .stallOpen ? 0 : 1))
            try check(rig.words == (mode == .normal ? ["draft"] : []) && rig.errors.isEmpty)
        }
    }

    private static func interruptions(_ root: URL) async throws {
        for mode in [Socket.Mode.normal, .stallOpen, .reject] {
            let take = newTake(root)
            let rig = Rig(take: take, socketMode: mode)
            try await rig.start()
            if mode == .reject { try await eventually { take.liveState == .disconnected } }
            await rig.audio.feed()
            if mode == .stallOpen { await rig.audio.endUnexpectedly() }
            else { await rig.audio.interrupt() }
            try await eventually { rig.errors.count == 1 }
            try check(!rig.cancelledCallback)
            try await eventually { await rig.audio.stops == 1 }
            try await rig.close(failed: true)
            try checkWAV(take.url, pcm)
            try check(take.writeFailed)
            try check(await rig.socket.actions.isEmpty)
        }
    }

    private static func heldLimit(_ root: URL, realTime: Bool) async throws {
        let press = Press(root, realTime ? .normal : .stallPCM)
        let packets = (1...55).map { Data(repeating: UInt8($0), count: 32_000) }
        // Queue the synthetic input, not the network writes. stop() finishes
        // the input stream and the relay still drains its buffered packets.
        if !realTime { await press.audio.flood(packets) }
        let limit: Duration = realTime ? .seconds(55) : .seconds(1)
        let take = try await press.begin(limit: limit)
        let epoch = ContinuousClock.now
        var bytes = Data()
        for (second, packet) in packets.enumerated() {
            if realTime {
                try await Task.sleep(until: epoch.advanced(by: .seconds(second)), clock: .continuous)
                await press.audio.feed(packet)
            }
            bytes.append(packet)
            let count = bytes.count
            try await eventually { await press.socket.bytes.count == count }
            if !realTime {
                try await eventually { await press.socket.waitingForPCM }
                // Once streaming, keep the second write pending across the
                // capture deadline. A slow sender must not delay input stop.
                if second == 1 {
                    try await eventually { await press.audio.stops == 1 }
                    try check(press.mic.releasePending && press.mic.limited)
                }
                await press.socket.resume()
            }
        }
        try await eventually { press.mic.releasePending }
        try await eventually { await press.audio.stops == 1 }
        try check((await press.audio.elapsed ?? .zero) >= limit)
        try check(await press.socket.audioWrites == packets.count)
        try check(press.mic.limited && press.mic.recording && take.meter.seconds == 55)
        try check(take.liveState == .streaming)
        try check(await press.socket.actions.isEmpty)
        try check(press.reply.isEmpty && press.mic.recent == nil)
        try check(!FileManager.default.fileExists(atPath: take.url.appendingPathExtension("json").path))
        press.mic.finish()
        try await eventually { await press.socket.actions == [closeStream] }
        try checkWAV(take.url, bytes)
        try check(await press.socket.bytes == bytes)
        try check(await press.socket.published)
        await press.socket.feed(result("all words", final: true))
        await press.socket.feed(receipt(55))
        try await eventually { press.mic.recent != nil }
        try check(press.reply == ["all words"] && press.mic.recent?.partial == false)
        try check(await press.audio.stops == 1)
        try check(await press.socket.attempts == 1)
    }

    static func run(_ root: URL) async throws {
        try await invalidSetup(root)
        try await delayedOpen(root)
        try await shortPress(root)
        try await refusedProxy(root)
        try await radioFailure(root)
        try await interruptions(root)
        let realTime = CommandLine.arguments.contains("--long-hold")
        try await heldLimit(root, realTime: realTime)
        print("PASS prompt local capture, ordered handoff, offline retention and 55 s PCM (real time: \(realTime))")
    }
}

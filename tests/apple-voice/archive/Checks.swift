// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

private func expect(_ condition: Bool, line: UInt = #line) {
    if !condition { fatalError("Recording library check failed at line \(line)") }
}

private func rejected(_ operation: @Sendable () async throws -> Void, line: UInt = #line) async {
    do { try await operation() } catch { return }
    fatalError("Unexpected success at line \(line)")
}

private final class Changes: @unchecked Sendable {
    private let lock = NSLock()
    private var events = 0
    var count: Int { lock.withLock { events } }
    func received() { lock.withLock { events += 1 } }
}

@main
enum ArchiveChecks {
    private static var manager: FileManager { FileManager.default }

    // Both containers are encoded directly from a synthetic mono PCM buffer.
    private static func audio(_ url: URL) throws {
        try autoreleasepool {
            let rate = 24_000.0
            let settings: [String: Any] =
                url.pathExtension == "wav"
                ? [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                    AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                ]
                : [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 64_000,
                ]
            let file = try AVAudioFile(forWriting: url, settings: settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 6_000)!
            buffer.frameLength = 6_000
            for frame in 0..<6_000 {
                buffer.floatChannelData![0][frame] = 0.2 * sin(2 * .pi * Float(frame) * 320 / Float(rate))
            }
            try file.write(from: buffer)
        }
    }

    private static func protected(_ url: URL, mode: Int) throws {
        let attributes = try manager.attributesOfItem(atPath: url.path)
        expect((attributes[.posixPermissions] as? NSNumber)?.intValue == mode)
        expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    private static func reserve(_ library: RecordingLibrary, temporary: Bool = false, format: String = "wav")
        async throws -> URL
    {
        let url = try await library.reserve(fileExtension: format, temporary: temporary)
        expect(url.pathExtension == format && !manager.fileExists(atPath: url.path))
        try protected(url.deletingLastPathComponent(), mode: 0o700)
        try audio(url)
        return url
    }

    private static func history(_ root: URL) async throws {
        let library = RecordingLibrary(root: root)
        let changes = Changes()
        let observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("vey.recordingsChanged"), object: nil, queue: nil
        ) { _ in changes.received() }
        defer { NotificationCenter.default.removeObserver(observer) }

        let url = try await reserve(library)
        try protected(root, mode: 0o700)
        let clip = try await library.keep(url, mode: "local", language: "zh-HK", partial: true)
        expect(clip.url == url && clip.id == url.deletingPathExtension().lastPathComponent)
        expect(clip.language == "zh-HK" && clip.mode == "local" && !clip.temporary && clip.partial)
        expect(clip.seconds == 0.25 && clip.bytes > 12_000)
        try protected(url, mode: 0o600)
        try protected(url.appendingPathExtension("json"), mode: 0o600)
        expect(try await library.file(for: clip) == url)
        expect(try await library.keep(url, mode: "flux", language: "auto", partial: false) == clip)
        expect(try await library.recordings() == [clip])
        expect(changes.count == 1)

        let temp = try await reserve(library, temporary: true)
        let second = try await reserve(library, temporary: true)
        expect(temp.deletingLastPathComponent() != url.deletingLastPathComponent())
        let one = try await library.keep(temp, mode: "flux", language: "auto", partial: false)
        let two = try await library.keep(second, mode: "local", language: "en-US", partial: false)
        expect(one.temporary && two.temporary && one.id != two.id)
        expect(try await library.file(for: one) == temp)
        expect(!manager.fileExists(atPath: temp.appendingPathExtension("json").path))
        expect(try await library.recordings() == [clip])
        try await library.discard(temp)
        await rejected { _ = try await library.file(for: one) }
        expect(try await library.file(for: two) == second)
        let unfinished = try await reserve(library, temporary: true)
        let durable = try await reserve(library, format: "m4a")
        try await library.endTemporary()
        expect(!manager.fileExists(atPath: second.path) && !manager.fileExists(atPath: unfinished.path))
        expect(manager.fileExists(atPath: durable.path))
        await rejected { _ = try await library.file(for: two) }
        expect(changes.count == 1)

        let next = try await library.keep(durable, mode: "file", language: "auto", partial: false)
        expect(next.seconds > 0 && next.mode == "file" && !next.partial && next.created > clip.created)
        expect(try await library.file(for: next) == durable)
        expect(try await library.recordings() == [next, clip])
        expect(changes.count == 2)
        let orphan = try await reserve(library)
        let uncommitted = try await reserve(library, temporary: true)
        let privateURL = try await reserve(library, temporary: true)
        _ = try await library.keep(privateURL, mode: "flux", language: "ja-JP", partial: true)

        let reopened = RecordingLibrary(root: root)
        expect(try await reopened.recordings() == [next, clip])
        expect(try await reopened.file(for: next) == next.url)
        expect(try await reopened.keep(url, mode: "local", language: "zh-HK", partial: false) == clip)
        for stale in [orphan, uncommitted, privateURL] { expect(!manager.fileExists(atPath: stale.path)) }
        expect(try await reopened.prune(olderThan: clip.created) == 0)
        expect(changes.count == 2)
        expect(try await reopened.prune(olderThan: next.created) == 1)
        expect(changes.count == 3)
        expect(try await reopened.recordings() == [next])
        await rejected { _ = try await reopened.file(for: clip) }
        expect(!manager.fileExists(atPath: url.path))
        try await reopened.discard(durable)
        try await reopened.discard(durable)
        expect(!manager.fileExists(atPath: durable.path))
        expect(try await reopened.recordings().isEmpty)
        expect(changes.count == 4)
    }

    /// Simulate termination after keep has protected and written its final
    /// metadata but before its rename. A reservation alone is never consent.
    private static func interruptedPublication(_ root: URL) async throws {
        func stage(_ url: URL) throws -> URL {
            let target = root.appendingPathComponent("Pending", isDirectory: true)
                .appendingPathComponent(url.lastPathComponent).appendingPathExtension("pending")
            try manager.moveItem(at: url.appendingPathExtension("json"), to: target)
            return target
        }
        let initial = RecordingLibrary(root: root)
        let first = try await reserve(initial)
        let wav = try await initial.keep(first, mode: "local", language: "zh-CN", partial: true)
        let marker = try stage(first)
        let second = try await reserve(initial, format: "m4a")
        let aac = try await initial.keep(second, mode: "file", language: "en-US", partial: false)
        let secondMarker = try stage(second)
        let abandoned = try await reserve(initial)
        let cancelled = try await reserve(initial)
        try await initial.discard(cancelled)
        let temporary = try await reserve(initial, temporary: true)
        _ = try await initial.keep(temporary, mode: "local", language: "en-US", partial: false)

        let changed = try await reserve(initial)
        _ = try await initial.keep(changed, mode: "local", language: "ja-JP", partial: false)
        _ = try stage(changed)
        let other = root.appendingPathComponent("different.wav")
        try manager.moveItem(at: changed, to: other)
        try manager.copyItem(at: other, to: changed)
        let broken = try await reserve(initial)
        _ = try await initial.keep(broken, mode: "local", language: "en-US", partial: false)
        let brokenMarker = try stage(broken)
        try Data("{}".utf8).write(to: brokenMarker)
        let restored = RecordingLibrary(root: root)
        expect(try await restored.maintain(minutes: 0) == nil)
        expect(try await restored.recordings() == [aac, wav])
        expect(try await restored.file(for: wav) == first)
        expect(try await restored.file(for: aac) == second)
        for url in [first, second] {
            try protected(url, mode: 0o600)
            try protected(url.appendingPathExtension("json"), mode: 0o600)
        }
        for url in [abandoned, cancelled, temporary, marker, secondMarker] {
            expect(!manager.fileExists(atPath: url.path))
        }
        expect(manager.fileExists(atPath: changed.path))
        expect(!manager.fileExists(atPath: changed.appendingPathExtension("json").path))
        expect(!manager.fileExists(atPath: broken.appendingPathExtension("json").path))
        let next = RecordingLibrary(root: root)
        expect(try await next.recordings() == [aac, wav])
        _ = try await next.maintain(minutes: 1, now: aac.created.addingTimeInterval(61))
        expect(try await next.recordings().isEmpty)
        expect(!manager.fileExists(atPath: first.path) && !manager.fileExists(atPath: second.path))
    }

    private static func invalidInput(_ root: URL) async throws {
        let library = RecordingLibrary(root: root)
        for ext in ["", "../wav", "caf", "mp3"] {
            await rejected { _ = try await library.reserve(fileExtension: ext, temporary: false) }
        }
        let empty = try await library.reserve(fileExtension: "wav", temporary: false)
        await rejected { _ = try await library.keep(empty, mode: "local", language: "auto", partial: false) }
        try Data().write(to: empty)
        await rejected { _ = try await library.keep(empty, mode: "local", language: "auto", partial: true) }
        try Data("unplayable payload".utf8).write(to: empty)
        await rejected { _ = try await library.keep(empty, mode: "file", language: "auto", partial: false) }
        try await library.discard(empty)
        expect(!manager.fileExists(atPath: empty.path))

        let url = try await reserve(library)
        let wrong = try await library.reserve(fileExtension: "m4a", temporary: false)
        try manager.copyItem(at: url, to: wrong)
        await rejected { _ = try await library.keep(wrong, mode: "file", language: "auto", partial: false) }
        try await library.discard(wrong)
        let large = try await reserve(library)
        let file = try FileHandle(forWritingTo: large)
        try file.truncate(atOffset: 24 * 1_048_576 + 1)
        try file.close()
        await rejected { _ = try await library.keep(large, mode: "flux", language: "auto", partial: true) }
        try await library.discard(large)
        await rejected { _ = try await library.keep(url, mode: "arbitrary", language: "auto", partial: false) }
        expect(try await library.recordings().isEmpty)
        let clip = try await library.keep(url, mode: "flux", language: "not a locale", partial: false)
        expect(clip.language == "auto")
        let metadata = url.appendingPathExtension("json")
        let saved = try Data(contentsOf: metadata)
        let fields = try JSONSerialization.jsonObject(with: saved) as! [String: Any]
        expect(Set(fields.keys) == ["created", "seconds", "stamp", "language", "mode", "partial"])
        try Data(repeating: 65, count: 4_096).write(to: metadata)
        expect(try await library.recordings().isEmpty)
        await rejected { _ = try await library.file(for: clip) }
        expect(try await library.prune(olderThan: .distantFuture) == 0)
        expect(manager.fileExists(atPath: url.path))
        try saved.write(to: metadata)
        try manager.removeItem(at: url)
        expect(try await library.recordings().isEmpty)
        await rejected { _ = try await library.file(for: clip) }
        try await library.discard(url)
        expect(!manager.fileExists(atPath: metadata.path))
    }

    private static func boundaries(_ scratch: URL) async throws {
        let root = scratch.appendingPathComponent("Boundaries", isDirectory: true)
        let library = RecordingLibrary(root: root)
        let external = scratch.appendingPathComponent(UUID().uuidString + ".wav")
        try audio(external)
        let pending = try await library.reserve(fileExtension: "wav", temporary: false)
        let history = pending.deletingLastPathComponent()
        let unknown = history.appendingPathComponent(UUID().uuidString + ".wav")
        try manager.copyItem(at: external, to: unknown)
        for other in [external, unknown, history.appendingPathComponent("../../" + external.lastPathComponent)] {
            await rejected { _ = try await library.keep(other, mode: "local", language: "auto", partial: false) }
            await rejected { try await library.discard(other) }
        }
        try manager.createSymbolicLink(at: pending, withDestinationURL: external)
        await rejected { _ = try await library.keep(pending, mode: "local", language: "auto", partial: false) }
        await rejected { try await library.discard(pending) }
        try manager.removeItem(at: pending)
        try manager.linkItem(at: external, to: pending)
        await rejected { _ = try await library.keep(pending, mode: "local", language: "auto", partial: false) }
        await rejected { try await library.discard(pending) }
        try manager.removeItem(at: pending)
        try await library.discard(pending)

        let url = try await reserve(library)
        let clip = try await library.keep(url, mode: "local", language: "en-US", partial: false)
        let fabricated = VoiceClip(
            id: clip.id, url: clip.url, created: clip.created, seconds: clip.seconds, bytes: clip.bytes,
            language: clip.language, mode: clip.mode, temporary: false, partial: true)
        await rejected { _ = try await library.file(for: fabricated) }
        let original = scratch.appendingPathComponent("original.wav")
        try manager.moveItem(at: url, to: original)
        try manager.copyItem(at: original, to: url)
        expect(try await library.recordings().isEmpty)
        await rejected { _ = try await library.file(for: clip) }
        await rejected { try await library.discard(url) }
        try manager.removeItem(at: url)
        try manager.createSymbolicLink(at: url, withDestinationURL: external)
        await rejected { _ = try await library.file(for: clip) }
        await rejected { try await library.discard(url) }
        expect(try await library.prune(olderThan: .distantFuture) == 0)
        try manager.removeItem(at: url)
        try manager.moveItem(at: original, to: url)
        expect(try await library.file(for: clip) == url)

        let moved = scratch.appendingPathComponent("Moved", isDirectory: true)
        try manager.moveItem(at: history, to: moved)
        try manager.createSymbolicLink(at: history, withDestinationURL: moved)
        await rejected { _ = try await library.file(for: clip) }
        await rejected { try await library.discard(url) }
        try manager.removeItem(at: history)
        try manager.moveItem(at: moved, to: history)
        let privateURL = try await reserve(library, temporary: true)
        let privateClip = try await library.keep(privateURL, mode: "local", language: "auto", partial: false)
        expect(try await library.prune(olderThan: .distantFuture) == 1)
        expect(try await library.file(for: privateClip) == privateURL)
        try await library.endTemporary()
        expect(manager.fileExists(atPath: external.path) && manager.fileExists(atPath: unknown.path))
    }

    private static func refreshAndCleanup(_ root: URL) async throws {
        let library = RecordingLibrary(root: root)
        let first = try await reserve(library)
        let bytes = try Data(contentsOf: first)
        var clips = [try await library.keep(first, mode: "local", language: "en-US", partial: false)]
        for _ in 0..<63 {
            let file = try await library.reserve(fileExtension: "wav", temporary: false)
            try bytes.write(to: file, options: .withoutOverwriting)
            clips.append(try await library.keep(file, mode: "local", language: "en-US", partial: false))
        }
        let temporary = try await reserve(library, temporary: true)
        let privateTake = try await library.keep(temporary, mode: "local", language: "ja-JP", partial: false)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await library.recordings()
        }
        do {
            _ = try await cancelled.value
            fatalError("Cancelled list returned a result")
        } catch is CancellationError {}

        let all = try await library.recordings()
        expect(all.count == clips.count && Set(all.map(\.id)) == Set(clips.map(\.id)))
        let target = clips[clips.count / 2]
        let refreshing = Task { try await library.recordings() }
        try await library.discard(target.url)
        let refreshed = try await refreshing.value
        let remaining = all.filter { $0 != target }
        // A refresh must represent one whole view, including across a deletion.
        expect(refreshed == all || refreshed == remaining)
        expect(try await library.recordings() == remaining)
        await rejected { _ = try await library.file(for: target) }

        async let left = library.prune(olderThan: .distantFuture)
        async let right = library.prune(olderThan: .distantFuture)
        let pair = try await (left, right)
        expect(min(pair.0, pair.1) == 0 && max(pair.0, pair.1) == remaining.count)
        expect(try await library.recordings().isEmpty)
        expect(try await library.file(for: privateTake) == temporary)
        try await library.endTemporary()
        let next = try await reserve(library)
        let published = try await library.keep(next, mode: "local", language: "en-US", partial: false)
        expect(try await library.recordings() == [published])
    }

    static func main() async throws {
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: scratch) }
        try await history(scratch.appendingPathComponent("HistoryFixture", isDirectory: true))
        try await invalidInput(scratch.appendingPathComponent("InvalidFixture", isDirectory: true))
        try await interruptedPublication(scratch.appendingPathComponent("Publish", isDirectory: true))
        try await boundaries(scratch)
        try await refreshAndCleanup(scratch.appendingPathComponent("Refresh", isDirectory: true))
        print("Recording library fixtures passed.")
    }
}

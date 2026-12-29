// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

// The settings view is compiled against the same in-memory host as the boundary tests.
extension Session {
    var error: String? {
        get { nil }
        set { preconditionFailure("Unexpected presentation of the settings UI") }
    }
}

struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

func check(_ value: Bool, _ test: String = #function, line: Int = #line) throws {
    if !value { throw CheckFailure(description: "\(test) failed at line \(line)") }
}

@MainActor
func eventually(_ test: String = #function, line: Int = #line, _ predicate: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(6))
    while !predicate() {
        try check(ContinuousClock.now < deadline, "\(test) timed out", line: line)
        try await Task.sleep(for: .milliseconds(3))
    }
}

func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

/// The source deliberately permits the test to deliver stale events and replies.
/// The only real audio APIs here write or read synthetic samples in scratch files.
@MainActor
final class Capture: DictationSource {
    enum Call { case start, pause, finish, close }

    static let silence = Data(repeating: 0, count: 3_200)
    static let packet: Data = {
        // 50 ms at half scale followed by 50 ms of silence. No speech or tones.
        var data = silence
        for i in stride(from: 1, to: 1_600, by: 2) { data[i] = 0x40 }
        return data
    }()

    private nonisolated let gate = DictationGate()
    private let block: Call?
    private let empty: Bool
    private let reply: Result<String?, NetworkFault>
    private var update: DictationUpdate?
    private var wait: CheckedContinuation<Void, Never>?
    private(set) var calls = [Call]()
    private(set) var publishedAtFinish = false
    private(set) var returned = false
    private(set) weak var take: DictationTake?
    let url: URL
    var waiting: Bool { wait != nil }
    var invalidated: Bool { (try? gate.check()) == nil }

    init(_ take: DictationTake, empty: Bool, block: Call?, reply: Result<String?, NetworkFault>) {
        self.take = take
        self.url = take.url
        self.empty = empty
        self.block = block
        self.reply = reply
    }

    private func enter(_ call: Call) async {
        calls.append(call)
        if block == call && !calls.dropLast().contains(call) {
            await withCheckedContinuation { wait = $0 }
        }
    }

    func resume() {
        precondition(wait != nil)
        wait?.resume()
        wait = nil
    }

    func send(_ event: DictationEvent) { update?(event) }
    nonisolated func invalidate() { gate.invalidate() }
    func pauseCapture() async { await enter(.pause) }
    func close() async { await enter(.close) }

    func start(update: @escaping DictationUpdate) async throws {
        self.update = update
        await enter(.start)
        try gate.check()
        guard let take else { throw VeyFault.invalidFile }
        if url.pathExtension == "wav" {
            take.preparePCM(sampleRate: 16_000)
            if !empty { take.appendPCM16(Self.packet) }
        } else {
            // Exercise file mode with the real AAC container, without AVAudioRecorder.
            take.beginRecorder()
            if !empty {
                try Self.encodeAAC(url)
                take.observeRecorder(seconds: 0.2, averageDB: -30, peakDB: -6)
            }
        }
    }

    private static func encodeAAC(_ url: URL) throws {
        try autoreleasepool {
            let audio = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24_000.0, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4_800),
                let output = buffer.floatChannelData?[0] else { throw VeyFault.invalidFile }
            buffer.frameLength = 4_800
            output.update(repeating: 0, count: 4_800)
            output.update(repeating: 0.5, count: 800)
            try audio.write(from: buffer)
        }
    }

    func finish() async throws -> String? {
        // Sample synchronously at the simulated upload boundary, before any suspension.
        publishedAtFinish = exists(url.appendingPathExtension("json"))
        await enter(.finish)
        returned = true
        return try reply.get()
    }
}

@MainActor
final class Fixture {
    let root: URL
    let library: RecordingLibrary
    let app = Session()
    let mic = Dictation()
    var boundary: VoiceBoundary { app.voiceBoundary }
    private(set) var sources = [Capture]()
    private(set) var results = [String]()
    private(set) var insertion: DictationInsertion?

    init() {
        root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        library = RecordingLibrary(root: root)
    }

    func open(
        mode: String = "local", temporary: Bool = false, hold: Bool = false,
        limit: Duration = .seconds(55), empty: Bool = false, block: Capture.Call? = nil,
        reply: Result<String?, NetworkFault> = .success("  new text \n")
    ) {
        mic.open(
            library: library, mode: mode, language: "ja-JP", temporary: temporary,
            waitForRelease: hold, limit: limit, boundary: boundary,
            make: { [weak self] take in
                guard let take else { preconditionFailure("Missing recording reservation") }
                let source = Capture(take, empty: empty, block: block, reply: reply)
                self?.sources.append(source)
                return source
            }
        ) { [weak self] words in
            guard let self else { return }
            self.results.append(words)
            self.insertion = DictationInsertion.proposal(
                text: words, draft: self.app.draft, previous: nil, replace: false)
            if let insertion = self.insertion { self.app.draft = insertion.after }
        }
    }

    func listening(line: Int = #line) async throws -> Capture {
        try await eventually(line: line) { mic.recording && !sources.isEmpty }
        try check(boundary.dictating && !mic.transcribing, line: line)
        return sources.last!
    }

    func settled(_ source: Capture, line: Int = #line) async throws {
        // The fixture holds the take weakly. Its release fences asynchronous
        // publication and disposal, including the paths that publish no UI.
        try await eventually(line: line) { source.take == nil && source.calls.contains(.close) }
        try check(source.invalidated && !source.waiting, line: line)
        try check(!mic.recording && !mic.transcribing && !mic.releasePending && !boundary.dictating, line: line)
        try check(!mic.fileMode && !mic.streaming && mic.partial.isEmpty, line: line)
    }

    func clip(for source: Capture, line: Int = #line) async throws -> VoiceClip {
        try await settled(source, line: line)
        guard let clip = mic.recent else { throw CheckFailure(description: "No recovery clip at line \(line)") }
        try check(try await library.file(for: clip) == source.url, line: line)
        try check(clip.language == "ja-JP" && clip.seconds > 0 && mic.failure == nil, line: line)
        return clip
    }

    func noShortcut(line: Int = #line) throws {
        try check(mic.recent == nil && mic.recoveryText.isEmpty && mic.recoveryMessage == nil, line: line)
    }

    func noRecordings(line: Int = #line) async throws {
        try noShortcut(line: line)
        try check(try await library.recordings().isEmpty, line: line)
        for directory in ["History", "Pending", "Temporary"] {
            let folder = root.appendingPathComponent(directory)
            try check(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty, line: line)
        }
    }
}

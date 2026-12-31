// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

func check(_ value: Bool, _ test: String = #function, line: Int = #line) throws {
    if !value { throw CheckFailure(description: "\(test) failed at line \(line)") }
}

@MainActor
func eventually(_ test: String = #function, line: Int = #line, _ predicate: () async -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while !(await predicate()) {
        try check(ContinuousClock.now < deadline, "\(test) timed out", line: line)
        try await Task.sleep(for: .milliseconds(3))
    }
}

@MainActor
func expectError(_ test: String = #function, line: Int = #line, _ body: () async throws -> Void) async throws {
    do { try await body() } catch { return }
    throw CheckFailure(description: "\(test) unexpectedly succeeded at line \(line)")
}

let origin = "https://api.deepgram.com"
let closeStream = #"{"type":"CloseStream"}"#
let keepAlive = #"{"type":"KeepAlive"}"#
let pcm = Data(repeating: 7, count: 3_200)

func route(
    model: String = "nova-3", url: String = origin, provider: String = "deepgram", key: String = "fixture",
    timeout: Double = 30
) -> ServiceRoute {
    ServiceRoute(
        id: "selected", provider: provider, model: model, baseURL: url, apiKey: key,
        proxyID: "chosen", proxyURL: "https://test:fixture@proxy.invalid",
        directOnProxyAuth: true, timeout: timeout)
}

func result(_ words: String, _ start: Double = 0, final: Bool = false, silence: Bool = false) -> String {
    """
    {"type":"Results","start":\(start),"duration":0.1,"channel_index":[0,1],
     "channel":{"alternatives":[{"transcript":"\(words)"}]},"metadata":{"request_id":"fixture-id"},
     "is_final":\(final),"speech_final":\(silence)}
    """
}

func receipt(_ seconds: Double = 0.1) -> String {
    #"{"type":"Metadata","request_id":"fixture-id","channels":1,"duration":\#(seconds)}"#
}

func checkWAV(_ url: URL, _ expected: Data) throws {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
    try check(file.length == expected.count / 2 && file.fileFormat.sampleRate == 16_000)
    try check(file.fileFormat.channelCount == 1)
    guard let output = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)
    else { throw VeyFault.invalidFile }
    // A successful read can return fewer frames than fit in the buffer.
    // Advance by the actual bytes and verify every sample, including the tail.
    var offset = 0
    while offset < expected.count {
        try file.read(into: output, frameCount: output.frameCapacity)
        let bytes = Int(output.frameLength) * 2
        try check(bytes > 0 && bytes <= expected.count - offset)
        let chunk = Data(bytes: output.int16ChannelData![0], count: bytes)
        try check(chunk.elementsEqual(expected.dropFirst(offset).prefix(bytes)))
        offset += bytes
    }
}

actor Audio: LiveAudioDevice {
    enum Mode { case normal, denied, delayed, failed }
    private let mode: Mode
    private let permission = AsyncStream<Void>.makeStream()
    private let frames = MicrophoneFrames.makeStream()
    private(set) var authorizations = 0
    private(set) var starts = 0
    private(set) var stops = 0
    private var startedAt: ContinuousClock.Instant?
    private(set) var elapsed: Duration?
    init(_ mode: Mode = .normal) { self.mode = mode }
    func authorized() async -> Bool {
        authorizations += 1
        if mode == .delayed { for await _ in permission.stream {} }
        return mode != .denied
    }
    func grant() { permission.continuation.finish() }
    func start(inputRate: Int, outputRate: Int) throws -> MicrophoneFrames {
        starts += 1
        try check(inputRate == 16_000 && outputRate == 24_000)
        if mode == .failed { throw VeyFault.unavailable }
        startedAt = .now
        return frames.stream
    }
    func feed(_ bytes: Data = pcm) { frames.continuation.yield(bytes) }
    func flood(_ packets: [Data]) { for bytes in packets { feed(bytes) } }
    func interrupt() { frames.continuation.finish(throwing: NetworkFault.overloaded) }
    func endUnexpectedly() { frames.continuation.finish() }
    func stop() {
        stops += 1
        elapsed = startedAt?.duration(to: .now)
        frames.continuation.finish()
    }
    func flush() {}
    func play(_ bytes: Data) throws { throw CheckFailure(description: "Unexpected playback") }
}

/// Only test frames enter this transport. A stalled call may outlive cancellation.
actor Socket: BinaryInputTransport {
    enum Mode { case normal, stallOpen, reject, stallPCM, rejectPCM, lateReply, stallClose, rejectClose }
    private let mode: Mode
    private let inbound = AsyncThrowingStream<Data, Error>.makeStream()
    private var waiting: CheckedContinuation<Void, Never>?
    private(set) var request: URLRequest?
    private(set) var waitingForReply = false
    private(set) var returnedLateReply = false
    private(set) var opened = false
    private(set) var earlyWrite = false
    private(set) var audioWrites = 0
    private(set) var attempts = 0
    private(set) var actions = [String]()
    private(set) var bytes = Data()
    private(set) var closes = 0
    private(set) var failed = false
    private(set) var finalCommand: String?
    private(set) var reads = 0
    private(set) var published = false
    private var expectedClip: URL?
    var waitingForPCM: Bool { mode == .stallPCM && waiting != nil }

    init(_ mode: Mode = .normal) { self.mode = mode }
    func watch(_ url: URL) { expectedClip = url }
    private func stall() async { await withCheckedContinuation { waiting = $0 } }
    func resume() { waiting?.resume(); waiting = nil }
    func open(_ request: URLRequest, route: ServiceRoute) async throws {
        attempts += 1
        self.request = request
        try check(route.id == "selected" && route.proxyID == "chosen" && !route.directOnProxyAuth)
        try check(route.proxyURL == "https://test:fixture@proxy.invalid" && route.accepts(request.url!))
        if mode == .stallOpen { await stall() }
        if mode == .reject { throw NetworkFault.http(407) }
        opened = true
    }
    func sendAudio(_ packet: Data) async throws {
        audioWrites += 1
        if !opened { earlyWrite = true }
        try check(!packet.isEmpty && !actions.contains(closeStream))
        bytes.append(packet)
        if mode == .stallPCM { await stall() }
        if mode == .rejectPCM || mode == .lateReply { throw URLError(.networkConnectionLost) }
    }
    func send(_ command: String) async throws {
        if !opened { earlyWrite = true }
        actions.append(command)
        if command == closeStream {
            if let expectedClip {
                published = FileManager.default.fileExists(atPath: expectedClip.appendingPathExtension("json").path)
            }
            if mode == .stallClose || mode == .rejectClose { await stall() }
            if mode == .rejectClose { throw URLError(.networkConnectionLost) }
        }
    }
    func feed(_ json: String) { inbound.continuation.yield(Data(json.utf8)) }
    func disconnect() { inbound.continuation.finish(throwing: URLError(.networkConnectionLost)) }
    func next() async throws -> Data {
        if mode == .lateReply {
            waitingForReply = true
            await stall()
            returnedLateReply = true
            return Data(result("late", final: true).utf8)
        }
        var iterator = inbound.stream.makeAsyncIterator()
        guard let data = try await iterator.next() else { throw CancellationError() }
        reads += 1
        return data
    }
    func close(event: String?, failed: Bool) {
        closes += 1
        self.failed = failed
        finalCommand = event
        inbound.continuation.finish()
        resume()
    }
}

@MainActor
final class Rig {
    let audio: Audio
    let socket: Socket
    let source: NovaSpeech
    var words = [String]()
    var errors = [Error]()
    var cancelledCallback = false
    var completions = [String]()

    init(
        _ selected: ServiceRoute = route(), locale: String = "zh-CN", take: DictationTake? = nil,
        audioMode: Audio.Mode = .normal, socketMode: Socket.Mode = .normal
    ) {
        audio = Audio(audioMode)
        socket = Socket(socketMode)
        source = NovaSpeech(route: selected, locale: locale, take: take, device: audio, transport: socket)
    }
    func start() async throws {
        try await source.start { [weak self] event in
            switch event {
            case .interim(let words): self?.words.append(words)
            case .failed(let error):
                self?.cancelledCallback = Task.isCancelled
                self?.errors.append(error)
            case .complete(let words): self?.completions.append(words)
            }
        }
    }
    func release() async throws -> Task<String?, Error> {
        let pending = Task { try await source.finish() }
        try await eventually { await self.socket.actions.last == closeStream }
        return pending
    }
    func close(failed: Bool = false, stops: Int = 1) async throws {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 { group.addTask { [source] in await source.close() } }
        }
        try check(await socket.closes == 1)
        try check(await socket.finalCommand == nil)
        try check(await socket.failed == failed)
        try check(await audio.stops == stops)
        try check(completions.isEmpty)
    }
}

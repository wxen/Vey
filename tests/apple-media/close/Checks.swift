// SPDX-License-Identifier: MIT
// A deterministic socket with no network, microphone, local storage or system settings.
import Foundation

extension LiveSocket {
    typealias URLSessionWebSocketTask = SimulatedSocket
    typealias URLSession = SimulatedSession
    typealias Wire = SimulatedWire
    typealias Traffic = MemoryTraffic
}

actor MemoryTraffic {
    static let shared = MemoryTraffic()
    var count = 0
    var failed = false
    var inbound = 0
    var reported: Double?
    func reserve(_ route: ServiceRoute) throws {}
    func release(
        _ route: ServiceRoute, code: Int, sent: Int, received: Int, start: TimeInterval, fallback: Bool,
        failed: Bool, liveSeconds: Double? = nil
    ) {
        reported = liveSeconds
        count += 1
        self.failed = failed
        inbound = received
    }
}

final class SimulatedSocket: @unchecked Sendable {
    typealias Message = Foundation.URLSessionWebSocketTask.Message
    typealias Code = Foundation.URLSessionWebSocketTask.CloseCode
    let lock = NSLock()
    var maximumMessageSize = 1
    let packets: [String]
    let delay: Int
    private var active = 0
    private var maxActive = 0
    private var sent = 0
    private var closed = false
    private let pair = AsyncStream<String>.makeStream()
    init(packets: [String], delay: Int) {
        self.packets = packets
        self.delay = delay
    }
    var readers: Int { lock.withLock { active } }
    var peakReaders: Int { lock.withLock { maxActive } }
    var writes: Int { lock.withLock { sent } }
    var state: URLSessionTask.State { lock.withLock { closed ? .completed : .running } }
    var response: URLResponse? { nil }
    func cancel(with: Code, reason: Data?) {
        lock.withLock { closed = true }
        pair.continuation.finish()
    }
    func resume() {}
    func send(_ event: Message) async throws {
        guard state == .running else { throw CancellationError() }
        lock.withLock { sent += 1 }
        Task.detached { [self] in
            try? await Task.sleep(for: .milliseconds(delay))
            if state == .running { for packet in packets { pair.continuation.yield(packet) } }
        }
    }
    func receive() async throws -> Message {
        lock.withLock {
            active += 1
            maxActive = max(maxActive, active)
        }
        defer { lock.withLock { active -= 1 } }
        // The underlying network read remains pending until the socket is
        // cancelled or a message arrives, even if its parent pump has stopped.
        let value = await Task.detached { [self] in
            var it = pair.stream.makeAsyncIterator()
            return await it.next()
        }.value
        guard let value else { throw CancellationError() }
        return .string(value)
    }
}

struct SimulatedSession {
    let socket: SimulatedSocket
    func webSocketTask(with: URLRequest) -> SimulatedSocket { socket }
    func invalidateAndCancel() {}
}

enum SimulatedWire {
    @TaskLocal static var pending: SimulatedSocket?
    static func session(for route: ServiceRoute) throws -> SimulatedSession {
        guard let socket = pending else { throw CancellationError() }
        return SimulatedSession(socket: socket)
    }
}
struct Failure: Error { let line: Int }
func expect(_ ok: Bool, line: Int = #line) throws { if !ok { throw Failure(line: line) } }

@main enum Runner {
    static let close = #"{"type":"session.close"}"#
    static let done = #"{"type":"session.closed","reason":"close_requested","usage":{"seconds":7}}"#
    static let googleDone = #"{"event_type":"interaction.completed"}"#
    static let update = #"{"type":"session.usage.updated","usage":{"seconds":2}}"#
    static let output = #"{"type":"session.output_audio.delta","delta":"AAA="}"#

    static func one(
        _ name: String, _ packets: [String], delay: Int = 10, kind: String = "openai-live",
        event: String? = close, reader: Bool = false, cancelPump: Bool = false, expectOk: Bool = true,
        expectConfirmed: Bool = true, custom: Bool = false
    ) async throws {
        let mock = SimulatedSocket(packets: packets, delay: delay)
        let host =
            custom
            ? "voice.invalid"
            : (kind == "openai-live"
                ? "api.openai.com"
                : (kind == "google-live" ? "generativelanguage.googleapis.com" : "api.deepgram.com"))
        let route = ServiceRoute(
            id: "offline", provider: kind, model: "synthetic", baseURL: "https://" + host, apiKey: "")
        let conn = LiveSocket()
        let before = await MemoryTraffic.shared.count
        try await SimulatedWire.$pending.withValue(mock) {
            try await conn.open(URLRequest(url: URL(string: "wss://" + host + "/v1")!), route: route)
        }
        var task: Task<Data?, Never>?
        if reader {
            task = Task { try? await conn.next() }
            for _ in 0..<500 where mock.readers == 0 { try await Task.sleep(for: .milliseconds(1)) }
            try expect(mock.readers == 1)
        }
        if event != nil { conn.prepareToClose() }
        if cancelPump { task?.cancel() }
        let began = ProcessInfo.processInfo.systemUptime
        await conn.close(event: event, failed: false)
        await conn.close(event: event, failed: false)
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - began) * 1000)
        _ = await task?.value
        let failed = await MemoryTraffic.shared.failed
        let inbound = await MemoryTraffic.shared.inbound
        try expect(await MemoryTraffic.shared.count == before + 1)
        try expect(mock.peakReaders <= 1)
        try expect(mock.state == .completed)
        let receipt = await conn.closeConfirmed
        try expect(receipt == expectConfirmed)
        try expect(failed != expectOk)
        try expect(mock.writes == (event == nil ? 0 : 1))
        let accounted = await MemoryTraffic.shared.reported
        let final = await conn.finalUsageSeconds
        try expect(accounted == final)
        if expectConfirmed && !custom && kind == "openai-live" {
            try expect(await conn.finalUsageSeconds == 7)
        } else {
            try expect(await conn.finalUsageSeconds == nil)
        }
        if expectConfirmed { try expect(elapsed >= delay - 2 && inbound > 0) }
        if name == "missing_terminal" { try expect(elapsed >= 3300 && elapsed < 7000) }
        if !expectConfirmed && expectOk { try expect(elapsed < 350) }
    }
    static func main() async {
        do {
            let old = #"{"requests":4,"failures":0,"sent":0,"received":0,"directFallbacks":0,"lastCode":200,"lastMilliseconds":17}"#
            var counters = try JSONDecoder().decode(TrafficCount.self, from: Data(old.utf8))
            try expect(counters.requests == 4 && counters.reportedLiveSeconds == nil)
            for duration in [nil, -1, Double.nan, .infinity, 0, 0.75, 3.5] as [Double?] {
                counters.recordLiveDuration(duration)
            }
            let encoded = try JSONEncoder().encode(counters)
            let restored = try JSONDecoder().decode(TrafficCount.self, from: encoded)
            try expect(restored.liveReceipts == 3 && restored.reportedLiveSeconds == 4.25)
        } catch {
            print("Traffic counter migration failed")
            exit(1)
        }
        do {
            try await one("delayed_terminal", [update, output, done], delay: 500, reader: true)
            try await one("terminal_during_inflight_read", [done], reader: true, cancelPump: true)
            try await one("no_active_reader", [done])
            try await one("missing_terminal", [], expectOk: false, expectConfirmed: false)
            try await one(
                "missing_usage", [#"{"type":"session.closed","reason":"close_requested"}"#], expectOk: false,
                expectConfirmed: false)
            try await one(
                "wrong_reason", [#"{"type":"session.closed","reason":"timeout","usage":{"seconds":7}}"#],
                expectOk: false, expectConfirmed: false)
            try await one("provider_error", [#"{"type":"error"}"#], expectOk: false, expectConfirmed: false)
            try await one("compatibility_endpoint", [#"{"type":"session.closed"}"#], custom: true)
            try await one(
                "google_live", [googleDone], kind: "google-live",
                event: #"{"event_type":"interaction.complete"}"#, reader: true, cancelPump: true)
            try await one(
                "google_cancelled", [#"{"event_type":"interaction.cancelled"}"#], kind: "google-live",
                event: #"{"event_type":"interaction.complete"}"#, expectOk: false, expectConfirmed: false)
            try await one(
                "detach_without_drain", [], kind: "google-live",
                event: #"{"event_type":"interaction.disconnect"}"#, expectConfirmed: false)
            try await one(
                "flux_without_drain", [], kind: "deepgram", event: #"{"type":"CloseStream"}"#,
                expectConfirmed: false)
            try await one(
                "immediate_cancellation", [], event: nil, reader: true, cancelPump: true,
                expectConfirmed: false)
            print("Apple Live close receipt checks passed.")
        } catch let failure as Failure {
            FileHandle.standardError.write(Data("Offline close check failed at line \(failure.line).\n".utf8))
            exit(1)
        } catch { exit(1) }
    }
}

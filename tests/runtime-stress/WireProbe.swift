// SPDX-License-Identifier: MIT
import Foundation
private final class ActivityRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var latest = false
    private var deltaCount = 0
    private var total = 0
    private var shownBeforeEscape = false
    var snapshot: (Int, Int, Bool) { lock.withLock { (deltaCount, total, shownBeforeEscape) } }
    func delta(_ n: Int) {
        lock.withLock {
            deltaCount += 1; total += n; if latest { shownBeforeEscape = true }
        }
    }
    func markCancelled() { lock.withLock { latest = true } }
}
private func describeFailure(_ error: Error) -> String {
    if error is CancellationError { return "cancelled" }
    if let n = error as? NetworkFault { return String(describing: n) }
    if let n = error as? VeyFault { return String(describing: n) }
    let err = error as NSError
    return "\(err.domain):\(err.code)"
}
@main struct Stress {
    static func main() async throws {
        let args = CommandLine.arguments
        precondition(UInt16(args[1]) != nil)
        let mode = args[2], steps = Int(args[3])!
        var route = ServiceRoute(
            id: "wire", provider: "openai", model: "fixture", baseURL: "http://127.0.0.1:" + args[1] + "/v1",
            apiKey: "")
        route.timeout = 5; route.concurrency = 1
        let model = route
        beginSampler()
        Probe.report("boot", round: 0)
        func single(
            _ name: String, n: Int, stall: Int = 0, cancel: Int = 0, chunkDelay: Int = 0, incremental: Bool = false,
            stream: Bool = true
        ) async -> String {
            let recorder = ActivityRecorder()
            let start = Probe.t()
            let task = Task { () throws -> (Bool, Int, Int, Double, Bool, Int, Int) in
                var delivered = "", immediate = 0, first = 0.0
                let result = try await ChatTransport.receive(
                    Exchange(), route: model, service: Service(), system: "synthetic",
                    messages: [["role": "user", "content": name]], tools: [], effort: "auto", stream: stream,
                    incremental: incremental, reuseConnection: true,
                    onDelta: { text in
                        recorder.delta(text.utf8.count)
                        if first == 0 {
                            first = Probe.t() - start
                            if stall > 0 { try? await Task.sleep(for: .milliseconds(stall)) }
                        }
                        if chunkDelay > 0 { try? await Task.sleep(for: .milliseconds(chunkDelay)) }
                        delivered += text
                    }, onCall: { _ in immediate += 1 })
                return (
                    delivered == result.text && result.done, result.text.utf8.count, result.calls.count, first,
                    result.timing.attempts.first?.transaction?.reused ?? false, immediate,
                    result.usage.integer("outputTokens")
                )
            }
            if cancel > 0 {
                try? await Task.sleep(for: .milliseconds(cancel))
                recorder.markCancelled(); task.cancel()
            }
            var outcome = "ok"
            var details: [String: Any] = [
                "stall": stall, "cancel": cancel, "incremental": incremental, "stream": stream,
            ]
            do {
                let (ok, bytes, calls, first, reused, immediate, usage) = try await task.value
                details.merge(
                    [
                        "bytes": bytes, "calls": calls, "first": first * 1000, "reused": reused,
                        "incCalls": immediate, "usage": usage,
                    ], uniquingKeysWith: { _, b in b })
                if !ok { outcome = "mismatch" }
            } catch { outcome = describeFailure(error) }
            let (deltas, total, after) = recorder.snapshot
            details["error"] = outcome
            details["deltas"] = deltas
            details["shown"] = total
            details["afterCancel"] = after
            Probe.report(name, round: n, Probe.t() - start, details: details)
            return outcome
        }
        _ = await single("warm", n: 0)
        switch mode {
        case "pressure":
            for i in 1...steps {
                for delay in [0, 50, 125, 250, 500] {
                    _ = await single("rapid", n: i, stall: delay)
                    _ = await single("warm", n: i)
                }
            }
        case "fragment":
            for i in 1...steps {
                for name in ["whole", "small", "tiny", "one", "utf8", "tools"] {
                    _ = await single(name, n: i, incremental: name == "tools")
                }
            }
        case "recover":
            for i in 1...steps {
                for kind in ["cancel", "quiet", "reset", "cut", "truncated", "quota", "fail", "ok-zero"] {
                    _ = await single(kind, n: i, cancel: kind == "cancel" || kind == "quiet" ? 24 : 0)
                    _ = await single("recover", n: i)
                }
            }
        case "ordinary":
            for i in 1...steps { _ = await single("warm", n: i) }
        case "huge":
            for i in 1...steps {
                for name in ["long", "large"] {
                    _ = await single(name, n: i)
                    _ = await single(name, n: i, stream: false)
                }
            }
        case "cancelBuffer":
            for i in 1...steps {
                _ = await single("pair", n: i, stall: 600, cancel: 45)
                _ = await single("recover", n: i)
            }
        case "queue":
            for i in 1...steps {
                let owner = try await Traffic.shared.reserve(model)
                let task = Task { try await Traffic.shared.reserve(model) }
                try await Task.sleep(for: .milliseconds(5))
                let start = Probe.t()
                task.cancel()
                var cancelled = false
                do { _ = try await task.value } catch { cancelled = error is CancellationError }
                await Traffic.shared.abandon(model, at: owner)
                Probe.report("queue", round: i, Probe.t() - start, details: ["cancelled": cancelled])
                _ = await single("recover", n: i)
            }
        default: fatalError("Unexpected mode")
        }
        let snapshot = await Traffic.shared.snapshot()[model.id]!
        let totals: [String: Any] = [
            "requests": snapshot.requests, "failures": snapshot.failures, "received": snapshot.received,
            "sent": snapshot.sent,
        ]
        Probe.report("stop", round: steps, details: totals)
        Wire.resetChatSessions()
        try? await Task.sleep(for: .milliseconds(140))
        Probe.report("settled", round: steps)
        drainPressure()
        Probe.report("drained", round: steps)
        endSampler()
    }
}

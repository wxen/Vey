// SPDX-License-Identifier: MIT
import Foundation

@MainActor private final class Recorder: LiveActivityDriver {
    var enabled = true
    var succeed = true
    var events: [String] = []
    func restore() { events.append("restore") }
    func begin(_ phase: VeyLivePhase) -> Bool {
        events.append("begin-\(phase.rawValue)")
        return succeed
    }
    func update(_ phase: VeyLivePhase) { events.append("update-\(phase.rawValue)") }
    func end(_ phase: VeyLivePhase, immediately: Bool) {
        events.append("end-\(phase.rawValue)-\(immediately)")
    }
}

@main
struct WidgetChecks {
    private static func routes() {
        #if VEY_INTERNAL
            let scheme = "vey-internal"
            let wrong = "vey"
        #else
            let scheme = "vey"
            let wrong = "vey-internal"
        #endif
        precondition(VeyWidgetAction.scheme == scheme)
        precondition(Set(VeyWidgetAction.allCases.map(\.rawValue)) == ["new", "open", "search", "voice"])
        for action in VeyWidgetAction.allCases {
            let exact = "\(scheme)://\(action.rawValue)"
            precondition(action.url.absoluteString == exact)
            precondition(VeyWidgetAction(url: action.url) == action)
            for value in [
                exact + "/", exact + "?q=test", exact + "#launch", exact + ":25", exact + "/text",
                "\(scheme)://x@\(action.rawValue)", "\(wrong)://\(action.rawValue)",
            ] {
                guard let url = URL(string: value) else { continue }
                precondition(VeyWidgetAction(url: url) == nil)
            }
        }
        for value in [
            "\(scheme)://send", "\(scheme)://%6eew", "\(scheme)://voice?start=true", "https://open",
        ] {
            guard let url = URL(string: value) else { continue }
            precondition(VeyWidgetAction(url: url) == nil)
        }
    }

    @MainActor static func main() async throws {
        routes()
        let recorder = Recorder()
        let status = LiveStatus(driver: recorder, delay: 4_000_000, interval: 4_000_000)
        func pause() async throws { try await Task.sleep(nanoseconds: 40_000_000) }
        status.restore()
        status.restore()
        status.start(id: "private", phase: .researching, privateMode: true)
        status.update(id: "private", phase: .tools)
        status.finish(id: "private")
        status.start(id: "quick", privateMode: false)
        status.finish(id: "quick")
        try await pause()
        precondition(recorder.events == ["restore"])
        recorder.enabled = false
        status.start(id: "unavailable", privateMode: false)
        try await pause()
        precondition(recorder.events == ["restore"])
        recorder.enabled = true
        status.start(id: "first", privateMode: false)
        status.update(id: "first", phase: .connecting)
        status.update(id: "first", phase: .researching)
        try await pause()
        precondition(recorder.events.last == "begin-researching")
        status.update(id: "stale", phase: .responding)
        status.finish(id: "stale")
        status.update(id: "first", phase: .tools)
        status.update(id: "first", phase: .connecting)
        for _ in 0..<5000 { status.update(id: "first", phase: .responding) }
        try await pause()
        precondition(recorder.events == ["restore", "begin-researching", "update-responding"])
        status.finish(id: "first")
        status.finish(id: "first")
        precondition(recorder.events.last == "end-finished-false")
        status.start(id: "second", phase: .media, privateMode: false)
        try await pause()
        status.update(id: "second", phase: .tools)
        status.start(id: "hidden", privateMode: true)
        try await pause()
        precondition(recorder.events.suffix(2) == ["begin-media", "end-stopped-true"])
        recorder.succeed = false
        status.start(id: "refused", privateMode: false)
        try await pause()
        status.update(id: "refused", phase: .responding)
        status.finish(id: "refused")
        precondition(recorder.events.last == "begin-preparing")
        recorder.succeed = true
        status.start(id: "final", privateMode: false)
        try await pause()
        status.finish(id: "refused", phase: .stopped)
        status.update(id: "final", phase: .failed)
        precondition(recorder.events.last == "end-failed-true")
        status.reset()
        precondition(recorder.events.count == 9)
        status.start(id: "reading", privateMode: false)
        status.update(id: "reading", phase: .waiting)
        try await pause()
        status.update(id: "reading", phase: .approval)
        try await pause()
        status.update(id: "reading", phase: .preparing)
        try await pause()
        status.finish(id: "reading", phase: .stopped)
        status.update(id: "reading", phase: .waiting)
        try await pause()
        precondition(recorder.events.suffix(4) == ["begin-waiting", "update-approval", "update-preparing", "end-stopped-true"])
        print("Fixed routes and activity lifecycle passed for \(VeyWidgetAction.title)")
    }
}

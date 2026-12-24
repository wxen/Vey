// SPDX-License-Identifier: MIT
import Foundation

private actor DeferredApproval {
    var revoked = false
    var checking = 0
    var waiting = false
    func queued() { waiting = true }
    func withdraw() { revoked = true }
    func validate() throws {
        checking += 1
        // Also block an early callback, so a failing test never sends a request.
        guard revoked else { throw VeyFault.unavailable }
        throw VeyFault.native("memory_changed")
    }
}

extension Checks {
    static func queueChecks() async throws {
        var s = Service.preset(.chat)
        s.model = "test"; s.baseURL = "http://127.0.0.1:1/v1"; s.concurrency = 1
        let model = try s.validated()
        var preferences = Preferences()
        preferences.services = [model]
        let settings = preferences.forChat(preferred: model.id)
        let route = try settings.route(model)
        for mode in ["stream", "buffered", "short"] {
            let reserved = try await Traffic.shared.reserve(route)
            let approval = DeferredApproval()
            let submit = Task {
                await approval.queued()
                do {
                    let validate: @Sendable () async throws -> Void = { try await approval.validate() }
                    let input: [Object] = [["role": "user", "content": "synthetic"]]
                    if mode == "short" {
                        _ = try await ChatTransport.short(
                            model, prefs: settings, system: "", messages: input, validate: validate)
                    } else {
                        _ = try await ChatTransport.receive(
                            Exchange(), route: route, service: model, system: "", messages: input, tools: [],
                            effort: "low", stream: mode == "stream", validate: validate)
                    }
                    return false
                } catch VeyFault.native("memory_changed") { return true }
                catch { return false }
            }
            while !(await approval.waiting) { await Task.yield() }
            try await Task.sleep(for: .milliseconds(40))
            let early = await approval.checking
            precondition(early == 0)
            await approval.withdraw()
            await Traffic.shared.abandon(route, at: reserved)
            let stopped = await submit.value
            let count = await approval.checking
            let usage = await Traffic.shared.snapshot()
            precondition(stopped && count == 1 && usage[route.id] == nil)
        }
        var limited = route
        limited.proxyID = uuid()
        limited.proxyConcurrency = 1; limited.requestsPerMinute = 1
        limited.beforeResume = { throw VeyFault.native("memory_changed") }
        precondition(limited.direct().beforeResume != nil)
        for _ in 0..<2 {
            let slot = try await Traffic.shared.reserve(limited)
            await Traffic.shared.abandon(limited, at: slot)
        }
        let usage = await Traffic.shared.snapshot()
        precondition(usage[limited.id] == nil && usage[limited.proxyID!] == nil)
        print("Queued streaming, buffered and short requests stopped before resume. Usage and rate credit unchanged")
    }
}

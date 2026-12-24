// SPDX-License-Identifier: MIT
import Foundation

private struct Check: Error { let line: Int }

private func require(_ condition: Bool, _ line: Int = #line) throws {
    guard condition else { throw Check(line: line) }
}

@main
private struct DictationChecks {
    static func models(_ route: ServiceRoute) async throws {
        let packet = try Native.provider([
            "op": "models", "allowLocalHTTP": true, "provider": route.provider, "model": route.model,
            "apiKey": route.apiKey, "baseURL": route.baseURL,
        ])
        let request = try Native.request(packet, for: route)
        try require(request.httpMethod == "GET" && request.url?.absoluteString == route.baseURL + "/v1/models")
        try require(request.value(forHTTPHeaderField: "Authorization") == "Token " + route.apiKey)
        let (bytes, response) = try await Wire.data(request, route: route, limit: 4 * 1_048_576)
        guard response.statusCode == 200 else { throw NetworkFault.http(response.statusCode) }
        let listing = try Native.provider([
            "op": "parseModels", "provider": route.provider,
            "data": JSONSerialization.jsonObject(with: bytes),
        ])
        try require(listing["models"] as? [String] == ["whisper-local"])
    }

    static func cancel(_ file: URL, route: ServiceRoute) async throws {
        let transfer = Task { try await MediaEngine.transcribe(file, route: route) }
        defer { transfer.cancel() }
        let flag = file.deletingLastPathComponent().appendingPathComponent("stop-request")
        let deadline = ContinuousClock.now.advanced(by: .seconds(7))
        while !FileManager.default.fileExists(atPath: flag.path) {
            try require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(10))
        }
        transfer.cancel()
        do {
            _ = try await transfer.value
            throw Check(line: #line)
        } catch is CancellationError {
        } catch let problem as URLError where problem.code == .cancelled {
        }
    }

    static func run(mode: String, token: String, trust: LocalTrust) async throws {
        let route = ServiceRoute(
            id: "loopback", provider: "deepgram",
            model: mode == "bad-model" ? "unsupported-local" : "whisper-local",
            baseURL: "https://127.0.0.1:\(trust.port)",
            apiKey: mode == "missing-token" ? "" : token, timeout: 8)
        let directory = URL(fileURLWithPath: CommandLine.arguments[3]).deletingLastPathComponent()
        try require(directory.lastPathComponent.hasPrefix("vey-apple-dictation-"))
        let names = [
            "bad-container": "malformed.m4a", "invalid-file": "invalid.m4a",
            "too-large": "oversized.m4a",
        ]
        let file = directory.appendingPathComponent(names[mode] ?? "silence.m4a")
        let expected: [String: Int] = [
            "models": 200, "models-rejected": 401, "roundtrip": 200, "after-cancel": 200,
            "bad-token": 401, "missing-token": 401, "bad-model": 400, "busy": 429,
            "no-speech": 422, "bad-container": 502, "too-large": 413, "upstream-failure": 502,
        ]
        if mode == "invalid-file" {
            do {
                _ = try await MediaEngine.transcribe(file, route: route)
                throw Check(line: #line)
            } catch VeyFault.invalidFile {}
            try require(await MemoryTraffic.shared.leases == 0)
            try require(trust.snapshot.verified == 0 && trust.snapshot.rejected == 0)
            return
        }
        if mode == "bad-root" || mode == "bad-host" {
            var refused = false
            do { _ = try await MediaEngine.transcribe(file, route: route) } catch { refused = true }
            try require(refused && trust.snapshot.rejected > 0 && trust.snapshot.verified == 0)
        } else if mode == "cancel" {
            try await cancel(file, route: route)
            try require(trust.snapshot.verified > 0)
        } else {
            guard let status = expected[mode] else { throw Check(line: #line) }
            do {
                if mode == "models" || mode == "models-rejected" {
                    try await models(route)
                } else {
                    let text = try await MediaEngine.transcribe(file, route: route)
                    try require(text == "Sample transcription")
                }
                try require(status == 200)
            } catch NetworkFault.http(let code) {
                try require(code == status && status != 200)
            }
            try require(trust.snapshot.verified > 0 && trust.snapshot.rejected == 0)
            try require(await MemoryTraffic.shared.code == status)
        }
        try require(await MemoryTraffic.shared.leases == 1)
        try require(await MemoryTraffic.shared.releases == 1)
    }

    static func main() async {
        guard let trust = LoopbackWire.trust,
            let token = ProcessInfo.processInfo.environment["VEY_TEST_TOKEN"], token.utf8.count == 43
        else { exit(2) }
        let mode = CommandLine.arguments[1]
        do {
            try await run(mode: mode, token: token, trust: trust)
            print("PASS \(mode)")
        } catch {
            // Never print documents, decoded text, request metadata or raw errors.
            let snapshot = trust.snapshot
            let counts = "verified=\(snapshot.verified) rejected=\(snapshot.rejected)"
            let line = (error as? Check)?.line ?? 0
            let code = (error as NSError).code
            let status = await MemoryTraffic.shared.code
            print("FAIL \(mode) line=\(line) code=\(code) \(counts) http=\(status)")
            exit(1)
        }
    }
}

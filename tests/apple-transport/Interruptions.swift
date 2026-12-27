// SPDX-License-Identifier: MIT
import Foundation

// The fixture runner installs this protocol before creating an ephemeral session.
final class OfflineProtocol: URLProtocol, @unchecked Sendable {
    enum Scenario { case beforeHeaders, firstLine, visible, terminal, truncated, complete }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var current = Scenario.beforeHeaders
    nonisolated(unsafe) private static var attempts = 0
    static var count: Int { lock.withLock { attempts } }
    static func reset(_ value: Scenario) { lock.withLock { current = value; attempts = 0 } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.host == "transport.invalid", request.httpMethod == "POST" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let stage = Self.lock.withLock { Self.attempts += 1; return Self.current }
        let failure = URLError(.networkConnectionLost, userInfo: [NSLocalizedDescriptionKey: "private-body"])
        if stage == .beforeHeaders {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let first = #"data: {"choices":[{"delta":{"content":"A"}}]}"# + "\n"
        let second = #"data: {"choices":[{"delta":{"content":"B"}}]}"# + "\n\n"
        let end = #"data: {"choices":[{"delta":{},"finish_reason":"stop"}],"usage":{"prompt_tokens":17,"completion_tokens":2}}"# + "\n\n"
        client?.urlProtocol(self, didLoad: Data((stage == .firstLine ? first : first + "\n").utf8))
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.010) { [self] in
            if stage != .firstLine { client?.urlProtocol(self, didLoad: Data(second.utf8)) }
            if stage == .terminal || stage == .complete {
                client?.urlProtocol(self, didLoad: Data(end.utf8))
            }
            // Give URLSession time to deliver the last accepted frame before
            // failing. A synchronous failure can discard queued protocol data.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.010) { [self] in
                if stage == .complete || stage == .truncated {
                    client?.urlProtocolDidFinishLoading(self)
                } else {
                    client?.urlProtocol(self, didFailWithError: failure)
                }
            }
        }
    }
}

private func expect(_ success: Bool, _ line: Int = #line) {
    if !success {
        print("Interrupted stream check failed at line", line)
        exit(1)
    }
}

@main struct Interruptions {
    static func main() async { await run() }
    private static func run() async {
        let route = ServiceRoute(id: "interruption", provider: "openai", model: "text",
                                 baseURL: "https://transport.invalid/v1", apiKey: "")
        for stage in [OfflineProtocol.Scenario.beforeHeaders, .firstLine, .visible, .terminal, .truncated, .complete] {
            OfflineProtocol.reset(stage)
            var bytes = 0
            var observed: ChatTiming?
            do {
                let answer = try await ChatTransport.receive(
                    Exchange(), route: route, service: Service(), system: "",
                    messages: [["role": "user", "content": "Example"]], tools: [], effort: "none",
                    stream: true, onTiming: { observed = $0 }, onDelta: { bytes += $0.utf8.count })
                expect(stage == .complete && answer.done)
            } catch {
                if stage == .truncated {
                    expect((error as? VeyFault) == .native("truncated_stream"))
                } else {
                    expect(stage != .complete && (error as? URLError)?.code == .networkConnectionLost)
                }
                expect(ChatTransport.next(error, hasKey: true, hasProvider: true, started: bytes > 0) == "stop")
                expect(!describe(error).contains("private-body"))
            }
            expect(OfflineProtocol.count == 1)
            guard let timing = observed, let last = timing.attempts.last else { expect(false); return }
            expect(timing.elapsedMS != nil && last.resumed != nil)
            expect((last.headers != nil) == (stage != .beforeHeaders))
            expect((timing.firstEventMS != nil) == (bytes > 0))
            expect(bytes == (stage == .firstLine || stage == .beforeHeaders ? 0 : 2))
            if stage == .terminal {
                expect(timing.terminalUsage?.input == 17 && timing.terminalUsage?.output == 2)
            } else {
                expect(timing.terminalUsage == nil)
            }
        }
        print("Interrupted POST, terminal usage, visibility and no-replay checks passed.")
    }
}

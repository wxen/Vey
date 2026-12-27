// SPDX-License-Identifier: MIT
import Foundation

// The session seam intercepts all traffic. No DNS, account, device or network is involved.
final class OfflineProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var reply = (0, Data())
    nonisolated(unsafe) private static var calls = 0
    static func start(_ code: Int, _ bytes: Data) {
        lock.withLock { reply = (code, bytes); calls = 0 }
    }
    static var attempts: Int { lock.withLock { calls } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.host == "model.invalid" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (code, bytes) = Self.lock.withLock { Self.calls += 1; return Self.reply }
        let http = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        if !bytes.isEmpty {
            client?.urlProtocol(self, didLoad: bytes.prefix(5))
            client?.urlProtocol(self, didLoad: bytes.dropFirst(5))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func expect(_ value: Bool, _ line: Int = #line) {
    if !value { print("Model error check failed at line", line); exit(1) }
}

@main struct BalanceChecks {
    static let model = ServiceRoute(id: "chat", provider: "openai", model: "example",
                                    baseURL: "https://model.invalid/v1", apiKey: "")
    static func rejected(_ status: Int, _ body: Data, _ expected: NetworkFault, stream: Bool) async {
        OfflineProtocol.start(status, body)
        var output = ""
        do {
            _ = try await ChatTransport.receive(
                Exchange(), route: model, service: Service(), system: "",
                messages: [["role": "user", "content": "What does insufficient_balance mean?"]],
                tools: [], effort: "none", stream: stream, onDelta: { output += $0 })
            expect(false)
        } catch {
            expect((error as? NetworkFault) == expected)
            expect(!describe(error).contains("DO-NOT-EXPORT"))
            if case .insufficientBalance(let original) = expected {
                expect(original == status && describe(error).contains("insufficient credit"))
                for started in [false, true] {
                    for key in [false, true] {
                        for provider in [false, true] {
                            let result = ChatTransport.next(error, hasKey: key, hasProvider: provider, started: started)
                            if status == 429 && !started && (key || provider) {
                                expect(result == (key ? "next_key" : "next_provider"))
                                expect(result == ChatTransport.next(NetworkFault.http(429), hasKey: key,
                                                                     hasProvider: provider, started: false))
                            } else {
                                expect(result == "stop")
                            }
                        }
                    }
                }
            }
        }
        expect(OfflineProtocol.attempts == 1 && output.isEmpty)
    }
    static func main() async throws {
        let examples = [
            (400, #"{"error":{"code":"Arrearage","message":"DO-NOT-EXPORT"}}"#),
            (402, #"{"error":{"type":"insufficient_balance_error","message":"DO-NOT-EXPORT"}}"#),
            (403, #"{"error":{"code":"insufficient_balance","message":"DO-NOT-EXPORT"}}"#),
            (429, #"{"error":{"code":"credit_balance_exhausted","message":"DO-NOT-EXPORT"}}"#),
        ]
        for stream in [false, true] {
            for (status, json) in examples {
                let bytes = Data(json.utf8)
                await rejected(status, bytes, .insufficientBalance(status), stream: stream)
                await rejected(status, Data(), .http(status), stream: stream)
                await rejected(401, bytes, .http(401), stream: stream)
                await rejected(407, bytes, .http(407), stream: stream)
                await rejected(status, bytes + Data(repeating: 32, count: 8193 - bytes.count),
                               .http(status), stream: stream)
            }
            await rejected(403, Data(#"{"error":{"code":"invalid_api_key"}}"#.utf8), .http(403), stream: stream)
            await rejected(429, Data(#"{"error":{"code":"rate_limit_exceeded"}}"#.utf8), .http(429), stream: stream)
            await rejected(400, Data(#"{"error":{"code":"context_length_exceeded"}}"#.utf8), .contextLimit, stream: stream)
            await rejected(403, Data(#"{"choices":[],"error":{"code":"insufficient_balance"}}"#.utf8),
                           .http(403), stream: stream)
            await rejected(403, Data(#"{"error":{"code":"invalid_api_key","code":"insufficient_balance"}}"#.utf8),
                           .http(403), stream: stream)
            let raw = Data(#"{"error":{"code":"insufficient_balance"}}"#.utf8) + Data([255])
            await rejected(403, raw, .http(403), stream: stream)
        }
        let listing = URLRequest(url: URL(string: model.baseURL + "/models")!)
        OfflineProtocol.start(403, Data(examples[2].1.utf8))
        do {
            _ = try await Wire.data(listing, route: Native.modelRoute(model))
            expect(false)
        } catch NetworkFault.insufficientBalance(403) {}
        expect(OfflineProtocol.attempts == 1)
        OfflineProtocol.start(403, Data(examples[2].1.utf8))
        let (bytes, response) = try await Wire.data(listing, route: model)
        expect(bytes.isEmpty && response.statusCode == 403 && OfflineProtocol.attempts == 1)
        expect(ChatTransport.next(NetworkFault.http(429), hasKey: true, hasProvider: true, started: false) == "next_key")
        let mixed = #"{"output":[{"type":"message"}],"error":{"code":"credit_balance_exhausted"}}"#
        do {
            _ = try Native.provider(["op": "parse", "provider": "openai-responses", "data": mixed])
            expect(false)
        } catch {
            expect((error as? VeyFault) == .native("provider_error"))
            expect(ChatTransport.next(error, hasKey: true, hasProvider: true, started: false) == "stop")
        }
        print("Apple model rejections, malformed envelopes and non-replay checks passed.")
    }
}

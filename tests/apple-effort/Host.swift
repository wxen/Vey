// SPDX-License-Identifier: MIT
import SwiftUI

// Compile the production comparison view without mounting an application.
@Observable final class Session {
    var prefs = Preferences()
    var selected: Service?
    var chatPreferences: Preferences { prefs.forChat(preferred: selected?.id) }
    func fail(_ error: Error) {}
}
struct Destination: View {
    enum Target { case services }
    init(_ target: Target) {}
    var body: some View { EmptyView() }
}
enum Platform { static func copy(_ text: String) {} }
func uuid() -> String { UUID().uuidString }
enum Vault { static func read(_ key: String) throws -> String { throw VeyFault.keychain } }
enum Home { static func directory() throws -> URL { throw VeyFault.database } }

// Both paths are in memory. No URLSession, credential lookup or endpoint is used.
extension ChatTransport { typealias Wire = Fixture }
enum Connectors {
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        try await Fixture.shared.reply(request, route: route)
    }
}
actor Fixture {
    static let shared = Fixture()
    private(set) var requests = 0
    private(set) var body = Data()
    func reply(_ request: URLRequest, route: ServiceRoute) throws -> Data {
        guard route.apiKey.isEmpty, request.value(forHTTPHeaderField: "Authorization") == nil,
            request.httpMethod == "POST", let bytes = request.httpBody
        else { throw VeyFault.config }
        requests += 1
        body = bytes
        if route.id == "http" { throw NetworkFault.http(400) }
        let packet: Object
        switch route.provider {
        case "openai-responses":
            packet = [
                "status": "completed",
                "output": [
                    ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "ok"]]]
                ],
                "usage": ["output_tokens_details": ["reasoning_tokens": 9]],
            ]
        case "anthropic":
            packet = ["type": "message", "content": [["type": "text", "text": "ok"]], "stop_reason": "end_turn"]
        case "google":
            packet = [
                "candidates": [["content": ["parts": [["text": "ok"]]], "finishReason": "STOP"]],
                "usageMetadata": ["thoughtsTokenCount": 9],
            ]
        default:
            var part: Object = ["role": "assistant", "content": "ok"]
            if ["declined", "refused-at-limit"].contains(route.id) { part = ["refusal": "declined"] }
            if route.id == "empty" { part = ["content": ""] }
            if route.id == "call" {
                part["tool_calls"] = [
                    [
                        "id": "a", "type": "function",
                        "function": ["name": "test", "arguments": "{}"],
                    ]
                ]
            }
            let terminal =
                route.id == "call"
                ? "tool_calls"
                : route.id == "context" ? "model_context_window_exceeded"
                : ["partial", "empty", "refused-at-limit"].contains(route.id) ? "length" : "stop"
            packet = [
                "choices": [["message": part, "finish_reason": terminal]],
                "usage": ["completion_tokens_details": ["reasoning_tokens": 9]],
            ]
        }
        return try JSONSerialization.data(withJSONObject: packet)
    }

    static func stream(
        _ request: URLRequest, route: ServiceRoute, receive: (Data) async throws -> Void
    ) async throws -> HTTPURLResponse {
        let bytes = try await shared.reply(request, route: route)
        var event = try Native.object(bytes)
        let usage = event.removeValue(forKey: "usage") as? Object ?? [:]
        let body = try Native.object(request.httpBody ?? Data())
        var wire = Data("data: ".utf8) + (try JSONSerialization.data(withJSONObject: event))
        if body.object("stream_options").flag("include_usage") {
            let report: Object = ["choices": [], "usage": usage]
            wire += Data("\n\ndata: ".utf8) + (try JSONSerialization.data(withJSONObject: report))
        }
        wire += Data("\n\ndata: [DONE]\n\n".utf8)
        for i in stride(from: 0, to: wire.count, by: 13) {
            try await receive(wire.subdata(in: i..<min(i + 13, wire.count)))
        }
        guard let url = request.url,
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { throw NetworkFault.response }
        return response
    }
}

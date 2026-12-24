// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

private func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func stable(_ value: Any) throws -> Data {
    Data(try Native.json(value).utf8)
}

private func require(_ ok: Bool) throws {
    if !ok { throw VeyFault.malformed }
}

// Capture the provider's exact body member before Foundation can reorder dictionaries.
// This second invocation uses a fresh context and the same request parameters.
private func providerBytes(_ params: Object, expected: Object) throws -> Data {
    guard let context = aip_context_new() else { throw VeyFault.malformed }
    defer { aip_context_free(context) }
    guard let encoded = aip_context_call(context, try Native.json(params)) else { throw VeyFault.malformed }
    defer { aip_free(encoded) }
    let packet = Data(bytes: encoded, count: strlen(encoded))
    try require(stable(Native.object(packet)) == stable(expected))
    guard let mark = packet.range(of: Data("\"body\":".utf8)),
          mark.upperBound < packet.count, packet[mark.upperBound] == 123 else { throw VeyFault.malformed }
    let start = mark.upperBound
    var objectDepth = 0, quote = false, escape = false
    for pos in start..<packet.count {
        let byte = packet[pos]
        if escape { escape = false; continue }
        if quote && byte == 92 { escape = true; continue }
        if byte == 34 { quote.toggle(); continue }
        if quote { continue }
        if byte == 123 { objectDepth += 1 }
        if byte == 125 { objectDepth -= 1 }
        if objectDepth == 0 {
            let body = packet.subdata(in: start..<(pos + 1))
            try require(stable(Native.object(body)) == stable(expected.object("body")))
            return body
        }
    }
    throw VeyFault.malformed
}

private struct Row: Decodable {
    let sonnet: Bool
    let first: String
    let earlier: String?
    let follow: String?
}

private func project(_ item: Row, store: LocalStore) async throws -> Object {
    let family = item.sonnet ? "anthropic" : "openai-responses"
    let model = item.sonnet ? "claude-sonnet-5-6" : "gpt-6.3-astra"
    let root = item.sonnet ? "https://example.org/anthropic/v1" : "https://api.openai.com/v1"
    let service = Service(id: "offline", name: "Local projection", kind: .chat, provider: family,
                          baseURL: root, model: model, stream: true)
    var settings = Preferences()
    settings.services = [service]
    settings.depth = 0
    settings.enabledTools = false
    settings.useMemory = false
    settings.useDocuments = false
    settings.autoFallback = false
    try require(settings.contextBudget == 24_576 && settings.effort == "auto")
    let conversation = Conversation(id: "temporary", title: "", privateMode: true)
    var history = [Message(role: "user", text: item.first)]
    if let previous = item.earlier, let user = item.follow {
        history.append(Message(role: "assistant", text: previous))
        history.append(Message(role: "user", text: user))
    } else {
        try require(item.earlier == nil && item.follow == nil)
    }
    let turn = UserTurn(conversation: conversation, history: history, research: false, image: nil, mime: nil)
    let agent = Agent(prefs: settings, store: store, events: { _ in }, allow: { _ in false })
    let (projection, messages, tools) = try await agent.prepare(turn, routes: settings.ordered(.chat))
    try require(tools.selected.isEmpty && tools.memories.isEmpty && tools.documents.isEmpty)
    try require(messages.count == history.count && projection.integer("omitted_messages") == 0)
    for (row, message) in zip(messages, history) {
        try require(row.string("role") == message.role && row.string("content").utf8.elementsEqual(message.text.utf8))
    }
    let system = projection.string("system"), depth = projection.string("depth")
    let limit = ["high", "max"].contains(depth) ? 16_384 : 8_192
    let route = ServiceRoute(id: service.id, provider: family, model: model, baseURL: root, apiKey: "")
    let (params, packet, request) = try ChatTransport.offline(
        Exchange(), route: route, service: service, system: system, messages: messages,
        tools: tools.selected, effort: depth, stream: service.stream, budget: limit)
    guard let raw = request.httpBody else { throw VeyFault.malformed }
    try require(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == nil
        && request.value(forHTTPHeaderField: "x-api-key") == nil)
    let object = try Native.object(raw)
    try require(object.string("model") == model && object.flag("stream") && object["tools"] == nil)
    try require(object.integer(item.sonnet ? "max_tokens" : "max_output_tokens") == limit)
    try require(object.string(item.sonnet ? "system" : "instructions") == system)
    let canonical = try stable(object)
    try require(canonical == stable(packet.object("body")))
    let provider = try providerBytes(params, expected: packet)
    return [
        "promptDigest": digest(Data(system.utf8)), "plannedDepth": depth,
        "preparedTokens": projection.integer("estimated_tokens"),
        "projectionDigest": digest(try stable(projection)), "messagesDigest": digest(try stable(messages)),
        "providerDigest": digest(provider), "canonicalDigest": digest(canonical), "rawDigest": digest(raw)
    ]
}

@main struct Projection {
    static func main() async {
        do {
            let input = FileHandle.standardInput.readDataToEndOfFile()
            let rows = try JSONDecoder().decode([Row].self, from: input)
            try require(!rows.isEmpty && rows.count <= 30)
            let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            let store = LocalStore(at: scratch.appendingPathComponent("empty.sqlite"), origin: "offline")
            var output = [Object]()
            for item in rows { output.append(try await project(item, store: store)) }
            FileHandle.standardOutput.write(try stable(output))
        } catch {
            // Rejected inputs, Foundation errors and provider diagnostics never enter logs.
            exit(2)
        }
    }
}

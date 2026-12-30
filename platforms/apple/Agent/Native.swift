import Foundation

typealias Object = [String: Any]

enum VeyFault: Error, Equatable {
    case noProvider, disabled, keychain, database, malformed, toolDenied, invalidFile, unavailable, config,
        permission
    case native(String)
}
extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func integer(_ key: String) -> Int { self[key] as? Int ?? 0 }
    func object(_ key: String) -> Object { self[key] as? Object ?? [:] }
    func objects(_ key: String) -> [Object] { self[key] as? [Object] ?? [] }
}

enum Native {
    typealias Pointer = UnsafeMutablePointer<CChar>
    // Release temporary Foundation objects before the worker starts the next
    // synchronous bridge. A queued client can make many calls between waits.
    static func json(_ value: Any) throws -> String {
        try autoreleasepool {
            guard JSONSerialization.isValidJSONObject(value) else { throw VeyFault.malformed }
            return String(
                decoding: try JSONSerialization.data(
                    withJSONObject: value, options: [.withoutEscapingSlashes, .sortedKeys]), as: UTF8.self)
        }
    }
    static func object(_ data: Data) throws -> Object {
        try autoreleasepool {
            guard let o = try JSONSerialization.jsonObject(with: data) as? Object else { throw VeyFault.malformed }
            return o
        }
    }
    static func unpack(_ p: Pointer?, _ free: (Pointer?) -> Void, deepSeekSearch: Bool = false) throws -> Object {
        guard let p else { throw VeyFault.malformed }
        defer { free(p) }
        let data = Data(bytesNoCopy: p, count: strlen(p), deallocator: .none)
        let obj = try object(data)
        if !obj.flag("ok") {
            // Only the search decoder sets a positive failure count when no
            // row survived. A top-level provider error has no such receipt.
            if deepSeekSearch, obj.string("error") == "provider_error",
               let count = obj["failedCount"] as? Int, (1...100).contains(count) {
                throw VeyFault.native("web_results_filtered")
            }
            let code = obj.object("error").string("code")
            throw VeyFault.native(code.isEmpty ? obj.string("error") : code)
        }
        return obj
    }
    static func tools(_ value: Object) throws -> Object {
        try unpack(vey_tools(json(value)), vey_tools_free)
    }
    static func agent(_ value: Object) throws -> Object {
        try unpack(vey_agents(json(value)), vey_agents_free)
    }
    static func provider(_ value: Object) throws -> Object {
        let search = value.string("webAction") == "search" && value.string("provider") == "deepseek"
            && value.string("op") == "parse"
        return try unpack(aip_call(json(value)), aip_free, deepSeekSearch: search)
    }
    static func modelRoute(_ supplied: ServiceRoute) -> ServiceRoute {
        var route = supplied
        let format = route.provider
        guard ["openai", "openai-responses", "anthropic", "google", "deepseek"].contains(format) else {
            return route
        }
        route.balanceRejected = { status, bytes in
            guard [400, 402, 403, 429].contains(status), !bytes.isEmpty, bytes.count <= 8192,
                let text = String(data: bytes, encoding: .utf8) else { return false }
            let diagnosis = try? Native.provider([
                "op": "classifyModelRejection", "provider": format, "status": status, "data": text,
            ])
            return diagnosis?.string("reason") == "balance_rejected"
        }
        return route
    }
    static func request(_ packet: Object, for route: ServiceRoute) throws -> URLRequest {
        guard let url = URL(string: packet.string("url")), route.accepts(url) else {
            throw NetworkFault.originMismatch
        }
        var req = URLRequest(url: url)
        req.httpMethod = packet.string("method")
        for (k, v) in packet.object("headers") {
            guard let text = v as? String, !text.contains("\r"), !text.contains("\n") else {
                throw VeyFault.malformed
            }
            req.setValue(text, forHTTPHeaderField: k)
        }
        if let body = packet["body"], !(body is NSNull), req.httpMethod != "GET" {
            // The Messages continuation contract compares the key order of
            // schemas and output settings across requests.
            let options: JSONSerialization.WritingOptions = route.provider == "anthropic"
                ? [.withoutEscapingSlashes, .sortedKeys] : [.withoutEscapingSlashes]
            req.httpBody = try autoreleasepool {
                try JSONSerialization.data(withJSONObject: body, options: options)
            }
        }
        return req
    }
}

/// Owns provider continuity only for this one exchange. Never store or export the handle.
final class Exchange {
    private let handle: OpaquePointer
    init() throws {
        guard let h = aip_context_new() else { throw VeyFault.malformed }
        handle = h
    }
    deinit { aip_context_free(handle) }
    func run(_ args: Object) throws -> Object {
        try Native.unpack(aip_context_call(handle, Native.json(args)), aip_free)
    }
    func stream(_ provider: String, incremental: Bool) throws -> DecoderStream {
        let settings: Object = ["provider": provider, "incrementalTools": incremental]
        guard let s = aip_context_stream_new(handle, try Native.json(settings)) else { throw VeyFault.malformed }
        return DecoderStream(s, owner: self)
    }
}

final class DecoderStream {
    private let handle: OpaquePointer
    private let owner: Exchange
    fileprivate init(_ p: OpaquePointer, owner: Exchange) { handle = p; self.owner = owner }
    deinit { aip_stream_free(handle) }
    func push(_ data: Data, end: Bool = false) throws -> Object {
        try data.withUnsafeBytes { bytes in
            try Native.unpack(aip_stream_push(handle, bytes.baseAddress, bytes.count, end ? 1 : 0), aip_free)
        }
    }
}

enum Encode {
    static func object<T: Encodable>(_ item: T) throws -> Object { try Native.object(JSONEncoder().encode(item)) }
    static func read<T: Decodable>(_ type: T.Type, _ object: Object) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }
}

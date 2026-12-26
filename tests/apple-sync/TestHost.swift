// SPDX-License-Identifier: MIT
// Isolated boundary for tests. No application settings, system Keychain
// account, real device or network service is opened by this target.
import Foundation
import Observation

enum VeyFault: Error { case config, database, invalidFile, disabled }
enum NetworkFault: Error { case invalidProxy, missingKey, originMismatch }
struct ServiceRoute {
    let id, provider, model, baseURL, apiKey, voice: String
    let proxyID, proxyURL: String?
    let directOnProxyAuth: Bool
    let concurrency, proxyConcurrency, requestsPerMinute: Int
    let timeout: Double
    var webTrial = false
}
enum Wire {
    static func accepts(_ value: URL) -> Bool { false }
    static func validateProxy(_ raw: String) throws -> URLComponents { throw NetworkFault.invalidProxy }
}
enum Vault {
    static func read(_ key: String) throws -> String { throw NetworkFault.missingKey }
    static func write(_ data: String, as key: String) throws -> String { throw VeyFault.config }
}
enum Native {
    typealias Pointer = UnsafeMutablePointer<CChar>
    static func json(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }
    static func object(_ data: Data) throws -> Object {
        guard let object = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw VeyFault.database
        }
        return object
    }
    static func unpack(_ p: Pointer?, _ release: (Pointer?) -> Void) throws -> Object {
        guard let p else { throw VeyFault.database }
        defer { release(p) }
        let value = try object(Data(String(cString: p).utf8))
        guard value.flag("ok") else { throw VeyFault.database }
        return value
    }
}
enum Encode {
    static func read<T: Decodable>(_ type: T.Type, _ value: Object) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: value))
    }
    static func object<T: Encodable>(_ value: T) throws -> Object {
        try Native.object(JSONEncoder().encode(value))
    }
}
typealias Object = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func object(_ key: String) -> Object { self[key] as? Object ?? [:] }
    func objects(_ key: String) -> [Object] { self[key] as? [Object] ?? [] }
    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func integer(_ key: String) -> Int { self[key] as? Int ?? 0 }
}

@MainActor @Observable final class Session {
    let store: LocalStore
    var prefs = Preferences()
    var conversations = [Conversation]()
    var messages = [Message]()
    var current = Conversation(title: "")
    var memory = [Recall]()
    var notebookRevision = 0
    var running = false
    var hasOlder = false
    init(_ store: LocalStore) { self.store = store }
    func refresh() async {
        conversations = (try? await store.threads()) ?? []
        memory = (try? await store.recalls()) ?? []
    }
    func update(_ next: Preferences) throws { prefs = next }
}
func L(_ value: String) -> String { value }

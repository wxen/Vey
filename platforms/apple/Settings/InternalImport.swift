#if VEY_INTERNAL
    import Foundation
    import CryptoKit

    enum InternalImport {
        static var available: Bool { Bundle.main.url(forResource: "Preset", withExtension: "vdat") != nil }
        static func decode(_ bytes: Data, code: String) throws -> Object {
            guard let key = Data(base64Encoded: code.trimmingCharacters(in: .whitespacesAndNewlines)),
                key.count == 16
            else { throw VeyFault.config }
            let plain = try AES.GCM.open(
                AES.GCM.SealedBox(combined: bytes), using: SymmetricKey(data: key),
                authenticating: Data("app.wxen.vey.internal/v1".utf8))
            return try Native.object(plain)
        }
        static func apply(code: String, to input: Preferences) throws -> Preferences {
            guard let url = Bundle.main.url(forResource: "Preset", withExtension: "vdat"),
                input.services.allSatisfy({ $0.kind == .catalog })
            else { throw VeyFault.config }
            let data = try decode(Data(contentsOf: url), code: code)
            guard data.integer("version") == 1, let keys = data["tokens"] as? [String], !keys.isEmpty else {
                throw VeyFault.config
            }
            let route = data.string("proxy")
            _ = try Wire.validateProxy(route)
            var written = [String]()
            do {
                var p = input
                let profile = ProxyProfile(name: "Tokyo", secretID: try Vault.write(route), concurrency: 24)
                written.append(profile.secretID)
                p.proxies.append(profile)
                for tool in WebTool.allCases where p.webRouting[tool.rawValue] == nil {
                    p.bindProxy(tool.rawValue, proxy: profile.id)
                }
                func add(_ i: Int) throws -> String {
                    guard keys.indices.contains(i - 1) else { throw VeyFault.config }
                    let id = try Vault.write(keys[i - 1])
                    written.append(id)
                    return id
                }
                for (i, entry) in data.objects("services").enumerated() {
                    let provider = entry.string("provider")
                    guard let kind = ServiceKind.allCases.first(where: { $0.adapters.contains(provider) }) else {
                        throw VeyFault.config
                    }
                    var s = Service.preset(kind, provider)
                    s.baseURL = entry.string("baseURL")
                    s.model = entry.string("model")
                    s.voice = entry.string("voice")
                    s.enabled = entry["enabled"] as? Bool ?? true
                    s.proxyID = entry.flag("proxied") ? profile.id : nil
                    s.keyID = try add(entry.integer("keyIndex"))
                    if entry.integer("alternateKeyIndex") > 0 {
                        s.alternateKeyID = try add(entry.integer("alternateKeyIndex"))
                    }
                    s.priority = i
                    s.concurrency = 20
                    s.timeout = kind == .video ? 420 : 180
                    if kind == .chat { s.name = s.model }
                    if entry.string("id").hasPrefix("closeai-") && kind != .chat { s.name = "CloseAI · " + s.model }
                    if provider == "deepseek" { p.memoryModel = s.id; p.narrator = s.id }
                    if p.selectedChat == nil && kind == .chat { p.selectedChat = s.id }
                    p.services.append(try s.validated())
                }
                p.autoFallback = true
                p.selectNextOnRefusal = true
                p.theme = ChatTheme()
                p.language = "zh"
                try p.save()
                return p
            } catch {
                for id in written { try? Vault.remove(id) }
                throw error
            }
        }
    }
#endif

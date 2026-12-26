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
        static func keepsSettings(_ input: Preferences) -> Bool {
            input.services.contains { $0.kind != .catalog } || !input.proxies.isEmpty
                || !input.webRouting.isEmpty || input.selectedChat != nil
        }
        static func mayOffer(_ prefs: Preferences) -> Bool {
            guard available else { return false }
            let installed = Set(prefs.presetServiceIDs ?? [])
            return !prefs.services.contains { installed.contains($0.id) }
        }

        // An existing operator profile is never replaced or silently rerouted.
        // New services remain inactive during a merge, including web and backup choices.
        static func apply(code: String, to input: Preferences) throws -> Preferences {
            guard mayOffer(input), let url = Bundle.main.url(forResource: "Preset", withExtension: "vdat")
            else { throw VeyFault.config }
            let data = try decode(Data(contentsOf: url), code: code)
            let entries = data.objects("services")
            guard data.integer("version") == 1, let keys = data["tokens"] as? [String],
                !keys.isEmpty, (1...128).contains(entries.count) else { throw VeyFault.config }
            let route = data.string("proxy")
            _ = try Wire.validateProxy(route)
            let pristine = !keepsSettings(input)
            let custom = input.services.filter { $0.kind != .catalog }
            var next = [(Service,Int,Int,Bool)]()
            for (i,entry) in entries.enumerated() {
                let provider = entry.string("provider")
                guard let kind = ServiceKind.allCases.first(where: { $0.adapters.contains(provider) }),
                    kind != .catalog, kind != .mcp else { throw VeyFault.config }
                var service = Service.preset(kind,provider)
                service.baseURL = entry.string("baseURL")
                service.model = entry.string("model")
                service.voice = entry.string("voice")
                service.enabled = pristine && (entry["enabled"] as? Bool ?? true)
                service.priority = pristine ? i : min(100, input.services.count + i)
                service.concurrency = 20
                service.timeout = kind == .video ? 420 : 180
                if kind == .chat { service.name = service.model }
                if entry.string("id").hasPrefix("closeai-") && kind != .chat { service.name = "CloseAI · " + service.model }
                let primary = entry.integer("keyIndex"), alternate = entry.integer("alternateKeyIndex")
                guard primary > 0, primary <= keys.count, alternate >= 0, alternate <= keys.count
                else { throw VeyFault.config }
                // Validate before writing keychain items. Match only routes already held on this device.
                service = try service.validated()
                let collision = custom.contains {
                    $0.kind == kind && $0.provider == provider && $0.baseURL == service.baseURL
                        && $0.model == service.model && $0.voice == service.voice
                }
                if collision { continue }
                next.append((service,primary,alternate,entry.flag("proxied")))
            }
            // A legacy installation may already have all services but no import marker.
            if next.isEmpty { return input }
            var written = [String]()
            do {
                var p = input
                func store(_ secret: String) throws -> String {
                    let id = try Vault.write(secret)
                    written.append(id)
                    return id
                }
                var proxyID: String?
                if pristine || next.contains(where: { $0.3 }) {
                    let profile = ProxyProfile(name: pristine ? "Tokyo" : "Tokyo · Vey Internal",
                                               secretID: try store(route), concurrency: 24)
                    proxyID = profile.id
                    p.proxies.append(profile)
                    if pristine {
                        for tool in WebTool.allCases { p.bindProxy(tool.rawValue, proxy: profile.id) }
                    }
                }
                for (item,primary,alternate,proxied) in next {
                    var service = item
                    service.proxyID = proxied ? proxyID : nil
                    service.keyID = try store(keys[primary - 1])
                    if alternate > 0 { service.alternateKeyID = try store(keys[alternate - 1]) }
                    if pristine {
                        if service.provider == "deepseek" { p.memoryModel = service.id; p.narrator = service.id }
                        if p.selectedChat == nil && service.kind == .chat && service.enabled {
                            p.selectedChat = service.id
                        }
                    }
                    p.services.append(try service.validated())
                }
                p.presetServiceIDs = next.map { $0.0.id }
                if pristine {
                    p.autoFallback = true
                    p.selectNextOnRefusal = true
                    p.theme = ChatTheme()
                    p.language = "zh"
                }
                try p.save()
                return p
            } catch {
                for id in written { try? Vault.remove(id) }
                throw error
            }
        }
    }
#endif

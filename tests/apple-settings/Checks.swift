import CryptoKit
import Foundation

@main struct Checks {
    static func testGatewayDestinations() {
        let gateway = Plugin(id: "sub2api", name: "Sub2API", version: "1.0.0", kind: "model-provider",
                             adapter: "sub2api", description: [:], source: "official")
        var options = Preferences()
        options.installed = [gateway]
        var route = gateway.connection(priority: 0)
        route.keyID = "must-not-be-read"
        route.proxyID = "must-not-be-read"
        for root in ["https://gateway.example", "https://gateway.example:8443"] {
            for path in ["", "/", "/v1", "/v1/"] {
                route.baseURL = root + path
                precondition(options.gatewayKeyPage(for: route)?.absoluteString == root + "/keys")
            }
        }
        let invalid = ["", "http://gateway.example", "https://127.0.0.1/v1", "https://localhost",
                       "https://user@gateway.example", "https://gateway.example/prefix/v1",
                       "https://gateway.example/v1?k=synthetic", "https://gateway.example#tag",
                       "https://gateway.example/%76%31", "https://gateway.example:/",
                       "https://gateway.example:0", "https://gateway.example:65536",
                       "https://gateway.example/../v1", "https://gateway.example//",
                       "https://gateway.example\\path", "https://gate way.example"]
        for root in invalid {
            route.baseURL = root
            precondition(options.gatewayKeyPage(for: route) == nil)
        }
        route.baseURL = "https://gateway.example"
        route.provider = "deepseek"
        precondition(options.gatewayKeyPage(for: route) == nil)
        route.provider = "openai"
        route.pluginID = nil
        precondition(options.gatewayKeyPage(for: route) == nil)
        print("Gateway destinations passed 8 accepted origins and 18 exclusion checks. No browser launched.")
    }

    static func main() throws {
        testGatewayDestinations()
        let folder = try Home.directory()
        let input = folder.appendingPathComponent("Preset.vdat")
        let settings = folder.appendingPathComponent("settings.json")
        let codeFile = folder.appendingPathComponent("activation.txt")
        precondition(Preferences().theme.accent.hex == "#000000")
        precondition(Preferences().theme.resolvedAccent(dark: true).hex == "#FFFFFF")
        precondition(Preferences().theme.resolvedAccent(dark: false).hex == "#000000")
        if CommandLine.arguments.count == 2 {
            var former = Preferences()
            former.theme = ChatTheme()
            former.paletteRevision = nil
            try former.save()
            let updated = try Preferences.load()
            precondition(updated.paletteRevision == 1 && updated.theme == .veyDefault)
            var manual = updated
            manual.theme = ChatTheme()
            try manual.save()
            let stillBlue = try Preferences.load()
            precondition(stillBlue.theme == ChatTheme())
            former.theme.textSize = 19
            try former.save()
            let customized = try Preferences.load()
            precondition(customized.theme == former.theme)
            precondition(Preferences().theme.replyEmphasis == .subtle)
            // Old installs have no emphasis field. A migration must also keep
            // the user's size, palette and language.
            let saved = try Data(contentsOf: settings)
            var previous = try JSONSerialization.jsonObject(with: saved) as! [String: Any]
            var theme = previous["theme"] as! [String: Any]
            theme.removeValue(forKey: "replyEmphasis")
            previous["theme"] = theme
            try JSONSerialization.data(withJSONObject: previous).write(to: settings)
            let migrated = try Preferences.load()
            precondition(migrated.theme == customized.theme && migrated.language == customized.language)
            for weight in ReplyEmphasis.allCases {
                var preference = migrated
                preference.theme.replyEmphasis = weight
                try preference.save()
                let reopened = try Preferences.load()
                precondition(reopened.theme == preference.theme && reopened.theme.replyEmphasis == weight)
                precondition(reopened.selectedChat == preference.selectedChat)
            }
            print("Missing reply style and the three explicit appearance choices survived local settings reload.")
            var notes = migrated
            precondition(previous["replyNoteSearch"] == nil && notes.searchNotesDuringReply)
            notes.useMemory = true
            notes.searchNotesDuringReply = false
            try notes.save()
            let limited = try Preferences.load()
            precondition(limited == notes && limited.useMemory && !limited.allowsChatTool("memory_search"))
            notes.searchNotesDuringReply = true
            notes.setChatTool("memory_search", enabled: false)
            try notes.save()
            let blocked = try Preferences.load()
            precondition(blocked == notes && blocked.searchNotesDuringReply && !blocked.allowsChatTool("memory_search"))
            print("Missing lookup preference, initial matching and disabled saved notes survived a restart.")
            try FileManager.default.removeItem(at: settings)
        }
        if CommandLine.arguments.count == 2 {
            let key = SymmetricKey(size: .bits128)
            let code = key.withUnsafeBytes { Data($0).base64EncodedString() }
            let a: Object = [
                "provider": "anthropic", "model": "test-v1", "baseURL": "https://model.example/v1",
                "keyIndex": 1, "proxied": true, "alternateKeyIndex": 2,
            ]
            let b: Object = [
                "provider": "deepseek", "model": "example", "baseURL": "https://service.example",
                "keyIndex": 2, "proxied": false,
            ]
            let service: Object = [
                "services": [a, b], "version": 1, "proxy": "https://user:test@proxy.example:443",
                "tokens": ["synthetic-primary", "synthetic-backup"],
            ]
            let bytes = try JSONSerialization.data(withJSONObject: service)
            let sealed = try AES.GCM.seal(bytes, using: key, authenticating: Data("app.wxen.vey.internal/v1".utf8))
            try sealed.combined!.write(to: input)
            try Data(code.utf8).write(to: codeFile)
        }
        let code = try String(contentsOf: codeFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = try InternalImport.decode(Data(contentsOf: input), code: code)
        let original = payload.objects("services")
        let tokens = payload["tokens"] as! [String]
        precondition(InternalImport.available)
        let wrong = Data(repeating: 1, count: 16).base64EncodedString()
        do { _ = try InternalImport.apply(code: wrong, to: Preferences()); fatalError("unexpected unlock") } catch {
            precondition(Vault.secrets.isEmpty)
        }
        Vault.failOn = 2
        do {
            _ = try InternalImport.apply(code: code, to: Preferences()); fatalError("expected a write failure")
        } catch { precondition(Vault.secrets.isEmpty && !FileManager.default.fileExists(atPath: settings.path)) }
        Vault.failOn = nil
        var prefs = try InternalImport.apply(code: code, to: Preferences())
        precondition(prefs.proxies.count == 1 && prefs.proxies[0].concurrency == 24)
        let configured = prefs.services.filter { $0.kind != .catalog }
        precondition(configured.count == original.count && prefs.selectedChat == configured.first?.id)
        precondition(!Preferences().selectNextOnRefusal && prefs.selectNextOnRefusal)
        let ordered = prefs.ordered(.chat)
        precondition(ordered.count >= 2)
        for (index, service) in ordered.enumerated() {
            let proposed = prefs.nextSelection(after: service.id, current: prefs)
            precondition(proposed == (index + 1 < ordered.count ? ordered[index + 1] : nil))
        }
        var altered = prefs
        altered.selectNextOnRefusal = false
        precondition(prefs.nextSelection(after: ordered[0].id, current: altered) == nil)
        precondition(altered.nextSelection(after: ordered[0].id, current: prefs) == nil)
        altered = prefs
        altered.services.removeAll(where: { $0.id == ordered[1].id })
        precondition(prefs.nextSelection(after: ordered[0].id, current: altered) == nil)
        precondition(prefs.nextSelection(after: "absent", current: prefs) == nil)
        for (item, raw) in zip(configured, original) {
            let match = try Vault.read(item.keyID!)
            precondition(match == tokens[raw.integer("keyIndex") - 1])
            precondition(item.model == raw.string("model") && item.baseURL == raw.string("baseURL"))
            precondition(item.enabled == (raw["enabled"] as? Bool ?? true))
            precondition(item.proxyID == (raw.flag("proxied") ? prefs.proxies[0].id : nil))
            if item.enabled {
                let route = try prefs.route(item)
                precondition(route.apiKey == match)
                precondition(route.proxyURL == (raw.flag("proxied") ? payload.string("proxy") : nil))
                if raw.integer("alternateKeyIndex") > 0 {
                    let alternate = try prefs.route(item, alternate: true)
                    precondition(alternate.apiKey == tokens[raw.integer("alternateKeyIndex") - 1])
                }
            }
        }
        let profile = prefs.proxies[0]
        var controls = prefs
        let searchHost = "html.duckduckgo.com"
        let search = try controls.webRoute(.search, host: searchHost)
        let page = try controls.webRoute(.page, host: "reader.example")
        precondition(search.apiKey.isEmpty && page.apiKey.isEmpty && search.id != page.id)
        precondition(search.proxyURL == payload.string("proxy") && page.proxyID == profile.id)
        precondition(!page.directOnProxyAuth && !search.directOnProxyAuth)
        precondition(controls.proxyBindings.count == prefs.services.count + 2)
        controls.bindProxy(WebTool.page.rawValue, proxy: profile.id, fallback: true)
        let retry = try controls.webRoute(.page, host: "reader.example")
        precondition(retry.directOnProxyAuth && retry.proxyID == profile.id)
        controls.bindProxy(WebTool.page.rawValue, proxy: nil, fallback: true)
        let direct = try controls.webRoute(.page, host: "reader.example")
        precondition(direct.proxyID == nil && direct.proxyURL == nil && !direct.directOnProxyAuth)
        let unchanged = try controls.webRoute(.search, host: searchHost)
        precondition(unchanged.proxyID == profile.id && !unchanged.directOnProxyAuth)
        let invalid = try? controls.webRoute(.search, host: "other.example")
        precondition(invalid == nil)
        controls.proxies = []
        let missing = try? controls.webRoute(.search, host: searchHost)
        precondition(missing == nil)
        let fresh = try Preferences().webRoute(.search, host: searchHost)
        precondition(fresh.proxyURL == nil && !fresh.directOnProxyAuth && fresh.apiKey.isEmpty)
        let onDisk = try Data(contentsOf: settings)
        for secret in tokens + [payload.string("proxy"), code] {
            precondition(onDisk.range(of: Data(secret.utf8)) == nil)
        }
        let restored = try Preferences.load()
        precondition(restored == prefs && restored.theme == .veyDefault)
        prefs.services[2].name = "Edited by the operator"
        try prefs.save()
        let after = try Preferences.load()
        precondition(after.services[2].name == "Edited by the operator")
        do {
            _ = try InternalImport.apply(code: code, to: prefs); fatalError("preset overwrote existing settings")
        } catch {}
        precondition(!InternalImport.mayOffer(prefs))
        if CommandLine.arguments.count == 2 {
            var manual = Preferences()
            var prior = configured[1]
            prior.name = "Manually selected account"
            prior.keyID = try Vault.write("local-fixture-only")
            prior.priority = 19
            manual.services.append(prior)
            manual.selectedChat = prior.id
            manual.memoryModel = prior.id
            manual.narrator = prior.id
            manual.language = "ja"
            manual.confirmEveryTime = true
            manual.webRouting[WebTool.search.rawValue] = WebRouting()
            manual.approvals = ["prior"]
            precondition(InternalImport.mayOffer(manual))
            try manual.save()
            let preserved = Vault.secrets
            Vault.failOn = preserved.count + 1
            do {
                _ = try InternalImport.apply(code: code, to: manual)
                fatalError("expected a partial merge failure")
            } catch {
                let unchanged = try Preferences.load()
                precondition(unchanged == manual && Vault.secrets == preserved)
            }
            Vault.failOn = nil
            let combined = try InternalImport.apply(code: code, to: manual)
            precondition(Array(combined.services.prefix(manual.services.count)) == manual.services)
            precondition(combined.services.count == manual.services.count + 1)
            precondition(combined.services.last?.enabled == false && combined.services.last?.proxyID != nil)
            precondition(combined.selectedChat == prior.id && combined.memoryModel == prior.id && combined.narrator == prior.id)
            precondition(combined.language == "ja" && combined.confirmEveryTime && combined.approvals == manual.approvals)
            precondition(!combined.autoFallback && !combined.selectNextOnRefusal && combined.webRouting == manual.webRouting)
            precondition(!InternalImport.mayOffer(combined) && combined.ordered(.chat) == [prior])
            let afterMerge = try Preferences.load()
            let priorToken = try Vault.read(prior.keyID!)
            precondition(afterMerge == combined && priorToken == "local-fixture-only")
            print("Manual service, route and language preserved. Duplicate skipped. Inactive additions and rollback passed.")
        }
        Vault.secrets = [:]
        let service = Service.official[1], route = try Preferences().route(service)
        let url = URL(string: service.baseURL)!
        let raw = "https://raw.giteeusercontent.com/wxever/vey-plugins/raw/main/index.json"
        let candidates = [
            raw, raw + "?time=1", raw.replacingOccurrences(of: "https:", with: "http:"),
            raw.replacingOccurrences(of: ".com/", with: ".com.example/"), raw + "/other", "https://example.org",
        ]
        for (i, location) in candidates.enumerated() {
            let response = HTTPURLResponse(
                url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": location])!
            var req = URLRequest(url: url)
            precondition((route.publicMirror(req, redirect: response) != nil) == (i < 2))
            req.setValue("Bearer fixture", forHTTPHeaderField: "Authorization")
            precondition(route.publicMirror(req, redirect: response) == nil)
        }
        print(
            "Checked", configured.count,
            "profiles, primary and backup selection, rollback, editable persistence, secret separation and public redirect constraints"
        )
    }
}

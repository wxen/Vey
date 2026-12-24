// SPDX-License-Identifier: MIT
import Foundation

private actor CatalogFixtureSource {
    private(set) var calls = [String]()
    let data: Data
    let failed: Set<String>
    init(_ data: Data, failed: Set<String> = []) {
        self.data = data
        self.failed = failed
    }
    func get(_ repo: Service) throws -> [Plugin] {
        calls.append(repo.id)
        if failed.contains(repo.id) { throw NetworkFault.response }
        return try Connectors.decodeCatalog(data, source: repo.id)
    }
}

extension Checks {
    static func catalogChecks(_ file: URL) async throws {
        let bytes = try Data(contentsOf: URL(fileURLWithPath: "platforms/apple/Resources/OfficialCatalog.json"))
        let official = try Connectors.decodeCatalog(bytes, source: "official")
        precondition(official.map(\.localID) == ["official:local-text", "official:sub2api"])
        let json = String(decoding: bytes, as: UTF8.self)
        func reject(_ data: Data) {
            precondition((try? Connectors.decodeCatalog(data, source: "offline")) == nil)
        }
        let key = #""schema": 1"#
        for replacement in [
            #""schema": true"#, #""schema": 1.0"#, #""schema": 1, "schema": 1"#,
            #""schema": 1, "sch\u0065ma": 1"#, #""schema": 1, "extra": "ignored""#,
        ] {
            reject(Data(json.replacingOccurrences(of: key, with: replacement).utf8))
        }
        for marker in ["\u{E000}", "\u{202E}", "\u{007f}", "\u{0000}", "\u{200D}", #"\uFDD0"#,
            " leading", "trailing ", String(repeating: "名", count: 81)] {
            reject(Data(json.replacingOccurrences(of: "Vey Local Text", with: marker).utf8))
        }
        for (a, b) in [
            (#""adapter": "openai""#, #""adapter": "openai", "adapter": "google""#),
            (#""en":"#, #""url": "https://example.invalid", "en":"#),
            ("1.0.0", "01.0.0"), ("1.0.0", "1.0.0\n"), ("1.0.0", "1000000000.1.0"),
            ("local-text", "sub2api"), ("local-text", "bad--id"), ("local-text", "UPPER"),
            ("openai", "shell"), ("model-provider", "executable"),
        ] {
            reject(Data(json.replacingOccurrences(of: a, with: b).utf8))
        }
        reject(Data([0xef, 0xbb, 0xbf]) + bytes)
        reject(bytes + Data([0]))
        reject(bytes + Data(repeating: 32, count: 524288))
        reject(Data(String(repeating: "[", count: 4500).utf8))
        reject(Data(#"{"schema":1,"plugins":[]}"#.utf8))
        reject(Data())
        precondition(vey_catalog_valid(nil, Int.max) == 0)

        var a = Service.preset(.catalog)
        a.baseURL = "https://one.example/index.json"; a.name = "One"
        var b = Service.preset(.catalog)
        b.baseURL = "https://two.example/index.json"; b.name = "Two"
        var settings = Preferences()
        settings.services += [a, b]
        let first = CatalogFixtureSource(bytes)
        let fresh = try await CatalogShelf.refresh(settings, bundled: official) { repo, _ in try await first.get(repo) }
        let calls = await first.calls
        precondition(calls == ["catalog-github", a.id, b.id])
        precondition(fresh.received.count == 3 && Set(fresh.items.map(\.localID)).count == 6)
        let second = CatalogFixtureSource(bytes, failed: ["catalog-github"])
        let replica = try await CatalogShelf.refresh(settings, bundled: official) { repo, _ in try await second.get(repo) }
        let secondCalls = await second.calls
        precondition(secondCalls == ["catalog-github", "catalog-gitee", a.id, b.id])
        precondition(fresh.items == replica.items)

        for (source, items) in fresh.received { settings.cache(items, from: source) }
        let before = settings
        let stale = try await CatalogShelf.refresh(before, bundled: []) { _, _ in throw NetworkFault.overloaded }
        precondition(stale.received.isEmpty && stale.items == fresh.items)
        precondition(CatalogShelf.offline(before, bundled: []).items == fresh.items)
        settings.services[2].baseURL = "https://changed.example/index.json"
        settings.services[3].keyID = "rotated"
        precondition(!fresh.canApply(snapshot: before, current: settings))
        settings.clearStaleCatalogs()
        precondition(CatalogShelf.offline(settings, bundled: []).items == official)
        settings.services.removeAll(where: { $0.isOfficialCatalog })
        precondition(CatalogShelf.offline(settings, bundled: official).items.isEmpty)
        precondition(!settings.includesSource(of: official[1]))

        settings = before
        let other = fresh.items.first { $0.source == a.id && $0.id == "local-text" }!
        let fake = other.connection(priority: 4)
        precondition(!fake.isLocalConnector && fake.baseURL.isEmpty && fake.model.isEmpty && fake.keyID == nil)
        for item in fresh.items { try settings.install(item) }
        precondition(settings.installed.count == 6)
        let real = official[0].connection(priority: 5)
        precondition(real.isLocalConnector && real.baseURL == Service.localRoot && real.model == "vey-local")
        precondition(real.concurrency == 1 && !real.useTools && real.alternateKeyID == nil)
        try settings.checkBinding(real)
        var wrong = real
        wrong.provider = "google"
        precondition((try? settings.checkBinding(wrong)) == nil)
        let gateway = official[1]
        precondition(gateway.allowedProviders == ["openai", "openai-responses", "anthropic"])
        var hijack = gateway
        hijack.adapter = "anthropic"; hijack.version = "1.0.1"
        precondition(settings.change(for: hijack) == .incompatible)
        precondition((try? settings.install(hijack)) == nil)
        hijack = gateway; hijack.name = "Same version"
        precondition(settings.change(for: hijack) == .changed)
        precondition((try? settings.install(hijack)) == nil)
        var update = gateway
        update.version = "1.10.0"
        precondition(settings.change(for: update) == .upgrade)
        try settings.install(update)
        update.version = "1.9.8"
        precondition(settings.change(for: update) == .downgrade)
        precondition((try? settings.install(update)) == nil)
        settings.services += [real, fake]
        settings.uninstall(official[0])
        precondition(settings.installed.count == 5)
        let detached = settings.services.first(where: { $0.id == real.id })!
        precondition(!detached.enabled && detached.isLocalChat && detached.pluginID == nil)
        precondition(settings.services.contains(fake))
        precondition((try? settings.checkBinding(real)) == nil)
        var mockGateway = gateway.connection(priority: 2)
        mockGateway.baseURL = "https://api.example/v1"
        mockGateway.model = "sample"
        for provider in ServiceKind.chat.adapters {
            var route = mockGateway
            route.provider = provider
            precondition(((try? settings.checkBinding(route)) != nil) == gateway.allowedProviders.contains(provider))
            precondition(route.sharesCredentialScope(with: mockGateway) == (provider == mockGateway.provider))
        }
        var changed = mockGateway
        changed.baseURL = "https://api.example/other"
        precondition(!mockGateway.sharesCredentialScope(with: changed))
        changed = mockGateway
        changed.pluginID = nil
        precondition(!mockGateway.sharesCredentialScope(with: changed))
        let sample = try settings.route(mockGateway, transientKey: "one-check")
        precondition(sample.apiKey == "one-check" && mockGateway.keyID == nil)
        print("Catalog strict bytes, mirror fallback, offline cache, credentials, version and source checks passed")
    }
}

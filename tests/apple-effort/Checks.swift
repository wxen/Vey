// SPDX-License-Identifier: MIT
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
}
private func check(_ value: Bool, _ label: String, line: Int = #line) throws {
    if !value { throw Failure(description: "Effort check failed at line \(line) for \(label)") }
}

private let depths = ["auto", "low", "medium", "high", "max"]
private let standard = ["-", "low", "medium", "high", "max"]
private let extended = ["-", "low", "medium", "high", "xhigh"]
private let capped = ["-", "low", "medium", "high", "high"]
private let omitted = ["-", "-", "-", "-", "-"]
private let gemini = ["-", "LOW", "MEDIUM", "HIGH", "HIGH"]
private let neon = ["-", "LOW", "MEDIUM", "HIGH", "XHIGH"]
private let custom = "https://gateway.invalid/v1"

private struct Profile {
    let service: Service
    let expected: [String]
    let path: String
    let label: String
    init(_ provider: String, _ model: String, _ values: [String], endpoint: String? = nil) {
        var s = Service.preset(.chat, provider)
        if let endpoint { s.baseURL = endpoint }
        s.stream = false
        s.model = model
        service = s
        label = provider + "/" + model + (endpoint == nil ? "/provider" : "/custom")
        expected = values
        switch provider {
        case "openai-responses": path = "reasoning.effort"
        case "anthropic": path = "output_config.effort"
        case "google":
            path =
                "generationConfig.thinkingConfig."
                + (model == "gemini-2.5-flash-lite" ? "thinkingBudget" : "thinkingLevel")
        default: path = "reasoning_effort"
        }
    }
}

private func lookup(_ body: Object, _ path: String) -> String {
    var component: Any = body
    for key in path.split(separator: ".") {
        guard let next = (component as? Object)?[String(key)] else { return "-" }
        component = next
    }
    return String(describing: component)
}

private let profiles = [
    Profile("openai-responses", "gpt-6.3-astra", standard),
    Profile("openai-responses", "gpt-6.2-sol", standard),
    Profile("openai-responses", "gpt-6.1-terra", standard),
    Profile("openai-responses", "gpt-6-luna", standard),
    Profile("openai", "gpt-6.3-astra", extended),
    Profile("openai", "gpt-5.5", extended),
    Profile("openai-responses", "gpt-5.4-2026-03-05", extended),
    Profile("openai-responses", "gpt-5.3-codex", extended),
    Profile("openai-responses", "gpt-5.2-pro", ["-", "medium", "medium", "high", "xhigh"]),
    Profile("openai-responses", "gpt-5-pro", ["-", "high", "high", "high", "high"]),
    Profile("openai-responses", "gpt-5.1-codex-max", extended),
    Profile("openai", "gpt-5.1", capped),
    Profile("openai", "gpt-5", capped),
    Profile("openai", "o3-mini", capped),
    Profile("openai", "gpt-4o", omitted),
    Profile("anthropic", "claude-opus-5-6", standard),
    Profile("anthropic", "claude-sonnet-5-6", standard),
    Profile("anthropic", "claude-haiku-5-5", standard),
    Profile("anthropic", "claude-opus-4-8", standard),
    Profile("anthropic", "claude-sonnet-4-6", standard),
    Profile("anthropic", "claude-opus-4-5", capped),
    Profile("anthropic", "claude-haiku-4-5", omitted),
    Profile("google", "gemini-4-carbon", gemini),
    Profile("google", "gemini-4-neon", neon),
    Profile("google", "gemini-4-hydrogen", neon),
    Profile("google", "gemini-helium", neon),
    Profile("google", "gemini-3.8-flash", gemini),
    Profile("google", "gemini-3.1-pro-preview", gemini),
    Profile("google", "gemini-3-pro-preview", ["-", "LOW", "HIGH", "HIGH", "HIGH"]),
    Profile("google", "gemini-2.5-flash-lite", ["-", "512", "1024", "2048", "3072"]),
    Profile("deepseek", "deepseek-flash", ["-", "low", "high", "high", "max"]),
    Profile("deepseek", "deepseek-v4-pro", ["-", "low", "high", "high", "max"]),
    Profile("openai", "gpt-6.3-astra", extended, endpoint: custom),
    Profile("openai", "gpt-60-local", omitted, endpoint: custom),
    Profile("openai-responses", "private-model", omitted, endpoint: custom),
    Profile("deepseek", "deepseek-custom", omitted, endpoint: custom),
    Profile("anthropic", "claude-sonnet-5-private", omitted, endpoint: custom),
    Profile("google", "gemini-4-custom", omitted, endpoint: custom),
]

@main
private struct Checks {
    static let sharedNote = "No native effort mapping. Low, Medium and High share the same chat instructions. Context and output limits can still differ."
    static let maxNote = "No native effort mapping. Max asks the model to check the strongest alternative explanation."

    static func limitHint(_ n: Int) -> String {
        "  ·  " + L("Preview limit of {count} output tokens")
            .replacingOccurrences(of: "{count}", with: n.formatted())
    }

    static func sliderLimits() throws {
        try check(Language.table["Preview limit of {count} output tokens"]?.count == 3, "limit translations")
        var model = Service.preset(.chat, "deepseek")
        model.contextWindow = 1_000_000
        let high = "reasoning_effort = high"
        try check(try ModelLab.sliderHint(model, depth: "medium") == high + limitHint(8192), "ordinary medium")
        try check(try ModelLab.sliderHint(model, depth: "high") == high + limitHint(16384), "ordinary high")
        try check(try ModelLab.sliderHint(model, depth: "high", ordinary: false) == high, "dynamic budget")
        try check(try ModelLab.sliderHint(model, depth: "auto") == L("Vey chooses a level when you send."), "auto")
        model.contextWindow = 49152
        try check(try ModelLab.sliderHint(model, depth: "high") == high + limitHint(12288), "bounded high")
        model.extra = #"{"max_tokens":3100}"#
        try check(try ModelLab.sliderHint(model, depth: "high") == high + limitHint(3100), "custom cap")
        var gateway = Service.preset(.chat, "openai")
        gateway.baseURL = "https://gateway.example.org"
        gateway.model = "custom"
        gateway.extra = #"{"max_completion_tokens":1200,"max_tokens":700}"#
        let visible = try ModelLab.sliderHint(gateway, depth: "high")
        try check(visible == L(sharedNote), "ambiguous gateway aliases")
    }

    static func deliveryLabels() throws {
        let inactive: Object = ["effortSource": "unmapped", "appliedEffort": "auto", "outputLimit": 2048]
        try check(EffortReceipt([:]).apiLabel == L("Unavailable"), "missing receipt")
        try check(EffortReceipt(inactive).apiLabel == L("No effort field sent"), "unmapped receipt")
        try check(EffortReceipt(["effortSource": "limited"]).apiLabel == L("Output limit too small"), "limited")
        try check(EffortReceipt(["effortSource": "default"]).apiLabel == L("Service default"), "default")
        try check(EffortReceipt(["thinkingType": "enabled"]).apiLabel == "thinking.type = enabled", "explicit switch")
        let native: Object = ["effortField": "reasoning_effort", "effortValue": "high"]
        try check(EffortReceipt(native).apiLabel == "reasoning_effort = high", "explicit field")
        var model = Service.preset(.chat, "google")
        model.model = "gemini-2.5-flash-lite"
        model.contextWindow = 1024
        try check(try ModelLab.sliderHint(model, depth: "high") == L("Output limit too small"), "small window")
        model = Service.preset(.chat, "openai")
        model.model = "vey-local"
        model.baseURL = Service.localRoot
        model.pluginID = "official:local-text"
        model.extra = #"{"seed":314}"#
        for level in ["low", "medium", "high", "max"] {
            let text = level == "max" ? maxNote : sharedNote
            try check(Language.table[text]?.count == 3, "all localizations")
            try check(try ModelLab.sliderHint(model, depth: level) == L(text) + limitHint(2048), "local slider")
        }
    }

    static func compare(_ profile: Profile, depth: Int, usePrompt: Bool) async throws -> String {
        var prefs = Preferences()
        prefs.depth = depth
        let requested = depths[depth]
        let plan = depth == 0 && usePrompt ? 2 : depth
        let value = profile.expected[plan]
        let service = profile.service
        let json = try ModelLab.preview(service, prompt: "Hello", depth: requested, usePrompt: usePrompt)
        let preview = try Native.object(Data(json.utf8))
        let view = preview.object("effortReceipt")
        let actual = lookup(preview.object("body"), profile.path)
        let label = profile.label + "/" + requested
        let hint = try ModelLab.sliderHint(service, depth: requested)
        let suffix = limitHint(["high", "max"].contains(requested) ? 16384 : 8192)
        if requested == "auto" {
            try check(hint == L("Vey chooses a level when you send."), label)
        } else if value == "-" {
            try check(hint == L(requested == "max" ? maxNote : sharedNote) + suffix, label)
        } else {
            try check(hint == profile.path + " = " + value + suffix, label)
        }
        try check(actual == value, label)
        try check(preview.string("requestedEffort") == requested, label)
        try check(preview.string("plannedEffort") == depths[plan], label)
        try check(preview.flag("includedInstructions") == usePrompt, label)
        try check(view.integer("outputLimit") == 4096, label)
        try check(view.string("field") == (value == "-" ? "" : profile.path), label)
        try check((view["value"] as? String ?? "-") == value, label)
        let mode =
            value == "-"
            ? (plan == 0 ? "default" : "unmapped")
            : value.lowercased() == depths[plan] ? "native" : "mapped"
        try check(view.string("source") == mode, label)
        if service.provider == "anthropic", service.model.contains("-4-"), !service.model.hasSuffix("-4-5"),
            actual != "-"
        {
            try check(view.string("thinkingType") == "adaptive", label)
        }
        if service.provider == "deepseek" && actual != "-" {
            try check(view.string("thinkingType") == "enabled", label)
        }
        let row = await ModelLab.run(service, prefs: prefs, prompt: "Hello", usePrompt: usePrompt)
        let exported = try Encode.object(row)
        let posted = try Native.object(await Fixture.shared.body)
        try check((preview.object("body") as NSDictionary).isEqual(to: posted), label)
        if service.provider == "openai-responses" {
            let prefix = usePrompt && service.baseURL == "https://api.openai.com/v1"
                && ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.2-astra"].contains(service.model)
            try check((posted.objects("input").first?.string("role") == "developer") == prefix, label)
            try check(posted.keys.contains("instructions") == (usePrompt && !prefix), label)
        }
        try check(row.text == "ok" && !row.failed && !row.refused, label)
        try check(exported.string("effort") == preview.string("effort"), label)
        try check(exported.string("requestedEffort") == requested && row.plannedEffort == depths[plan], label)
        try check((exported.object("effortReceipt") as NSDictionary).isEqual(to: view), label)
        if service.provider != "anthropic" { try check(row.reasoningTokens == 9, label) }
        if value == "-" {
            let expected =
                plan == 0
                ? L("Service default") : usePrompt ? L("Vey instructions only") : L("No effort field sent")
            try check(row.apiSetting == expected, label)
        } else {
            try check(row.apiSetting == value, label)
        }
        return actual
    }

    static func failures() async throws {
        let prefs = Preferences()
        var service = profiles[4].service
        var original = await Fixture.shared.requests
        service.extra = #"{"temperature":0.5}"#
        let preview = try ModelLab.preview(service, prompt: "Hello", depth: "max", usePrompt: false)
        try check(preview.contains("temperature"), "temperature preview")
        let conflict = await ModelLab.run(service, prefs: prefs, prompt: "Hello", usePrompt: true)
        try check(conflict.failed && conflict.text.contains("temperature"), "specific failure")
        try check(conflict.effort.isEmpty && conflict.effortReceipt == nil, "failed request report")
        try check(await Fixture.shared.requests == original, "no HTTP on incompatibility")
        service.extra = ""
        service.keyID = "unused"
        _ = try ModelLab.preview(service, prompt: "Hello", depth: "high", usePrompt: false)
        service.extra = #"{"headers":{}}"#
        do {
            _ = try ModelLab.preview(service, prompt: "Hello", depth: "high", usePrompt: true)
            throw Failure(description: "unexpected unvalidated custom parameters")
        } catch VeyFault.config {}
        service = profiles[4].service
        for id in ["declined", "partial", "call", "http", "empty"] {
            service.id = id
            let row = await ModelLab.run(service, prefs: prefs, prompt: "Verify this", usePrompt: true)
            try check(row.failed && row.plannedEffort == "high", id)
            try check((id == "declined") == row.refused, id)
            try check((id == "http") == (row.effortReceipt == nil), id)
        }
        for (prompt, expected) in [
            ("Translate this", "low"), ("Hello", "medium"), ("Verify this", "high"),
            ("验证", "high"), ("翻訳", "low"),
        ] {
            let plan = try ModelLab.prepared(prompt, depth: "auto", usePrompt: true)
            try check(plan.string("depth") == expected, "automatic planning")
        }
        let tool: Object = ["name": "sample", "description": "Offline sample", "inputSchema": ["type": "object"]]
        service = profiles[4].service
        original = await Fixture.shared.requests
        do {
            _ = try await ChatTransport.receive(
                Exchange(), route: prefs.route(service), service: service, system: "",
                messages: [["role": "user", "content": "Hello"]], tools: [tool], effort: "max", stream: false)
            throw Failure(description: "unsupported tools should have stopped before HTTP")
        } catch VeyFault.native("responses_tools") {}
        try check(await Fixture.shared.requests == original, "incompatible tools")
        service.baseURL = custom
        service.extra = #"{"temperature":0.5}"#
        _ = try await ChatTransport.receive(
            Exchange(), route: prefs.route(service), service: service, system: "",
            messages: [["role": "user", "content": "Hello"]], tools: [tool], effort: "max", stream: false)
        try check(await Fixture.shared.requests == original + 1, "compatible custom endpoint")
        service.stream = true
        let streamed = await ModelLab.run(service, prefs: prefs, prompt: "Hello", usePrompt: true)
        try check(!streamed.failed && streamed.text == "ok" && streamed.effort == "medium", "stream")
        try check(streamed.reasoningTokens == nil, "custom endpoint usage must stay optional")
        for provider in ["openai", "deepseek"] {
            var native = Service.preset(.chat, provider)
            if provider == "openai" { native.model = "gpt-6.3-astra" }
            native.stream = true
            let raw = try ModelLab.preview(native, prompt: "Hello", depth: "auto", usePrompt: true)
            let preview = try Native.object(Data(raw.utf8)).object("body")
            try check(preview.object("stream_options").flag("include_usage"), "stream usage preview")
            let row = await ModelLab.run(native, prefs: prefs, prompt: "Hello", usePrompt: true)
            let posted = try Native.object(await Fixture.shared.body)
            try check(!row.failed && row.reasoningTokens == 9, "terminal usage chunk")
            try check((preview as NSDictionary).isEqual(to: posted), "stream usage payload")
        }
    }

    static func workerOutcomes() async throws {
        var service = Service.preset(.chat, "deepseek")
        for (id, expected) in [
            ("empty", VeyFault.native("worker_length")), ("partial", .native("worker_length")),
            ("declined", .native("provider_refused")), ("refused-at-limit", .native("provider_refused")),
            ("context", .unavailable), ("call", .unavailable),
        ] {
            let count = await Fixture.shared.requests
            service.id = id
            do {
                _ = try await ChatTransport.short(
                    service, prefs: Preferences(), system: "", messages: [["role": "user", "content": "Test"]],
                    effort: "medium", limit: 2048, researchWorker: true)
                throw Failure(description: "Incomplete worker report accepted")
            } catch let fault as VeyFault {
                try check(fault == expected, id)
            }
            try check(await Fixture.shared.requests == count + 1, "worker must not retry")
        }
    }

    static func main() async {
        do { try await suite() } catch let issue as Failure {
            FileHandle.standardError.write(Data((issue.description + "\n").utf8))
            exit(1)
        } catch {
            FileHandle.standardError.write(Data("Unexpected offline fixture error\n".utf8))
            exit(1)
        }
    }

    static func suite() async throws {
        try deliveryLabels()
        try sliderLimits()
        print("Provider/model/endpoint\tPath\tAuto\tLow\tMedium\tHigh\tMax\tAuto with instructions")
        let verbose = ProcessInfo.processInfo.environment["VEY_EFFORT_PROGRESS"] == "1"
        func progress(_ step: String) {
            if verbose { FileHandle.standardError.write(Data(("Apple effort fixture · " + step + "\n").utf8)) }
        }
        for (index, profile) in profiles.enumerated() {
            if index % 5 == 0 { progress("Profile \(index + 1) of \(profiles.count)") }
            var values = [profile.label, profile.path]
            for i in depths.indices {
                values.append(try await compare(profile, depth: i, usePrompt: false))
            }
            for i in depths.indices {
                let value = try await compare(profile, depth: i, usePrompt: true)
                if i == 0 { values.append(value) }
            }
            print(values.joined(separator: "\t"))
        }
        progress("Check incompatible combinations")
        try await failures()
        try check(await Fixture.shared.requests == profiles.count * 10 + 9, "unexpected retry or missing call")
        progress("Check worker outcomes")
        try await workerOutcomes()
    }
}

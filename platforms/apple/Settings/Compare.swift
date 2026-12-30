import SwiftUI

struct Comparison: Identifiable, Codable, Sendable {
    let id: String
    let name: String
    let format: String
    let model: String
    let host: String
    let requestedEffort: String
    let includedInstructions: Bool
    var plannedEffort: String?
    var effort: String
    var effortReceipt: EffortReceipt?
    var reasoningTokens: Int?
    var refused = false
    var text: String
    var firstTextMs: Int?
    var elapsedMs: Int
    var inputTokens: Int?
    var outputTokens: Int?
    var cacheRead: Int?
    var failed: Bool
    var apiSetting: String {
        guard let report = effortReceipt else { return L("Unavailable") }
        if let value = report.value { return value }
        if report.source == "default" { return L("Service default") }
        if report.source == "limited" { return L("Output limit too small") }
        return includedInstructions ? L("Vey instructions only") : L("No effort field sent")
    }
}

enum ModelLab {
    /// A slider preview uses a fixed local sample and no account state. Auto is
    /// decided by the actual turn, so it deliberately has no static wire value.
    static func sliderHint(_ service: Service, depth: String, ordinary: Bool = true) throws -> String {
        guard depth != "auto" else { return L("Vey chooses a level when you send.") }
        let service = try service.validated()
        let params: Object = service.extra.isEmpty ? [:] : try Native.object(Data(service.extra.utf8))
        let packet = try Native.provider([
            "op": "request", "provider": service.provider, "model": service.model,
            "messages": [["role": "user", "content": "Preview"]],
            "effort": depth, "allowLocalHTTP": true, "baseURL": service.chatRoot,
            "apiKey": "", "stream": service.stream, "params": params,
            "maxTokens": service.ordinaryOutputLimit(at: depth),
        ])
        if let issue = packet["compatibilityIssue"] as? String { throw VeyFault.native(issue) }
        let receipt = EffortReceipt(packet)
        let hint: String
        if receipt.source == "unmapped", receipt.field == nil, receipt.thinkingType == nil {
            hint = depth == "max" ? L("No native effort mapping. Max asks the model to check the strongest alternative explanation.")
                : L("No native effort mapping. Low, Medium and High share the same chat instructions. Context and output limits can still differ.")
        } else {
            hint = receipt.apiLabel
        }
        // Display the serialized preview. Two aliases on a custom gateway can disagree.
        guard ordinary, receipt.source != "limited", let count = receipt.outputLimit, count > 0
        else { return hint }
        let body = packet.object("body")
        let limits = [body["max_tokens"], body["max_completion_tokens"], body["max_output_tokens"],
                      body.object("generationConfig")["maxOutputTokens"]].compactMap { $0 }
        guard limits.count == 1, limits[0] as? Int == count else { return hint }
        let amount = L("Preview limit of {count} output tokens").replacingOccurrences(
            of: "{count}", with: count.formatted())
        return hint + "  ·  " + amount
    }

    static func prepared(_ prompt: String, depth: String, usePrompt: Bool) throws -> Object {
        let messages = [["role": "user", "content": prompt]]
        if !usePrompt { return ["messages": messages, "depth": depth, "system": ""] }
        return try Native.agent([
            "op": "prepare", "messages": messages, "depth": depth,
            "tools": false, "memory_enabled": false, "budget": 24576,
        ])
    }
    /// Reconstruct a data-only plan without accessing the keychain.
    static func preview(_ service: Service, prompt: String, depth: String, usePrompt: Bool) throws -> String {
        let service = try service.validated()
        let input = try prepared(prompt, depth: depth, usePrompt: usePrompt)
        var request: Object = [
            "op": "request", "provider": service.provider, "model": service.model,
            "messages": input.objects("messages"), "system": input.string("system"),
            "effort": input.string("depth"),
            "allowLocalHTTP": true, "baseURL": service.baseURL, "stream": service.stream, "apiKey": "",
            "maxTokens": 4096,
        ]
        if ChatTransport.directResponses(service.provider, root: service.baseURL) {
            request["developerPrefix"] = true
        }
        if service.stream && ChatTransport.labUsage(service.provider, root: service.baseURL) {
            request["includeUsage"] = true
        }
        if !service.extra.isEmpty { request["params"] = try Native.object(Data(service.extra.utf8)) }
        let packet = try Native.provider(request)
        // Display only the origin and generated body. Paths or headers can embed operator-specific data.
        var view: Object = [
            "host": URL(string: service.baseURL)?.host ?? "",
            "method": packet.string("method"), "body": packet.object("body"),
            "requestedEffort": depth, "plannedEffort": input.string("depth"),
            "includedInstructions": usePrompt, "effort": packet.string("appliedEffort"),
            "effortReceipt": try Encode.object(EffortReceipt(packet)), "format": service.provider,
        ]
        if let issue = packet["compatibilityIssue"] as? String {
            view["compatibilityIssue"] = describe(VeyFault.native(issue))
        }
        let json = try JSONSerialization.data(
            withJSONObject: view, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
        return String(decoding: json, as: UTF8.self)
    }
    static func run(_ service: Service, prefs: Preferences, prompt: String, usePrompt: Bool) async -> Comparison {
        let t = ProcessInfo.processInfo.systemUptime
        func ms() -> Int { Int((ProcessInfo.processInfo.systemUptime - t) * 1000) }
        var result = Comparison(
            id: service.id, name: service.title, format: service.provider, model: service.model,
            host: URL(string: service.baseURL)?.host ?? "", requestedEffort: prefs.effort,
            includedInstructions: usePrompt, effort: "", text: "", elapsedMs: 0, failed: false)
        do {
            let plan = try prepared(prompt, depth: prefs.effort, usePrompt: usePrompt)
            result.plannedEffort = plan.string("depth")
            try Task.checkCancellation()
            let route = try prefs.route(service)
            let data = try await ChatTransport.receive(
                Exchange(), route: route, service: service,
                system: plan.string("system"), messages: plan.objects("messages"), tools: [],
                effort: plan.string("depth"),
                stream: service.stream, budget: 4096, comparison: true,
                onDelta: { value in
                    if result.firstTextMs == nil && !value.isEmpty { result.firstTextMs = ms() }
                })
            result.text = data.text
            result.effort = data.effort
            result.effortReceipt = data.effortReceipt
            result.reasoningTokens = data.usage["reasoningTokens"] as? Int
            result.refused = data.refused
            result.inputTokens = data.usage["inputTokens"] as? Int
            result.outputTokens = data.usage["outputTokens"] as? Int
            result.cacheRead = data.usage["cachedTokens"] as? Int
            result.failed =
                data.incomplete || data.refused || !data.calls.isEmpty
                || data.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } catch {
            result.failed = true
            result.text = describe(error)
        }
        result.elapsedMs = ms()
        return result
    }
}

struct CompareView: View {
    @Environment(Session.self) private var app
    @State private var selected = Set<String>()
    @State private var prompt = ""
    @State private var requestedDepth = 0
    @State private var usePrompt = true
    @State private var job: Task<Void, Never>?
    @State private var results = [Comparison]()
    @State private var receipt: LabPreview?
    @State private var confirm = false
    @State private var generation = uuid()
    private var services: [Service] { app.chatPreferences.ordered(.chat, preferred: app.selected?.id) }
    private var active: [Service] { services.filter { selected.contains($0.id) } }
    private var cleanText: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canRun: Bool { !active.isEmpty && !cleanText.isEmpty && cleanText.utf8.count <= 32000 }
    var body: some View {
        Form {
            Section {
                if services.isEmpty { Destination(.services) }
                ForEach(services) { value in
                    HStack {
                        Button {
                            if selected.contains(value.id) {
                                selected.remove(value.id)
                            } else if selected.count < 4 {
                                selected.insert(value.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected.contains(value.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(value.title).font(.headline)
                                    Text(label(value)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Button(L("Preview")) { preview(value) }.buttonStyle(.borderless)
                    }
                }
            } header: {
                Text(L("Choose up to four models"))
            } footer: {
                Text(
                    L(
                        "Each model receives the same test prompt. No chat history, saved notes, tools or fallback routes are used."
                    ))
            }
            .disabled(job != nil)
            Section {
                TextField(L("Test prompt"), text: $prompt, axis: .vertical).lineLimit(3...10)
                Toggle(L("Include Vey instructions"), isOn: $usePrompt)
                EffortScale(
                    selection: $requestedDepth, title: L("Thinking depth"),
                    values: ["Auto", "Low", "Medium", "High", "Max"].map(L), accent: app.prefs.theme.actionColor)
                if cleanText.utf8.count > 32000 { Text(L("Shorten the test prompt.")).foregroundStyle(.red) }
            }.disabled(job != nil)
            Section {
                if job == nil {
                    Button(L("Compare responses"), systemImage: "square.split.2x1") { confirm = true }.disabled(
                        !canRun)
                } else {
                    HStack {
                        ProgressView(); Spacer(); Button(L("Stop")) { stop() }
                    }
                }
                if !results.isEmpty, let data = try? JSONEncoder().encode(results) {
                    ShareLink(item: String(decoding: data, as: UTF8.self)) {
                        Label(L("Export results as JSON"), systemImage: "square.and.arrow.up")
                    }
                }
            } footer: {
                Text(L("The API value shows the request setting. A service may interpret it differently."))
                Text(
                    L(
                        "The preview shows the request body without credentials. Results are held in this view until you close or export them."
                    ))
            }
            ForEach(results) { row in
                Section(row.name) {
                    Text(row.host + " · " + row.model).font(.caption).foregroundStyle(.secondary)
                    LabeledContent(L("Selected depth"), value: L(row.requestedEffort.capitalized))
                    if let plan = row.plannedEffort, plan != row.requestedEffort {
                        LabeledContent(L("Planned depth"), value: L(plan.capitalized))
                    }
                    if row.effortReceipt?.field?.hasSuffix(".thinkingBudget") == true {
                        LabeledContent(L("Thinking budget (tokens)"), value: row.apiSetting)
                    } else {
                        LabeledContent(L("API effort"), value: row.apiSetting)
                    }
                    if let limit = row.effortReceipt?.outputLimit {
                        LabeledContent(L("Output token limit"), value: "\(limit)")
                    }
                    if let tokens = row.reasoningTokens {
                        LabeledContent(L("Reasoning tokens"), value: "\(tokens)")
                    }
                    if row.refused {
                        Label(L("Response declined"), systemImage: "exclamationmark.circle").foregroundStyle(
                            .orange)
                    } else if row.failed {
                        Label(L("Incomplete"), systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                    }
                    if let t = row.firstTextMs { LabeledContent(L("First text"), value: "\(t) ms") }
                    LabeledContent(L("Total time"), value: "\(row.elapsedMs) ms")
                    if let input = row.inputTokens { LabeledContent(L("Input tokens"), value: "\(input)") }
                    if let output = row.outputTokens { LabeledContent(L("Output tokens"), value: "\(output)") }
                    if let cache = row.cacheRead { LabeledContent(L("Cached"), value: "\(cache)") }
                    if row.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(describe(VeyFault.native("no_text"))).foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: row.text).textSelection(.enabled)
                        Button(L("Copy")) { Platform.copy(row.text) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            requestedDepth = min(max(0, app.prefs.depth), app.prefs.effortNames.count - 1)
            if selected.isEmpty { selected = Set(services.prefix(2).map(\.id)) }
        }
        .onDisappear { stop() }
        .sheet(item: $receipt) { preview in
            NavigationStack {
                ScrollView {
                    Text(verbatim: preview.body).font(.system(.caption, design: .monospaced)).textSelection(
                        .enabled
                    ).padding(18)
                }
                .navigationTitle(L("Request preview"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { receipt = nil } }
                    ToolbarItem(placement: .automatic) { Button(L("Copy")) { Platform.copy(preview.body) } }
                }
            }
            #if os(macOS)
                .frame(width: 580, height: 500)
            #endif
        }
        .alert(L("Send independent requests?"), isPresented: $confirm) {
            Button(L("Send")) { run() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Each provider can charge for this test.") + "\n" + active.map(label).joined(separator: "\n"))
        }
    }
    private func label(_ s: Service) -> String {
        let path = app.prefs.proxies.first(where: { $0.id == s.proxyID })?.name ?? L("Direct")
        return (URL(string: s.baseURL)?.host ?? s.provider) + " · " + path
    }
    private func preview(_ s: Service) {
        do {
            let body = try ModelLab.preview(
                s, prompt: cleanText.isEmpty ? L("Test prompt") : cleanText,
                depth: app.prefs.effortNames[requestedDepth], usePrompt: usePrompt)
            receipt = LabPreview(body: body)
        } catch { app.fail(error) }
    }
    private func run() {
        guard canRun, job == nil else { return }
        let selection = active, question = cleanText, system = usePrompt, ticket = uuid()
        var config = app.chatPreferences
        config.depth = requestedDepth
        let settings = config
        generation = ticket; results = []
        job = Task {
            await withTaskGroup(of: Comparison.self) { group in
                for service in selection {
                    group.addTask {
                        await ModelLab.run(service, prefs: settings, prompt: question, usePrompt: system)
                    }
                }
                for await result in group {
                    if generation == ticket && !Task.isCancelled { results.append(result) }
                }
            }
            if generation == ticket { job = nil }
        }
    }
    private func stop() { generation = uuid(); job?.cancel(); job = nil }
    private struct LabPreview: Identifiable { let id = uuid(); let body: String }
}

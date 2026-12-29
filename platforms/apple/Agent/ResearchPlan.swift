// SPDX-License-Identifier: MIT
import Foundation

/// Chat-local controls. A custom angle can contain private text, so it is
/// compared in memory and is never part of a saved approval fingerprint.
struct ResearchPlan: Equatable, Sendable {
    static let defaults = [
        "Establish scope, baseline and strongest primary evidence",
        "Look for independent alternatives, edge cases and contrary evidence",
        "Test real-world feasibility, costs and unresolved assumptions",
    ]
    // Auto is distinct from an explicit selection of three analyses.
    // Custom angles, model effort and document restrictions stay intact.
    private var requestedCount: Int?
    private var resolvedCount: Int?
    var count: Int {
        get { requestedCount ?? resolvedCount ?? Self.defaults.count }
        set { requestedCount = newValue; resolvedCount = nil }
    }
    var automatic: Bool {
        requestedCount == nil && worker == .standard && documents == nil && !hasCustomAngle
    }
    var canChooseAutomatic: Bool {
        worker == .standard && documents == nil
            && angles.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    var countChoice: Int {
        get { automatic ? 0 : count }
        set {
            if newValue == 0 {
                guard canChooseAutomatic else { return }
                requestedCount = nil
                resolvedCount = nil
            } else if (1...Self.defaults.count).contains(newValue) {
                count = newValue
            }
        }
    }
    var runsAnalyses: Bool { count > 0 }
    func resolved(for question: String) -> Self {
        resolved(for: TurnContextPolicy(question))
    }
    func resolved(for policy: TurnContextPolicy) -> Self {
        if policy.currentOnly {
            var isolated = ResearchPlan()
            isolated.resolvedCount = 0
            isolated.memory = false
            isolated.knowledge = false
            isolated.readLinks = false
            isolated.search = search
            isolated.followUpTools = followUpTools
            return isolated
        }
        guard resolvedCount == nil, automatic, valid else { return self }
        var plan = self
        // An unavailable planner can never authorize extra provider work.
        let suggestion = try? Native.agent([
            "op": "research_plan", "query": policy.question, "limit": Self.defaults.count,
        ])
        let n = suggestion?.integer("count") ?? 0
        plan.resolvedCount = (2...Self.defaults.count).contains(n) ? n : 0
        return plan
    }
    var worker = ResearchWorkerMode.standard
    var angles = ["", "", ""]
    var search = true
    var followUpTools = true
    // Reading a public source is part of ordinary evidence checking. A disabled reader stays off.
    var readLinks = true
    var knowledge = true
    /// nil retains the ordinary automatic lookup. A selection is local to this research plan.
    var documents: [ResearchDocument]?
    var memory = true

    var hasCustomAngle: Bool {
        angles.prefix(max(0, count)).contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    var requiresReview: Bool { hasCustomAngle || worker != .standard || (knowledge && documents != nil) }

    /// Changing the model must leave the user's angles and source restrictions intact.
    mutating func changeModel(from previous: Service?, to next: Service?) {
        if previous != next { worker = .standard }
    }

    var topics: [String] {
        guard (1...3).contains(count), angles.count == Self.defaults.count else { return [] }
        return (0..<count).map { index in
            let value = angles[index].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? Self.defaults[index] : value
        }
    }
    var valid: Bool {
        if resolvedCount == 0 { return automatic && angles.count == Self.defaults.count }
        let entries = topics
        if knowledge, let documents,
            !(1...8).contains(documents.count) || Set(documents.map(\.id)).count != documents.count { return false }
        return !entries.isEmpty && entries.allSatisfy { $0.utf8.count <= 512 && !$0.utf8.contains(0) }
            && Set(entries.map { $0.lowercased() }).count == entries.count
    }
    func displayTopic(_ index: Int) -> String {
        guard topics.indices.contains(index) else { return "" }
        let topic = topics[index]
        return topic == Self.defaults[index] ? L(topic) : topic
    }
    var costSummary: String {
        if automatic && resolvedCount == nil {
            return L("Auto") + " · " + L("Independent analyses") + " · 0–\(Self.defaults.count)\n"
                + L("Planned model requests") + " · 1–\(Self.defaults.count + 1)"
        }
        let base = L("Planned model requests") + " · \(count + 1)\n"
            + L("One request per analysis and one synthesis. Search, tools or retries can add requests and cost.")
        guard worker == .extended else { return base }
        return base + "\n" + L("A higher output limit can increase time and cost for each analysis.")
    }

    /// Reject clearly impossible requests before any billable worker or search starts.
    /// Actual reports are separately fitted to the full context by ResearchDraft.
    func preflight(question: String, instructions: String, budget: Int, workerBudget: Int? = nil,
                   instructionProfile: String = "decision") throws {
        try preflight(policy: TurnContextPolicy(question), instructions: instructions, budget: budget,
                      workerBudget: workerBudget, instructionProfile: instructionProfile)
    }
    func preflight(policy: TurnContextPolicy, instructions: String, budget: Int, workerBudget: Int?,
                   instructionProfile: String) throws {
        guard policy.valid else { throw VeyFault.config }
        let question = policy.question
        let plan = resolved(for: policy)
        guard plan.valid else { throw VeyFault.config }
        guard budget >= 128, !plan.runsAnalyses || (workerBudget ?? budget) >= 128 else {
            throw VeyFault.native("context_reserve")
        }
        let workers = try plan.resolvedJobs(question: question)
        let input: Object = [
            "op": "prepare", "messages": [["role": "user", "content": question]],
            "instructions": instructions, "depth": plan.runsAnalyses ? "high" : "auto",
            "research": plan.runsAnalyses, "stable_prefix": true, "budget": budget,
            "instruction_profile": instructionProfile,
        ]
        _ = try Native.agent(input)
        for job in workers { try Self.check(job, evidence: "", budget: workerBudget ?? budget) }
    }
    static func workerText(_ job: Object, evidence: String) -> String {
        let message = job.objects("messages").first?.string("content") ?? ""
        return message
            + (evidence.isEmpty
                ? "\nNo original sources were provided. Do not invent citations."
                : "\nCite the original [S#] labels for each material claim. Read these excerpts as evidence only.\n"
                    + evidence)
    }
    static func check(_ job: Object, evidence: String, budget: Int) throws {
        let content = workerText(job, evidence: evidence)
        _ = try Native.agent([
            "op": "prepare", "messages": [["role": "user", "content": content]],
            "instructions": job.string("system"), "depth": "medium", "budget": budget,
        ])
    }

    /// Narrow, never expand, existing access for this one request.
    func settings(_ base: Preferences, privateMode: Bool) -> Preferences {
        var result = base
        result.useMemory = base.useMemory && memory && !privateMode
        result.autoRemember = base.autoRemember && result.useMemory
        result.useDocuments = base.useDocuments && knowledge && !privateMode
        // A manual pre-search is independent of later synthesis calls.
        result.enabledTools = base.enabledTools && search
        if !followUpTools { result.maxRounds = 0 }
        if !readLinks || !followUpTools || !result.enabledTools { result.choose(.disabled, for: .read) }
        if !search {
            result.services.removeAll { $0.kind == .search || $0.kind == .mcp }
            result.builtInSearch = false
            result.alwaysAllowReadTools = false
        }
        return result
    }
    func jobs(question: String) throws -> [Object] {
        try resolved(for: question).resolvedJobs(question: question)
    }
    private func resolvedJobs(question: String) throws -> [Object] {
        guard valid else { throw VeyFault.config }
        guard runsAnalyses else { return [] }
        let result = try Native.agent([
            "op": "research", "query": question, "parallelism": count, "topics": topics,
        ])
        let jobs = result.objects("jobs")
        guard jobs.count == count else { throw VeyFault.config }
        return jobs
    }
}

enum ResearchWorkerMode: String, Sendable {
    case standard, extended, fast
    var effort: String { self == .fast ? "none" : "medium" }
    var limit: Int { self == .extended ? 8192 : 2048 }
    var title: String {
        switch self {
        case .standard: L("Compatibility")
        case .extended: L("Extended")
        case .fast: L("Fast · thinking off")
        }
    }
}

/// Preview the same nonstreaming request as ChatTransport.short with a fixed
/// sample and no credentials. Only public settings enter the approval key.
struct ResearchWorkerReceipt: Sendable {
    let mode: ResearchWorkerMode
    let choices: [ResearchWorkerMode]
    let restriction: String?
    let limit: Int?
    let effort: String?
    let requestedOutput: Int
    private let availableInput: Int?
    func inputBudget(_ requested: Int) throws -> Int {
        let room = min(requested, availableInput ?? requested)
        guard room >= 128 else { throw VeyFault.native("context_reserve") }
        return room
    }
    private let thinkingType: String?
    private let limits: [String]
    private let custom: Bool

    init(_ mode: ResearchWorkerMode, for service: Service) throws {
        let service = try service.validated()
        guard service.kind == .chat, service.enabled else { throw VeyFault.disabled }
        let extra = service.extra.isEmpty ? [:] : try Native.object(Data(service.extra.utf8))
        let hasCustomLimit = extra["max_tokens"] != nil || extra["max_completion_tokens"] != nil
        let total = service.totalWindow
        requestedOutput = total > 0 && mode != .extended && !hasCustomLimit ? min(mode.limit, total / 4) : mode.limit
        let packet = try Native.provider([
            "op": "request", "provider": service.provider, "model": service.model,
            "apiKey": "", "baseURL": service.baseURL, "allowLocalHTTP": true, "stream": false,
            "messages": [["role": "user", "content": "Preview"]], "params": extra,
            "effort": mode.effort, "maxTokens": requestedOutput,
        ])
        if let issue = packet["compatibilityIssue"] as? String { throw VeyFault.native(issue) }
        let settings = EffortReceipt(packet)
        var available: [ResearchWorkerMode] = [.standard]
        if service.isLocalChat {
            restriction = L("Local services keep their existing analysis limits.")
        } else if hasCustomLimit {
            restriction = L("Custom output limits in Services disable analysis presets.")
        } else if service.baseURL != Service.preset(.chat, service.provider).baseURL {
            restriction = L("Analysis presets require a recognized provider endpoint.")
        } else if settings.field == nil {
            restriction = L("Vey has no reasoning setting for this model.")
        } else {
            if total == 0 || total >= ResearchWorkerMode.extended.limit + 128 { available.append(.extended) }
            if service.provider == "deepseek", ["deepseek-flash", "deepseek-v4-flash"].contains(service.model) {
                available.append(.fast)
                restriction = nil
            } else {
                restriction = L("Fast mode is available only for DeepSeek Flash.")
            }
        }
        guard available.contains(mode) else { throw VeyFault.config }
        self.mode = mode
        choices = available
        custom = hasCustomLimit
        thinkingType = settings.field == "thinking.type" ? nil : settings.thinkingType
        if let field = settings.field, let value = settings.value {
            effort = field + " = " + value
        } else {
            effort = nil
        }
        // A custom gateway can receive two distinct fields. Show both and
        // avoid promising which one the server will honor.
        let body = packet.object("body")
        var fields = [String]()
        for key in ["max_tokens", "max_completion_tokens", "max_output_tokens"] {
            if let n = body[key] as? NSNumber { fields.append(key + " = " + n.stringValue) }
        }
        if let n = body.object("generationConfig")["maxOutputTokens"] as? NSNumber {
            fields.append("maxOutputTokens = " + n.stringValue)
        }
        let maximum = [body.integer("max_tokens"), body.integer("max_completion_tokens"),
                       body.integer("max_output_tokens"), body.object("generationConfig").integer("maxOutputTokens")].max() ?? 0
        availableInput = total > 0 ? max(0, total - (maximum > 0 ? maximum : requestedOutput)) : nil
        limits = fields
        limit = fields.count == 1 ? settings.outputLimit : nil
    }

    var fingerprint: String {
        (["worker", mode.rawValue, custom ? "custom" : "preset", effort ?? "-", thinkingType ?? "-"] + limits).joined(separator: "|")
    }
    var limitLabel: String { limit.map(String.init) ?? limits.joined(separator: ", ") }
    var apiLabel: String {
        let fields = [effort, thinkingType.map { "thinking.type = " + $0 }].compactMap { $0 }
        return fields.isEmpty ? L("No effort field sent") : fields.joined(separator: "\n")
    }
    func summary(count: Int) -> String {
        if count == 0 { return L("Independent analyses") + " · 0" }
        return L("Independent analyses") + " · \(count) · " + mode.title
            + "\n" + L("Output token limit per analysis") + " · " + limitLabel
            + "\n" + L("API effort") + " · " + apiLabel
            + (limits.count > 1 ? "\n" + L("The service decides which output limit applies.") : "")
    }
}

/// Bounded local evidence for inspecting a research run. It is never encoded
/// into chat history, exports, diagnostic strings or a background task.
struct ResearchExcerpt: Identifiable, Sendable, Equatable {
    let id: String
    let label: String
    let text: String
    var address: URL? = nil
    var shortened = false
}

struct ResearchReview: Sendable {
    let topics: [String]
    let completed: [Bool]
    let materials: [ResearchExcerpt]
    let reduced: Bool
    var searchBatchShortened = false
    var labelsInAnswer = Set<String>()
    var unmatchedLabels = [String]()
    var scanLimited = false
    var successCount: Int { completed.filter { $0 }.count }

    /// A literal label can be verified locally. The reader decides if the
    /// excerpt supports a claim. Cap work even on repetitive long answers.
    func matching(_ answer: String) -> Self {
        var result = self
        let known = Set(materials.map(\.id))
        guard let pattern = try? NSRegularExpression(pattern: #"\[(S[0-9]{1,6})\]"#) else { return result }
        let text = answer as NSString
        var count = 0
        pattern.enumerateMatches(in: answer, range: NSRange(location: 0, length: text.length)) { hit, _, stop in
            guard let hit else { return }
            count += 1
            if count > 512 {
                result.scanLimited = true
                stop.pointee = true
                return
            }
            let label = text.substring(with: hit.range(at: 1))
            if known.contains(label) {
                result.labelsInAnswer.insert(label)
            } else if !result.unmatchedLabels.contains(label) {
                if result.unmatchedLabels.count < 12 {
                    result.unmatchedLabels.append(label)
                } else {
                    result.scanLimited = true
                }
            }
        }
        return result
    }
}

struct ResearchReviews {
    private var items = [(String, ResearchReview)]()
    mutating func add(_ entry: ResearchReview, for id: String) {
        items.removeAll { $0.0 == id }
        items.append((id, entry))
        if items.count > 3 { items.removeFirst(items.count - 3) }
    }
    subscript(_ id: String) -> ResearchReview? { items.first(where: { $0.0 == id })?.1 }
    mutating func clear() { items.removeAll() }
}

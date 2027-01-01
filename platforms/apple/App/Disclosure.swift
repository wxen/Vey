// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI
import CryptoKit

struct Recipient: Identifiable, Sendable {
    let id: String
    let name: String
    let address: String
    let purpose: String
    let proxy: String
    let allowsDirect: Bool
    let revision: String
}

extension Preferences {
    /// A stable receipt belongs to the actual recipient of a thread. Cosmetic names
    /// and inference settings cannot change it. No credentials are read or saved.
    func chatRevision(_ service: Service) -> String {
        let proxy = proxies.first { $0.id == service.proxyID }
        let identity: [String?] = [
            service.id, service.provider, service.baseURL, service.model, service.pluginID,
            service.keyID, service.alternateKeyID, service.proxyID, proxy?.secretID,
            service.directOnProxyAuth ? "direct-fallback" : "no-fallback",
            service.isLocalChat ? "local" : "remote",
        ]
        let bytes = identity.map { value in
            value.map { "\($0.utf8.count):" + $0 } ?? "-"
        }.joined(separator: "|")
        return "v1:" + Data(SHA256.hash(data: Data(bytes.utf8))).base64EncodedString()
    }
}

struct DeliveryReview: Identifiable {
    let id = uuid()
    let turnID: String
    let draft: String
    let attachmentID: String?
    let action: Composition
    let recipients: [Recipient]
    let data: [String]
    let fingerprint: String
    let automaticText: Bool
    let changedRecipient: Bool
    var canRemember: Bool {
        !changedRecipient && !privateMode && attachmentID == nil && action.kind == .chat && research?.requiresReview != true
    }

    func needsConfirmation(strict: Bool, nextModel: Bool, remembered: [String]) -> Bool {
        if strict || privateMode || attachmentID != nil || nextModel || changedRecipient || research?.requiresReview == true { return true }
        if automaticText { return false }
        return !canRemember || !remembered.contains(fingerprint)
    }
    let privateMode: Bool
    let local: Bool
    let research: ResearchPlan?
    let worker: ResearchWorkerReceipt?
    let contextInfo: String?

    /// A single model can provide chat, search and page reading. Show its
    /// route once and retain each purpose. The approval still covers the
    /// original ordered recipients and the original fingerprint.
    struct Destination: Identifiable {
        let route: Recipient
        var purposes: [String]
        var id: String { route.id }
    }

    static func grouped(_ recipients: [Recipient]) -> [Destination] {
        var positions = [[String]: Int](), rows = [Destination]()
        for receiver in recipients {
            let identity = [receiver.revision, receiver.name, receiver.address, receiver.proxy,
                            receiver.allowsDirect ? "fallback" : "fixed"]
            if let i = positions[identity] {
                if !rows[i].purposes.contains(receiver.purpose) { rows[i].purposes.append(receiver.purpose) }
            } else {
                positions[identity] = rows.count
                rows.append(Destination(route: receiver, purposes: [receiver.purpose]))
            }
        }
        return rows
    }
}

extension Attachment {
    var characterLabel: String {
        let count = text?.count ?? 0
        if count == 1 { return L("1 character") }
        return L("{n} characters").replacingOccurrences(of: "{n}", with: count.formatted())
    }
}

/// Informed permission is tied to the actual destinations, including optional routes.
/// No credentials, chat contents, files or user names enter the saved authorization.
extension Session {
    /// One synchronous preparation only. Approving a sheet always starts a
    /// fresh check, as do dispatch and subsequent messages.
    struct DeliveryInput {
        let action: Composition
        let policy: TurnContextPolicy?
        let plan: ResearchPlan?
        let settings: Preferences
    }
    func deliveryInput(_ action: Composition, question: String) -> DeliveryInput {
        let base = chatPreferences
        guard action.kind == .chat else {
            return DeliveryInput(action: action, policy: nil, plan: nil, settings: base)
        }
        let policy = TurnContextPolicy(question, previous: TurnContextPolicy.previous(in: messages[...]))
        let plan = action == .research ? resolvedResearchPlan(policy) : nil
        let narrowed = policy.applying(to: base)
        return DeliveryInput(action: action, policy: policy, plan: plan,
                             settings: plan?.settings(narrowed, privateMode: current.privateMode) ?? narrowed)
    }
    func disclosure(_ action: Composition) throws -> DeliveryReview? {
        try disclosure(for: deliveryInput(action, question: deliveryQuestion))
    }
    func disclosure(for input: DeliveryInput) throws -> DeliveryReview? {
        let action = input.action
        guard let kind = action.kind else { return nil }
        let plan = input.plan
        let prefs = input.settings
        let isolated = input.policy?.currentOnly == true
        let candidates = prefs.ordered(kind, preferred: kind == .chat ? selected?.id : nil)
        guard let first = candidates.first else { return nil }
        // Older threads and imports have no receipt. Confirm their first transfer once.
        let changed = kind == .chat && (current.reviewNextModel == true ||
            (!messages.isEmpty && current.chatRecipientRevision != prefs.chatRevision(first)))
        var services = [Recipient]()
        var keys = [String]()
        var additionalRecipient = false
        func include(_ service: Service?, _ reason: String) {
            guard let item = service, item.enabled, let url = URL(string: item.baseURL), let host = url.host else {
                return
            }
            let address = host + (url.port.map { ":" + String($0) } ?? "")
            let profile = prefs.proxies.first(where: { $0.id == item.proxyID })
            let name = item.kind == .search ? prefs.webTitle(item) : item.title
            let key: [String] = [
                item.id, item.provider, item.baseURL, item.model, item.proxyID ?? "-",
                item.keyID ?? "-", item.alternateKeyID ?? "-", profile?.secretID ?? "-",
                item.directOnProxyAuth ? "1" : "0", reason,
            ]
            if item.webTrial == true { keys.append("web-trial") }
            if (reason == "Tool discovery" || reason == "Memory model" || reason == "Description model"
                || reason == "Text to speech") && item.id != first.id { additionalRecipient = true }
            // Do not persist display names, URLs, identifiers or an ambiguous concatenation.
            let parts = key + [item.kind.rawValue, item.useTools ? "tools" : "no-tools",
                               item.pluginID ?? "", item.isLocalChat ? "device" : "network"]
            keys.append(parts.map { "\($0.utf8.count):" + $0 }.joined())
            services.append(
                Recipient(
                    id: item.id + "-" + reason, name: name, address: address, purpose: L(reason),
                    proxy: profile?.name ?? L("Direct"), allowsDirect: profile != nil && item.directOnProxyAuth,
                    revision: prefs.chatRevision(item)))
        }
        include(first, kind.title)
        if kind == .chat && prefs.autoFallback {
            for service in candidates.dropFirst() where !service.isLocalChat { include(service, "Backup") }
        }
        var data = [L("Your current message")]
        if kind == .chat {
            guard let policy = input.policy, policy.valid else { throw VeyFault.config }
            if first.isLocalChat {
                data.insert(L("Only the selected local service receives this turn. Network helpers and backups are off."), at: 0)
            }
            if changed {
                data.insert(
                    L("Confirm the model that will receive this conversation."), at: 0
                )
            }
            if !isolated { data.append(L("Relevant chat context and enabled instructions")) }
            if !current.privateMode {
                if prefs.singleTimeline && prefs.retrieveEarlier && current.id == prefs.longID {
                    data.append(L("Relevant earlier requests from this chat"))
                }
                if prefs.useMemory {
                    data.append(L("Selected saved notes"))
                    // Retain the original scope for old settings. Approval of the
                    // narrower scope cannot enable a lookup on a later send.
                    if !prefs.searchNotesDuringReply { keys.append("initial-notes-only") }
                }
                if prefs.useDocuments {
                    data.append(plan?.documents == nil ? L("Relevant document passages") : L("Only selected library documents"))
                }
                if prefs.autoRemember && prefs.useMemory {
                    include(candidates.first(where: { $0.id == prefs.memoryModel }), "Memory model")
                }
                if prefs.readAloud { include(prefs.ordered(.speech).first, "Text to speech") }
            }
            let online = !prefs.isLocalTurn && policy.permitsNetwork
            let web = online && policy.permitsWeb
            let mayUseTools = prefs.enabledTools && prefs.maxRounds > 0 && policy.permitsTools && first.useTools
            if mayUseTools {
                if !current.privateMode, prefs.useMemory, prefs.allowsChatTool("memory_search"),
                    (try? ModelCapacity.canStartTools(first, preferences: prefs)) == true {
                    data.append(Decision.noteSearchDisclosure)
                }
                data.append(L("Results from permitted tools"))
                if !current.privateMode && prefs.description == "delegate" && prefs.theme.showToolActivity {
                    include(candidates.first(where: { $0.id == prefs.narrator }), "Description model")
                }
                if online {
                    for s in prefs.toolServers(for: policy.question) {
                        include(s, "Tool discovery")
                        let excluded = s.excludedMethodNames.sorted()
                        if !excluded.isEmpty { keys.append(try Native.json(excluded)) }
                    }
                }
            }
            let searchUse = action == .research ? WebUse.research : WebUse.search
            let target = prefs.endpoint(searchUse, privateMode: current.privateMode, chat: first)
            if web && (mayUseTools || (prefs.enabledTools && plan?.automatic == false && plan?.search == true)) {
                if let service = target.service {
                    include(service, searchUse.label)
                } else if mayUseTools && target == .builtin {
                    let id = WebTool.search.rawValue
                    let binding = prefs.webRouting[id] ?? WebRouting()
                    var search = Service(
                        id: id, name: L(WebTool.search.label), kind: .search, provider: "page",
                        baseURL: "https://html.duckduckgo.com")
                    search.proxyID = binding.proxyID
                    search.directOnProxyAuth = binding.directOnProxyAuth
                    include(search, "Web search")
                } else if target == .unavailable {
                    data.append(L("The selected web service is unavailable. No alternative will receive the request."))
                }
            }
            if web && mayUseTools {
                let reader = prefs.endpoint(.read, privateMode: current.privateMode, chat: first)
                if let service = reader.service {
                    include(service, "Read a link")
                    data.append(L("The reading service receives the full URL of each page it opens."))
                } else if reader == .unavailable {
                    data.append(L("The selected page reader is unavailable. Vey will not open the link directly."))
                }
            }
        }
        if let attachment {
            data.append(attachment.name + (attachment.original == nil ? "" : " · " + attachment.characterLabel))
            keys.append(attachment.image == nil ? "file" : "image")
        }
        if services.isEmpty { return nil }
        keys.insert(action.rawValue, at: 0)
        if isolated { keys.append("single-message") }
        var contextInfo: String?
        if kind == .chat {
            keys.append("input-\(prefs.boundedInput)")
            keys.append("window-\(first.totalWindow)")
            keys.append(prefs.canRouteLonger ? "long-review" : "no-longer-route")
            if let disabled = prefs.disabledChatTools, !disabled.isEmpty {
                keys.append("disabled-tools-" + (try Native.json(disabled.sorted())))
            }
            if prefs.longTokenLimit > 0 {
                keys.append("sustained-\(prefs.longTokenLimit)-\(prefs.longMinuteLimit)-\(prefs.longRoundLimit)")
            }
            if first.totalWindow > 0 || prefs.contextBudget > 262_144 || prefs.canRouteLonger {
                var lines = [L("Developer input budget") + " · " + prefs.boundedInput.formatted()]
                if first.totalWindow > 0 {
                    lines.append(L("Current window") + " · " + first.totalWindow.formatted())
                }
                if prefs.canRouteLonger && first.totalWindow > 0 && action != .research && attachment?.image == nil {
                    lines.append(L("You will be asked before using a different model for a longer context."))
                }
                if prefs.contextBudget > 262_144 {
                    lines.append(L("Long inputs can increase cost and latency."))
                }
                contextInfo = lines.joined(separator: "\n")
            }
        }
        let worker = try plan.map { try ResearchWorkerReceipt($0.worker, for: first) }
        if let plan, let worker {
            guard let policy = input.policy else { throw VeyFault.config }
            let cap = try ModelCapacity(first, depth: prefs.effort == "auto" ? "high" : prefs.effort, preferences: prefs)
            try plan.preflight(
                policy: policy,
                instructions: [prefs.instructions, isolated ? "" : current.instructions].filter { !$0.isEmpty }.joined(separator: "\n"),
                budget: cap.available(prefs.boundedInput),
                workerBudget: plan.runsAnalyses ? worker.inputBudget(prefs.boundedInput) : nil,
                instructionProfile: first.instructionProfile)
            keys.append(plan.automatic ? "automatic" : "manual")
            keys.append(plan.followUpTools ? "follow-up-tools" : "no-follow-up-tools")
            keys.append(plan.readLinks ? "allow-links" : "no-links")
            if plan.runsAnalyses { keys.append(worker.fingerprint) }
            keys.append("passes-\(plan.count)")
            keys.append(plan.search ? "search-enabled" : "no-search")
        }
        keys.append(
            contentsOf: [
                prefs.useMemory, prefs.useDocuments, prefs.enabledTools, prefs.alwaysAllowReadTools,
                prefs.singleTimeline && prefs.retrieveEarlier,
            ].map { $0 ? "1" : "0" })
        let preferred = current.modelID ?? prefs.selectedChat
        // With no pin, a fresh chat visibly selects the first configured
        // model. An unavailable explicit pin still needs review.
        let intended = preferred.map { $0 == first.id } ?? (candidates.count == 1 ||
            (messages.isEmpty && selected?.id == first.id && prefs.configured(first)))
        let ordinary = kind == .chat && intended && !additionalRecipient && !current.privateMode
            && attachment == nil && !changed
            && (plan == nil || (plan?.automatic == true && plan?.runsAnalyses == false))
        let digest = SHA256.hash(data: try JSONEncoder().encode(keys))
        let scope = "routes-v2:" + Data(digest).base64EncodedString()
        return DeliveryReview(
            turnID: current.id, draft: draft, attachmentID: attachment?.id, action: action, recipients: services,
            data: data, fingerprint: scope, automaticText: ordinary, changedRecipient: changed, privateMode: current.privateMode,
            local: first.isLocalChat, research: plan, worker: worker, contextInfo: contextInfo)
    }
    private func stillMatches(_ review: DeliveryReview) -> Bool {
        guard !running, !preparing, current.id == review.turnID, current.privateMode == review.privateMode,
              draft == review.draft, attachment?.id == review.attachmentID, mode == review.action,
              let fresh = try? disclosure(mode) else { return false }
        return fresh.fingerprint == review.fingerprint && fresh.research == review.research
    }

    func dismissDelivery(_ id: String) {
        if delivery?.id == id { delivery = nil }
    }

    struct CorrectionChoice {
        let sheet: String
        let source: NavigationSource
        let value: ReplyCorrection
    }

    private func correctionSource(_ review: DeliveryReview) -> (Message, InitialNote, Service)? {
        guard delivery?.id == review.id, !review.changedRecipient, !review.privateMode, !review.local,
              review.action == .chat, review.attachmentID != nil, attachment?.image == nil,
              attachment?.text?.isEmpty == false, !navigationPending, !voiceBoundary.dictating,
              let model = selected, !localChatOnly, let reply = messages.last, reply.role == "assistant",
              reply.complete, reply.importedHistory != true, let notes = reply.initialNotes, notes.count == 1,
              stillMatches(review), deliveryInput(.chat, question: deliveryQuestion).settings.useMemory
        else { return nil }
        return (reply, notes[0], model)
    }

    func correctionChoice(_ review: DeliveryReview) async -> CorrectionChoice? {
        guard let (reply, reference, model) = correctionSource(review) else { return nil }
        let anchor = navigationSource
        guard let note = try? await store.correction(for: reference, in: review.turnID),
              !Task.isCancelled, anchor == navigationSource, correctionSource(review)?.0 == reply
        else { return nil }
        return CorrectionChoice(sheet: review.id, source: anchor,
            value: ReplyCorrection(reply: reply.id, reference: reference, note: note, service: model))
    }

    func approve(_ review: DeliveryReview, remember: Bool, including choice: CorrectionChoice? = nil) {
        guard delivery?.id == review.id else { return }
        if let choice {
            defer { if delivery?.id == review.id { delivery = nil } }
            guard reviewingLibrary == nil, choice.sheet == review.id, choice.source == navigationSource,
                  let (reply, reference, model) = correctionSource(review), reply.id == choice.value.reply,
                  reference == choice.value.reference, model == choice.value.service,
                  choice.value.note.available(in: current.id), choice.value.note.scope == current.id
            else { fail(VeyFault.native("memory_changed")); return }
            delivery = nil
            send(approved: review.fingerprint, correction: choice.value)
            return
        }
        delivery = nil
        guard reviewingLibrary == nil, stillMatches(review) else { return }
        if let plan = review.research, let documents = plan.documents {
            // A change in the library must not consume the user's draft, file or one-turn settings.
            let ticket = uuid()
            // A toggle and its reversal must still retire a pending approval.
            // Keep the shared library lock until its owning operation finishes.
            let lookupRevision = noteLookupRevision
            reviewingLibrary = ticket
            let activeStore = store
            let budget = prefs.boundedInput
            let attachmentText = attachment?.text
            Task { @MainActor [weak self] in
                do {
                    try await activeStore.reviewDocuments(
                        documents, thread: review.turnID, draft: review.draft, attachment: attachmentText,
                        plan: plan, budget: budget)
                } catch {
                    guard let self, self.reviewingLibrary == ticket else { return }
                    self.reviewingLibrary = nil
                    if self.noteLookupRevision == lookupRevision && self.stillMatches(review) { self.fail(error) }
                    return
                }
                guard let self, self.reviewingLibrary == ticket else { return }
                self.reviewingLibrary = nil
                guard self.noteLookupRevision == lookupRevision, self.stillMatches(review),
                    self.prefs.boundedInput == budget else { return }
                self.send(approved: review.fingerprint)
            }
            return
        }
        if remember && review.canRemember && !prefs.confirmEveryTime && current.reviewNextModel != true {
            var approvals = prefs.approvals
            approvals.removeAll { $0 == review.fingerprint }
            approvals.append(review.fingerprint)
            prefs.approvals = Array(approvals.suffix(32))
        }
        send(approved: review.fingerprint)
    }
}

struct ApprovalSheet: View {
    @Environment(Session.self) var app
    let review: DeliveryReview
    @State private var remember = false
    @State private var correction: Session.CorrectionChoice?
    @State private var includedSheet: String?
    @State private var expandedSheet: String?
    @Environment(\.scenePhase) private var scene
    var body: some View {
        NavigationStack {
            Form {
                Section(L("Information to send")) {
                    ForEach(review.data.indices, id: \.self) { i in
                        Label(review.data[i], systemImage: "checkmark.circle").lineLimit(3)
                    }
                    if let correction, correction.sheet == review.id, correction.source == app.navigationSource {
                        let selected = includedSheet == review.id
                        let visible = expandedSheet == review.id
                        let label = L("Include the correction for this reply")
                        Toggle(label, isOn: Binding(
                            get: { includedSheet == review.id },
                            set: { includedSheet = $0 ? review.id : nil }))
                        .accessibilityLabel(Text(label))
                        .accessibilityIdentifier("include-reply-correction")
                        HStack(spacing: 12) {
                            Button {
                                expandedSheet = visible ? nil : review.id
                            } label: {
                                Label(L(visible ? "Hide correction" : "View correction"),
                                      systemImage: visible ? "chevron.up" : "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .layoutPriority(1)
                            .accessibilityIdentifier("show-reply-correction")
                            Spacer(minLength: 0)
                            Text(L(selected ? "This reply stays on the current model and account."
                                            : "Automatic note matching still applies."))
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if visible {
                            Text(verbatim: correction.value.note.text)
                                .font(.callout).textSelection(.enabled).privacySensitive()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Section {
                    ForEach(DeliveryReview.grouped(review.recipients)) { destination in
                        let item = destination.route
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name).font(.headline)
                            Text(verbatim: item.address).font(.callout.monospaced()).textSelection(.enabled)
                            Text(verbatim: (destination.purposes + [item.proxy]).joined(separator: " · "))
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if item.allowsDirect {
                                Text(L("Direct requests can disclose your source IP.")).font(.caption)
                            }
                        }.padding(.vertical, 4)
                    }
                } header: {
                    Text(L("Destinations"))
                } footer: {
                    if review.local {
                        Text(L("Vey connects to this device. A local server can still make its own network requests."))
                    } else {
                        Text(L("The services listed here may process and retain what you send. Their own privacy policies and fees apply."))
                    }
                }
                if let info = review.contextInfo {
                    Section(L("Context window")) {
                        Text(verbatim: info).font(.callout).accessibilityIdentifier("context-review")
                    }
                }
                if let plan = review.research, let worker = review.worker {
                    Section(L("Research plan")) {
                        Text(verbatim: worker.summary(count: plan.count))
                            .accessibilityIdentifier("research-worker-receipt")
                        if plan.knowledge, let picks = plan.documents, !review.privateMode {
                            ForEach(picks) { doc in
                                Label { Text(verbatim: doc.title) } icon: { Image(systemName: "doc.text") }
                                    .accessibilityIdentifier("approved-document-" + doc.id)
                            }
                        }
                        ForEach(plan.topics.indices, id: \.self) { i in
                            Text(verbatim: "\(i + 1). " + plan.displayTopic(i))
                        }
                        Text(plan.costSummary).font(.callout).foregroundStyle(.secondary)
                    }
                }
                if review.canRemember && !app.prefs.confirmEveryTime && app.current.reviewNextModel != true
                {
                    Toggle(L("Remember this choice for these routes"), isOn: $remember)
                }
            }.formStyle(.grouped)
                .navigationTitle(L("Review"))
                .task(id: review.id) { correction = await app.correctionChoice(review) }
                .onChange(of: app.navigationSource) { _, source in
                    if let correction, source != correction.source { app.dismissDelivery(review.id) }
                }
                .onChange(of: app.notebookRevision) { _, _ in
                    if correction != nil { app.dismissDelivery(review.id) }
                }
                .onChange(of: app.prefs.useMemory) { _, enabled in
                    if !enabled, correction != nil { app.dismissDelivery(review.id) }
                }
                .onChange(of: scene) { _, phase in
                    if phase == .background, correction != nil { app.dismissDelivery(review.id) }
                }
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { app.dismissDelivery(review.id) } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Allow and send")) {
                            app.approve(review, remember: remember, including: includedSheet == review.id ? correction : nil)
                        }
                            .accessibilityIdentifier("approve-transfer")
                    }
                }
        }
        #if os(macOS)
            .frame(width: 550, height: 540)
        #endif
    }
}

// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI

struct Recipient: Identifiable, Sendable {
    let id: String
    let name: String
    let address: String
    let purpose: String
    let proxy: String
    let allowsDirect: Bool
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
    let privateMode: Bool
    let local: Bool
    let research: ResearchPlan?
    let worker: ResearchWorkerReceipt?
    let contextInfo: String?
}

/// Informed permission is tied to the actual destinations, including optional routes.
/// No credentials, chat contents, files or user names enter the saved authorization.
extension Session {
    func disclosure(_ action: Composition) throws -> DeliveryReview? {
        guard let kind = action.kind else { return nil }
        let plan = action == .research ? activeResearchPlan : nil
        let prefs = settings(for: action)
        let candidates = prefs.ordered(kind, preferred: kind == .chat ? selected?.id : nil)
        guard let first = candidates.first else { return nil }
        var services = [Recipient]()
        var keys = [String]()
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
            keys.append(key.joined(separator: "\u{1e}"))
            services.append(
                Recipient(
                    id: item.id + "-" + reason, name: name, address: address, purpose: L(reason),
                    proxy: profile?.name ?? L("Direct"), allowsDirect: profile != nil && item.directOnProxyAuth))
        }
        include(first, kind.title)
        if kind == .chat && prefs.autoFallback {
            for service in candidates.dropFirst() where !service.isLocalChat { include(service, "Backup") }
        }
        var data = [L("Your current message")]
        if kind == .chat {
            if first.isLocalChat {
                data.insert(L("Only the selected local service receives this turn. Network helpers and backups are off."), at: 0)
            }
            if current.reviewNextModel == true {
                data.insert(
                    L("The previous request stopped. Confirm the new model and the context it will receive."), at: 0
                )
            }
            data.append(L("Relevant chat context and enabled instructions"))
            if !current.privateMode {
                if prefs.singleTimeline && prefs.retrieveEarlier && current.id == prefs.longID {
                    data.append(L("Relevant earlier requests from this chat"))
                }
                if prefs.useMemory { data.append(L("Selected saved notes")) }
                if prefs.useDocuments {
                    data.append(plan?.documents == nil ? L("Relevant document passages") : L("Only selected library documents"))
                }
                if prefs.autoRemember && prefs.useMemory {
                    include(candidates.first(where: { $0.id == prefs.memoryModel }), "Memory model")
                }
                if prefs.description == "delegate" {
                    include(candidates.first(where: { $0.id == prefs.narrator }), "Description model")
                }
                if prefs.readAloud { include(prefs.ordered(.speech).first, "Text to speech") }
            }
            if prefs.enabledTools
                && (first.useTools || (prefs.autoFallback && candidates.contains(where: { $0.useTools })))
            {
                data.append(L("Results from permitted tools"))
                let query = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                for s in prefs.toolServers(for: query.isEmpty ? L("Describe the attached file.") : query) {
                    include(s, "Tool discovery")
                }
            }
            let mayUseTools = prefs.enabledTools
                && (first.useTools || (prefs.autoFallback && candidates.contains(where: { $0.useTools })))
            let searchUse = action == .research ? WebUse.research : WebUse.search
            let target = prefs.endpoint(searchUse, privateMode: current.privateMode)
            if mayUseTools || (action == .research && plan?.search == true) {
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
            if mayUseTools {
                let reader = prefs.endpoint(.read, privateMode: current.privateMode)
                if let service = reader.service {
                    include(service, "Read a link")
                    data.append(L("The page service can receive a full URL after your confirmation."))
                } else if reader == .unavailable {
                    data.append(L("The selected page reader is unavailable. Vey will not open the link directly."))
                }
            }
        }
        if let attachment {
            data.append(attachment.name)
            keys.append(attachment.image == nil ? "file" : "image")
        }
        if services.isEmpty { return nil }
        keys.insert(action.rawValue, at: 0)
        var contextInfo: String?
        if kind == .chat {
            keys.append("input-\(prefs.boundedInput)")
            keys.append("window-\(first.totalWindow)")
            keys.append(prefs.canRouteLonger ? "long-review" : "no-longer-route")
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
            let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            let cap = try ModelCapacity(first, depth: prefs.effort == "auto" ? "high" : prefs.effort)
            try plan.preflight(
                question: prompt.isEmpty ? L("Describe the attached file.") : prompt,
                instructions: [prefs.instructions, current.instructions].filter { !$0.isEmpty }.joined(separator: "\n"),
                budget: cap.available(prefs.boundedInput), workerBudget: worker.inputBudget(prefs.boundedInput))
            keys.append(worker.fingerprint)
            keys.append("passes-\(plan.count)")
            keys.append(plan.search ? "search-enabled" : "no-search")
        }
        keys.append(
            contentsOf: [
                prefs.useMemory, prefs.useDocuments, prefs.enabledTools, prefs.alwaysAllowReadTools,
                prefs.singleTimeline && prefs.retrieveEarlier,
            ].map { $0 ? "1" : "0" })
        return DeliveryReview(
            turnID: current.id, draft: draft, attachmentID: attachment?.id, action: action, recipients: services,
            data: data, fingerprint: keys.joined(separator: "\u{1f}"), privateMode: current.privateMode,
            local: first.isLocalChat, research: plan, worker: worker, contextInfo: contextInfo)
    }
    private func stillMatches(_ review: DeliveryReview) -> Bool {
        !running && !preparing && current.id == review.turnID && current.privateMode == review.privateMode
            && draft == review.draft && attachment?.id == review.attachmentID && mode == review.action
            && (try? disclosure(mode))?.fingerprint == review.fingerprint
            && review.research == (mode == .research ? activeResearchPlan : nil)
    }

    func approve(_ review: DeliveryReview, remember: Bool) {
        delivery = nil
        guard reviewingLibrary == nil, stillMatches(review) else { return }
        if let plan = review.research, let documents = plan.documents {
            // A change in the library must not consume the user's draft, file or one-turn settings.
            let ticket = uuid()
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
                    if self.stillMatches(review) { self.fail(error) }
                    return
                }
                guard let self, self.reviewingLibrary == ticket else { return }
                self.reviewingLibrary = nil
                guard self.stillMatches(review), self.prefs.boundedInput == budget else { return }
                self.send(approved: review.fingerprint)
            }
            return
        }
        if remember && !review.privateMode && review.research?.requiresReview != true {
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
    var body: some View {
        NavigationStack {
            Form {
                Section(L("Information to send")) {
                    ForEach(review.data.indices, id: \.self) { i in
                        Label(review.data[i], systemImage: "checkmark.circle").lineLimit(3)
                    }
                }
                Section {
                    ForEach(review.recipients) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name).font(.headline)
                            Text(verbatim: item.address).font(.callout.monospaced()).textSelection(.enabled)
                            Text(item.purpose + " · " + item.proxy).font(.caption).foregroundStyle(.secondary)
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
                if !review.privateMode && review.attachmentID == nil && !app.prefs.confirmEveryTime
                    && review.research?.requiresReview != true
                {
                    Toggle(L("Remember this choice for these routes"), isOn: $remember)
                }
            }.formStyle(.grouped)
                .navigationTitle(L("Review"))
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { app.delivery = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Allow and send")) { app.approve(review, remember: remember) }
                            .accessibilityIdentifier("approve-transfer")
                    }
                }
        }
        #if os(macOS)
            .frame(width: 550, height: 540)
        #endif
    }
}

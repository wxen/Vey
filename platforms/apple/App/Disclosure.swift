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
}

/// Informed permission is tied to the actual destinations, including optional routes.
/// No credentials, chat contents, files or user names enter the saved authorization.
extension Session {
    func disclosure(_ action: Composition) -> DeliveryReview? {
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
            let name = item.title
            let key: [String] = [
                item.id, item.provider, item.baseURL, item.model, item.proxyID ?? "-",
                item.keyID ?? "-", item.alternateKeyID ?? "-", profile?.secretID ?? "-",
                item.directOnProxyAuth ? "1" : "0", reason,
            ]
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
                if prefs.useDocuments { data.append(L("Relevant document passages")) }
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
            if action == .research || prefs.alwaysAllowReadTools {
                if let service = prefs.ordered(.search).first {
                    include(service, "Web search")
                } else if prefs.enabledTools && prefs.builtInSearch && prefs.alwaysAllowReadTools {
                    let id = WebTool.search.rawValue
                    let binding = prefs.webRouting[id] ?? WebRouting()
                    var search = Service(
                        id: id, name: L(WebTool.search.label), kind: .search, provider: "page",
                        baseURL: "https://html.duckduckgo.com")
                    search.proxyID = binding.proxyID
                    search.directOnProxyAuth = binding.directOnProxyAuth
                    include(search, "Web search")
                }
            }
        }
        if let attachment {
            data.append(attachment.name)
            keys.append(attachment.image == nil ? "file" : "image")
        }
        if services.isEmpty { return nil }
        keys.insert(action.rawValue, at: 0)
        if let plan {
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
            local: first.isLocalChat, research: plan)
    }
    func approve(_ review: DeliveryReview, remember: Bool) {
        delivery = nil
        guard !running, current.id == review.turnID, draft == review.draft, attachment?.id == review.attachmentID,
            mode == review.action, disclosure(mode)?.fingerprint == review.fingerprint,
            review.research == (mode == .research ? activeResearchPlan : nil)
        else { return }
        if remember && !review.privateMode && review.research?.hasCustomAngle != true {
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
                if let plan = review.research {
                    Section(L("Research plan")) {
                        ForEach(plan.topics.indices, id: \.self) { i in
                            Text(verbatim: "\(i + 1). " + plan.displayTopic(i))
                        }
                        Text(plan.costSummary).font(.callout).foregroundStyle(.secondary)
                    }
                }
                if !review.privateMode && review.attachmentID == nil && !app.prefs.confirmEveryTime
                    && review.research?.hasCustomAngle != true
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

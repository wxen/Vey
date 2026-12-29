// SPDX-License-Identifier: MIT
import SwiftUI

struct ResearchEditor: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var plan: ResearchPlan
    @State private var choosingDocuments = false
    let thread: String
    private var route: WebEndpoint { app.chatPreferences.endpoint(.research, privateMode: app.current.privateMode, chat: app.selected) }
    private var service: Service? { route.service }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Independent analyses"), selection: $plan.countChoice) {
                        if plan.canChooseAutomatic { Text(L("Auto")).tag(0) }
                        ForEach(1...3, id: \.self) { n in Text("\(n)").tag(n) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("research-count")
                    if plan.automatic {
                        Text(L("Vey can answer directly or compare independent analyses when the question calls for it."))
                            .font(.callout).foregroundStyle(.secondary)
                    } else if let model = app.selected {
                        AnalysisControls(model: model, count: plan.count, mode: $plan.worker)
                    } else {
                        Text(L("Add or enable a service in Settings.")).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L("Independent analyses"))
                } footer: {
                    Text(plan.costSummary)
                }
                if !plan.automatic {
                    Section {
                        ForEach(0..<plan.count, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "\(index + 1) · " + L(ResearchPlan.defaults[index]))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                TextField(L("Optional custom angle"), text: $plan.angles[index], axis: .vertical)
                                    .lineLimit(1...5)
                                    .accessibilityIdentifier("research-angle-\(index)")
                            }.padding(.vertical, 3)
                        }
                        if !plan.valid { Text(L("Use distinct angles of up to 512 bytes each.")).foregroundStyle(.red) }
                    } header: {
                        Text(L("Questions to investigate"))
                    } footer: {
                        Text(
                            L(
                                "Enter a custom angle to replace the suggestion. Each analyst receives the question, its own angle and the same selected excerpts."
                            ))
                    }
                }
                Section {
                    if app.localChatOnly {
                        Label(L("This research uses only the local model and permitted local sources."), systemImage: "lock")
                    } else if service != nil || app.prefs.enabledTools || route == .unavailable {
                        if route == .unavailable {
                            Text(L("The selected web service is unavailable. No alternative will receive the request."))
                                .foregroundStyle(.secondary).font(.callout)
                        }
                        Toggle(L("Allow web search and tools"), isOn: $plan.search)
                            .accessibilityIdentifier("research-permit-web")
                        if let service, plan.search {
                            LabeledContent(L("Search before analysis"), value: app.prefs.webTitle(service))
                        }
                        if app.prefs.enabledTools && plan.search {
                            Toggle(L("Allow tools during synthesis"), isOn: $plan.followUpTools)
                                .accessibilityIdentifier("research-additional-tools")
                            if plan.followUpTools {
                                let reader = app.chatPreferences.endpoint(.read, privateMode: app.current.privateMode, chat: app.selected)
                                if reader.offered {
                                    Toggle(L("Allow reading links during synthesis"), isOn: $plan.readLinks)
                                        .accessibilityIdentifier("research-allow-pages")
                                    if plan.readLinks {
                                        Text(verbatim: reader.service.map { app.prefs.webRecipient($0) }
                                             ?? L("Read directly on this device"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    if !app.current.privateMode && app.prefs.useDocuments
                        && app.prefs.disabledChatTools?.contains("document_find") != true {
                        Toggle(L("Use knowledge in chats"), isOn: $plan.knowledge)
                            .accessibilityIdentifier("research-library")
                        if plan.knowledge {
                            Button {
                                choosingDocuments = true
                            } label: {
                                LabeledContent {
                                    HStack {
                                        if let items = plan.documents { Text(verbatim: String(items.count)) }
                                        Image(systemName: "chevron.right").font(.footnote)
                                    }
                                } label: {
                                    Label(L("Choose documents"), systemImage: "doc.text.magnifyingglass")
                                }
                            }
                            .accessibilityIdentifier("research-choose-documents")
                            .disabled(app.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if let picks = plan.documents {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(L("Only selected library documents")).font(.subheadline.weight(.medium))
                                    ForEach(picks) { item in
                                        Text(verbatim: item.title).font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                                Button(L("Use automatic document search")) { plan.documents = nil }
                                    .accessibilityIdentifier("research-auto-documents")
                            } else if app.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(L("Type your question before choosing documents."))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !app.current.privateMode && app.prefs.useMemory
                        && app.prefs.disabledChatTools?.contains("memory_search") != true {
                        Toggle(L("Use cross-chat memory"), isOn: $plan.memory)
                            .accessibilityIdentifier("research-notes")
                    }
                    Text(
                        L(
                            "The selected model still receives the question and relevant chat context. Explicit attachments remain included. These options reset when you leave research mode or switch chats."
                        )
                    )
                    .font(.callout).foregroundStyle(.secondary)
                } header: {
                    Text(L("Sources and tools"))
                }
                Button(L("Reset plan")) { plan = ResearchPlan() }
            }.formStyle(.grouped)
                .privacySensitive()
                .navigationTitle(L("Research plan"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) {
                            if app.current.id == thread && !app.running && app.mode == .research {
                                app.researchPlan = plan
                            }
                            dismiss()
                        }
                        .disabled(!plan.valid)
                        .accessibilityIdentifier("save-research-plan")
                    }
                }
        }
        #if os(macOS)
            .frame(width: 560, height: 620)
        #endif
        .onChange(of: app.current.id) { _, _ in dismiss() }
        .onChange(of: app.selected) { previous, next in plan.changeModel(from: previous, to: next) }
        .sheet(isPresented: $choosingDocuments) {
            if !app.current.privateMode, app.current.id == thread, app.prefs.useDocuments, plan.knowledge {
                ResearchDocumentPicker(store: app.store, thread: thread, question: app.draft, selected: $plan.documents)
                    .onChange(of: app.notebookRevision) { _, _ in choosingDocuments = false }
                    .onChange(of: app.draft) { _, _ in choosingDocuments = false }
            }
        }
        .onChange(of: app.prefs.useDocuments) { _, enabled in
            if !enabled { choosingDocuments = false }
        }
    }
}

/// Keep provider projection independent from edits to the question and research angles.
private struct AnalysisControls: View {
    let model: Service
    let count: Int
    @Binding var mode: ResearchWorkerMode

    var body: some View {
        switch Result(catching: { try ResearchWorkerReceipt(mode, for: model) }) {
        case .success(let receipt):
            if receipt.choices.count > 1 {
                Picker(L("Analysis mode"), selection: $mode) {
                    ForEach(receipt.choices, id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                }.accessibilityIdentifier("research-worker-mode")
            }
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(L("Output token limit per analysis"), value: receipt.limitLabel)
                    .font(.callout).monospacedDigit()
                Text(verbatim: receipt.apiLabel)
                    .font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                if mode != .standard {
                    Text(L("This mode applies to the next research request only. Synthesis stays unchanged."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let restriction = receipt.restriction {
                    Text(restriction).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: receipt.summary(count: count)))
            .accessibilityIdentifier("research-worker-settings")
        case .failure(let error):
            Text(describe(error)).foregroundStyle(.red)
        }
    }
}

private struct ResearchDocumentPicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: LocalStore
    let thread: String
    let question: String
    @Binding var selected: [ResearchDocument]?
    @State private var matches: ResearchMatches?
    @State private var included = Set<String>()
    @State private var issue: String?

    private var picked: [ResearchDocument] {
        matches?.candidates.compactMap { included.contains($0.id) ? $0.document : nil } ?? []
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(verbatim: question).lineLimit(3)
                    Text(L("Choose up to eight documents. Search tools will stay within this set for library lookups."))
                        .font(.callout).foregroundStyle(.secondary)
                } header: {
                    Text(L("Selected") + " · " + String(included.count) + " / 8")
                }
                if let matches {
                    if matches.limited {
                        Text(L("The local search reached its size limit. Some older records may be missing."))
                            .foregroundStyle(.secondary)
                    }
                    if matches.candidates.isEmpty {
                        Text(L("No matching entries")).foregroundStyle(.secondary)
                    }
                    documentSection(matches, related: false)
                    documentSection(matches, related: true)
                } else if let issue {
                    Text(verbatim: issue).foregroundStyle(.red)
                } else {
                    ProgressView()
                }
            }
            .privacySensitive()
            .navigationTitle(L("Library"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Apply")) {
                        let chosen = picked
                        guard (1...8).contains(chosen.count) else { return }
                        selected = chosen
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!(1...8).contains(picked.count))
                    .accessibilityIdentifier("research-apply-documents")
                }
            }
        }
        #if os(macOS)
            .frame(width: 540, height: 540)
        #endif
        .task {
            do {
                let result = try await store.researchMatches(query: question, thread: thread)
                try Task.checkCancellation()
                // Revised records are never preselected solely by ID.
                included = Set(result.candidates.filter { selected?.contains($0.document) == true }.map(\.id))
                matches = result
            } catch is CancellationError {
                return
            } catch { issue = describe(error) }
        }
    }

    @ViewBuilder private func documentSection(_ matches: ResearchMatches, related: Bool) -> some View {
        let options = matches.candidates.filter { $0.related == related }
        if !options.isEmpty {
            Section {
                ForEach(options) { item in
                    let isPicked = included.contains(item.id)
                    Button {
                        if isPicked { included.remove(item.id) }
                        else if included.count < 8 { included.insert(item.id) }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isPicked ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(verbatim: item.document.title).font(.headline)
                                    if item.pinned { Image(systemName: "pin.fill").accessibilityLabel(L("Pinned")) }
                                }
                                Text(verbatim: item.preview).font(.callout).lineLimit(5).foregroundStyle(.secondary)
                            }
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("research-document-" + item.id)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                    .disabled(!isPicked && included.count >= 8)
                }
            } header: {
                Text(related ? L("Possible name matches") : L("Matching documents"))
            } footer: {
                Text(related
                    ? L("A shared name can match unrelated material. Include only documents you recognize.")
                    : L("Excerpts are previews. Other passages from selected documents may be used. Attachments and chat history are separate."))
            }
        }
    }
}

struct ResearchReviewPage: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    let report: ResearchReview
    let thread: String

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(report.topics.indices, id: \.self) { i in
                        let name = report.topics[i]
                        let standard = ResearchPlan.defaults.indices.contains(i) && ResearchPlan.defaults[i] == name
                        let passed = report.completed.indices.contains(i) && report.completed[i]
                        HStack(alignment: .top) {
                            Image(systemName: passed ? "checkmark.circle.fill" : "minus.circle")
                                .foregroundStyle(passed ? Color.green : Color.orange)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: standard ? L(name) : name)
                                Text(L(passed ? "Completed" : "Excluded from synthesis"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(L("Independent analyses"))
                }
                if !report.unmatchedLabels.isEmpty || report.scanLimited {
                    Section {
                        if !report.unmatchedLabels.isEmpty {
                            let labels = report.unmatchedLabels.map { "[" + $0 + "]" }.joined(separator: ", ")
                            Label(
                                L("Labels without a matching excerpt") + " · " + labels,
                                systemImage: "exclamationmark.triangle"
                            )
                            .foregroundStyle(.orange)
                        }
                        if report.scanLimited { Text(L("Only part of the label list was checked.")) }
                    }
                }
                Section {
                    if report.materials.isEmpty {
                        Text(L("The analysis has no external source excerpts."))
                            .accessibilityIdentifier("research-without-sources")
                    }
                    if report.searchBatchShortened {
                        Text(L("Some search results were already shortened before analysis."))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("research-upstream-shortening")
                    }
                    if report.reduced {
                        Text(L("Some materials were shortened or left out to fit the input limit."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(report.materials) { material in
                        DisclosureGroup {
                            if report.labelsInAnswer.contains(material.id) {
                                Text(
                                    L(
                                        "This label appears in the answer. Check whether the excerpt supports the claim."
                                    )
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Text(verbatim: material.text).font(.callout).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let url = material.address {
                                Link(destination: url) { Label(L("Open source page"), systemImage: "safari") }
                            }
                        } label: {
                            Text(verbatim: "[\(material.id)] " + material.label)
                                .lineLimit(3).font(.callout.weight(.medium))
                        }.accessibilityIdentifier("research-material-" + material.id)
                    }
                } header: {
                    Text(L("Excerpts sent for analysis"))
                } footer: {
                    Text(
                        L(
                            "These are the excerpts the analysts received. Check the source before relying on a claim. The last three reviews stay in memory until you leave this chat."
                        ))
                }
            }.formStyle(.grouped)
                .privacySensitive()
                .navigationTitle(L("Review research"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) { dismiss() }.accessibilityIdentifier("close-research-review")
                    }
                }
        }
        #if os(macOS)
            .frame(width: 580, height: 580)
        #endif
        .onChange(of: app.current.id) { _, _ in dismiss() }
    }
}

// SPDX-License-Identifier: MIT
import SwiftUI

struct ResearchEditor: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var plan: ResearchPlan
    let thread: String
    private var service: Service? { app.chatPreferences.ordered(.search).first }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Independent analyses"), selection: $plan.count) {
                        ForEach(1...3, id: \.self) { n in Text("\(n)").tag(n) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("research-count")
                    Text(plan.costSummary).font(.callout).foregroundStyle(.secondary)
                } header: {
                    Text(L("Independent analyses"))
                }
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
                Section {
                    if app.localChatOnly {
                        Label(L("This research uses only the local model and permitted local sources."), systemImage: "lock")
                    } else if service != nil || app.prefs.enabledTools {
                        Toggle(L("Allow web search and tools"), isOn: $plan.search)
                            .accessibilityIdentifier("research-permit-web")
                        if let service, plan.search {
                            LabeledContent(L("Search before analysis"), value: service.title)
                        }
                        if app.prefs.enabledTools && plan.search {
                            Toggle(L("Allow tools during synthesis"), isOn: $plan.followUpTools)
                                .accessibilityIdentifier("research-additional-tools")
                        }
                    }
                    if !app.current.privateMode && app.prefs.useDocuments {
                        Toggle(L("Use knowledge in chats"), isOn: $plan.knowledge)
                            .accessibilityIdentifier("research-library")
                    }
                    if !app.current.privateMode && app.prefs.useMemory {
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

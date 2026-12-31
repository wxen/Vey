// SPDX-License-Identifier: MIT
import SwiftUI

/// Read extracted text without loading an embedded browser, registering a
/// file URL or submitting the document. Closing leaves the attachment intact.
struct AttachmentReviewSheet: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17
    @FocusState private var searching: Bool
    @State private var reader = MessageSelectionReader(tracking: true)
    @State private var query = ""
    @State private var missing = false
    @State private var invalid = false
    let review: Session.TextReview

    var body: some View {
        let available = app.canUpdateAttachment(review)
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                search
                if available {
                    HStack {
                        Label(review.name, systemImage: review.isExcerpt ? "text.quote" : "doc.text")
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if missing {
                            Text(L("No matching text")).accessibilityIdentifier("attachment-no-match")
                        } else {
                            Text(verbatim: app.attachment?.characterLabel ?? "").monospacedDigit()
                                .accessibilityIdentifier("attachment-size")
                        }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                    NativeMessageText(text: review.text, source: false, size: size, reader: reader)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("attachment-text")
                        .task(id: review.id) {
                            guard let selected = review.selection else { return }
                            await Task.yield()
                            guard !Task.isCancelled, app.canUpdateAttachment(review) else { return }
                            if !reader.highlight(selected, in: review.text) { invalid = true }
                        }
                    description
                    actions
                }
            }
            .padding(16)
            .privacySensitive()
            .navigationTitle(L("Review attachment"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Done")) { dismiss() }.accessibilityIdentifier("close-attachment")
                }
            }
        }
        .font(.body).foregroundStyle(.primary)
        #if os(macOS)
        .frame(minWidth: 510, idealWidth: 630, minHeight: 440, idealHeight: 565)
        #endif
        .onChange(of: available, initial: true) { _, valid in if !valid { dismiss() } }
        .onChange(of: scene) { _, value in if value == .background { dismiss() } }
    }

    private var search: some View {
        HStack(spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Find in attachment"), text: $query)
                    .focused($searching).textFieldStyle(.plain).autocorrectionDisabled()
                    .submitLabel(.search).onSubmit { find(false) }
                    .accessibilityIdentifier("find-attachment")
                if !query.isEmpty {
                    Button(L("Clear"), systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
            ForEach([true, false], id: \.self) { backwards in
                Button {
                    find(backwards)
                } label: {
                    Image(systemName: backwards ? "chevron.up" : "chevron.down")
                        .frame(minWidth: 36, minHeight: 42).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(query.isEmpty)
                .accessibilityLabel(L(backwards ? "Previous match" : "Next match"))
                .accessibilityIdentifier(backwards ? "attachment-previous" : "attachment-next")
            }
        }
        .onChange(of: query) { _, _ in
            missing = false
            invalid = false
            reader.clearMatch()
        }
    }

    private func find(_ backwards: Bool) {
        guard !query.isEmpty, app.canUpdateAttachment(review) else { return }
        searching = false
        invalid = false
        missing = !reader.find(query, in: review.text, backwards: backwards)
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: 4) {
            if invalid {
                Text(L("Choose one nonempty passage of complete characters."))
            } else if !reader.hasSelection {
                Text(L("Select a passage to attach. The original file stays unchanged."))
            }
            if review.attached.count > 12_000 && app.mode == .chat {
                Text(L("The initial chat request can include up to the first 12,000 characters."))
                    .accessibilityIdentifier("attachment-initial-limit")
            } else {
                Text(L("This is extracted text. The original document may contain more."))
            }
        }
        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            if review.isExcerpt {
                Button(L("Restore full text")) {
                    if app.restoreAttachment(review) { dismiss() }
                }
                .buttonStyle(.bordered).accessibilityIdentifier("restore-attachment")
            }
            Spacer(minLength: 0)
            Button(L("Use selection")) {
                guard let range = reader.selectedRange(in: review.text, source: false),
                      app.keepAttachmentSelection(range, in: review) else { invalid = true; return }
                dismiss()
            }
            .buttonStyle(.borderedProminent).disabled(!reader.hasSelection)
            .accessibilityIdentifier("use-attachment-selection")
        }
        .controlSize(.large)
    }
}

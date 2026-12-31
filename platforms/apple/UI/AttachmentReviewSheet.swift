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
    @State private var suggestions = AttachmentSuggestions()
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
                    if app.draft.contains(where: { !$0.isWhitespace }) { questionSearch }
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
                            guard !Task.isCancelled, app.canUpdateAttachment(review), !reader.hasSelection,
                                  suggestions.state == .idle, query.isEmpty else { return }
                            if !reader.highlight(selected, in: review.text, focus: review.focus) { invalid = true }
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
                    Button(L("Done")) { close() }.accessibilityIdentifier("close-attachment")
                }
            }
        }
        .font(.body).foregroundStyle(.primary)
        #if os(macOS)
        .frame(minWidth: 510, idealWidth: 630, minHeight: 440, idealHeight: 565)
        #endif
        .onChange(of: available, initial: true) { _, valid in if !valid { close() } }
        .onChange(of: scene) { _, value in if value == .background { close() } }
        .onChange(of: app.editorRevision) { _, _ in suggestions.reset(clear: reader) }
        .onChange(of: app.voiceBoundary.revision) { _, _ in suggestions.reset(clear: reader) }
        .onDisappear { suggestions.reset() }
    }

    private func close() {
        suggestions.reset()
        dismiss()
    }

    private var questionSearch: some View {
        HStack(spacing: 6) {
            Button {
                searching = false
                missing = false
                invalid = false
                suggestions.start(review, in: app, reader: reader)
            } label: {
                Label(L("Find from question"), systemImage: "text.magnifyingglass")
            }
            .buttonStyle(.bordered)
            .disabled(suggestions.state == .searching)
            .accessibilityIdentifier("find-attachment-question")
            Spacer(minLength: 0)
            if suggestions.state == .searching { ProgressView().controlSize(.small) }
            if suggestions.state == .ready {
                let count = suggestions.ranges.count
                Text(verbatim: "\(suggestions.position + 1) / \(count)").monospacedDigit()
                    .accessibilityIdentifier("attachment-suggestion-number")
                if count > 1 {
                    ForEach([true, false], id: \.self) { previous in
                        Button {
                            invalid = false
                            let index = (suggestions.position + (previous ? count - 1 : 1)) % count
                            suggestions.select(index, in: review, app: app, reader: reader)
                        } label: {
                            Image(systemName: previous ? "chevron.left" : "chevron.right")
                                .frame(minWidth: 36, minHeight: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L(previous ? "Previous suggestion" : "Next suggestion"))
                        .accessibilityIdentifier(previous ? "attachment-suggestion-previous" : "attachment-suggestion-next")
                    }
                }
            }
        }
        .font(.subheadline)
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
            suggestions.reset()
            missing = false
            invalid = false
            reader.clearMatch()
        }
    }

    private func find(_ backwards: Bool) {
        guard !query.isEmpty, app.canUpdateAttachment(review) else { return }
        searching = false
        suggestions.reset()
        invalid = false
        missing = !reader.find(query, in: review.text, backwards: backwards)
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: 4) {
            if invalid {
                Text(L("Choose one nonempty passage of complete characters."))
            } else {
                switch suggestions.state {
                case .long:
                    Text(L("Question exceeds 1,024 UTF-8 bytes. Shorten it or use Find in attachment."))
                case .empty:
                    Text(L("No suggested passage. Try Find in attachment."))
                case .unavailable:
                    Text(L("Suggestions are unavailable. Try Find in attachment."))
                case .ready:
                    Text(L("Suggestions can include older information. Check and adjust the selection before using it."))
                case .idle, .searching:
                    if review.isExcerpt, !app.draft.isEmpty {
                        Text(L("Find from question searches only the attached excerpt on this device."))
                    } else if !reader.hasSelection {
                        Text(L("Select a passage to attach. The original file stays unchanged."))
                    }
                }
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
                    if app.restoreAttachment(review) { close() }
                }
                .buttonStyle(.bordered).accessibilityIdentifier("restore-attachment")
            }
            Spacer(minLength: 0)
            Button(L("Use selection")) {
                guard suggestions.current(in: app), let range = reader.selectedRange(in: review.text, source: false),
                      app.keepAttachmentSelection(range, in: review, focus: suggestions.focus) else { invalid = true; return }
                close()
            }
            .buttonStyle(.borderedProminent).disabled(!reader.hasSelection || suggestions.state == .searching)
            .accessibilityIdentifier("use-attachment-selection")
        }
        .controlSize(.large)
    }
}

/// The model menu and the exact preview search are independent of this action.
/// Only the attached slice crosses this in-process boundary. The response
/// contains UTF-16 positions and never needs to re-find text in the original.
enum AttachmentPassages {
    static let byteLimit = 3000
    static let queryLimit = 1024

    struct Position: Sendable, Equatable {
        let range: NSRange
        let focus: NSRange
        func shifted(by base: Int) -> Self {
            Self(range: NSRange(location: base + range.location, length: range.length),
                 focus: NSRange(location: base + focus.location, length: focus.length))
        }
    }

    #if compiler(>=6.2)
    @concurrent
    #endif
    nonisolated static func locate(_ attached: String, question: String) async throws -> [Position] {
        try Task.checkCancellation()
        guard question.utf8.count <= queryLimit, question.contains(where: { !$0.isWhitespace }) else {
            throw VeyFault.malformed
        }
        let packet = try Native.tools([
            "op": "local", "name": "document_find", "anchor_matches": true, "ranges_only": true, "include_match": true,
            "arguments": ["text": attached, "query": question, "limit": 3] as Object,
            "max_bytes": byteLimit,
        ])
        try Task.checkCancellation()
        guard let rows = packet["ranges"] as? [Object] else { throw VeyFault.malformed }
        return try checked(rows, in: attached)
    }

    /// A byte-limited passage can start or end inside a composed character.
    /// Move inward at both edges so no extra text enters the selection.
    static func checked(_ rows: [Object], in text: String) throws -> [Position] {
        func offset(_ value: Any?) -> Int? {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                !CFNumberIsFloatType(number) else { return nil }
            return value as? Int
        }
        guard rows.count <= 3 else { throw VeyFault.malformed }
        var result = [Position]()
        var bytes = max(0, rows.count - 1) * 2
        let units = text.utf16.count
        for row in rows {
            guard let first = offset(row["start"]), let end = offset(row["end"]),
                let hit = offset(row["match_start"]), let hitEnd = offset(row["match_end"]),
                first >= 0, end > first, end <= units, first <= hit, hit < hitEnd, hitEnd <= end
            else { throw VeyFault.malformed }
            let begin = String.Index(utf16Offset: first, in: text)
            let stop = String.Index(utf16Offset: end, in: text)
            let hitStart = String.Index(utf16Offset: hit, in: text)
            let hitStop = String.Index(utf16Offset: hitEnd, in: text)
            guard hitStart.samePosition(in: text.unicodeScalars) != nil, hitStop.samePosition(in: text.unicodeScalars) != nil,
                begin.samePosition(in: text.unicodeScalars) != nil, stop.samePosition(in: text.unicodeScalars) != nil
            else { throw VeyFault.malformed }
            bytes += text.utf8.distance(from: begin, to: stop)
            guard bytes <= byteLimit else { throw VeyFault.malformed }
            // NSString and Swift can disagree at a CRLF boundary. Walk
            // native Character indices only when a scalar edge needs repair.
            var lower = begin, upper = stop
            if begin.samePosition(in: text) == nil {
                lower = text.startIndex
                while lower < begin { text.formIndex(after: &lower) }
            }
            guard lower < stop else { continue }
            if stop.samePosition(in: text) == nil {
                upper = lower
                while upper < stop {
                    let next = text.index(after: upper)
                    if next > stop { break }
                    upper = next
                }
            }
            guard lower < upper, text[lower..<upper].contains(where: { !$0.isWhitespace }) else { continue }
            guard hitStart < upper, lower < hitStop else { continue }
            var start = max(lower, hitStart)
            if start.samePosition(in: text) == nil {
                start = lower
                while text.index(after: start) <= hitStart { text.formIndex(after: &start) }
            }
            let focus = NSRange(start..<text.index(after: start), in: text)
            let range = NSRange(lower..<upper, in: text)
            guard result.allSatisfy({ NSIntersectionRange($0.range, range).length == 0 }) else { throw VeyFault.malformed }
            result.append(Position(range: range, focus: focus))
        }
        return result
    }
}

@MainActor @Observable final class AttachmentSuggestions {
    enum State { case idle, searching, ready, empty, long, unavailable }
    private(set) var state = State.idle
    private(set) var ranges = [AttachmentPassages.Position]()
    private(set) var position = 0
    var focus: NSRange? { state == .ready ? ranges[position].focus : nil }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var draft: UInt64?
    @ObservationIgnored private var voice: UInt64?
    @ObservationIgnored private var marked: UInt64?

    func reset(clear reader: MessageSelectionReader? = nil) {
        task?.cancel()
        task = nil
        if let reader, marked == reader.selectionRevision { reader.clearMatch() }
        draft = nil
        voice = nil
        marked = nil
        state = .idle
        ranges.removeAll()
        position = 0
    }

    func current(in app: Session) -> Bool {
        draft == nil || (app.editorRevision == draft && app.voiceBoundary.revision == voice)
    }

    func start(_ review: Session.TextReview, in app: Session, reader: MessageSelectionReader) {
        guard app.canUpdateAttachment(review), state != .searching else { return }
        reset()
        let question = app.draft
        guard question.contains(where: { !$0.isWhitespace }) else { return }
        guard question.utf8.count <= AttachmentPassages.queryLimit else { state = .long; return }
        let offset = review.selection?.location ?? 0
        let attached = review.attached
        let bounds = NSRange(location: offset, length: attached.utf16.count)
        let size = review.text.utf16.count
        guard offset >= 0, offset <= size, bounds.length <= size - offset,
            review.selection == nil || review.selection == bounds,
            let span = Range(bounds, in: review.text), review.text[span].utf8.elementsEqual(attached.utf8),
            let initial = reader.selectedRange(in: review.text, source: false)
        else { state = .unavailable; return }
        draft = app.editorRevision
        voice = app.voiceBoundary.revision
        let selection = reader.selectionRevision
        state = .searching
        task = Task { @MainActor [weak self, weak app, weak reader] in
            let found = try? await AttachmentPassages.locate(attached, question: question)
            guard !Task.isCancelled, let self, let app, let reader else { return }
            task = nil
            guard current(in: app), app.canUpdateAttachment(review), selection == reader.selectionRevision,
                reader.selectedRange(in: review.text, source: false) == initial
            else { reset(); return }
            guard let found else { state = .unavailable; return }
            guard !found.isEmpty else { state = .empty; return }
            ranges = found.map { $0.shifted(by: offset) }
            select(0, in: review, app: app, reader: reader)
        }
    }

    func select(_ index: Int, in review: Session.TextReview, app: Session, reader: MessageSelectionReader) {
        guard current(in: app), app.canUpdateAttachment(review), ranges.indices.contains(index)
        else { reset(clear: reader); return }
        let selected = ranges[index]
        guard reader.highlight(selected.range, in: review.text, focus: selected.focus) else {
            reset()
            state = .unavailable
            return
        }
        marked = reader.selectionRevision
        position = index
        state = .ready
    }
}

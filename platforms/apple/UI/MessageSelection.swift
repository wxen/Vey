// SPDX-License-Identifier: MIT
import SwiftUI
#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// Keep the selection tied to the original message even if a new chat
/// reuses the row, or the same conversation is reopened while preparing.
struct MessageSelection: Identifiable, Sendable {
    let id = UUID()
    private let thread: String
    private let epoch: String
    private let messageID: String
    private let role: String
    let temporary: Bool
    let original: String
    let notice: String?

    @MainActor init?(_ message: Message, in app: Session) {
        thread = app.current.id
        epoch = app.composerEpoch
        temporary = app.current.privateMode
        messageID = message.id
        role = message.role
        original = message.text
        notice = message.pageNotice
        guard !original.isEmpty, isCurrent(in: app) else { return nil }
    }

    @MainActor func isCurrent(in app: Session) -> Bool {
        guard !app.changingChat, app.current.id == thread, app.composerEpoch == epoch,
              app.current.privateMode == temporary,
              let row = app.messages.first(where: { $0.id == messageID })
        else { return false }
        return row.role == role && row.pageNotice == notice && row.text.utf8.elementsEqual(original.utf8)
    }

    struct Content: Sendable {
        let plain: String
        let original: String
        let hasMarkup: Bool
        func text(showingSource: Bool) -> String { showingSource ? original : plain }
    }

    #if compiler(>=6.2)
    @concurrent
    #endif
    nonisolated func prepare() async -> Content {
        let rendered = !Task.isCancelled && role == "assistant" ? ReplyMarkdown.plainText(original) : original
        let different = !rendered.isEmpty && !rendered.utf8.elementsEqual(original.utf8)
        return Content(plain: different ? rendered : original, original: original, hasMarkup: different)
    }
}

/// Read the exact range from the native editor on demand. File previews
/// observe one bit of selection state so empty selections cannot be sent.
@MainActor @Observable final class MessageSelectionReader: NSObject {
    #if os(macOS)
        typealias Editor = NSTextView
    #else
        typealias Editor = UITextView
    #endif
    @ObservationIgnored private weak var editor: Editor?
    @ObservationIgnored private var source = false
    private let tracking: Bool
    // A delayed passage suggestion must not supersede a manual adjustment,
    // including moving the selection away and then back to the original.
    @ObservationIgnored private(set) var selectionRevision: UInt64 = 0
    @ObservationIgnored private var trackedRange: NSRange?
    private(set) var hasSelection = false

    init(tracking: Bool = false) {
        self.tracking = tracking
        super.init()
    }

    func bind(_ view: Editor, source: Bool) {
        if tracking && editor !== view { selectionRevision &+= 1 }
        editor = view
        self.source = source
        if tracking {
            view.delegate = self
            changed(view)
        }
    }

    fileprivate func changed(_ view: Editor) {
        guard tracking, view === editor else { return }
        let selected = current(view)
        if selected != trackedRange {
            trackedRange = selected
            selectionRevision &+= 1
        }
        let present = selected.map { $0.length > 0 } ?? false
        if hasSelection != present { hasSelection = present }
    }

    private func current(_ view: Editor) -> NSRange? {
        #if os(macOS)
            guard view.selectedRanges.count == 1 else { return nil }
            return view.selectedRange()
        #else
            return view.selectedRange
        #endif
    }

    private func matches(_ view: Editor, _ text: String, _ source: Bool) -> Bool {
        guard self.source == source else { return false }
        #if os(macOS)
            return view.string.utf8.elementsEqual(text.utf8)
        #else
            return (view.text ?? "").utf8.elementsEqual(text.utf8)
        #endif
    }

    func selectedRange(in text: String, source: Bool) -> NSRange? {
        guard let editor, matches(editor, text, source), let chosen = current(editor),
              chosen.location >= 0, chosen.length >= 0, chosen.location <= text.utf16.count,
              chosen.length <= text.utf16.count - chosen.location else { return nil }
        return chosen
    }

    func value(for text: String, source: Bool) -> String? {
        guard let selected = selectedRange(in: text, source: source) else { return nil }
        if selected.length == 0 { return text }
        guard let span = Range(selected, in: text), span.lowerBound.samePosition(in: text) != nil,
              span.upperBound.samePosition(in: text) != nil else { return nil }
        return String(text[span])
    }

    func highlight(_ range: NSRange, in text: String, focus: NSRange? = nil) -> Bool {
        guard tracking, let editor, matches(editor, text, false), range.location >= 0,
              range.length > 0, range.location <= text.utf16.count,
              range.length <= text.utf16.count - range.location, let span = Range(range, in: text),
              span.lowerBound.samePosition(in: text) != nil, span.upperBound.samePosition(in: text) != nil
        else { return false }
        if let focus {
            guard focus.location >= range.location, focus.location < NSMaxRange(range),
                focus.length > 0, focus.length <= NSMaxRange(range) - focus.location,
                let target = Range(focus, in: text), target.lowerBound.samePosition(in: text) != nil,
                target.upperBound.samePosition(in: text) != nil else { return false }
        }
        apply(range, to: editor, focus: focus)
        return current(editor) == range
    }

    func clearMatch() {
        guard tracking, let editor else { return }
        apply(NSRange(location: 0, length: 0), to: editor)
    }

    /// Find one occurrence at a time. The search has no index on disk and
    /// wraps at either end. Nothing outside the visible text can match.
    func find(_ term: String, in text: String, backwards: Bool) -> Bool {
        guard tracking, let editor, let range = selectedRange(in: text, source: false),
              !term.isEmpty, term.utf16.count <= text.utf16.count else { clearMatch(); return false }
        let body = text as NSString
        let edge = backwards ? range.location : NSMaxRange(range)
        let rest = backwards ? NSRange(location: 0, length: edge)
                             : NSRange(location: edge, length: body.length - edge)
        let options: NSString.CompareOptions = backwards ? [.caseInsensitive, .literal, .backwards]
                                                         : [.caseInsensitive, .literal]
        var match = body.range(of: term, options: options, range: rest)
        if match.location == NSNotFound { match = body.range(of: term, options: options) }
        guard match.location != NSNotFound, match.length > 0 else { clearMatch(); return false }
        match = body.rangeOfComposedCharacterSequences(for: match)
        guard let span = Range(match, in: text), span.lowerBound.samePosition(in: text) != nil,
              span.upperBound.samePosition(in: text) != nil else { clearMatch(); return false }
        apply(match, to: editor)
        return true
    }

    private func apply(_ range: NSRange, to view: Editor, focus: NSRange? = nil) {
        #if os(macOS)
            view.setSelectedRange(range)
        #else
            view.selectedRange = range
        #endif
        // A passage can be taller than the viewport. Scroll to its first
        // matched character without shrinking the user's adjustable selection.
        if range.length > 0 { view.scrollRangeToVisible(focus ?? range) }
        changed(view)
    }

    static func spacing(size: CGFloat) -> NSParagraphStyle {
        let format = NSMutableParagraphStyle()
        format.lineSpacing = size * 0.22
        format.tabStops = []
        format.defaultTabInterval = size * 5
        return format
    }
}

#if os(macOS)
    extension MessageSelectionReader: NSTextViewDelegate {
        func textViewDidChangeSelection(_ notification: Notification) {
            if let editor = notification.object as? NSTextView { changed(editor) }
        }
    }
#else
    extension MessageSelectionReader: UITextViewDelegate {
        func textViewDidChangeSelection(_ textView: UITextView) { changed(textView) }
    }
#endif

struct MessageSelectionSheet: View {
    @Environment(Session.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 17
    let selection: MessageSelection
    @State private var reader = MessageSelectionReader()
    @State private var content: MessageSelection.Content?
    @State private var showingSource = false
    @State private var copied = false

    var body: some View {
        let available = selection.isCurrent(in: app)
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                if available, let content {
                    if content.hasMarkup {
                        Picker(L("Format"), selection: $showingSource) {
                            Text(L("Plain text")).tag(false)
                            Text("Markdown").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 18)
                        .accessibilityIdentifier("selection-format")
                    }
                    if let notice = selection.notice {
                        Label(notice, systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                    }
                    // Recreate the editor on a representation change. Indices
                    // in the selected words cannot be reused in the markup.
                    NativeMessageText(text: content.text(showingSource: showingSource),
                                      source: showingSource,
                                      size: app.prefs.theme.textSize * scale / 17, reader: reader)
                        .id(showingSource)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("selection-body")
                } else if available {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.top, 10)
            .navigationTitle(L("Select text"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Done")) { dismiss() }
                        .accessibilityIdentifier("close-selection")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard let content, selection.isCurrent(in: app),
                              let text = reader.value(for: content.text(showingSource: showingSource),
                                                      source: showingSource)
                        else { return }
                        Platform.copy(text)
                        copied = true
                    } label: {
                        Label(L(copied ? "Copied" : "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                            .labelStyle(.titleOnly)
                    }
                    .disabled(!available || content == nil)
                    .help(L("Copy the selection, or all text if nothing is selected."))
                    .accessibilityHint(L("Copy the selection, or all text if nothing is selected."))
                    .accessibilityIdentifier("copy-selection-body")
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 400, idealWidth: 590, minHeight: 330, idealHeight: 540)
        #endif
        .task(id: selection.id) {
            guard selection.isCurrent(in: app) else { dismiss(); return }
            let prepared = await selection.prepare()
            guard !Task.isCancelled, selection.isCurrent(in: app) else { return }
            content = prepared
        }
        .onChange(of: available) { _, valid in if !valid { content = nil; dismiss() } }
        .onChange(of: scene) { _, phase in
            if phase == .background && selection.temporary { content = nil; dismiss() }
        }
        .onChange(of: showingSource) { _, _ in copied = false }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .milliseconds(1300))
            if !Task.isCancelled { copied = false }
        }
    }
}

#if os(macOS)
    struct NativeMessageText: NSViewRepresentable {
        let text: String
        let source: Bool
        let size: CGFloat
        let reader: MessageSelectionReader

        func makeNSView(context: Context) -> NSScrollView {
            let scroll = Self.make(text, source: source, size: size)
            if let editor = scroll.documentView as? NSTextView { reader.bind(editor, source: source) }
            return scroll
        }
        func updateNSView(_ scroll: NSScrollView, context: Context) {
            // Selection and scroll position belong to the native text view.
            guard let view = scroll.documentView as? NSTextView, view.font?.pointSize != size else { return }
            view.font = Self.font(source, size)
            view.defaultParagraphStyle = MessageSelectionReader.spacing(size: size)
        }
        private static func font(_ source: Bool, _ size: CGFloat) -> NSFont {
            source ? .monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
        }
        static func make(_ text: String, source: Bool, size: CGFloat) -> NSScrollView {
            let scroll = NSTextView.scrollableTextView()
            scroll.drawsBackground = false
            guard let view = scroll.documentView as? NSTextView else { return scroll }
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.allowsUndo = false
            view.isAutomaticLinkDetectionEnabled = false
            view.drawsBackground = false
            view.textContainerInset = NSSize(width: 14, height: 10)
            view.font = font(source, size)
            view.textColor = .labelColor
            view.defaultParagraphStyle = MessageSelectionReader.spacing(size: size)
            view.string = text
            return scroll
        }
    }
#else
    struct NativeMessageText: UIViewRepresentable {
        let text: String
        let source: Bool
        let size: CGFloat
        let reader: MessageSelectionReader

        func makeUIView(context: Context) -> UITextView {
            let view = Self.make(text, source: source, size: size)
            reader.bind(view, source: source)
            return view
        }
        func updateUIView(_ view: UITextView, context: Context) {
            if view.font?.pointSize != size {
                view.font = Self.font(source, size)
                Self.setSpacing(view, size: size)
            }
        }
        private static func setSpacing(_ view: UITextView, size: CGFloat) {
            view.textStorage.addAttribute(.paragraphStyle, value: MessageSelectionReader.spacing(size: size),
                                          range: NSRange(location: 0, length: view.textStorage.length))
        }
        private static func font(_ source: Bool, _ size: CGFloat) -> UIFont {
            source ? .monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
        }
        static func make(_ text: String, source: Bool, size: CGFloat) -> UITextView {
            let view = UITextView()
            view.isEditable = false
            view.isSelectable = true
            view.isScrollEnabled = true
            view.dataDetectorTypes = []
            view.backgroundColor = .clear
            view.textContainerInset = UIEdgeInsets(top: 6, left: 14, bottom: 18, right: 14)
            view.font = font(source, size)
            view.textColor = .label
            view.text = text
            setSpacing(view, size: size)
            return view
        }
    }
#endif

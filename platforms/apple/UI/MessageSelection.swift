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

/// Query the live native selection only when the user explicitly taps Copy.
/// Retain neither a second message nor a stale range across mode changes.
@MainActor final class MessageSelectionReader {
    #if os(macOS)
        typealias Editor = NSTextView
    #else
        typealias Editor = UITextView
    #endif
    private weak var editor: Editor?
    private var source = false
    func bind(_ view: Editor, source: Bool) {
        editor = view
        self.source = source
    }

    func value(for text: String, source: Bool) -> String? {
        guard let editor, self.source == source else { return nil }
        #if os(macOS)
            let value = editor.string
            let selection = editor.selectedRange()
        #else
            let value = editor.text ?? ""
            let selection = editor.selectedRange
        #endif
        guard value.utf8.elementsEqual(text.utf8) else { return nil }
        if selection.length == 0 { return text }
        guard let span = Range(selection, in: value) else { return nil }
        return String(value[span])
    }

    static func spacing(size: CGFloat) -> NSParagraphStyle {
        let format = NSMutableParagraphStyle()
        format.lineSpacing = size * 0.22
        format.tabStops = []
        format.defaultTabInterval = size * 5
        return format
    }
}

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

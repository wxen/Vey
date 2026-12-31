// SPDX-License-Identifier: MIT
import SwiftUI
#if os(macOS)
    import AppKit
#endif

@main @MainActor struct SelectionChecks {
    static func main() async {
        let sample = """
        ### Schedule
        Keep **two** records.

        - 価格は **20 円**
        - 请核对[说明](https://example.org/record) 👩🏽‍💻

        A | B
        --- | ---
        2**3 | 8
        """
        let expected = "Schedule\nKeep two records.\n\n• 価格は 20 円\n• 请核对说明 👩🏽‍💻\n\nA\tB\n2**3\t8"
        let row = Message(text: sample, pageNotice: "Local notice")
        let app = Session()
        app.messages = [row]
        guard let request = MessageSelection(row, in: app) else { fatalError("No active message") }
        let display = await request.prepare()
        precondition(display.hasMarkup && display.text(showingSource: false) == expected)
        precondition(display.text(showingSource: true).utf8.elementsEqual(sample.utf8))
        precondition(request.notice == "Local notice" && request.isCurrent(in: app))
        app.messages.append(Message(id: "m2", text: "Later answer"))
        precondition(request.isCurrent(in: app))
        app.messages[0].pageNotice = nil
        precondition(!request.isCurrent(in: app))
        app.messages[0] = row
        app.changingChat = true
        precondition(!request.isCurrent(in: app) && MessageSelection(row, in: app) == nil)
        app.changingChat = false
        app.current.privateMode = true
        precondition(!request.isCurrent(in: app))
        app.current.privateMode = false
        app.current.id = "another"
        precondition(!request.isCurrent(in: app))
        app.current.id = "t1"
        app.composerEpoch = "epoch-two"
        precondition(!request.isCurrent(in: app))
        let user = Message(role: "user", text: sample)
        app.messages = [user]
        guard let literal = MessageSelection(user, in: app) else { fatalError() }
        let raw = await literal.prepare()
        precondition(!raw.hasMarkup && raw.plain == sample)
        app.messages = [Message(text: "café")]
        guard let marked = MessageSelection(app.messages[0], in: app) else { fatalError() }
        app.messages[0].text = "cafe\u{301}"
        precondition(!marked.isCurrent(in: app))
        app.messages = [Message(text: "")]
        precondition(MessageSelection(app.messages[0], in: app) == nil)
        app.messages = []
        precondition(!marked.isCurrent(in: app) && MessageSelection(row, in: app) == nil)
        let large = "### Source\n" + String(repeating: "語", count: 30_000)
        app.messages = [Message(text: large)]
        guard let huge = MessageSelection(app.messages[0], in: app) else { fatalError() }
        let fallback = await huge.prepare()
        precondition(!fallback.hasMarkup && fallback.plain == large)
        print("PASS plain/source, multilingual text, tables, emoji, user source, large input, edits and chat scope")
        #if os(macOS)
            if CommandLine.arguments.contains("--native") {
                let process = NSApplication.shared
                _ = process.setActivationPolicy(.prohibited)
                let piece = "two records.\n\n• 価格は 20 円\n• 请核对说明 👩🏽‍💻\n\nA\tB\n2**3"
                let view = NativeMessageText.make(expected, source: false, size: 17)
                guard let text = view.documentView as? NSTextView else { fatalError() }
                precondition(text.isSelectable && !text.isEditable && !text.isAutomaticLinkDetectionEnabled)
                let range = (text.string as NSString).range(of: piece)
                precondition(range.location != NSNotFound)
                text.setSelectedRange(range)
                precondition((text.string as NSString).substring(with: text.selectedRange()) == piece)
                let reader = MessageSelectionReader()
                reader.bind(text, source: false)
                precondition(reader.value(for: expected, source: false) == piece)
                precondition(reader.value(for: sample, source: false) == nil)
                precondition(reader.value(for: expected, source: true) == nil)
                let another = NativeMessageText.make(sample, source: true, size: 16)
                guard let source = another.documentView as? NSTextView else { fatalError() }
                precondition(source.string.utf8.elementsEqual(sample.utf8) && source.selectedRange().length == 0)
                reader.bind(source, source: true)
                precondition(reader.value(for: sample, source: true) == sample)
                precondition(reader.value(for: expected, source: false) == nil)
                print("PASS AppKit read-only selection across a paragraph, two list items and table cells")
                let finder = MessageSelectionReader(tracking: true)
                let raw = "North 北\r\n" + String(repeating: "東", count: 12_400) + " NORTH 👩🏽‍💻 café"
                let pane = NativeMessageText.make(raw, source: false, size: 17)
                guard let editor = pane.documentView as? NSTextView else { fatalError() }
                finder.bind(editor, source: false)
                precondition(!finder.hasSelection && !editor.isEditable)
                precondition(finder.find("north", in: raw, backwards: false))
                precondition(finder.value(for: raw, source: false) == "North" && finder.hasSelection)
                precondition(finder.find("North", in: raw, backwards: false))
                precondition(finder.value(for: raw, source: false) == "NORTH")
                precondition(finder.find("North", in: raw, backwards: false))
                precondition(finder.selectedRange(in: raw, source: false)?.location == 0)
                precondition(finder.find("North", in: raw, backwards: true))
                precondition(finder.selectedRange(in: raw, source: false)!.location > 12_000)
                precondition(finder.find("👩", in: raw, backwards: false))
                precondition(finder.value(for: raw, source: false) == "👩🏽‍💻")
                precondition(!finder.find("missing", in: raw, backwards: true))
                precondition(!finder.hasSelection && finder.selectedRange(in: raw, source: false)?.length == 0)
                precondition(!finder.find("North", in: raw + " changed", backwards: false))
                precondition(finder.selectedRange(in: raw, source: true) == nil)
                editor.setSelectedRange((raw as NSString).range(of: "café"))
                precondition(finder.hasSelection && finder.value(for: raw, source: false) == "café")
                finder.clearMatch()
                precondition(!finder.hasSelection)
                print("PASS attachment search, repeated labels, wrapped navigation, CRLF and composed emoji")
            }
        #endif
    }
}

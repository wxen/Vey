// SPDX-License-Identifier: MIT
import SwiftUI
#if os(macOS)
    import AppKit
#endif

@main @MainActor struct SelectionChecks {
    static func main() async throws {
        try await QuestionChecks.run()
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
                try await QuestionChecks.native()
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

/// Comparisons run in-process against generated documents. Only counts and
/// timing leave the fixture. The production button never requests snippets.
@MainActor enum QuestionChecks {
    static func run() async throws {
        func packet(_ start: Int, _ end: Int) -> Object {
            ["start": start, "end": end, "match_start": start, "match_end": end]
        }
        let body = "X\r\nABe\u{301}Y"
        let clipped = try AttachmentPassages.checked([packet(2, 6)], in: body)
        precondition(clipped.map(\.range) == [NSRange(location: 3, length: 2)])
        let emoji = "👩🏽‍💻ABC🇳🇿"
        let whole = try AttachmentPassages.checked([packet(2, emoji.utf16.count - 2)], in: emoji)
        precondition(whole.map(\.range) == [(emoji as NSString).range(of: "ABC")])
        for cluster in ["👩🏽‍💻", "🇳🇿", "e\u{301}", "\r\n"] {
            let source = "甲" + cluster + "乙"
            let end = 1 + cluster.utf16.count
            let offset = source.index(source.startIndex, offsetBy: 1)
            let tail = source.unicodeScalars.index(before: source.index(after: offset))
            let match: Object = [
                "start": 0, "end": source.utf16.count, "match_start": tail.utf16Offset(in: source), "match_end": end,
            ]
            let positions = try AttachmentPassages.checked([match], in: source)
            precondition(positions.first?.focus == NSRange(location: 1, length: cluster.utf16.count))
        }
        let whitespace = try AttachmentPassages.checked([packet(0, 2)], in: "  ")
        precondition(whitespace.isEmpty)
        let invalid: [([Object], String)] = [
            ([packet(1, 2)], "👩"),
            ([["start": 0, "end": 3, "match_start": 1, "match_end": 2]], "👩a"),
            ([["start": 0, "end": 3, "match_start": 1, "match_end": 4]], "abcd"),
            ([["start": 1, "end": 3, "match_start": 0, "match_end": 2]], "abcd"),
            ([["start": 0, "end": 3, "match_start": 2, "match_end": 2]], "abc"),
            ([["start": false, "end": 1, "match_start": 0, "match_end": 1]], "x"),
            ([["start": 0, "end": 1.5, "match_start": 0, "match_end": 1]], "xy"),
            ([packet(-1, 2)], "xy"),
            ([packet(0, Int.max)], "xy"),
            ([packet(2, 1)], "xy"),
            ([packet(0, 2), packet(1, 3)], "xyz"),
            (Array(repeating: packet(0, 1), count: 4), "x"),
            ([packet(0, 1001)], String(repeating: "字", count: 1001))
        ]
        for (rows, source) in invalid {
            do {
                _ = try AttachmentPassages.checked(rows, in: source)
                preconditionFailure("Unexpected passage range")
            } catch VeyFault.malformed {}
        }
        let question = "Are the library rooms open on Friday?"
        let padding = String(repeating: "Shelf. ", count: 400)
        let faq = question + " — Old FAQ.\r\n" + padding + "\r\nFinal: closed on Friday."
        let found = try await AttachmentPassages.locate(faq, question: question)
        precondition(!found.isEmpty)
        let earlier = (faq as NSString).substring(with: found[0].range)
        precondition(earlier.contains("Old FAQ") && !earlier.contains("Final:"))
        let missing = try await AttachmentPassages.locate("No match in this sample.", question: "KELP-647")
        precondition(missing.isEmpty)
        let exact = String(repeating: "語", count: 341) + "A"
        precondition(exact.utf8.count == 1024)
        _ = try await AttachmentPassages.locate(exact, question: exact)
        for value in [" \t\n", exact + "B"] {
            do {
                _ = try await AttachmentPassages.locate("Sample", question: value)
                preconditionFailure("Invalid question accepted")
            } catch VeyFault.malformed {}
        }

        var comparisons = 0
        for filler in ["x ", "列。", "e\u{301} ", "文\r\n", "👩🏽‍💻 ", "🇳🇿 "] {
            for offset in 0..<9 {
                let gap = String(repeating: filler, count: 1550 / filler.utf8.count)
                let source = String(repeating: " ", count: offset) + gap + " KELP-647 launch " + gap
                    + " KELP-647 change " + gap + " KELP-647 final " + gap
                let args: Object = ["query": "KELP-647", "text": source, "limit": 3]
                var request: Object = [
                    "op": "local", "name": "document_find", "arguments": args,
                    "anchor_matches": true, "max_bytes": 3000,
                ]
                let baseline = try Native.tools(request)
                request["ranges_only"] = true
                let now = try Native.tools(request)
                precondition(now["text"] == nil && now["passages"] == nil && now["ranges"] != nil)
                let ranges = now.objects("ranges")
                let prior = baseline.objects("passages")
                precondition(ranges.count == 3 && prior.count == ranges.count)
                var sum = 2 * (ranges.count - 1)
                for (range, snippet) in zip(ranges, prior) {
                    let start = range.integer("start"), end = range.integer("end")
                    let prefix = String(decoding: source.utf8.prefix(snippet.integer("offset")), as: UTF8.self)
                    precondition(prefix.utf16.count == start)
                    let actual = (source as NSString).substring(with: NSRange(location: start, length: end - start))
                    precondition(actual.utf8.elementsEqual(snippet.string("text").utf8))
                    sum += actual.utf8.count
                    comparisons += 1
                }
                let spans = try await AttachmentPassages.locate(source, question: "KELP-647")
                precondition(sum <= 3000 && spans.count == 3)
                for (entry, range) in zip(spans, ranges) {
                    let selected = entry.range
                    precondition((source as NSString).substring(with: entry.focus) == "K")
                    precondition(selected.location >= range.integer("start") && NSMaxRange(selected) <= range.integer("end"))
                    let slice = source[Range(selected, in: source)!]
                    precondition(slice.contains("KELP-647"))
                }
            }
        }
        print("PASS \(comparisons) UTF-8 to UTF-16 comparisons, exact limits, composed edges, an older FAQ and no-match handling")
    }

    #if os(macOS)
    static func native() async throws {
        let session = Session()
        let gap = String(repeating: " 会場👩🏽‍💻 ", count: 105)
        let body = gap + " NW-100 former " + gap + " NW-100 middle " + gap + " NW-100 final " + gap
        let prefix = "HiddenTerm\r\n" + body + "\r\n重复内容 👩🏽‍💻 "
        let full = prefix + body + "\r\nHiddenTerm"
        let selected = NSRange(location: prefix.utf16.count, length: body.utf16.count)
        let review = Session.TextReview(text: full, attached: body, selection: selected)
        let pane = NativeMessageText.make(full, source: false, size: 17)
        let reader = MessageSelectionReader(tracking: true)
        let editor = pane.documentView as! NSTextView
        reader.bind(editor, source: false)
        let finder = AttachmentSuggestions()
        func wait() async throws {
            for _ in 0..<500 where finder.state == .searching { try await Task.sleep(for: .milliseconds(1)) }
            precondition(finder.state != .searching)
        }
        session.draft = "HiddenTerm"
        finder.start(review, in: session, reader: reader)
        try await wait()
        precondition(finder.state == .empty && finder.ranges.isEmpty && !reader.hasSelection)
        precondition(reader.find("HiddenTerm", in: full, backwards: false))
        reader.clearMatch()
        session.draft = "NW-100"
        finder.start(review, in: session, reader: reader)
        try await wait()
        precondition(!session.enabledTools && finder.state == .ready && finder.ranges.count == 3)
        for i in [0, 1, 2, 0] {
            finder.select(i, in: review, app: session, reader: reader)
            let current = editor.selectedRange()
            precondition(current == finder.ranges[i].range && NSIntersectionRange(current, selected) == current)
            precondition(reader.value(for: full, source: false)?.contains("NW-100") == true)
            precondition(finder.focus == finder.ranges[i].focus)
            precondition((full as NSString).substring(with: finder.focus!) == "N")
        }
        let adjusted = (full as NSString).range(of: "middle", options: [], range: selected)
        editor.setSelectedRange(adjusted)
        finder.reset(clear: reader)
        precondition(editor.selectedRange() == adjusted && finder.focus == nil)
        for action in 0..<6 {
            editor.setSelectedRange(adjusted)
            finder.start(review, in: session, reader: reader)
            switch action {
            case 0: session.draft = "Updated"; session.draft = "NW-100"
            case 1: session.voiceBoundary.revision &+= 1
            case 2: session.voiceBoundary.dictating = true
            case 3: session.changingChat = true
            case 4: editor.setSelectedRange(selected); editor.setSelectedRange(adjusted)
            default: finder.reset()
            }
            try await wait()
            precondition(finder.state == .idle && finder.ranges.isEmpty && editor.selectedRange() == adjusted)
            session.changingChat = false
            session.voiceBoundary.dictating = false
        }
        finder.start(review, in: session, reader: reader)
        try await wait()
        session.draft = "Updated"
        finder.select(1, in: review, app: session, reader: reader)
        precondition(finder.state == .idle && !reader.hasSelection)
        session.draft = String(repeating: "字", count: 342)
        finder.start(review, in: session, reader: reader)
        precondition(finder.state == .long && !reader.hasSelection)
        print("PASS local excerpt boundaries, duplicate text, manual editing, cancellation, voice and stale request checks")
        try await focusChecks()
    }

    private static func focusChecks() async throws {
        let token = "KELP-647"
        let padding = String(repeating: "Filler and shelf labels.\n", count: 100)
        for input in [token + "\n" + padding, padding + token + "\n" + padding, padding + token] {
            let pane = NativeMessageText.make(input, source: false, size: 17)
            pane.frame = NSRect(x: 0, y: 0, width: 310, height: 150)
            let editor = pane.documentView as! NSTextView
            let layout = editor.layoutManager!
            let container = editor.textContainer!
            editor.isVerticallyResizable = true
            editor.setFrameSize(pane.contentSize)
            container.widthTracksTextView = true
            container.containerSize = NSSize(width: pane.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
            pane.tile()
            layout.ensureLayout(for: container)
            let height = layout.usedRect(for: container).height + 2 * editor.textContainerInset.height
            editor.setFrameSize(NSSize(width: pane.contentSize.width, height: height))
            pane.layoutSubtreeIfNeeded()
            let reader = MessageSelectionReader(tracking: true)
            reader.bind(editor, source: false)
            let matches = try await AttachmentPassages.locate(input, question: token)
            let hit = (input as NSString).range(of: token)
            let first = matches[0]
            precondition(first.focus.location == hit.location && first.range.length == 1024)
            let excerpt = (input as NSString).substring(with: first.range)
            let reopened = Session.TextReview(text: input, attached: excerpt, selection: first.range, focus: first.focus)
            precondition(reader.highlight(reopened.selection!, in: reopened.text, focus: reopened.focus))
            pane.layoutSubtreeIfNeeded()
            let target = layout.glyphRange(forCharacterRange: hit, actualCharacterRange: nil)
            let location = layout.boundingRect(forGlyphRange: target, in: container)
                .offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
            precondition(editor.selectedRange() == first.range && editor.visibleRect.intersects(location))
            precondition(reader.value(for: input, source: false) == excerpt)
            precondition(!reader.highlight(first.range, in: input, focus: NSRange(location: NSNotFound, length: 1)))
        }
        print("PASS first, middle and last hits visible in a short AppKit viewport with the complete passage selected")
    }
    #endif
}

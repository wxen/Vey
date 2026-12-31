// SPDX-License-Identifier: MIT
// Copyright (c) 2026 wxen and contributors
#if canImport(Darwin)
import Foundation

/// A small Markdown projection for native chat clients. Keep the caller's
/// original source for replay, editing, sharing and exact copy operations.
public enum ReplyMarkdown {
    public enum Column: Equatable, Sendable { case leading, center, trailing }
    public struct Table: Equatable, Sendable {
        public let source: String
        public let columns: [Column]
        public let rows: [[String]]
    }
    public enum Block: Equatable, Sendable { case prose(String), table(Table) }

    /// The buffer can split either side of a newline or inside a physical line.
    public enum Seam: Equatable, Sendable {
        case start, withinLine, line, paragraph

        public static func after(_ previous: String, next: String) -> Self {
            let ends = previous.last?.isNewline == true
            let starts = next.first?.isNewline == true
            if (ends && (starts || previous.dropLast().last?.isNewline == true))
                || (starts && next.dropFirst().first?.isNewline == true) { return .paragraph }
            return ends || starts ? .line : .withinLine
        }
    }

    public struct Paragraph: Equatable, Sendable {
        public enum Style: Equatable, Sendable {
            case body
            case heading(Int)
            case item(String)
            case literal
        }
        public let style: Style
        public let text: String
        public let separated: Bool
        /// Zero for root items and non-list content. Nested items use 1 or 2.
        public let listDepth: Int
        /// An explicit single-level quotation. Its marker stays in the source.
        public fileprivate(set) var quoted = false
    }

    // A heading ends at the first physical line break, even when a model
    // puts the body or a list immediately below it. Keep ordinary soft
    // breaks together to preserve selection and inline Markdown.
    /// Return bounded prose lines, lists and headings for one display fragment.
    public static func paragraphs(_ text: String, streaming: Bool = false, seam: Seam = .start) -> [Paragraph] {
        let limit = streaming ? 12_000 : 65_536
        func literal(_ value: String, separated: Bool = true) -> Paragraph {
            Paragraph(style: .literal, text: value, separated: separated, listDepth: 0)
        }
        guard text.utf8.count <= limit else { return [literal(text)] }
        let lines = text.split(maxSplits: 2048, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count <= 2048 else { return [literal(text)] }
        var result = [Paragraph]()
        var separated = false
        // Keep at most the root column and two nested columns. A four-space
        // child need not imply two levels and numbered markers can vary in width.
        var columns = [Int]()
        func itemDepth(_ indent: Int) -> Int {
            while let last = columns.last, last > indent { columns.removeLast() }
            if columns.count < 3 && (columns.last.map { indent >= $0 + 2 } ?? true) {
                columns.append(indent)
            }
            return columns.count - 1
        }
        var beginning: String.Index?
        var end = text.startIndex
        func flush() {
            if let first = beginning {
                result.append(Paragraph(style: .body, text: String(text[first..<end]), separated: separated, listDepth: 0))
                beginning = nil
                separated = false
            }
        }
        for line in lines {
            if result.count >= 256 {
                flush()
                result.append(literal(String(text[line.startIndex...])))
                return result
            }
            if line.allSatisfy({ $0 == " " || $0 == "\t" }) {
                flush()
                if separated { columns.removeAll(keepingCapacity: true) }
                separated = true
                continue
            }
            let first = line.startIndex == text.startIndex
            let continuation = first && seam == .withinLine
            let content = line.drop(while: { $0 == " " })
            let indent = line.utf8.distance(from: line.startIndex, to: content.startIndex)
            let nested = !separated && columns.last.map { indent <= $0 + 4 } == true
            if !continuation, indent >= 4, !nested, beginning == nil {
                // An indented block after a blank line is literal, even if
                // its first character looks like a Markdown list marker.
                if separated { columns.removeAll(keepingCapacity: true) }
                result.append(literal(String(line), separated: separated))
                separated = false
            } else if !continuation, indent <= 3, let quote = quotedBody(content) {
                flush()
                columns.removeAll(keepingCapacity: true)
                result.append(Paragraph(style: .body, text: String(quote), separated: separated,
                                        listDepth: 0, quoted: true))
                separated = false
            } else if !continuation, (indent <= 3 || (nested && content.first != "#")),
                      let (style, label) = blockLine(content) {
                flush()
                var depth = 0
                if case .item = style {
                    // A streaming fragment can start just after the parent's newline.
                    if streaming && first && seam == .line && (2...3).contains(indent) { columns.append(0) }
                    depth = itemDepth(indent)
                } else {
                    columns.removeAll(keepingCapacity: true)
                }
                result.append(Paragraph(style: style, text: String(label), separated: separated, listDepth: depth))
                separated = false
            } else {
                if separated || indent == 0 { columns.removeAll(keepingCapacity: true) }
                if beginning == nil { beginning = line.startIndex }
                end = line.endIndex
            }
        }
        flush()
        return result
    }

    private static func quotedBody(_ line: Substring) -> Substring? {
        guard line.first == ">", let space = line.dropFirst().first, space == " " || space == "\t" else { return nil }
        let body = line.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
        guard let first = body.first, !">=+-−.,#".contains(first),
              first.unicodeScalars.first?.properties.generalCategory != .currencySymbol else { return nil }
        // Preserve comparisons and quantities. A quoted sentence can begin
        // with a year in Chinese or Japanese, followed by a date or event.
        if first.isNumber {
            let digits = body.prefix(5).prefix { $0.isASCII && $0.isNumber }
            guard digits.count == 4, body.dropFirst(4).drop(while: { $0 == " " }).first == "年",
                  body.contains(where: { "。！？".contains($0) }) else { return nil }
        }
        return body
    }

    private static func blockLine(_ line: Substring) -> (Paragraph.Style, Substring)? {
        func space(_ c: Character) -> Bool { c == " " || c == "\t" }
        guard let start = line.first else { return nil }
        if start == "#" {
            let hashes = line.prefix(7).prefix { $0 == "#" }
            let rest = line[hashes.endIndex...]
            guard hashes.count <= 6, let first = rest.first, space(first) else { return nil }
            var body = rest.drop(while: space)
            while let last = body.last, space(last) { body = body.dropLast() }
            if body.last == "#" {
                var edge = body.endIndex
                while edge != body.startIndex, body[body.index(before: edge)] == "#" {
                    body.formIndex(before: &edge)
                }
                if edge > body.startIndex, space(body[body.index(before: edge)]) {
                    body = body[..<edge]
                    while let last = body.last, space(last) { body = body.dropLast() }
                }
            }
            // Keep incomplete markers such as a bare # visible.
            guard !body.isEmpty else { return nil }
            return (.heading(hashes.count), body)
        }
        let marker: Substring
        let number = start.isASCII && start.isNumber
        if number {
            let prefix = line.prefix(10).prefix { $0.isASCII && $0.isNumber }
            guard prefix.count <= 9, prefix.endIndex < line.endIndex,
                  line[prefix.endIndex] == "." || line[prefix.endIndex] == ")" else { return nil }
            marker = line[...prefix.endIndex]
        } else {
            guard start == "-" || start == "+" || start == "*" else { return nil }
            marker = line.prefix(1)
        }
        let rest = line[marker.endIndex...]
        guard let first = rest.first, space(first) else { return nil }
        let body = rest.drop(while: space)
        guard !body.isEmpty else { return nil }
        if !number {
            // Spaced rules, arithmetic and explicit signed quantities are prose.
            if body.allSatisfy({ $0 == start || space($0) }) { return nil }
            if let operand = body.first {
                if operand.unicodeScalars.first?.properties.generalCategory == .currencySymbol { return nil }
                if (operand == "." || operand == ","), body.dropFirst().first?.isNumber == true { return nil }
                if operand.isNumber {
                    // Preserve a sign, a factor or an offset instead of replacing it with a bullet.
                    let rest = body.drop(while: { $0.isNumber || ".,:，％%".contains($0) }).drop(while: space)
                    if rest.isEmpty || start != "-" || rest.first.map({ "+-*/×÷=^−°".contains($0) }) == true {
                        return nil
                    }
                }
            }
        }
        return (.item(number ? String(marker) : "•"), body)
    }

    /// A value-only override on static Text can hide the actual cell text
    /// in the accessibility tree. Keep the heading and the visible value.
    /// Preserve the link ranges in a cell, but do not make its column
    /// heading a second actionable link.
    public static func spokenValue(_ value: AttributedString, under heading: AttributedString?) -> AttributedString {
        let text = String(value.characters)
        guard let heading else { return value }
        let label = String(heading.characters)
        guard !label.isEmpty && label != text else { return value }
        return AttributedString(label + ", ") + value
    }

    /// Return the text form of a table cell with its column context.
    public static func spoken(_ value: AttributedString, under heading: AttributedString?) -> String {
        String(spokenValue(value, under: heading).characters)
    }

    /// Return alternating prose and code blocks. Each code block starts with a language line.
    public static func fenced(_ value: String) -> [String] {
        guard value.utf8.contains(96) || value.utf8.contains(126) else { return [value] }
        var parts = [String](), start = value.startIndex
        var marker: Character?, width = 0, language = ""
        var cursor = start
        while cursor < value.endIndex {
            let end = value[cursor...].firstIndex(where: \.isNewline) ?? value.endIndex
            let next = end == value.endIndex ? end : value.index(after: end)
            let line = value[cursor..<end].drop(while: { $0 == " " })
            defer { cursor = next }
            guard value.utf8.distance(from: cursor, to: line.startIndex) <= 3,
                let sign = line.first, sign == "`" || sign == "~" else { continue }
            let run = line.prefix(while: { $0 == sign })
            guard run.count >= 3 else { continue }
            guard parts.count < 256 else { return [value] }
            let rest = line[run.endIndex...].trimmingCharacters(in: .whitespaces)
            if let open = marker {
                guard open == sign, run.count >= width, rest.isEmpty else { continue }
                parts.append(language + "\n" + value[start..<cursor])
                marker = nil
            } else {
                guard sign != "`" || !rest.contains("`") else { continue }
                parts.append(String(value[start..<cursor]))
                language = rest
                marker = sign
                width = run.count
            }
            start = next
        }
        parts.append((marker == nil ? "" : language + "\n") + value[start...])
        return parts
    }

    // Visit unescaped characters outside matching inline code spans.
    private static func scan(_ text: String, _ visit: (String.Index, String.Index) -> Void) -> Bool {
        var index = text.startIndex, ticks = 0
        while index < text.endIndex {
            let here = index, ch = text[here]
            text.formIndex(after: &index)
            if ch == "\\", ticks == 0, index < text.endIndex {
                text.formIndex(after: &index)
            } else if ch == "`" {
                let run = text[here...].prefix(while: { $0 == "`" })
                if ticks == 0 { ticks = run.count } else if ticks == run.count { ticks = 0 }
                index = run.endIndex
            } else if ticks == 0 { visit(here, index) }
        }
        return ticks == 0
    }

    private static func fields(_ line: Substring) -> [String]? {
        guard line.utf8.count <= 8192, line.utf8.contains(124) else { return nil }
        let text = line.trimmingCharacters(in: .whitespaces)
        var fields = [String](), start = text.startIndex
        let balanced = scan(text) { here, next in
            if text[here] == "|" && fields.count <= 16 {
                if here != text.startIndex { fields.append(text[start..<here].trimmingCharacters(in: .whitespaces)) }
                start = next
            }
        }
        if start < text.endIndex { fields.append(text[start...].trimmingCharacters(in: .whitespaces)) }
        return balanced && (2...16).contains(fields.count) ? fields : nil
    }

    private static func column(_ value: String) -> Column? {
        let left = value.hasPrefix(":"), right = value.hasSuffix(":")
        let rule = value.dropFirst(left ? 1 : 0).dropLast(right ? 1 : 0)
        guard rule.count >= 3, rule.allSatisfy({ $0 == "-" }) else { return nil }
        return right ? (left ? .center : .trailing) : .leading
    }

    /// Split a completed prose block into prose and tables. Invalid tables stay literal.
    public static func blocks(_ text: String) -> [Block] {
        guard text.utf8.count <= 262144, text.utf8.contains(124), text.contains("---"),
            !text.contains("```"), !text.contains("~~~") else {
            return [.prose(text)]
        }
        let lines = text.split(maxSplits: 8192, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count <= 8192 else { return [.prose(text)] }
        var result = [Block](), start = text.startIndex, index = 0, remaining = 256
        while index + 2 < lines.count && remaining >= 4 {
            let first = index
            index += 1
            guard lines[index].contains("---"), let rule = fields(lines[index]),
                let header = fields(lines[first]), header.count == rule.count,
                header.contains(where: { !$0.isEmpty }) else { continue }
            let columns = rule.compactMap(column)
            guard columns.count == rule.count else { continue }
            var rows = [header], end = index + 1
            while end < lines.count, let row = fields(lines[end]), row.count == header.count {
                // Leave the entire oversized table as selectable prose.
                if (rows.count + 1) * header.count > remaining {
                    result.append(.prose(String(text[start...])))
                    return result
                }
                rows.append(row)
                end += 1
            }
            guard rows.count > 1 else { continue }
            let lower = lines[first].startIndex, upper = lines[end - 1].endIndex
            if start < lower { result.append(.prose(String(text[start..<lower]))) }
            result.append(.table(Table(source: String(text[lower..<upper]), columns: columns, rows: rows)))
            remaining -= rows.count * header.count
            start = upper
            index = end
        }
        if start < text.endIndex { result.append(.prose(String(text[start...]))) }
        return result
    }

    // Foundation may pair two unrelated ranges across several lines and
    // display "10~20" as "1020". Numeric entities also preserve URL targets.
    // Only protect infix operators. An amount can also be the entire
    // emphasized phrase ("今年**2026**年") or follow a label ("**Total**2").
    // Look at the next potential closer on this line, never the whole reply.
    private static func decimal(_ value: Character) -> Bool {
        value.unicodeScalars.first?.properties.numericType == .decimal
    }

    private static func startsQuantity(_ rest: Substring) -> Bool {
        var value = rest
        if let sign = value.first, "+-−".contains(sign) { value = value.dropFirst() }
        if value.first == "." { value = value.dropFirst() }
        return value.first.map(decimal) == true
    }

    private static func pairedAmount(_ rest: Substring, power: Bool) -> Bool {
        let word = rest.prefix(while: { !$0.isNewline && $0 != "*" && $0 != "`" })
        guard word.utf8.count <= 256, let last = word.last, !last.isWhitespace, !",，。;；:：、!?！？".contains(last) else { return false }
        let tail = rest[word.endIndex...]
        guard tail.hasPrefix(power ? "**" : "*") else { return false }
        return !startsQuantity(tail.dropFirst(power ? 2 : 1))
    }

    private static func numbers(_ text: String) -> String {
        guard text.utf8.contains(126) || text.utf8.contains(42) else { return text }
        var start = text.startIndex, output = ""
        var strong = false, italic = false
        var skip = text.startIndex
        _ = scan(text) { here, next in
            guard here >= skip else { return }
            let ch = text[here]
            if ch.isNewline { strong = false; italic = false; return }
            guard (ch == "~" || ch == "*"), next < text.endIndex else { return }
            let power = ch == "*" && text[next] == "*"
            let after = power ? text.index(after: next) : next
            skip = after
            guard after < text.endIndex else { return }
            let rest = text[after...]
            let lhs: Character = here > text.startIndex ? text[text.index(before: here)] : " "
            let rhs = text[after]
            let open = power ? strong : italic
            let protect: Bool
            if ch == "~" {
                protect = decimal(lhs) && decimal(rhs)
            } else if decimal(lhs) && decimal(rhs) {
                protect = true
            } else if open && !lhs.isWhitespace {
                protect = false
            } else if lhs.isLetter || decimal(lhs) || "_)]".contains(lhs) {
                if startsQuantity(rest) {
                    protect = !pairedAmount(rest, power: power)
                } else if rhs.isLetter {
                    // Keep a*b, 2*x, 2**n and repeated one-character dimensions.
                    let left = text.index(before: here)
                    let right = text.index(after: after)
                    let shortFactor = (left == text.startIndex || !text[text.index(before: left)].isLetter)
                        && (right == text.endIndex || !text[right].isLetter)
                    protect = (decimal(lhs) && rhs.isASCII)
                        || (!power && ((lhs.isASCII && rhs.isASCII) || shortFactor))
                } else { protect = false }
            } else { protect = false }
            if !protect {
                if ch == "*" {
                    let active = !(open && !lhs.isWhitespace) && !rhs.isWhitespace
                    if power { strong = active } else { italic = active }
                }
                return
            }
            output += text[start..<here]
            output += power ? "&#42;&#42;" : ch == "~" ? "&#126;" : "&#42;"
            start = after
        }
        return output.isEmpty ? text : output + text[start...]
    }

    // Foundation can pair the middle two markers in “见**「甲」**，或**「乙」**”.
    // Match whole simple spans before adding neutral edges. Matching only a
    // punctuation suffix can accidentally format the words between labels.
    private static let labels = try? NSRegularExpression(
        pattern: #"(?<![\\*])\*\*((?=\S)[^*\\\r\n`]{1,256}(?<!\s))\*\*(?!\*)"#)
    /// Return styled characters without changing the caller’s Markdown source.
    public static func inline(_ text: String) -> AttributedString {
        // Avoid the Markdown parser for unusually long literal-only output.
        if text.utf8.count > 16384, !text.utf8.contains(where: { byte in
            switch byte {
            case 38, 42, 58, 60, 91, 92, 95, 96, 126: true
            default: false
            }
        }) { return AttributedString(text) }
        func parse(_ value: String) -> AttributedString {
            (try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(text)
        }
        // Protect operators first. A closing parenthesis before a power can
        // otherwise look like the punctuation at the end of a bold label.
        let prepared = numbers(text)
        let edge = "\u{E001}"
        guard text.utf8.count <= 16384, text.contains("**"), !text.contains(edge), !text.contains("&#"),
            let labels else { return parse(prepared) }
        let range = NSRange(prepared.startIndex..., in: prepared)
        let pairs = labels.matches(in: prepared, range: range)
        guard (1...32).contains(pairs.count) else { return parse(prepared) }
        var start = prepared.startIndex, source = ""
        var count = 0
        for pair in pairs {
            guard let body = Range(pair.range(at: 1), in: prepared),
                  let first = prepared[body].first, let last = prepared[body].last,
                  first.isPunctuation || first.isSymbol || last.isPunctuation || last.isSymbol
            else { continue }
            source += prepared[start..<body.lowerBound]
            source += edge + prepared[body] + edge
            start = body.upperBound
            count += 1
        }
        guard count > 0 else { return parse(prepared) }
        source += prepared[start...]
        var rendered = parse(source)
        for _ in 0..<(2 * count) {
            // An edit inside a link destination is invisible. Reject the
            // entire repair in that case and preserve Foundation's original.
            guard let token = rendered.range(of: edge) else { return parse(prepared) }
            rendered.removeSubrange(token)
        }
        return rendered
    }
}
#endif

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 wxen and contributors
#if canImport(Darwin)
import Foundation

public extension ReplyMarkdown {
    /// Project one complete reply to words for a local speech engine.
    ///
    /// Links contribute their label. Code stays literal. List numbers and
    /// table cells keep their order. Keep the source separately for copying.
    /// Oversized inputs fall back to the original string. A recognized
    /// empty label or code block must never expand into its hidden source.
    static func readingText(_ source: String) -> String {
        project(source, forSelection: false)
    }

    /// A single selectable surface can preserve paragraph breaks and visible
    /// list markers without copying the Markdown commands. Return the source
    /// for a literal-only fallback. Never reconstruct a link from its label.
    static func plainText(_ source: String) -> String {
        project(source, forSelection: true)
    }

    private static func project(_ source: String, forSelection: Bool) -> String {
        guard !source.isEmpty, source.utf8.count <= 65_536 else { return source }
        let hasMarkup = source.utf8.contains { byte in
            switch byte {
            case 35, 38, 42, 43, 45, 60, 62, 91, 92, 95, 96, 124, 126: return true
            default: return false
            }
        }
        // A numbered sublist can have no other Markdown syntax. Ordinary
        // periods in plain prose should not change its paragraph breaks.
        guard hasMarkup || (source.contains("  ") && source.range(
            of: #"(?m)^ {2,}[0-9]{1,9}[.)][ \t]"#, options: .regularExpression) != nil) else { return source }

        var sections: [String] = []
        func words(_ value: String) -> String { String(inline(value).characters) }
        func paragraphBreak() {
            if forSelection, let last = sections.last, !last.isEmpty { sections.append("") }
        }

        for (index, part) in fenced(source).enumerated() {
            if !index.isMultiple(of: 2) {
                // The first line holds the fence's language tag.
                let code = part.drop(while: { !$0.isNewline }).dropFirst()
                if !code.isEmpty {
                    paragraphBreak()
                    sections.append(code.trimmingCharacters(in: .newlines))
                }
                continue
            }
            for block in blocks(part) {
                switch block {
                case .prose(let raw):
                    for (lineIndex, line) in paragraphs(raw).enumerated() {
                        if line.separated || lineIndex == 0 { paragraphBreak() }
                        switch line.style {
                        case .literal:
                            sections.append(line.text)
                        case .item(let marker) where forSelection || marker != "•":
                            let indent = forSelection ? String(repeating: "  ", count: line.listDepth) : ""
                            sections.append(indent + marker + " " + words(line.text))
                        default:
                            sections.append(words(line.text))
                        }
                    }
                case .table(let table):
                    paragraphBreak()
                    for row in table.rows {
                        sections.append(row.map(words).joined(separator: "\t"))
                    }
                }
            }
        }
        let result = sections.joined(separator: "\n")
        return result.contains(where: { !$0.isWhitespace }) ? result : ""
    }
}
#endif

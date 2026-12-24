// SPDX-License-Identifier: MIT
import Foundation

extension Checks {
    static func webEvidenceChecks() throws {
        let short = try WebEvidence.page("<html><body>Small &amp; complete.</body></html>")
        precondition(!short.shortened && short.text.contains("Small & complete.") && !short.text.contains("partial page"))
        for text in ["a", "語", "🌊"] {
            let base = String(repeating: text, count: 12000 / text.utf8.count)
            let full = try WebEvidence.page(base)
            precondition(!full.shortened && full.text == base)
            let clipped = try WebEvidence.page(base + "missing-final")
            precondition(clipped.shortened && clipped.text.hasPrefix("[Only a partial page"))
            precondition(!clipped.text.contains("�") && !clipped.text.contains("missing-final"))
        }
        let reliable: [Object] = [
            ["title":"Ledger", "highlights":["Approved first.", "第二条具体摘录。", "追加の資料。"],
             "url":"https://news.example/ledger", "unexpected":"omit-me", "text":"Fallback."],
            ["title":"Backup", "text":"Use the full-text field.", "highlights":[NSNull(), 2, " ", ""] as [Any]],
            ["title":"Mixed", "highlights":[3, "Selected sentence.", ["raw":"omit-me"]] as [Any]],
        ]
        let result = try WebEvidence.search(reliable)
        let decoded = try JSONSerialization.jsonObject(with: Data(result.body.utf8)) as! [Object]
        precondition(result.count == 3 && !result.shortened && !result.body.contains("omit-me"))
        precondition(decoded[0].string("text") == "Approved first.\n第二条具体摘录。\n追加の資料。")
        precondition(decoded[1].string("text") == "Use the full-text field.")
        precondition(decoded[2].string("text") == "Selected sentence.")
        let oversized = "https://news.example/article/" + String(repeating: "a", count: 2100)
        for item in ["🌊", "文", "\n", "\u{0001}", "\"\\"] {
            let huge = String(repeating: item, count: 5000)
            let samples = (0...5).map { index -> Object in
                ["url": index == 0 ? oversized : "https://news.example/\(index)",
                 "title": "row-\(index)-" + huge, "text":"start" + huge + "end", "publishedDate":"2026-01-01"]
            }
            let compact = try WebEvidence.search(samples)
            precondition(compact.body.utf8.count <= 16000 && compact.shortened && compact.count == 5)
            precondition(!compact.body.contains("�") && !compact.body.contains("row-5-"))
            let rows = try JSONSerialization.jsonObject(with: Data(compact.body.utf8)) as! [Object]
            precondition(rows.count == 5 && rows.allSatisfy { $0.flag("shortened") })
            precondition(rows[0]["url"] == nil && rows[1].string("url") == "https://news.example/1")
            precondition(rows[0].string("text").hasPrefix("start"))
        }
        let empty = try WebEvidence.search([])
        precondition(empty.body == "[]" && empty.count == 0 && !empty.shortened)
        print("Page truncation, multilingual highlights, fallback text and complete bounded JSON passed")
    }
}

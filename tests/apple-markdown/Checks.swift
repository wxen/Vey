// SPDX-License-Identifier: MIT
import Foundation

@main struct Checks {
    static func main() throws {
        typealias M = ReplyMarkdown
        func visible(_ s: AttributedString) -> String { String(s.characters) }
        func spans(_ text: AttributedString, _ intent: InlinePresentationIntent) -> String {
            text.runs.compactMap { run in
                run.inlinePresentationIntent?.contains(intent) == true ? String(text[run.range].characters) : nil
            }.joined()
        }
        func plain(_ source: String) {
            let blocks = M.blocks(source)
            guard blocks.count == 1, case .prose(let raw) = blocks.first else { fatalError("Not ordinary text") }
            precondition(raw == source)
        }
        let ranges = "押金10~20元\n2. 先试点\n3. 普通说明\n4. 原价2*3元\n5. 数量10~20把，1~2个月，另有4*5。"
        let original = try AttributedString(markdown:ranges, options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))
        print("Native parser reproduced numeric corruption:", visible(original) != ranges)
        let fixed = M.inline(ranges)
        precondition(visible(fixed) == ranges)
        precondition(spans(fixed,.strikethrough).isEmpty && spans(fixed,.emphasized).isEmpty)
        let explicit = M.inline("~~旧值~~ 10~20 3*4 *italic* 1~2 4*5 ~~不要删除此格式~~")
        precondition(visible(explicit) == "旧值 10~20 3*4 italic 1~2 4*5 不要删除此格式")
        precondition(spans(explicit,.strikethrough) == "旧值不要删除此格式")
        precondition(spans(explicit,.emphasized) == "italic")
        for (label, tail) in [("尚不能确定的：","这次只读到一部分"), ("Scope:","Public records"),
                              ("範囲：","本文"),("「要点！」","補足"),("10%","增长")] {
            let reply = M.inline("**" + label + "**" + tail)
            precondition(visible(reply) == label + tail && spans(reply,.stronglyEmphasized) == label, label)
        }
        let repeated = M.inline("**第一处：**内容1\n**第二处：**内容2，**末尾：**后文")
        precondition(visible(repeated) == "第一处：内容1\n第二处：内容2，末尾：后文")
        precondition(spans(repeated,.stronglyEmphasized) == "第一处：第二处：末尾：")
        let escaped = M.inline(#"\*\*字面：\*\*说明 \| \~ `**代码：**10~20 2*3`"#)
        precondition(visible(escaped) == "**字面：**说明 | ~ **代码：**10~20 2*3")
        precondition(spans(escaped,.stronglyEmphasized).isEmpty)
        precondition(spans(escaped,.code) == "**代码：**10~20 2*3")
        let linked = M.inline("**结论：**见[原文](https://example.org/10~20)和<https://example.org/1~2>")
        precondition(linked.runs.compactMap { $0.link?.absoluteString } ==
                     ["https://example.org/10~20","https://example.org/1~2"])
        precondition(!visible(linked).contains("**"))
        let source = """
        | 指标（2024年全年） | 数值 | 同比 |
        |:---|:---:|---:|
        | **总流通人次** | **13.4亿** | **+15.8%** |
        | 外借人次 | 3.6亿 | +7.7% |
        | 読書会 | 10~20 | +20.2% |
        """
        let sections = M.blocks("说明\n"+source+"\n- **范围**：正文")
        guard sections.count == 3, case .prose(let before) = sections[0],
            case .table(let table) = sections[1], case .prose(let after) = sections[2] else {
            fatalError("Table swallowed adjacent prose")
        }
        precondition(before + table.source + after == "说明\n"+source+"\n- **范围**：正文")
        precondition(table.source == source && table.columns == [.leading,.center,.trailing])
        precondition(table.rows.count == 4 && table.rows[2][1] == "3.6亿")
        precondition(spans(M.inline(table.rows[1][0]),.stronglyEmphasized) == "总流通人次")
        let pipe = "Name | 値 | Link\r\n---|---|---\r\nA \\| B | `x|y` | [site](https://example.org)\r\nEmpty | | End"
        guard case .table(let inline) = M.blocks(pipe).first else { fatalError("Missing CRLF table") }
        precondition(inline.source == pipe && inline.rows.count == 3)
        precondition(inline.rows[2][1].isEmpty && visible(M.inline(inline.rows[1][0])) == "A | B")
        precondition(spans(M.inline(inline.rows[1][1]),.code) == "x|y")
        precondition(M.inline(inline.rows[1][2]).runs.first?.link?.host == "example.org")
        for value in ["普通 | 文本\n1 | 2", "a|b\n---|---", "a|b\n---|---|---\n1|2",
                      "a|b\n---|---\n1|2|3", "a|b\n---|---\n`unterminated|2", "no | table"] { plain(value) }
        let raw = source+"\n**标题：**正文 1~2和3~4\n"
        for fence in ["```", "~~~~", "````"] {
            let body = raw + (fence == "````" ? "```\n" : "")
            let parts = M.fenced("引言\n"+fence+"txt\n"+body+fence+"\n后文")
            precondition(parts == ["引言\n","txt\n"+body,"后文"])
        }
        precondition(M.fenced("引言\n```md\n"+raw) == ["引言\n","md\n"+raw])
        precondition(M.fenced("A ```inline``` B").count == 1)
        let giant = "a|b\n---|---\n"+String(repeating:"item|value\n",count:400)
        plain(giant)
        let excessive = String(repeating: "```\n|a|b|\n|---|---|\n|a|b|\n```\n", count: 160)
        precondition(M.fenced(excessive) == [excessive])
        plain(excessive)
        let prose = String(repeating: "界", count: 100000)
        precondition(visible(M.inline(prose)) == prose)
        let oversized = String(repeating: "Ordinary words ", count: 2400)+"10~20\n2*3\n4*5\n1~2"
        precondition(visible(M.inline(oversized)) == oversized)
        let code = "A|B\n---|---\n``a|b``|2*3"
        guard case .table(let monospace) = M.blocks(code).first else { fatalError("Double inline delimiter") }
        precondition(monospace.rows[1][0] == "``a|b``")
        precondition(visible(M.inline("2*3、4*5 和 1~2、３~４")) == "2*3、4*5 和 1~2、３~４")
        let long = String(repeating:"item | prose\n",count:70_000)+"1~2\n3~4"
        plain(long)
        precondition(M.spoken(M.inline("**数量**"), under:nil) == "数量")
        precondition(M.spoken(M.inline("10~20"), under:M.inline("**数量**")) == "数量, 10~20")
        precondition(M.spoken(M.inline("2*3"), under:M.inline("")) == "2*3")
        // A table header must never redirect a link in the cell. The
        // selectable display and its spoken representation share a target.
        let column = M.inline("[Where](https://example.invalid/header)")
        let cell = M.inline("See [map](https://example.invalid/map)")
        let speech = M.spokenValue(cell, under: column)
        precondition(visible(speech) == "Where, See map")
        precondition(speech.runs.compactMap { $0.link?.absoluteString } == ["https://example.invalid/map"])
        precondition(speech.runs.first?.link == nil)
        precondition(M.spokenValue(cell, under: nil) == cell)
        precondition(M.spokenValue(cell, under: cell) == cell)
        precondition(M.spokenValue(cell, under: AttributedString("")) == cell)
        let numbers = M.spokenValue(M.inline("10~20"), under: M.inline("**数量**"))
        precondition(visible(numbers) == "数量, 10~20")
        let clock = ContinuousClock()
        let start = clock.now
        var total = 0
        for _ in 0..<100 {
            for block in M.blocks(source) {
                if case .table(let t) = block {
                    for row in t.rows { total += row.map { visible(M.inline($0)).utf8.count }.reduce(0,+) }
                }
            }
        }
        print("100 synthetic table projections", clock.now - start, "total display bytes", total)
        print("Ranges, cross-line arithmetic, emphasis, links, pipes, selection sources, fences and limits passed.")
    }
}

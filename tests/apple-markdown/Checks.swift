// SPDX-License-Identifier: MIT
import SwiftUI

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
        func checkLayout(_ input: String, _ expected: [(M.Paragraph.Style, String)]) {
            for streaming in [false,true] {
                let result = M.paragraphs(input, streaming: streaming)
                precondition(result.map(\.style) == expected.map { $0.0 })
                precondition(result.map(\.text) == expected.map { $0.1 })
            }
        }
        let stack = "### Bookings\n- **Today**: wait\n- Entry starts Saturday\n### Confirmation\nShow the receipt."
        checkLayout(stack, [(.heading(3),"Bookings"),(.item("•"),"**Today**: wait"),
                            (.item("•"),"Entry starts Saturday"),(.heading(3),"Confirmation"),
                            (.body,"Show the receipt.")])
        let fmt = M.paragraphs(stack)
        precondition(spans(M.inline(fmt[1].text),.stronglyEmphasized)=="Today")
        precondition(spans(M.inline(fmt[2].text),.stronglyEmphasized).isEmpty)
        checkLayout("## 注意事项\r\n今天可以预约。\r\n周六入场。\r\n\t \r\n### 例外 ###\r\n另行通知。",
                    [(.heading(2),"注意事项"),(.body,"今天可以预约。\r\n周六入场。"),
                     (.heading(3),"例外"),(.body,"另行通知。")])
        checkLayout("先说结论\n### 标题\n**重点：**余下的正文\n接下来是普通文字。",
                    [(.body,"先说结论"),(.heading(3),"标题"),(.body,"**重点：**余下的正文\n接下来是普通文字。")])
        checkLayout("   ######\t日程 ##\r1. 予約\r2) 入場\r+ 事前に受付",
                    [(.heading(6),"日程"),(.item("1."),"予約"),(.item("2)"),"入場"),(.item("•"),"事前に受付")])
        checkLayout("### C#\n#123\n####### marker\n   #hashtag\n    # indented\n\\# escaped",
                    [(.heading(3),"C#"),(.body,"#123\n####### marker\n   #hashtag\n    # indented\n\\# escaped")])
        checkLayout("# #12\n3.14\n- 1.5 °C\n+ 2\n* * *\n- - -\n**正文**",
                    [(.heading(1),"#12"),(.body,"3.14\n- 1.5 °C\n+ 2\n* * *\n- - -\n**正文**")])
        checkLayout("###\n# \n**A**\n# 笔记 `#` ##\n[原文](https://example.org/x#frag)",
                    [(.body,"###\n# \n**A**"),(.heading(1),"笔记 `#`"),(.body,"[原文](https://example.org/x#frag)")])
        let e = M.paragraphs("## 題名\n普通文\n\n**見出し**\n\n- 🔎 確認する")
        precondition(e.count==4 && !e[1].separated && e[2].separated && e[3].separated)
        for prefix in stack.indices {
            let part = String(stack[...prefix])
            for item in M.paragraphs(part,streaming:true) {
                if case .heading = item.style { precondition(!item.text.contains(where:\.isNewline)) }
            }
        }
        let multi = M.fenced("### Real\nBody\n```txt\n### Literal\n**Keep**\n```\n### Next\nBody")
        precondition(multi.count==3 && multi[1]=="txt\n### Literal\n**Keep**\n")
        let veryLong = "### Title\n" + String(repeating:"普通内容",count:6800)
        for streaming in [true,false] {
            let fragments=M.paragraphs(veryLong,streaming:streaming)
            precondition(fragments.count==1 && fragments[0].style == .literal && fragments[0].text == veryLong)
            let many=M.paragraphs(String(repeating:"## title\n",count:1000)+"end",streaming:streaming)
            precondition(many.count<=257 && many.last!.text.hasSuffix("end"))
        }
        let withBody = String(repeating:"## test\n- one\n- two\nDetails.\n",count:200)+"tail"
        let limited=M.paragraphs(withBody)
        precondition(limited.count<=258 && limited.last!.text.hasSuffix("tail"))
        print("Scoped titles, markers, CRLF, ordered and unordered items, soft breaks and live prefixes passed.")
        for text in ["# tag", "+ charge", "- item", "1. figure", "* 4"] {
            let live = M.paragraphs(text + "\n## New heading\n- Item", streaming: true, seam: .withinLine)
            precondition(live.map(\.style) == [.body, .heading(2), .item("•")])
            precondition(live.first?.text == text)
        }
        precondition(M.Seam.after("previous", next: "# tag") == .withinLine)
        precondition(M.Seam.after("previous", next: "\n# title") == .line)
        precondition(M.Seam.after("previous\r\n", next: "# title") == .line)
        precondition(M.Seam.after("previous\n", next: "\n# title") == .paragraph)
        precondition(M.Seam.after("previous\n\n", next: "# title") == .paragraph)
        precondition(M.Seam.after("previous", next: "\r\n\r\n# title") == .paragraph)
        let powers = M.inline("**结果：**2**3 + 4**2 = 24；８**２ = 64。 **说明**")
        precondition(visible(powers) == "结果：2**3 + 4**2 = 24；８**２ = 64。 说明")
        precondition(spans(powers,.stronglyEmphasized) == "结果：说明")
        for formula in ["2**3 和 3**2", "2**3**2 / 3*2", "2**3\\n4**5", "５**６\\n７**８"] {
            let value = M.inline(formula)
            precondition(visible(value)==formula && spans(value,.stronglyEmphasized).isEmpty)
        }
        for calculation in ["Total = 8\n* 3\n+ 2", "- $12.50\n+ $5.00\n- .5", "+ €17\n- ¥32\n- 15%",
                            "x**2 + y**2", "x*2 + y*3", "(x+1)**2 + (y+1)**2", "s[1]**3 + s[2]**2"] {
            checkLayout(calculation, [(.body,calculation)])
            let answer = M.inline(calculation)
            precondition(visible(answer)==calculation)
            precondition(spans(answer,.stronglyEmphasized).isEmpty && spans(answer,.emphasized).isEmpty)
        }
        checkLayout("- 35 件待确认\n- **完成** 20 件", [(.item("•"),"35 件待确认"),(.item("•"),"**完成** 20 件")])
        for formula in ["width**2 + height**2", "长**2 + 宽**2", "长*2 + 宽*2", "price*2 + cost*3",
                        "材料单价*2 + 运输单价*3", "长*宽*高", "price*qty + tax*rate", "a*b*c",
                        "n**.5 + m**.5", "width**-2 + height**-2", "2**n + 2**m", "2**n+2**m", "2*x + 3*y = 12"] {
            let rendered = M.inline(formula)
            precondition(visible(rendered) == formula, formula)
            precondition(spans(rendered, .stronglyEmphasized).isEmpty && spans(rendered, .emphasized).isEmpty)
        }
        for (input, text, strong) in [
            ("长**2+宽**2，**结果**保留两位", "长**2+宽**2，结果保留两位", "结果"),
            ("这叫**「机会成本」**，也叫**“取舍”**。", "这叫「机会成本」，也叫“取舍”。", "「机会成本」“取舍”"),
            ("涨了**+20%**，降了**-10%**。", "涨了+20%，降了-10%。", "+20%-10%"),
            ("价差为**￥150**，下月**$20**。", "价差为￥150，下月$20。", "￥150$20"),
            ("**Total**2 and **Rate**20%", "Total2 and Rate20%", "TotalRate"),
            ("作为总数**3**、**4**两组", "作为总数3、4两组", "34"),
            ("房租**3000元/月**，水电**150元**。", "房租3000元/月，水电150元。", "3000元/月150元"),
            ("v**2** and **12**hours", "v2 and 12hours", "212"),
            ("先**「讨论」**后再**「执行」**。", "先「讨论」后再「执行」。", "「讨论」「执行」"),
            ("**第一处**，第二句**也好**。", "第一处，第二句也好。", "第一处也好"),
        ] {
            let result = M.inline(input)
            precondition(visible(result) == text && spans(result, .stronglyEmphasized) == strong, input)
        }
        let versions = M.inline("v**2** in **2026**. 今年**2026**年。")
        precondition(visible(versions)=="v2 in 2026. 今年2026年。" && spans(versions,.stronglyEmphasized)=="220262026")
        let mixed = M.inline("**重要** `2**3` [出处](https://example.org/2**3) 3**2")
        precondition(visible(mixed) == "重要 2**3 出处 3**2")
        precondition(spans(mixed,.stronglyEmphasized)=="重要" && spans(mixed,.code)=="2**3")
        precondition(mixed.runs.compactMap { $0.link?.absoluteString } == ["https://example.org/2**3"])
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
        let citations = "**日期**与正文，example.org 和 [来源](https://example.org/2**3)。"
            + " **[摘要](https://example.org/note)** *斜体* `2**3`"
        let styled = ReplyTypography.display(citations, size: 21, design: .serif)
        let expected = M.inline(citations)
        precondition(visible(styled) == visible(expected))
        precondition(spans(styled, .stronglyEmphasized) == "日期摘要")
        precondition(spans(styled, .emphasized) == "斜体" && spans(styled, .code) == "2**3")
        precondition(styled.runs.compactMap { $0.link } == expected.runs.compactMap { $0.link })
        precondition(styled.runs.compactMap { $0.link }.count == 2)
        for run in styled.runs {
            precondition((run.link != nil) == (run.underlineStyle != nil))
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                precondition(run.font == Font.system(size: 21, weight: .semibold, design: .serif))
            } else {
                precondition(run.font == nil)
            }
        }
        let autolink = ReplyTypography.display("<https://example.org/>", size: 17, design: .default)
        precondition(autolink.runs.first?.link?.host == "example.org" &&
                     autolink.runs.first?.underlineStyle != nil)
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

// SPDX-License-Identifier: MIT
import Foundation

@main @MainActor
struct StreamChecks {
    static func drain(_ reply: ReplyStream, _ expected: String) async throws {
        let until = ContinuousClock.now.advanced(by: .seconds(3))
        while reply.blocks.reduce(reply.tail.utf8.count, { $0 + $1.value.utf8.count }) < expected.utf8.count {
            precondition(ContinuousClock.now < until)
            try await Task.sleep(for: .milliseconds(3))
        }
        precondition(reply.text.utf8.elementsEqual(expected.utf8))
        let displayed = reply.blocks.map(\.value).joined() + reply.tail
        precondition(displayed.utf8.elementsEqual(expected.utf8))
        precondition(reply.tail.utf8.count <= 1024)
        precondition(reply.blocks.allSatisfy { $0.value.utf8.count <= 2600 })
    }

    static func main() async throws {
        let reply = ReplyStream()
        let lead = String(repeating: "每周核对一次账单。", count: 37)
        // A pause just after the mark used to make the next fragment start
        // with a heading, bullet or dangling emphasis delimiter.
        for (prefix, suffix) in [
            ("总价按实际用量计算 +", " 服务费，月底一起支付。"),
            ("搜索时也可以使用 #", " 标签筛选已报销项目。"),
            ("总收入扣除各项支出 -", " 运费。"),
            ("最要紧的是：**先预留", "房租**，再决定日常开销。"),
            ("详见汇总中的项目 1.", " 收入明细。"),
            ("可参考这份[说明文档](https://example.invalid/", "guide) 中的公式。"),
        ] {
            let first = lead + prefix
            reply.reset(first)
            try await drain(reply, first)
            precondition(!reply.blocks.isEmpty)
            precondition(reply.blocks.last!.value.hasSuffix("。"))
            precondition(reply.tail.hasSuffix(prefix) && reply.tail.first?.isLetter == true)
            let sealed = reply.blocks
            reply.append(suffix)
            try await drain(reply, first + suffix)
            precondition(reply.blocks == sealed && reply.tail.hasSuffix(prefix + suffix))
        }

        for separator in ["\n", "\r\n", "\n\n"] {
            let heading = "### 下月的预算变化"
            let first = lead + separator + heading
            reply.reset(first)
            try await drain(reply, first)
            precondition(reply.tail == heading && reply.blocks.last?.value == lead + separator)
            let more = "\n- 租金\n- 水费"
            reply.append(more)
            try await drain(reply, first + more)
            precondition(reply.tail == heading + more)
        }

        for long in [
            String(repeating: "界", count: 4_000),
            String(repeating: "Place an order and check the total. ", count: 300),
            String(repeating: "👩🏽‍💻", count: 500),
            String(repeating: "9", count: 8_192),
        ] {
            reply.reset(long)
            try await drain(reply, long)
            precondition(reply.blocks.count <= long.utf8.count / 512 + 1)
            precondition(!reply.continuedCode && reply.blocks.allSatisfy { !$0.continuedCode })
        }

        let code = String(repeating: "let x = 12  // 价格 + 数量\n", count: 200)
        let fence = "```swift\n"
        let sample = fence + code + "```\n\n### 小结\n完成"
        reply.reset(sample)
        try await drain(reply, sample)
        let first = reply.blocks[0].value.dropFirst(fence.count)
        precondition(first + reply.codeRemainder(after: 0) == code)
        // The tail can start inside the fence and include its closing line.
        let closedInTail = reply.tail.components(separatedBy: "```").count.isMultiple(of: 2)
        precondition(reply.continuedCode == closedInTail)
        reply.reset("新回复")
        try await drain(reply, "新回复")
        precondition(reply.blocks.isEmpty)
        print("PASS live prose boundaries, real headings, inline text, code copy, exact bytes and bounded fragments")
    }
}

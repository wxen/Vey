// SPDX-License-Identifier: MIT
// Diagnostic only. The compiled host patch does not depend on platform-specific tokenizers.
import Foundation
struct Example: Decodable {
    let id: String
    let subject: String
    let body: String
}
@main struct Han {
    static func main() throws {
        let raw=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
        let examples=try JSONDecoder().decode([Example].self,from:raw)
        var out=[[String:Any]]()
        for e in examples {
            let text=e.body
            var starts=Set<String.Index>(), ends=Set<String.Index>()
            text.enumerateSubstrings(in:text.startIndex...,options:[.byWords,.substringNotRequired]) { _,r,_,_ in
                starts.insert(r.lowerBound)
                ends.insert(r.upperBound)
            }
            let literal=NSRegularExpression.escapedPattern(for:e.subject)
            let pattern=try NSRegularExpression(pattern:literal)
            let unicode=try NSRegularExpression(pattern:#"\b\#(literal)\b"#,options:.useUnicodeWordBoundaries)
            let all=NSRange(text.startIndex...,in:text)
            let ranges=pattern.matches(in:text,range:all).compactMap { Range($0.range,in:text) }
            precondition(!ranges.isEmpty)
            out.append(["id":e.id,
                        "words":ranges.contains { starts.contains($0.lowerBound) && ends.contains($0.upperBound) },
                        "unicode":unicode.firstMatch(in:text,range:all) != nil])
        }
        print(String(decoding:try JSONSerialization.data(withJSONObject:out,options:.sortedKeys),as:UTF8.self))
    }
}

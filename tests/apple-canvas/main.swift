import Foundation

var failures = [String]()
var checks = 0
func expect(_ name: String, _ success: Bool) {
    checks += 1
    if !success { failures.append(name) }
}
func test(_ name: String, _ input: String, _ expected: [String]) {
    let actual = CanvasHTML.sources(in: input)
    expect(name, actual.map { Data($0.utf8) } == expected.map { Data($0.utf8) })
    if actual != expected {
        print("Mismatch", name, "got", actual.map { String($0.prefix(80)) }, "expected", expected.map { String($0.prefix(80)) })
    }
    if let first = expected.first {
        expect(name + " initial", CanvasHTML.initialCode(input).utf8.elementsEqual(first.utf8))
        for item in expected {
            expect(name + " intact", CanvasHTML.initialCode(item).utf8.elementsEqual(item.utf8))
        }
    }
}
func fenced(_ content: String, _ language: String = "html", _ marker: String = "```") -> String {
    marker + language + "\n" + content + "\n" + marker
}
let a = "<!DOCTYPE html><HTML lang=\"ja\"><head><meta charset=utf-8><title>作品</title></head><BODY>🫶🏼 你好！</body></html>"
let b = "<html><body><button aria-label='A > B'>日本語</button></body></HTML>"
let frag = "<main>💡\n  <p>有很多例子</p>\n</main>"
let sample = "<main><script>const literal = '</html>'; if (2 < 3) a = '```';</script><p>Hi</p></main>"
let attr = "<html><body title=\"</html>\"><!-- </html> --><textarea></html></textarea></body></html>"

test("bare document", a, [a])
test("boilerplate then raw", "这是页面 🧑🏻‍💻\n\n" + b + "\n用浏览器打开。", [b])
test("raw doctype", "Preamble\n" + a + "\nPostscript", [a])
test("BOM and mixed case", "\u{feff} " + b + "\nEnd", [b])
test("fence", fenced(frag), [frag])
test("case-insensitive", "Working page\n\n" + fenced(a, " hTmL title=\"index.html\"") + "\nDone.", [a])
test("HTM", fenced(frag, "htm"), [frag])
test("tilde", fenced(frag, "HTML", "~~~~"), [frag])
test("untagged full document", fenced(a, ""), [a])
test("CRLF", "Test\r\n  ```HTML\r\n" + frag + "\r\n  ```\r\n", [frag])
test("embedded delimiter", fenced(sample), [sample])
test("html-looking scripts", "<html>" + sample + "</html>\nDone.", ["<html>" + sample + "</html>"])
test("quoted close and comments", attr, [attr])
test("multiple, raw and fenced", b + "\n" + fenced(frag) + "\n" + a + "\n", [b,frag,a])
test("deduplicate, keep first", fenced(frag) + "\n" + fenced(" " + frag + " ") + "\n" + fenced(frag), [frag])
test("empty source", "", [])
test("unclosed", "```HTML\n" + a, [])
test("unclosed raw", "<!doctype html>\n<html><body>X</body>", [])
test("unclosed fenced", fenced("<html><body>X</body>"), [])
test("unclosed fragment", fenced("<main><div>open"), [])
test("unclosed attribute", fenced("<div title='missing>oops</div>"), [])
test("mismatch", fenced("<p>text</div>"), [])
test("typed ellipsis", "<html>...</html>", [])
test("typed ellipsis only", fenced("..."), [])
test("doctype only", "<!doctype html>", [])
test("no fragment outside fences", frag, [])
test("empty fence", fenced(""), [])
test("untagged fragment", fenced(frag,""), [])
test("markdown example", fenced(fenced(a), "markdown", "````"), [])
test("python example", fenced("sample = '''\n" + b + "\n'''", "python"), [])
test("language prefix", fenced(a,"htmlish"), [])
test("inline fence", "Use ```html to mark code", [])
test("inline raw", "See this example " + b + " !", [])
test("inline code", "Wrap `" + a + "` first.", [])
test("plain explanation", "HTML pages use <html> and </html>.\nTags can contain <body>.", [])
test("blockquote", "> " + b, [])
test("indented", "    " + b, [])
test("not markup", fenced("const html = '<div>Hi</div>';"), [])
test("comment only", fenced("<!-- <div>inert</div> -->"), [])
test("blank document", "<html></html>", [])
test("placeholder", "<html/>", [])
test("comment mistaken as raw", "<!--\n" + b + "\n-->", [])
test("normal text in html", "<html>Hello</html>", ["<html>Hello</html>"])
test("no content extraction from body tag mentioned in prose", "</html> is a closing tag", [])
test("longer marker", "```html\n" + frag + "\n````", [frag])
test("too short marker", "````html\n" + frag + "\n```", [])
test("indented trailing marker not real", "```html\n" + frag + "\n    ```", [])
test("different marker", "```html\n" + frag + "\n~~~", [])
test("trailing content after marker", "```html\n" + frag + "\n``` extra", [])
let pre = "<pre>\n```html\n<h1>K</h1>\n```\n</pre>"
test("literal fence inside HTML", fenced(pre, "html", "````"), [pre])
let utf = " \n  <p>\u{0065}\u{0301} 👩🏽‍💻</p>  \n"
test("leading whitespace in fragment", fenced(utf), [utf])
test("another code block before html", fenced("print(3)", "python") + "\n" + fenced(a), [a])
test("non-HTML before actual raw", fenced(a, "python") + "\n" + b, [b])
test("unclosed comment", "<html><body><!-- </body></html>", [])
test("embedded script only", fenced("<script>const value = 0;</script>"), [])
test("valid SVG fragment", fenced("<svg><path d=\"M0 0\"/></svg>"), ["<svg><path d=\"M0 0\"/></svg>"])
let cap = CanvasHTML.maximumBytes
let atCap = String(repeating: "x", count: cap - a.utf8.count - 1) + "\n" + a
test("at byte limit", atCap, [a])
test("over byte limit", atCap + "a", [])
expect("over limit fallback", CanvasHTML.initialCode(atCap + "a") == atCap + "a")
let many = (1...20).map { "<p>\($0)</p>" }
test("source cap", many.map { fenced($0) }.joined(separator: "\n"), Array(many.prefix(CanvasHTML.maximumSources)))
test("excess depth", fenced(String(repeating: "<div>",count:129) + "X" + String(repeating:"</div>", count: 129)), [])
test("malformed doctype with long whitespace", "<!doctype html" + String(repeating:" ",count: cap-20), [])
test("malformed repeated comments", String(repeating:"<html>\n<!--\n", count: 60_000), [])
test("malformed repeated document declarations", String(repeating:"<!doctype html>\n", count: 60_000), [])
test("maximum allowed depth", fenced(String(repeating:"<div>",count:128) + "X" + String(repeating:"</div>",count:128)), [String(repeating:"<div>",count:128) + "X" + String(repeating:"</div>",count:128)])
test("well-formed doctype attributes", "<!DOCTYPE HTML PUBLIC \"demo\">\n" + b, ["<!DOCTYPE HTML PUBLIC \"demo\">\n" + b])
test("malformed raw then real", "<html>\n" + b, [b])
test("inert raw comments then real", "Result\n<!--\n" + b + "\n-->\n" + a, [a])
test("fenced complete wrapper containing HTML comment", fenced("<!-- demo -->\n" + a), ["<!-- demo -->\n" + a])
test("fake ending in style block", "<html><style>body::after{content:'</html>'}</style><div>Thanks</div></html>", ["<html><style>body::after{content:'</html>'}</style><div>Thanks</div></html>"])
test("unclosed style", fenced("<html><style>body { color:red } </html>"), [])
test("normal text after stray marker", "The \u{60}html\u{60} language tag means HTML.", [])
test("fence wrapped in quote", "> ```html\n> " + b + "\n> ```", [])
test("untrusted source treated only as text", fenced("<article><img src='https://example.invalid/widget'><p>Local only</p></article>"),["<article><img src='https://example.invalid/widget'><p>Local only</p></article>"])
print(checks,"checks,",failures.count,"failures", failures)
if !failures.isEmpty { exit(1) }

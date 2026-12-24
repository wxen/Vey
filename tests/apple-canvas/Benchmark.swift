import Foundation
@main struct Benchmark {
 static func main() {
  let count = Int(CommandLine.arguments[1])!
  let fixtures = [
    String(repeating: "A", count: count),
    String(repeating: "a<", count: count / 2),
    String(repeating: "Пример с текстом и отвлечённым диалогом.\n", count: count / 90) + "\n<html><body>OK</body></html>",
    String(repeating: "<html>\n", count: count / 7),
    String(repeating: "<!doctype html>\n", count: count / 16),
    String(repeating: "<html>\n<!--\n", count: count / 13),
    String(repeating: "```html\n<h1>sample</h1>\n```\n", count: count / 29),
    String(repeating: "<html><body>ok</body></html>\n", count: count / 30),
    "<html><body>" + String(repeating: "<p>a</p>", count: count / 8) + "</body></html>"
  ]
  for f in fixtures {
     let start = Date()
     let results = CanvasHTML.sources(in: f)
     print(String(format:"%g", Date().timeIntervalSince(start)), f.utf8.count, results.count, String(f.prefix(10)).debugDescription)
     fflush(stdout)
  }
 }
}

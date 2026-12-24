// SPDX-License-Identifier: MIT
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct ReaderTests {
    private static func draw(_ context: CGContext) {
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1100, height: 300))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 88, nil)
        let text = NSAttributedString(
            string: "RIVER PARK 4827",
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ])
        context.textPosition = CGPoint(x: 60, y: 120)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
    private static func makeMedia(_ root: URL) throws {
        let bitmap = CGContext(
            data: nil, width: 1100, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        draw(bitmap)
        let image = bitmap.makeImage()!
        let png = root.appendingPathComponent("sign.png")
        let destination = CGImageDestinationCreateWithURL(
            png as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
        for scan in [false, true] {
            let file = root.appendingPathComponent(scan ? "scan.pdf" : "text.pdf")
            var bounds = CGRect(x: 0, y: 0, width: 1100, height: 300)
            let pdf = CGContext(file as CFURL, mediaBox: &bounds, nil)!
            pdf.beginPDFPage(nil)
            if scan { pdf.draw(image, in: bounds) } else { draw(pdf) }
            pdf.endPDFPage()
            pdf.closePDF()
        }
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        try makeMedia(root)
        var checked = 0
        func read(_ name: String) async throws -> String {
            let start = ProcessInfo.processInfo.systemUptime
            let result = try await DocumentReader.read(root.appendingPathComponent(name))
            let milliseconds = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            if milliseconds >= 50 { print(name, milliseconds, "ms") }
            guard result.utf8.count <= DocumentText.byteLimit else { fatalError("Limit exceeded in \(name)") }
            return result
        }
        let exact = [
            "gb18030.csv": "仓库,货物\n上海,银杏", "big5.csv": "倉庫,產品\n臺北,咖啡",
            "shift_jis.csv": "支店,件数\n東京,りんご",
            "report.ods": "One  day\nKyoto\t42", "report.odt": "One  day\nKyoto\t42",
            "report.odp": "One  day\nKyoto\t42",
            "notes.md": "# 雪と風\n\n第二段。", "samples.csv": "site,count\nKyoto,18",
            "names.tsv": "名\t色\n梅\t紅", "wide.txt": "月亮",
            "page.html": "Heading\nLight & shadow", "styled.rtf": "Test text.",
            "memo.docx": "Project Orchid\n预算\t42", "stored.docx": "Project Orchid\n预算\t42",
            "sheet.xlsx": "## Sales\nCity\tCount\n京都\t42\n\n\n## Notes\nTRUE\t\t=SUM(A1:B1)",
            "slides.pptx": "[1]\nFirst\nLine\n\n\n[2]\nSecond",
        ]
        for name in exact.keys.sorted() {
            print("Reading \(name)")
            let value = try await read(name)
            guard value == exact[name] else { fatalError("Mismatch for \(name) \(value.debugDescription)") }
            checked += 1
        }
        for name in ["long.txt", "overflow.docx"] {
            let value = try await read(name)
            guard value.hasSuffix("[…]"), !value.contains("�") else { fatalError("Truncation in \(name)") }
            checked += 1
        }
        let bad = [
            "binary.txt", "empty.txt", "link.txt", "payload.exe", "locked.pdf", "large.pdf", "missing.docx",
            "nested.docx", "entity.docx", "escape.docx", "invalid.docx", "encrypted.docx", "badcrc.docx",
            "badsize.docx", "badpos.docx", "truncated.docx", "badindex.xlsx", "external.xlsx",
        ]
        for name in bad {
            do {
                _ = try await read(name)
                fatalError("Unexpectedly accepted \(name)")
            } catch VeyFault.invalidFile { checked += 1 }
        }
        do {
            _ = try await DocumentReader.read(URL(string: "https://example.invalid/paper.pdf")!)
            fatalError("Unexpected network URL")
        } catch VeyFault.invalidFile { checked += 1 }
        do {
            _ = try await Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await DocumentReader.read(root.appendingPathComponent("notes.md"))
            }.value
            fatalError("Cancelled request completed")
        } catch is CancellationError { checked += 1 }
        for name in ["text.pdf", "sign.png", "scan.pdf"] {
            print("Recognizing \(name)")
            let text = try await read(name)
            guard text.uppercased().contains("RIVER"), text.contains("4827") else {
                fatalError("Missing expected text in \(name)")
            }
            checked += 1
        }
        print("\(checked) document checks passed")
    }
}

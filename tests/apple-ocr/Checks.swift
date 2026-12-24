// SPDX-License-Identifier: MIT
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}
private func check(_ condition: Bool, line: Int = #line) throws {
    if !condition { throw CheckFailure(description: "Recognition check failed at line \(line)") }
}

private enum Fixture {
    static func line(_ phrase: String, face: String = "Helvetica-Bold") throws -> CGImage {
        guard
            let ctx = CGContext(
                data: nil, width: 1_120, height: 275,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else {
            throw VeyFault.invalidFile
        }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1_120, height: 275))
        let font = CTFontCreateWithName(face as CFString, 90, nil)
        let text = NSAttributedString(
            string: phrase,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ])
        ctx.textPosition = CGPoint(x: 54, y: 98)
        CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
        guard let image = ctx.makeImage() else { throw VeyFault.invalidFile }
        return image
    }

    static func rotate(_ image: CGImage, by degrees: Int) throws -> CGImage {
        let swapped = degrees % 180 != 0
        let w = swapped ? image.height : image.width
        let h = swapped ? image.width : image.height
        guard
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else {
            throw VeyFault.invalidFile
        }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        ctx.rotate(by: CGFloat(degrees) * .pi / 180)
        ctx.draw(
            image,
            in: CGRect(
                x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                width: CGFloat(image.width), height: CGFloat(image.height)))
        guard let output = ctx.makeImage() else { throw VeyFault.invalidFile }
        return output
    }

    /// Store the pixels counterclockwise and compensate using the PDF /Rotate
    /// metadata. Include a nonzero crop origin to catch translation mistakes.
    static func scan(_ original: CGImage, degrees: Int) throws -> Data {
        let raster = try rotate(original, by: degrees)
        let data = NSMutableData()
        let crop = CGRect(x: 17, y: 23, width: raster.width, height: raster.height)
        var bounds = CGRect(x: 0, y: 0, width: raster.width + 41, height: raster.height + 51)
        guard let sink = CGDataConsumer(data: data),
            let pdf = CGContext(consumer: sink, mediaBox: &bounds, nil)
        else { throw VeyFault.invalidFile }
        pdf.beginPDFPage(nil)
        pdf.draw(raster, in: crop)
        pdf.endPDFPage()
        pdf.closePDF()
        guard let document = PDFDocument(data: data as Data), let page = document.page(at: 0) else {
            throw VeyFault.invalidFile
        }
        page.setBounds(crop, for: .cropBox)
        page.rotation = degrees
        guard let saved = document.dataRepresentation() else { throw VeyFault.invalidFile }
        return saved
    }

    static func imageData(_ original: CGImage, orientation: CGImagePropertyOrientation) throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else {
            throw VeyFault.invalidFile
        }
        let options: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation.rawValue,
            kCGImageDestinationLossyCompressionQuality: 0.98,
        ]
        CGImageDestinationAddImage(target, original, options as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw VeyFault.invalidFile }
        return data as Data
    }
}

@main
private struct Checks {
    static func degraded(_ image: CGImage) throws -> LocalOCR.Reading {
        try LocalOCR.read(image) { input, orientation, level in
            if level == .accurate { throw VeyFault.invalidFile }
            return try LocalOCR.recognize(input, orientation, level)
        }
    }

    static func correct(_ text: String) -> Bool {
        let normalized = text.uppercased().filter { !$0.isWhitespace }
        return normalized.contains("RIVERPARK4827")
    }

    static func contracts(_ image: CGImage) throws {
        var calls = 0
        let accurate = try LocalOCR.read(image) { _, _, level in
            try check(level == .accurate)
            calls += 1
            return "京都の駅 · 杭州西湖"
        }
        try check(!accurate.fallback && accurate.text == "京都の駅 · 杭州西湖" && calls == 1)
        let blank = try LocalOCR.read(image) { _, _, _ in "" }
        try check(blank.text.isEmpty && !blank.fallback)
        do {
            _ = try LocalOCR.read(image) { sample, _, level in
                if level == .accurate { throw VeyFault.invalidFile }
                return sample.width == image.width ? "amount 480" : "amount 490"
            }
            throw CheckFailure(description: "Inconsistent digits must not reach the draft")
        } catch VeyFault.invalidFile {}
        do {
            _ = try LocalOCR.read(image) { _, _, level in
                if level == .accurate { throw VeyFault.invalidFile }
                return "invalid\u{fffd}output"
            }
            throw CheckFailure(description: "Replacement glyphs must not pass validation")
        } catch VeyFault.invalidFile {}
        calls = 0
        do {
            _ = try LocalOCR.read(image) { _, _, _ in
                calls += 1
                throw CancellationError()
            }
            throw CheckFailure(description: "Cancellation cannot trigger another recognition path")
        } catch is CancellationError {}
        try check(calls == 1)
    }

    static func fixtures(_ image: CGImage, realPrimary: Bool) throws {
        let directions: [(Int, CGImagePropertyOrientation)] = [
            (0, .up), (90, .right), (180, .down), (270, .left),
        ]
        for (angle, orientation) in directions {
            try autoreleasepool {
                let raw = try Fixture.rotate(image, by: angle)
                let untagged = try degraded(raw)
                try check(untagged.fallback && correct(untagged.text))
                let bytes = try Fixture.scan(image, degrees: angle)
                guard let doc = PDFDocument(data: bytes), let page = doc.page(at: 0),
                    let ref = page.pageRef
                else { throw VeyFault.invalidFile }
                try check(page.rotation == angle)
                try check(ref.getBoxRect(.cropBox).minX == 17 && ref.getBoxRect(.cropBox).minY == 23)
                try check((page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                let raster = try DocumentRecognition.render(page)
                try check(raster.width > raster.height && raster.width <= 1_792)
                let upright = try LocalOCR.recognize(raster, .up, .fast)
                try check(correct(upright))
                let result = try degraded(raster)
                try check(result.fallback && correct(result.text))
                if realPrimary {
                    let jpeg = try Fixture.imageData(raw, orientation: orientation)
                    let imageOutput = DocumentText()
                    try DocumentRecognition.image(jpeg, imageOutput)
                    try check(correct(imageOutput.finish()))
                    let fileOutput = DocumentText()
                    try DocumentRecognition.pdf(bytes, fileOutput)
                    try check(correct(fileOutput.finish()))
                }
                print("Orientation", angle, "passed")
            }
        }
    }
    static func main() {
        do {
            let source = try Fixture.line("RIVER PARK 4827")
            try contracts(source)
            try fixtures(source, realPrimary: !CommandLine.arguments.contains("--fallback-only"))
            print("OCR policy, rotated pixels and cropped PDF rotations passed.")
        } catch let error as CheckFailure {
            print(error.description)
            exit(1)
        } catch {
            print("Recognition failed", String(describing: type(of: error)))
            exit(1)
        }
    }
}

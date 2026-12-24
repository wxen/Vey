// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Vision

enum DocumentRecognition {
    private static let maxEdge = 1792
    private static let maxPages = 128
    private static let maxOCRPages = 8

    static func image(_ bytes: Data, _ output: DocumentText) throws {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
            CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0, width <= 80_000_000 / height,
            width <= 32_768, height <= 32_768
        else { throw VeyFault.invalidFile }
        let settings =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, settings) else {
            throw VeyFault.invalidFile
        }
        output.append(try recognize(image))
        if CGImageSourceGetCount(source) > 1 { output.markOmitted() }
    }

    static func pdf(_ bytes: Data, _ output: DocumentText) throws {
        guard let document = PDFDocument(data: bytes), !document.isLocked, document.allowsCopying,
            document.pageCount > 0
        else { throw VeyFault.invalidFile }
        if document.pageCount > maxPages { output.markOmitted() }
        var ocrCount = 0
        for i in 0..<min(document.pageCount, maxPages) {
            try Task.checkCancellation()
            if output.full {
                output.markOmitted()
                break
            }
            try autoreleasepool {
                guard let page = document.page(at: i) else {
                    output.markOmitted()
                    return
                }
                var text = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                // Prefer the searchable text layer. A page number alone is common on scans.
                if text.isEmpty || (text.count < 8 && text.allSatisfy({ $0.isNumber || $0.isWhitespace })) {
                    guard ocrCount < maxOCRPages else {
                        output.markOmitted()
                        return
                    }
                    ocrCount += 1
                    do {
                        let scanned = try recognize(render(page))
                        if !scanned.isEmpty { text = scanned }
                    } catch is CancellationError { throw CancellationError() } catch { output.markOmitted() }
                }
                if !text.isEmpty {
                    if document.pageCount > 1 { output.append("\n\n[\(i+1)]\n") }
                    output.append(text)
                }
            }
        }
    }

    private static func render(_ page: PDFPage) throws -> CGImage {
        guard let ref = page.pageRef else { throw VeyFault.invalidFile }
        let box = ref.getBoxRect(.cropBox)
        guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0,
            box.width <= 100_000, box.height <= 100_000
        else { throw VeyFault.invalidFile }
        let rotated = ref.rotationAngle % 180 != 0
        let w = rotated ? box.height : box.width
        let h = rotated ? box.width : box.height
        let scale = CGFloat(maxEdge) / max(w, h)
        guard scale.isFinite else { throw VeyFault.invalidFile }
        let width = max(1, Int((w * scale).rounded()))
        let height = max(1, Int((h * scale).rounded()))
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else {
            throw VeyFault.invalidFile
        }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(bounds)
        ctx.concatenate(ref.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(ref)
        guard let image = ctx.makeImage() else { throw VeyFault.invalidFile }
        return image
    }

    private static func recognize(_ image: CGImage) throws -> String {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        var preferred: [String] = []
        for language in Locale.preferredLanguages + ["zh-Hans", "zh-Hant", "en-US", "ja-JP"] {
            let base = language.split(separator: "-").first.map(String.init) ?? language
            let choice =
                supported.first(where: { language.hasPrefix($0) || $0.hasPrefix(language) })
                ?? supported.first(where: { $0.hasPrefix(base + "-") })
            if let choice, !preferred.contains(choice) { preferred.append(choice) }
        }
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

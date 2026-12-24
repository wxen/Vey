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
        let reading = try LocalOCR.read(image)
        output.append(reading.text)
        if reading.fallback { output.markOmitted() }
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
                        let scanned = try LocalOCR.read(render(page))
                        if !scanned.text.isEmpty { text = scanned.text }
                        if scanned.fallback { output.markOmitted() }
                    } catch is CancellationError { throw CancellationError() } catch { output.markOmitted() }
                }
                if !text.isEmpty {
                    if document.pageCount > 1 { output.append("\n\n[\(i+1)]\n") }
                    output.append(text)
                }
            }
        }
    }

    // The PDF drawing transform already applies the page rotation and crop origin.
    // This is internal so the offline tests can exercise the exact production raster.
    static func render(_ page: PDFPage) throws -> CGImage {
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

}

/// Vision's accurate engine can fail to initialize or fail on a later page.
/// Keep its multilingual path first. If that fails, accept only matching text
/// from two independent scales of a single orientation and flag the projection.
enum LocalOCR {
    struct Reading {
        let text: String
        let fallback: Bool
    }

    typealias Pass = (CGImage, CGImagePropertyOrientation, VNRequestTextRecognitionLevel) throws -> String

    static func read(_ image: CGImage, using pass: Pass = recognize) throws -> Reading {
        try Task.checkCancellation()
        var failed = false
        do {
            let text = try pass(image, .up, .accurate)
            try Task.checkCancellation()
            if !text.isEmpty { return Reading(text: text, fallback: false) }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            failed = true
        }
        try Task.checkCancellation()
        let secondary = try scaled(image)
        for direction: CGImagePropertyOrientation in [.up, .right, .left, .down] {
            try Task.checkCancellation()
            let first = try autoreleasepool { try pass(image, direction, .fast) }
            guard let normal = comparable(first) else { continue }
            try Task.checkCancellation()
            let second = try autoreleasepool { try pass(secondary, direction, .fast) }
            try Task.checkCancellation()
            if normal == comparable(second) { return Reading(text: first, fallback: true) }
        }
        if failed { throw VeyFault.invalidFile }
        return Reading(text: "", fallback: false)
    }

    private static func comparable(_ text: String) -> String? {
        guard !text.isEmpty, text.utf8.count <= DocumentText.byteLimit,
            !text.unicodeScalars.contains(where: {
                [0xfffd, 0xfffe, 0xffff].contains($0.value)
                    || ($0.value < 32 && ![9, 10, 13].contains($0.value))
            }),
            text.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) })
        else {
            return nil
        }
        return text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func scaled(_ image: CGImage) throws -> CGImage {
        guard image.width > 0, image.height > 0, image.width <= 1792, image.height <= 1792 else {
            throw VeyFault.invalidFile
        }
        let width = max(1, image.width * 4 / 5)
        let height = max(1, image.height * 4 / 5)
        guard width != image.width || height != image.height,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else {
            throw VeyFault.invalidFile
        }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.interpolationQuality = .high
        context.draw(image, in: bounds)
        guard let alternate = context.makeImage() else { throw VeyFault.invalidFile }
        return alternate
    }

    static func recognize(
        _ image: CGImage, _ direction: CGImagePropertyOrientation,
        _ level: VNRequestTextRecognitionLevel
    ) throws -> String {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = level == .accurate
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
        try VNImageRequestHandler(cgImage: image, orientation: direction, options: [:]).perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

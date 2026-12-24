// SPDX-License-Identifier: MIT
import CoreFoundation
import Foundation
import UniformTypeIdentifiers

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// Extracts bounded, local text. Pass only a user-selected file URL.
/// Keep the original document separately. This is a preview, not a lossless import.
enum DocumentReader {
    /// Project selected bytes without creating a second on-disk copy.
    static func preview(_ bytes: Data, fileExtension: String) async throws -> String {
        do {
            return try await DocumentPipeline.shared.preview(bytes, fileExtension: fileExtension)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw VeyFault.invalidFile
        }
    }

    static func read(_ url: URL) async throws -> String {
        do {
            return try await DocumentPipeline.shared.read(url)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A parser or provider error can include a private path or file content.
            throw VeyFault.invalidFile
        }
    }
}

/// Accumulate at most 48 KiB of UTF-8 and reserve space for an omission marker.
final class DocumentText {
    static let byteLimit = 48 * 1024
    private let marker = "\n[…]"
    private var text = ""
    private var count = 0
    private(set) var omitted = false
    var full: Bool { count >= Self.byteLimit - marker.utf8.count }

    func markOmitted() { omitted = true }

    func append(_ value: String) {
        let room = Self.byteLimit - marker.utf8.count - count
        if value.utf8.count <= room {
            text += value
            count += value.utf8.count
            return
        }
        // Preserve a valid UTF-8 boundary, including split multi-byte scalars.
        var bytes = value.utf8.prefix(room)
        while !bytes.isEmpty {
            if let piece = String(bytes: bytes, encoding: .utf8) {
                text += piece
                break
            }
            bytes = bytes.dropLast()
        }
        count += room
        omitted = true
    }

    func finish() throws -> String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !TransferMarker.contains(body) else { throw VeyFault.invalidFile }
        return omitted ? body + marker : body
    }
}

/// Keep PDF rendering and OCR serialized away from SwiftUI. This also bounds
/// peak memory when the user imports multiple attachments at once.
private actor DocumentPipeline {
    static let shared = DocumentPipeline()
    private static let fileLimit = 32 * 1024 * 1024
    private static let textReadLimit = 512 * 1024
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "gif", "bmp", "avif", "jp2",
    ]
    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "mdx", "csv", "tsv", "json", "jsonl", "xml", "yaml", "yml", "ini", "log",
        "toml", "tex", "rst", "sql", "swift", "m", "mm", "h", "hpp", "cpp", "cc", "c", "py", "js", "ts",
        "css",
        "jsx", "tsx", "kt", "kts", "java", "go", "rs", "rb", "sh", "dart", "srt", "vtt", "ics", "vcf",
    ]

    func read(_ url: URL) throws -> String {
        try Task.checkCancellation()
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else {
            throw VeyFault.invalidFile
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
            let size = info.fileSize, size > 0, size <= Self.fileLimit
        else { throw VeyFault.invalidFile }
        return try extract(size: size, ext: url.pathExtension.lowercased()) { count in
            try load(url, size: count)
        }
    }

    func preview(_ bytes: Data, fileExtension: String) throws -> String {
        try Task.checkCancellation()
        guard !bytes.isEmpty, bytes.count <= Self.fileLimit else { throw VeyFault.invalidFile }
        return try extract(size: bytes.count, ext: fileExtension.lowercased()) { bytes.prefix($0) }
    }

    private func extract(size: Int, ext: String, read: (Int) throws -> Data) throws -> String {
        guard ext != "veytransfer" else { throw VeyFault.invalidFile }
        let isHTML = ["htm", "html", "xhtml"].contains(ext)
        let isText =
            Self.textExtensions.contains(ext)
            || (UTType(filenameExtension: ext)?.conforms(to: .plainText) == true)
        let isOffice = ["docx", "xlsx", "pptx", "odt", "ods", "odp"].contains(ext)
        guard
            isText || isHTML || isOffice || ext == "pdf" || ext == "rtf"
                || Self.imageExtensions.contains(ext)
        else { throw VeyFault.invalidFile }
        if ext == "rtf" && size > 2 * 1024 * 1024 { throw VeyFault.invalidFile }
        let maximum = isText || isHTML ? Self.textReadLimit : Self.fileLimit
        let data = try read(min(size, maximum))
        try Task.checkCancellation()
        let output = DocumentText()
        if ext == "pdf" {
            try DocumentRecognition.pdf(data, output)
        } else if Self.imageExtensions.contains(ext) {
            try DocumentRecognition.image(data, output)
        } else if isOffice {
            try OfficeReader.read(data, ext: ext, into: output)
        } else if ext == "rtf" {
            guard data.count <= 2 * 1024 * 1024, data.starts(with: "{\\rtf".utf8) else {
                throw VeyFault.invalidFile
            }
            let attributed = try NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
            output.append(attributed.string)
        } else if isHTML || isText {
            let partial = data.count < size
            let source = try decode(data, partial: partial, legacy: ["csv", "tsv", "txt"].contains(ext))
            if isHTML {
                let parsed = try Native.tools([
                    "op": "local", "name": "page_read", "arguments": ["html": source],
                    "max_bytes": DocumentText.byteLimit,
                ])
                guard let page = parsed["text"] as? String else { throw VeyFault.invalidFile }
                output.append(page)
                if parsed["truncated"] as? Bool == true { output.markOmitted() }
            } else {
                output.append(source.replacingOccurrences(of: "\r\n", with: "\n"))
            }
            if partial { output.markOmitted() }
        } else {
            throw VeyFault.invalidFile
        }
        try Task.checkCancellation()
        return try output.finish()
    }

    private func load(_ url: URL, size: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var buffer = Data()
        buffer.reserveCapacity(size)
        while buffer.count < size {
            try Task.checkCancellation()
            guard let page = try handle.read(upToCount: min(size - buffer.count, 256 * 1024)),
                !page.isEmpty
            else { throw VeyFault.invalidFile }
            buffer.append(page)
        }
        return buffer
    }

    private func decode(_ data: Data, partial: Bool, legacy: Bool) throws -> String {
        let encoding: String.Encoding
        if data.starts(with: [0, 0, 0xfe, 0xff]) || data.starts(with: [0xff, 0xfe, 0, 0]) {
            encoding = .utf32
        } else if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) {
            encoding = .utf16
        } else {
            encoding = .utf8
        }
        let trim = partial ? 3 : 0
        for n in 0...trim {
            if var text = String(data: data.dropLast(n), encoding: encoding) {
                if text.first == "\u{feff}" { text.removeFirst() }
                guard
                    !text.unicodeScalars.contains(where: { value in
                        value.value < 32 && ![9, 10, 12, 13].contains(value.value)
                    })
                else { throw VeyFault.invalidFile }
                return text
            }
        }
        // Some regional spreadsheet exports still use legacy Chinese or Japanese encodings.
        // Restrict guessing to text and delimited files, and refuse any lossy conversion.
        if legacy && encoding == .utf8 && !partial && !data.contains(0) {
            let candidates: [String.Encoding] = [
                .shiftJIS, .japaneseEUC,
                String.Encoding(
                    rawValue: CFStringConvertEncodingToNSStringEncoding(
                        CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))),
                String.Encoding(
                    rawValue: CFStringConvertEncodingToNSStringEncoding(
                        CFStringEncoding(CFStringEncodings.big5.rawValue))),
            ]
            var value: NSString?
            var lossy: ObjCBool = false
            let selected = NSString.stringEncoding(
                for: data,
                encodingOptions: [
                    .suggestedEncodingsKey: candidates.map { NSNumber(value: $0.rawValue) },
                    .useOnlySuggestedEncodingsKey: true,
                    .allowLossyKey: false,
                ], convertedString: &value, usedLossyConversion: &lossy)
            if selected != 0, !lossy.boolValue, let value {
                let decoded = value as String
                guard
                    !decoded.unicodeScalars.contains(where: {
                        $0.value < 32 && ![9, 10, 12, 13].contains($0.value)
                    })
                else { throw VeyFault.invalidFile }
                return decoded
            }
        }
        throw VeyFault.invalidFile
    }
}

// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MediaBytes {
    private static var imageOptions: CFDictionary { [kCGImageSourceShouldCache: false] as CFDictionary }
    private static let mib = 1_048_576

    fileprivate static func imageSource(_ bytes: Data) throws -> CGImageSource {
        guard !bytes.isEmpty, bytes.count <= 32 * mib else { throw NetworkFault.tooLarge }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, imageOptions),
            CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, imageOptions) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0, width <= 80_000_000 / height
        else { throw VeyFault.invalidFile }
        return source
    }

    /// Re-encoding strips GPS, camera metadata and embedded thumbnails before upload.
    static func prepareImage(_ bytes: Data) throws -> (mime: String, bytes: Data) {
        let source = try imageSource(bytes)
        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3072,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw VeyFault.invalidFile
        }
        let transparent = [CGImageAlphaInfo.first, .last, .premultipliedFirst, .premultipliedLast]
            .contains(image.alphaInfo)
        let type: UTType = transparent ? .png : .jpeg
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else {
            throw VeyFault.invalidFile
        }
        let properties = [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw VeyFault.invalidFile }
        guard data.length <= 12 * mib else { throw NetworkFault.tooLarge }
        return (transparent ? "image/png" : "image/jpeg", data as Data)
    }

    static func validateImage(_ bytes: Data) throws {
        let source = try imageSource(bytes)
        guard let type = CGImageSourceGetType(source) as String?,
            [UTType.jpeg.identifier, UTType.png.identifier].contains(type),
            CGImageSourceGetStatus(source) == .statusComplete
        else { throw NetworkFault.response }
    }

    private static func marker(_ bytes: Data, _ value: String, at offset: Int = 0) -> Bool {
        bytes.dropFirst(offset).starts(with: value.utf8)
    }

    static func isMP3(_ bytes: Data) -> Bool {
        guard bytes.count >= 10 else { return false }
        if marker(bytes, "ID3") { return true }
        return bytes.first == 0xff && (bytes[bytes.startIndex + 1] & 0xe6) == 0xe2
    }

    static func audioMIME(_ bytes: Data, extension ext: String) throws -> String {
        switch ext.lowercased() {
        case "wav" where marker(bytes, "RIFF") && marker(bytes, "WAVE", at: 8): return "audio/wav"
        case "mp3" where isMP3(bytes): return "audio/mpeg"
        case "flac" where marker(bytes, "fLaC"): return "audio/flac"
        case "ogg" where marker(bytes, "OggS"): return "audio/ogg"
        case "m4a" where marker(bytes, "ftyp", at: 4): return "audio/mp4"
        case "aac" where bytes.count >= 7 && bytes.first == 0xff && bytes[bytes.startIndex + 1] & 0xf6 == 0xf0:
            return "audio/aac"
        default: throw VeyFault.invalidFile
        }
    }

    static func video(_ bytes: Data) throws -> Data {
        guard bytes.count >= 16, marker(bytes, "ftyp", at: 4) else { throw NetworkFault.response }
        let length = bytes.prefix(4).reduce(0) { ($0 << 8) + Int($1) }
        guard length >= 16 && length <= bytes.count else { throw NetworkFault.response }
        return bytes
    }
}

/// Downsample live frames off the UI thread and never write source metadata into a new JPEG.
actor LiveImages {
    static let shared = LiveImages()
    static let maxSide = 1_536
    static let byteLimit = 1_048_576

    func photo(file: URL) throws -> Data {
        try Task.checkCancellation()
        guard file.isFileURL else { throw VeyFault.invalidFile }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize, size > 0 else { throw VeyFault.invalidFile }
        guard size <= 32 * 1_048_576 else { throw NetworkFault.tooLarge }
        // The system owns the transferred file and can remove it as soon as
        // the import closure returns. Keep only the resized JPEG afterwards.
        return try photo(Data(contentsOf: file, options: [.mappedIfSafe]))
    }

    func photo(_ input: Data) throws -> Data {
        try Task.checkCancellation()
        return try autoreleasepool {
            let source = try MediaBytes.imageSource(input)
            let options =
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Self.maxSide,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
                throw VeyFault.invalidFile
            }
            return try frame(image)
        }
    }

    func frame(_ input: CGImage) throws -> Data {
        try Task.checkCancellation()
        for size in [Self.maxSide, 1_024, 768] {
            try Task.checkCancellation()
            let encoded: Data? = try autoreleasepool {
                let longest = max(input.width, input.height)
                let scale = min(1.0, Double(size) / Double(max(1, longest)))
                let width = max(1, Int((Double(input.width) * scale).rounded()))
                let height = max(1, Int((Double(input.height) * scale).rounded()))
                guard let color = CGColorSpace(name: CGColorSpace.sRGB),
                    let bitmap = CGContext(
                        data: nil, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: 0, space: color,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                else {
                    throw VeyFault.invalidFile
                }
                let rect = CGRect(x: 0, y: 0, width: width, height: height)
                bitmap.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                bitmap.fill(rect)
                bitmap.interpolationQuality = .high
                bitmap.draw(input, in: rect)
                guard let image = bitmap.makeImage() else { throw VeyFault.invalidFile }
                for quality in [0.82, 0.63] {
                    try Task.checkCancellation()
                    let result = NSMutableData()
                    guard
                        let dest = CGImageDestinationCreateWithData(
                            result, UTType.jpeg.identifier as CFString, 1, nil)
                    else { throw VeyFault.invalidFile }
                    CGImageDestinationAddImage(
                        dest, image,
                        [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                    guard CGImageDestinationFinalize(dest) else { throw VeyFault.invalidFile }
                    if result.length <= Self.byteLimit { return result as Data }
                }
                return nil
            }
            if let encoded { return encoded }
        }
        throw NetworkFault.tooLarge
    }
}

extension LiveImages {
    func preview(_ jpeg: Data) throws -> CGImage {
        try Task.checkCancellation()
        guard jpeg.count <= Self.byteLimit,
            let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(
                source, 0,
                [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
            image.width <= Self.maxSide, image.height <= Self.maxSide
        else {
            throw VeyFault.invalidFile
        }
        return image
    }
}

#if os(iOS)
    import CoreImage

    extension LiveImages {
        func camera(_ image: CGImage, orientation: CGImagePropertyOrientation) throws -> Data {
            try Task.checkCancellation()
            let source = CIImage(cgImage: image).oriented(orientation)
            let scale = min(1, CGFloat(Self.maxSide) / max(source.extent.width, source.extent.height))
            let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let context = CIContext(options: [.cacheIntermediates: false])
            guard let resized = context.createCGImage(scaled, from: scaled.extent) else {
                throw VeyFault.invalidFile
            }
            return try frame(resized)
        }
    }
#endif

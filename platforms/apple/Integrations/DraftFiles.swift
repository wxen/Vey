// SPDX-License-Identifier: MIT
import AppIntents
import Darwin
import Foundation
import UniformTypeIdentifiers

/// Start scope while the system's open-document callback is still on the stack.
/// The lease ends when the queued read completes or is cancelled.
final class SharedFileLease: @unchecked Sendable {
    let url: URL
    private let scoped: Bool
    init(_ url: URL) throws {
        guard url.isFileURL, url.baseURL == nil, url.user == nil, url.password == nil,
            url.port == nil, url.query == nil, url.fragment == nil,
            [nil, "", "localhost"].contains(url.host?.lowercased()),
            !url.hasDirectoryPath, url.path.hasPrefix("/"), !url.path.contains("\0")
        else {
            throw IntakeIssue.invalidFile
        }
        guard !SharedDraft.isDeviceTransfer(url.lastPathComponent) else { throw IntakeIssue.deviceTransfer }
        self.url = url
        self.scoped = url.startAccessingSecurityScopedResource()
    }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}

enum SharedFileReader {
    static let byteLimit = 32 * 1024 * 1024
    static let images: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "gif", "avif",
    ]
    static let documents: Set<String> = [
        "txt", "md", "markdown", "csv", "tsv", "json", "pdf", "docx", "xlsx", "pptx", "odt", "ods", "odp",
    ]

    static func fileName(_ name: String, hint: UTType? = nil) throws -> String {
        guard !SharedDraft.isDeviceTransfer(name) else { throw IntakeIssue.deviceTransfer }
        var label = (name as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, !label.hasPrefix("."), label.utf8.count <= 255,
            !label.contains("\\"),
            !label.unicodeScalars.contains(where: {
                $0.properties.generalCategory == .control || $0.properties.generalCategory == .format
            })
        else { throw IntakeIssue.invalidFile }
        if (label as NSString).pathExtension.isEmpty, let ext = hint?.preferredFilenameExtension {
            label += "." + ext
        }
        guard !SharedDraft.isDeviceTransfer(label) else { throw IntakeIssue.deviceTransfer }
        let ext = (label as NSString).pathExtension.lowercased()
        guard images.contains(ext) || documents.contains(ext) else { throw IntakeIssue.invalidFile }
        return label
    }

    static func read(_ file: IntentFile) async throws -> SharedDraft {
        try Task.checkCancellation()
        if let type = file.type,
            type.preferredFilenameExtension?.lowercased() == "veytransfer"
                || type.identifier.lowercased().hasSuffix(".veytransfer")
        {
            throw IntakeIssue.deviceTransfer
        }
        let name = try fileName(file.filename, hint: file.type)
        if let url = file.fileURL {
            return try await read(SharedFileLease(url), label: name)
        }
        return try await project(file.data, label: name)
    }

    static func read(_ lease: SharedFileLease, label: String? = nil) async throws -> SharedDraft {
        let name = try fileName(label ?? lease.url.lastPathComponent)
        try Task.checkCancellation()
        let bytes = try withExtendedLifetime(lease) { try coordinatedBytes(lease.url) }
        try Task.checkCancellation()
        return try await project(bytes, label: name)
    }

    static func project(_ bytes: Data, label: String) async throws -> SharedDraft {
        try Task.checkCancellation()
        let name = try fileName(label)
        guard !bytes.isEmpty else { throw IntakeIssue.empty }
        guard bytes.count <= byteLimit else { throw IntakeIssue.tooLarge }
        let ext = (name as NSString).pathExtension.lowercased()
        if images.contains(ext) {
            let prepared = try autoreleasepool { try MediaBytes.prepareImage(bytes) }
            try Task.checkCancellation()
            let outputName =
                (name as NSString).deletingPathExtension + (prepared.mime == "image/png" ? ".png" : ".jpg")
            return SharedDraft(
                kind: .image, name: outputName, text: "", image: prepared.bytes, mime: prepared.mime)
        }
        let text = try await DocumentReader.preview(bytes, fileExtension: ext)
        try Task.checkCancellation()
        try SharedDraft.validateText(text, limit: 48 * 1024)
        return SharedDraft(kind: .document, name: name, text: text, image: nil, mime: nil)
    }

    private static func canRead(_ url: URL) throws {
        guard url.isFileURL, [nil, "", "localhost"].contains(url.host?.lowercased()),
            !url.path.contains("\0"), !url.pathComponents.contains("..")
        else { throw IntakeIssue.invalidFile }
        guard !SharedDraft.isDeviceTransfer(url.lastPathComponent) else { throw IntakeIssue.deviceTransfer }
        let logical = url.standardizedFileURL.resolvingSymlinksInPath().path
            .precomposedStringWithCanonicalMapping.lowercased()
        let manager = FileManager.default
        var protected = [Bundle.main.bundleURL]
        if let library = manager.urls(for: .libraryDirectory, in: .userDomainMask).first {
            protected.append(library.appendingPathComponent("Preferences", isDirectory: true))
        }
        if let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            protected.append(
                support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Vey", isDirectory: true))
        }
        for root in protected {
            let path = root.standardizedFileURL.resolvingSymlinksInPath().path
                .precomposedStringWithCanonicalMapping.lowercased()
            guard logical != path, !logical.hasPrefix(path + "/") else {
                throw IntakeIssue.invalidFile
            }
        }
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey,
            .fileSizeKey, .ubiquitousItemDownloadingStatusKey,
        ])
        guard values.isRegularFile == true, values.isSymbolicLink != true, values.isAliasFile != true else {
            throw IntakeIssue.invalidFile
        }
        if values.ubiquitousItemDownloadingStatus == .notDownloaded { throw IntakeIssue.unavailable }
        guard let size = values.fileSize, size > 0 else { throw IntakeIssue.empty }
        guard size <= byteLimit else { throw IntakeIssue.tooLarge }
    }

    private static func coordinatedBytes(_ url: URL) throws -> Data {
        try canRead(url)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var providerError: NSError?
        var result: Result<Data, Error>?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &providerError) { source in
            result = Result { try checkedBytes(source) }
        }
        guard providerError == nil, let result else { throw IntakeIssue.unavailable }
        return try result.get()
    }

    private static func checkedBytes(_ url: URL) throws -> Data {
        try canRead(url)
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard fd >= 0 else { throw IntakeIssue.unavailable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_size > 0, info.st_size <= byteLimit
        else { throw IntakeIssue.invalidFile }
        let size = Int(info.st_size)
        var data = Data()
        data.reserveCapacity(size)
        while data.count < size {
            try Task.checkCancellation()
            guard let part = try file.read(upToCount: min(256 * 1024, size - data.count)), !part.isEmpty else {
                throw IntakeIssue.invalidFile
            }
            data.append(part)
        }
        var final = stat()
        guard fstat(fd, &final) == 0, final.st_size == info.st_size,
            final.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
            final.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec
        else { throw IntakeIssue.invalidFile }
        return data
    }
}

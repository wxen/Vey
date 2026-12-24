// SPDX-License-Identifier: MIT
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var veyTransfer: UTType {
        UTType(exportedAs: "app.wxen.vey.transfer", conformingTo: .data)
    }
}

/// Retain the system's read permission only while the file is selected.
final class PortableAccess: @unchecked Sendable {
    let url: URL
    private let scoped: Bool
    init(_ url: URL) throws {
        guard url.isFileURL, url.baseURL == nil, url.pathExtension.lowercased() == "veytransfer",
            url.user == nil, url.password == nil, url.query == nil, url.fragment == nil, url.port == nil,
            [nil, "", "localhost"].contains(url.host?.lowercased()), url.path.hasPrefix("/"),
            !url.path.contains("\0"), !url.hasDirectoryPath
        else { throw PortableFault.unsupported }
        self.url = url
        scoped = url.startAccessingSecurityScopedResource()
    }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}

struct PortableFile: FileDocument {
    static let readableContentTypes: [UTType] = [.veyTransfer]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let input = configuration.file.regularFileContents, input.count <= PortableEnvelope.maximum
        else { throw PortableFault.tooLarge }
        data = input
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    static func decode(_ lease: PortableAccess, key: String) async throws -> PortablePacket {
        defer { withExtendedLifetime(lease) {} }
        let url = lease.url
        guard url.isFileURL, url.pathExtension.lowercased() == "veytransfer" else {
            throw PortableFault.unsupported
        }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize, size > 0
        else { throw PortableFault.malformed }
        guard size <= PortableEnvelope.maximum else { throw PortableFault.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let block = try handle.read(upToCount: 64 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            guard bytes.count + block.count <= PortableEnvelope.maximum else { throw PortableFault.tooLarge }
            bytes.append(block)
        }
        guard bytes.count == size else { throw PortableFault.changed }
        try Task.checkCancellation()
        return try PortableEnvelope.open(bytes, key: key)
    }
}

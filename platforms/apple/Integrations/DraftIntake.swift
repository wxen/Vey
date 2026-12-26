// SPDX-License-Identifier: MIT
import Foundation
import Observation

/// Only stable error codes leave the loader. File-provider errors can reveal a private path.
enum IntakeIssue: Error, Equatable, Sendable {
    case empty, invalidLink, invalidFile, unavailable, tooLarge, busy, changed, replaceRequired, deviceTransfer
}

struct SharedDraft: Identifiable, Sendable {
    enum Kind: Equatable, Sendable { case text, link, document, image }
    static let textLimit = 128 * 1024
    static let composerLimit = 200_000

    let id = UUID()
    let kind: Kind
    let name: String
    let text: String
    let image: Data?
    let mime: String?
    var byteCount: Int { text.utf8.count + (image?.count ?? 0) }
    var hasAttachment: Bool { kind == .image || kind == .document }

    static func isDeviceTransfer(_ name: String) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".veytransfer")
    }

    static func plain(_ value: String) throws -> SharedDraft {
        try validateText(value, limit: textLimit)
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.lowercased().hasPrefix("file:"), let url = URL(string: clean),
            Self.isDeviceTransfer(url.lastPathComponent)
        {
            throw IntakeIssue.deviceTransfer
        }
        if !clean.contains(where: { $0.isWhitespace }),
            clean.lowercased().hasPrefix("https://") || clean.lowercased().hasPrefix("http://")
        {
            return try link(clean)
        }
        return SharedDraft(kind: .text, name: "", text: value, image: nil, mime: nil)
    }

    /// A URL is inert text. No link preview, redirect lookup or custom scheme dispatch.
    static func link(_ value: String) throws -> SharedDraft {
        guard value.utf8.count <= 16_384,
            !value.contains(where: { $0.isWhitespace }), !value.contains("\\"),
            let parts = URLComponents(string: value),
            ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
            let host = parts.host, !host.isEmpty,
            parts.user == nil, parts.password == nil,
            (1...65_535).contains(parts.port ?? 443)
        else { throw IntakeIssue.invalidLink }
        if Self.isDeviceTransfer(parts.path) { throw IntakeIssue.deviceTransfer }
        try validateText(value, limit: 16_384)
        return SharedDraft(kind: .link, name: "", text: value, image: nil, mime: nil)
    }

    static func validateText(_ value: String, limit: Int) throws {
        guard value.utf8.count <= limit else { throw IntakeIssue.tooLarge }
        guard !TransferMarker.contains(value) else { throw IntakeIssue.deviceTransfer }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw IntakeIssue.empty }
        guard !value.unicodeScalars.contains(where: { $0.value < 32 && ![9, 10, 13].contains($0.value) }) else {
            throw IntakeIssue.invalidFile
        }
    }
}

/// Capture the exact local destination reviewed by the user. A stale review cannot
/// replace another attachment, alter a newer draft, or land in another conversation.
struct DraftBoundary: Equatable, Sendable {
    let conversation: String
    let draft: String
    let attachment: String?
    let operation: String
    let fileTicket: String
    let privateMode: Bool
    var recipient: String?
    var editorRevision: UInt64 = 0
}

struct DraftChange: Equatable, Sendable {
    enum Addition: Equatable, Sendable {
        case preserve
        case document(name: String, text: String)
        case image(name: String, data: Data, mime: String)
    }
    let text: String
    let addition: Addition

    static func make(
        item: SharedDraft, edit: String, asText: Bool, replace: Bool,
        reviewed: DraftBoundary, current: DraftBoundary, available: Bool
    ) throws -> Self {
        guard available, reviewed == current else { throw IntakeIssue.changed }
        guard !SharedDraft.isDeviceTransfer(item.name) else { throw IntakeIssue.deviceTransfer }
        if item.hasAttachment && !(item.kind == .document && asText) {
            guard current.attachment == nil || replace else { throw IntakeIssue.replaceRequired }
            if item.kind == .image {
                guard let image = item.image, !image.isEmpty, let mime = item.mime else {
                    throw IntakeIssue.invalidFile
                }
                return Self(text: current.draft, addition: .image(name: item.name, data: image, mime: mime))
            }
            try SharedDraft.validateText(edit, limit: 48 * 1024)
            return Self(text: current.draft, addition: .document(name: item.name, text: edit))
        }
        try SharedDraft.validateText(edit, limit: SharedDraft.textLimit)
        let joiner =
            current.draft.isEmpty || current.draft.hasSuffix("\n\n")
            ? "" : (current.draft.hasSuffix("\n") ? "\n" : "\n\n")
        guard current.draft.utf8.count + joiner.utf8.count + edit.utf8.count <= SharedDraft.composerLimit else {
            throw IntakeIssue.tooLarge
        }
        return Self(text: current.draft + joiner + edit, addition: .preserve)
    }
}

/// A bounded, per-process handoff. Pending items hold a projection of the selected
/// content only. No shared defaults, notification payloads, disk queue or clipboard.
@MainActor @Observable
final class DraftInbox {
    static let shared = DraftInbox()
    static let maximumCount = 4
    static let retainedLimit = 16 * 1024 * 1024

    struct Slot: Identifiable, Sendable {
        enum Value: Sendable {
            case reading
            case ready(SharedDraft)
            case error(IntakeIssue)
        }
        let id = UUID()
        var value: Value
    }
    private(set) var items: [Slot] = []
    private(set) var owner: UUID?
    private(set) var overflow = false
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var loaders = [UUID: Task<Void, Never>]()

    var nextID: UUID? {
        guard owner == nil, let first = items.first else { return nil }
        if case .reading = first.value { return nil }
        return first.id
    }
    private var retainedBytes: Int {
        items.reduce(0) { sum, entry in
            if case .ready(let item) = entry.value { return sum + item.byteCount }
            return sum
        }
    }

    func offer(_ item: SharedDraft) throws {
        guard items.count < Self.maximumCount, retainedBytes + item.byteCount <= Self.retainedLimit else {
            overflow = true
            throw IntakeIssue.busy
        }
        items.append(Slot(value: .ready(item)))
    }

    func reject(_ issue: IntakeIssue) {
        guard items.count < Self.maximumCount else {
            overflow = true
            return
        }
        items.append(Slot(value: .error(issue)))
    }

    func clearOverflow() { overflow = false }

    /// Reserve the position before reading. Even a small text item that arrives
    /// while a PDF is loading stays in the order in which it was received.
    @discardableResult
    func read(_ loader: @escaping @Sendable () async throws -> SharedDraft) throws -> Task<Void, Never> {
        guard items.count < Self.maximumCount, loaders.count < Self.maximumCount else {
            overflow = true
            throw IntakeIssue.busy
        }
        let slot = Slot(value: .reading)
        items.append(slot)
        let previous = tail
        let work = Task { [weak self] in
            await previous?.value
            let result: Slot.Value
            do {
                try Task.checkCancellation()
                let item = try await loader()
                try Task.checkCancellation()
                result = .ready(item)
            } catch let issue as IntakeIssue {
                result = .error(issue)
            } catch {
                result = .error(.invalidFile)
            }
            guard let self else { return }
            self.loaders[slot.id] = nil
            defer { if self.loaders.isEmpty { self.tail = nil } }
            guard let i = self.items.firstIndex(where: { $0.id == slot.id }) else { return }
            if Task.isCancelled {
                self.items.remove(at: i)
            } else if case .ready(let item) = result, self.retainedBytes + item.byteCount > Self.retainedLimit {
                self.items[i].value = .error(.busy)
            } else {
                self.items[i].value = result
            }
        }
        loaders[slot.id] = work
        tail = work
        return work
    }

    func claim(_ scene: UUID) -> Slot? {
        guard nextID != nil else { return nil }
        owner = scene
        return items.first
    }

    @discardableResult
    func consume(_ id: UUID, by scene: UUID) -> Bool {
        guard owner == scene, items.first?.id == id else { return false }
        owner = nil
        items.removeFirst()
        return true
    }

    func release(_ scene: UUID) {
        if owner == scene { owner = nil }
    }

    func discardWaiting(_ id: UUID) {
        guard owner == nil, items.first?.id == id else { return }
        loaders[id]?.cancel()
        items.removeFirst()
    }
}

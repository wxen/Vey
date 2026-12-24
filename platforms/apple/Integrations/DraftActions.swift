// SPDX-License-Identifier: MIT
import AppIntents
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

#if os(macOS)
    import AppKit
#endif

extension IntakeIssue: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .empty: return L("There is no text to add.")
        case .deviceTransfer: return L("Use the transfer option in Settings to import this file.")
        case .invalidLink: return L("Choose an HTTP or HTTPS link without a username or password.")
        case .invalidFile: return L("Choose a supported document or image stored on this device.")
        case .unavailable: return L("Download the file to this device, then open it in Vey again.")
        case .tooLarge: return L("This item is too large. Use a shorter selection or a file up to 32 MB.")
        case .busy: return L("Review or discard a waiting item before adding more.")
        case .changed: return L("The draft changed. Close this preview and review the item again.")
        case .replaceRequired: return L("Choose whether to replace the current attachment.")
        }
    }
}

@MainActor
extension DraftInbox {
    func openFile(_ url: URL) {
        do {
            let file = try SharedFileLease(url)
            try read { try await SharedFileReader.read(file) }
        } catch let issue as IntakeIssue {
            if issue != .busy { reject(issue) }
        } catch { reject(.invalidFile) }
    }

    func receiveText(_ text: String) throws {
        try offer(SharedDraft.plain(text))
    }

    func receiveLink(_ url: URL) throws {
        try offer(SharedDraft.link(url.absoluteString))
    }

    func receiveFile(_ file: IntentFile) async throws {
        let task = try read { try await SharedFileReader.read(file) }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
    }
}

/// Available in the Shortcuts editor. The user explicitly picks which shortcuts
/// appear in the system share sheet. These actions run in the host app process.
struct DraftLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Review a shared link"
    static let openAppWhenRun = true
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    @available(iOS 26, macOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Link", inputConnectionBehavior: .connectToPreviousIntentResult)
    var link: URL

    @MainActor func perform() async throws -> some IntentResult {
        try Task.checkCancellation()
        try DraftInbox.shared.receiveLink(link)
        return .result()
    }
}

struct DraftFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Review a shared file"
    static let openAppWhenRun = true
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    @available(iOS 26, macOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    // This initializer keeps the action available on iOS 17 and macOS 14.
    @Parameter(
        title: "File",
        supportedTypeIdentifiers: [
            "public.plain-text", "net.daringfireball.markdown", "public.comma-separated-values-text",
            "public.tab-separated-values-text", "public.json", "com.adobe.pdf",
            "org.openxmlformats.wordprocessingml.document", "org.openxmlformats.spreadsheetml.sheet",
            "org.openxmlformats.presentationml.presentation", "org.oasis-open.opendocument.text",
            "org.oasis-open.opendocument.spreadsheet", "org.oasis-open.opendocument.presentation",
            "public.jpeg", "public.png", "public.heic", "public.heif", "public.tiff",
            "com.compuserve.gif", "org.webmproject.webp", "public.avif",
        ], inputConnectionBehavior: .connectToPreviousIntentResult)
    var file: IntentFile

    @MainActor func perform() async throws -> some IntentResult {
        try Task.checkCancellation()
        try await DraftInbox.shared.receiveFile(file)
        return .result()
    }
}

/// The system hands us only the dragged provider. Never resolve a file URL
/// embedded in a string. File imports have their own security-scoped path.
final class DraftDrop: @unchecked Sendable {
    private let provider: NSItemProvider
    private let isLink: Bool

    init?(_ providers: [NSItemProvider]) {
        guard providers.count == 1, let first = providers.first,
            !first.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        else { return nil }
        isLink = first.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        guard isLink || first.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) else { return nil }
        provider = first
    }

    func load() async throws -> SharedDraft {
        try Task.checkCancellation()
        if let name = provider.suggestedName, SharedDraft.isDeviceTransfer(name) {
            throw IntakeIssue.deviceTransfer
        }
        if isLink {
            let url = try await SelectionLoad<URL>().load(provider)
            return try .link(url.absoluteString)
        }
        let text = try await SelectionLoad<String>().load(provider)
        return try .plain(text)
    }
}

/// A cancelled drag must not leave subsequent file reads blocked on the provider.
private final class SelectionLoad<Value: Transferable & Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiter: CheckedContinuation<Value, Error>?
    private var progress: Progress?
    private var done = false

    func load(_ provider: NSItemProvider) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { target in
                lock.lock()
                guard !done else {
                    lock.unlock()
                    target.resume(throwing: CancellationError())
                    return
                }
                waiter = target
                lock.unlock()
                let task = provider.loadTransferable(type: Value.self) { [weak self] result in
                    self?.finish(result, cancelled: false)
                }
                lock.lock()
                let late = done
                if !late { progress = task }
                lock.unlock()
                if late { task.cancel() }
            }
        } onCancel: {
            self.finish(.failure(CancellationError()), cancelled: true)
        }
    }

    private func finish(_ result: Result<Value, Error>, cancelled: Bool) {
        lock.lock()
        guard !done else {
            lock.unlock()
            return
        }
        done = true
        let continuation = waiter
        let work = progress
        waiter = nil
        progress = nil
        lock.unlock()
        if cancelled { work?.cancel() }
        continuation?.resume(with: result)
    }
}

#if os(macOS)
    /// A Services call carries a dedicated pasteboard supplied by the invoking app.
    /// Read the selection once, never inspect or replace the general clipboard.
    @MainActor
    final class VeySelectionService: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ notification: Notification) {
            NSApp.servicesProvider = self
        }

        @objc(reviewInVey:userData:error:)
        func reviewInVey(
            _ selection: NSPasteboard, userData: String?,
            error: AutoreleasingUnsafeMutablePointer<NSString?>
        ) {
            do {
                guard let items = selection.pasteboardItems, items.count == 1, let item = items.first,
                    !item.types.contains(.fileURL)
                else { throw IntakeIssue.invalidFile }
                if let value = item.string(forType: .URL) {
                    try DraftInbox.shared.offer(.link(value))
                } else if let value = item.string(forType: .string) {
                    try DraftInbox.shared.receiveText(value)
                } else {
                    throw IntakeIssue.empty
                }
                NSApp.activate()
                NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
            } catch let issue as IntakeIssue {
                error.pointee = (issue.errorDescription ?? L("The selection could not be opened.")) as NSString
            } catch let issue {
                error.pointee =
                    ((issue as? IntakeIssue)?.errorDescription ?? L("The selection could not be opened."))
                    as NSString
            }
        }
    }
#endif

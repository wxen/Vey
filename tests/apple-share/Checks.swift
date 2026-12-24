// SPDX-License-Identifier: MIT
import AppIntents
import Foundation
import UniformTypeIdentifiers

private struct Failure: Error, CustomStringConvertible {
    let description: String
}
private func check(_ value: Bool, line: Int = #line) throws {
    if !value { throw Failure(description: "Incoming draft check failed at line \(line)") }
}
private func reject(_ expected: IntakeIssue? = nil, line: Int = #line, _ work: () async throws -> Void)
    async throws
{
    do { try await work() } catch {
        if let expected { try check(error as? IntakeIssue == expected, line: line) }
        return
    }
    throw Failure(description: "Expected the operation to be rejected at line \(line)")
}
private func boundary(
    _ text: String = "Existing", id: String = "chat", file: String? = "old",
    mode: String = "chat", ticket: String = "1", privateMode: Bool = false
) -> DraftBoundary {
    DraftBoundary(
        conversation: id, draft: text, attachment: file, operation: mode,
        fileTicket: ticket, privateMode: privateMode)
}
private actor DelayedReader {
    private var waiter: CheckedContinuation<Void, Never>?
    var ready: Bool { waiter != nil }
    func read() async throws -> SharedDraft {
        await withCheckedContinuation { waiter = $0 }
        return try .plain("First")
    }
    func complete() {
        waiter?.resume()
        waiter = nil
    }
}

@main
private struct Checks {
    static func content() async throws {
        let source = try SharedDraft.plain("雪\nSecond line")
        try check(source.kind == .text && source.text == "雪\nSecond line")
        let link = try SharedDraft.plain(" https://example.test/path?q=one%20two#anchor ")
        try check(link.kind == .link && link.text == "https://example.test/path?q=one%20two#anchor")
        let inert = try SharedDraft.plain("Read this text. vey://new")
        try check(inert.kind == .text)
        for item in [
            "file:///tmp/name.txt", "vey://new", "javascript:void(0)", "data:text/plain,body",
            "https://", "https://person" + "@example.test/", "https://a.example:70000/",
        ] {
            try await reject(.invalidLink) { _ = try SharedDraft.link(item) }
        }
        try await reject(.empty) { _ = try SharedDraft.plain(" \n\t") }
        try await reject(.tooLarge) { _ = try SharedDraft.plain(String(repeating: "文", count: 44_000)) }
        try await reject(.invalidFile) { _ = try SharedDraft.plain("before\0after") }
        let sourceDraft = boundary()
        let added = try DraftChange.make(
            item: source, edit: "Edited", asText: false, replace: false,
            reviewed: sourceDraft, current: sourceDraft, available: true)
        try check(added.text == "Existing\n\nEdited" && added.addition == .preserve)
        for changed in [
            boundary("Changed"), boundary(id: "other"), boundary(file: "new-file"),
            boundary(mode: "image"), boundary(ticket: "new"), boundary(privateMode: true),
        ] {
            try await reject(.changed) {
                _ = try DraftChange.make(
                    item: source, edit: "Edited", asText: false, replace: false,
                    reviewed: sourceDraft, current: changed, available: true)
            }
        }
        try await reject(.changed) {
            _ = try DraftChange.make(
                item: source, edit: "Edited", asText: false, replace: false,
                reviewed: sourceDraft, current: sourceDraft, available: false)
        }
        let full = boundary(String(repeating: "a", count: 199_999))
        try await reject(.tooLarge) {
            _ = try DraftChange.make(
                item: link, edit: "x", asText: true, replace: false,
                reviewed: full, current: full, available: true)
        }
        let doc = SharedDraft(kind: .document, name: "memo.txt", text: "Hello", image: nil, mime: nil)
        try await reject(.replaceRequired) {
            _ = try DraftChange.make(
                item: doc, edit: doc.text, asText: false, replace: false,
                reviewed: sourceDraft, current: sourceDraft, available: true)
        }
        let replaced = try DraftChange.make(
            item: doc, edit: "Edited", asText: false, replace: true,
            reviewed: sourceDraft, current: sourceDraft, available: true)
        try check(
            replaced.text == sourceDraft.draft
                && replaced.addition == .document(name: "memo.txt", text: "Edited"))
        let appended = try DraftChange.make(
            item: doc, edit: "Edited", asText: true, replace: false,
            reviewed: sourceDraft, current: sourceDraft, available: true)
        try check(appended.text == "Existing\n\nEdited" && appended.addition == .preserve)
        let unsupported = SharedDraft(
            kind: .document, name: "blocked.VeyTransfer", text: "Blocked",
            image: nil, mime: nil)
        try await reject(.deviceTransfer) {
            _ = try DraftChange.make(
                item: unsupported, edit: "x", asText: true, replace: true,
                reviewed: sourceDraft, current: sourceDraft, available: true)
        }
    }

    @MainActor static func queue() async throws {
        let queue = DraftInbox()
        let primary = UUID()
        let secondary = UUID()
        let slow = DelayedReader()
        let first = try queue.read { try await slow.read() }
        try queue.receiveText("Second")
        try check(queue.nextID == nil && queue.claim(primary) == nil)
        while !(await slow.ready) { await Task.yield() }
        await slow.complete()
        await first.value
        guard let pending = queue.claim(primary), case .ready(let item) = pending.value else {
            throw Failure(description: "No item after load")
        }
        try check(item.text == "First")
        try check(queue.claim(secondary) == nil)
        try check(!queue.consume(pending.id, by: secondary))
        queue.release(secondary)
        try check(queue.owner == primary)
        queue.release(primary)
        try check(queue.claim(secondary)?.id == pending.id)
        try check(queue.consume(pending.id, by: secondary))
        try check(!queue.consume(pending.id, by: secondary))
        let next = queue.claim(primary)!
        guard case .ready(let second) = next.value else { throw Failure(description: "Out of order") }
        try check(second.text == "Second")
        try check(queue.consume(next.id, by: primary))
        let cancel = DelayedReader()
        let work = try queue.read { try await cancel.read() }
        while !(await cancel.ready) { await Task.yield() }
        queue.discardWaiting(queue.items[0].id)
        try queue.receiveText("Retained")
        await cancel.complete()
        await work.value
        try check(queue.items.count == 1)
        for _ in 1..<DraftInbox.maximumCount { try queue.receiveText("Another") }
        do {
            try queue.receiveText("Overflow")
            throw Failure(description: "Expected capacity limit")
        } catch IntakeIssue.busy {}
        try check(queue.overflow && queue.items.count == DraftInbox.maximumCount)
        queue.clearOverflow()
        while let head = queue.items.first { queue.discardWaiting(head.id) }
        let bytes = Data(repeating: 0, count: DraftInbox.retainedLimit)
        try queue.offer(SharedDraft(kind: .image, name: "one.png", text: "", image: bytes, mime: "image/png"))
        do {
            try queue.receiveText("Too much")
            throw Failure(description: "Expected retained limit")
        } catch IntakeIssue.busy {}
        queue.discardWaiting(queue.items[0].id)
        queue.openFile(URL(fileURLWithPath: "/never-open/test.VEYTRANSFER"))
        if case .error(.deviceTransfer) = queue.items.first?.value {
        } else {
            throw Failure(description: "Device transfer must be filtered before file access")
        }
    }

    static func files(_ root: URL) async throws {
        let item = { (name: String) in root.appendingPathComponent(name) }
        for (name, token) in [
            ("notes.md", "雪と風"), ("samples.csv", "Kyoto"), ("wide.txt", "月亮"),
            ("memo.docx", "Orchid"), ("sheet.xlsx", "京都"), ("slides.pptx", "Second"),
        ] {
            let read = try await SharedFileReader.read(SharedFileLease(item(name)))
            try check(read.kind == .document && read.name == name && read.text.contains(token))
            try check(read.text == (try await DocumentReader.read(item(name))))
        }
        let long = try await SharedFileReader.read(SharedFileLease(item("long.txt")))
        try check(long.text.utf8.count <= 48 * 1024 && long.text.hasSuffix("[…]"))
        for name in [
            "empty.txt", "link.txt", "unknown.txt", "large.pdf", "badcrc.docx", "external.xlsx",
            "payload.exe", "binary.txt", "entity.docx", "page.html",
        ] {
            try await reject { _ = try await SharedFileReader.read(SharedFileLease(item(name))) }
        }
        try await reject(.invalidFile) { _ = try SharedFileLease(URL(string: "file://other.example/o.txt")!) }
        try await reject(.invalidFile) { _ = try SharedFileLease(URL(string: "https://example.test/o.txt")!) }
        try await reject(.invalidFile) { _ = try SharedFileReader.fileName("x\u{202E}etouq.txt") }
        try await reject(.deviceTransfer) { _ = try SharedFileReader.fileName("One.VEYTransfer ") }
        let wrapped = "Read this first\n\u{FEFF}" + TransferMarker.header + ".." + String(repeating: "a", count: 48)
        try await reject(.deviceTransfer) { _ = try SharedDraft.plain(wrapped) }
        try check(!TransferMarker.contains("How do I use .veytransfer files?"))
        do {
            _ = try await DocumentReader.preview(Data(wrapped.utf8), fileExtension: "txt")
            throw Failure(description: "A renamed transfer entered the text reader")
        } catch VeyFault.invalidFile {}
        try await reject(.deviceTransfer) { _ = try SharedDraft.link("https://example.test/one.veytransfer") }
        try await reject(.deviceTransfer) { _ = try SharedDraft.plain("file:///tmp/one.VeyTransfer") }
        let intentBytes = IntentFile(data: Data("Shortcuts text".utf8), filename: "take.txt", type: .plainText)
        let intent = try await SharedFileReader.read(intentBytes)
        try check(intent.text == "Shortcuts text")
        let disguised = IntentFile(fileURL: item("masked.veytransfer"), filename: "safe.txt", type: .plainText)
        try await reject(.deviceTransfer) { _ = try await SharedFileReader.read(disguised) }
        let fake = IntentFile(data: Data("hidden".utf8), filename: "blocked.veytransfer", type: .plainText)
        try await reject(.deviceTransfer) { _ = try await SharedFileReader.read(fake) }
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let photo = try await SharedFileReader.project(png, label: "picture.png")
        try check(photo.kind == .image && photo.image != nil && photo.text.isEmpty)
        try MediaBytes.validateImage(photo.image!)
        let draft = boundary("Prompt", file: nil)
        let change = try DraftChange.make(
            item: photo, edit: "", asText: false, replace: false,
            reviewed: draft, current: draft, available: true)
        if case .image(_, let bytes, _) = change.addition {
            try check(bytes == photo.image)
        } else {
            throw Failure(description: "Image missing")
        }
        try check(change.text == "Prompt")
        try await reject { _ = try await SharedFileReader.project(Data("bad".utf8), label: "bad.png") }
    }

    @MainActor static func actions() async throws {
        let inbox = DraftInbox.shared
        let link = DraftLinkIntent()
        link.link = URL(string: "https://example.test/shared?q=sample")!
        _ = try await link.perform()
        let file = DraftFileIntent()
        file.file = IntentFile(data: Data("Hello".utf8), filename: "local.txt", type: .plainText)
        _ = try await file.perform()
        try check(inbox.items.count == 2)
        guard case .ready(let first) = inbox.items[0].value, case .ready(let second) = inbox.items[1].value
        else {
            throw Failure(description: "Expected two staged actions")
        }
        try check(first.kind == .link && second.kind == .document)
        let provider = NSItemProvider(object: NSString(string: "A single selection"))
        let drop = DraftDrop([provider])
        try check(drop != nil && DraftDrop([provider, provider]) == nil)
        let projected = try await drop!.load()
        try check(projected.kind == .text && projected.text == "A single selection")
        let fileProvider = NSItemProvider(object: NSURL(fileURLWithPath: "/never-open/test.txt"))
        try check(DraftDrop([fileProvider]) == nil)
    }

    static func main() async {
        do {
            try await content()
            try await queue()
            try await files(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
            try await actions()
            print(
                "Incoming drafts, ordering, privacy, local projection, intents and transfer exclusions passed.")
        } catch let error as Failure {
            print(error.description)
            exit(1)
        } catch {
            print("Unexpected test error of type \(type(of: error))")
            exit(1)
        }
    }
}

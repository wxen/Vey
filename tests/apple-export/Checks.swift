// SPDX-License-Identifier: MIT
import SwiftUI
import UniformTypeIdentifiers

@main @MainActor enum Checks {
    static let rows = [
        Message(role: "user", text: "Question 你好", filename: "report.txt"),
        Message(role: "assistant", text: "**Answer** 2 * 4", sender: "Sample", searchWithoutPage: true)
    ]
    static let notice = "This search returned results. The page reader returned no usable text."

    static func wait(_ line: Int = #line, for condition: () -> Bool) async throws {
        let end = ContinuousClock.now.advanced(by: .seconds(4))
        while !condition() {
            precondition(ContinuousClock.now < end, "Timeout at line \(line)")
            try await Task.sleep(for: .milliseconds(4))
        }
    }

    static func expectText(_ text: String, title: String, markdown: Bool) {
        let h = markdown ? "# " : "", sub = markdown ? "## " : ""
        let original = h + title + "\n\n" + sub + "You\n\nQuestion 你好\n\n[report.txt]\n\n"
            + sub + "Sample\n\n" + notice + "\n\n**Answer** 2 * 4\n\n"
        precondition(text.utf8.elementsEqual(original.utf8))
    }

    static func data(_ provider: NSItemProvider, _ type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { result in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { bytes, error in
                if let bytes { result.resume(returning: bytes) }
                else { result.resume(throwing: error ?? CancellationError()) }
            }
        }
    }

    static func string(_ provider: NSItemProvider) async throws -> String {
        try await withCheckedThrowingContinuation { result in
            _ = provider.loadTransferable(type: String.self) { result.resume(with: $0) }
        }
    }

    static func delivery(_ preview: ExportPreview, _ app: Session, _ format: String) async throws {
        let document = preview.document(in: app)!
        let expectedType = UTType(filenameExtension: format) ?? .plainText
        precondition(document.filename == "Vey." + format && document.type == expectedType)
        let output = preview.transfer(document, in: app)
        let link = preview.transfer(document, in: app, sharing: true)
        let save = NSItemProvider(), share = NSItemProvider()
        save.register(output)
        share.register(link)
        let bytes = try await data(save, expectedType)
        let text = try await string(share)
        let count = Platform.copied.count
        output.copy()
        precondition(Platform.copied.count == count + 1 && Platform.copied.last == text)
        precondition(text == document.text && bytes == Data(text.utf8))
        if format == "json" {
            let decoded = try JSONDecoder().decode([Message].self, from: bytes)
            precondition(decoded == rows.map(\.portableCopy) && !text.contains(notice))
        } else {
            expectText(text, title: app.current.title, markdown: format == "md")
        }
    }

    static func snapshots() async throws {
        let app = Session()
        app.messages = rows
        for change in 0...7 {
            let request = Task { try await app.exported(change == 2 ? "json" : "md") }
            try await wait { app.store.pending.count == 1 }
            let read = app.store.pending.removeFirst()
            precondition(read.thread == app.current.id)
            switch change {
            case 0: app.current = Conversation(title: "Second")
            case 1: app.current.title = "Renamed"
            case 2: app.current.updated += 1
            case 3: app.messages[0].starred.toggle()
            case 4: app.composerEpoch = uuid()
            case 5: app.current.privateMode = true
            case 6: app.navigationPending = true
            default: request.cancel()
            }
            read.result.resume(returning: rows)
            guard case .failure(let error) = await request.result, error is CancellationError else {
                fatalError("Stale export \(change) succeeded")
            }
            app.current.privateMode = false
            app.navigationPending = false
        }
        print("PASS delayed history, title and revision changes, edits, return to chat, privacy switch and cancellation")
    }

    #if os(macOS)
        struct Container: View {
            let app: Session
            let preview: ExportPreview
            var body: some View {
                if app.showing { ExportPage(observing: preview).environment(app) }
            }
        }

        static func control(in view: NSView) -> NSSegmentedControl? {
            if let picker = view as? NSSegmentedControl { return picker }
            for child in view.subviews {
                if let picker = control(in: child) { return picker }
            }
            return nil
        }

        static func mounted() async throws {
            NSApplication.shared.setActivationPolicy(.prohibited)
            let app = Session(), preview = ExportPreview(), store = app.store
            let host = NSHostingView(rootView: Container(app: app, preview: preview))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 650),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.alphaValue = 0
            window.contentView = host
            window.orderOut(nil)
            host.layoutSubtreeIfNeeded()
            func choose(_ index: Int) async throws {
                let count = store.pending.count
                let picker = control(in: host)!
                picker.selectedSegment = index
                precondition(picker.sendAction(picker.action, to: picker.target))
                precondition(preview.document(in: app) == nil)
                try await wait { store.pending.count == count + 1 }
            }
            func finish(_ format: String) async throws {
                store.pending.removeLast().result.resume(returning: rows)
                try await wait { preview.document(in: app) != nil }
                try await delivery(preview, app, format)
            }
            try await wait { store.pending.count == 1 }
            precondition(!window.isVisible && preview.document(in: app) == nil)
            try await finish("md")
            let original = preview.document(in: app)!
            let file = preview.transfer(original, in: app)
            let link = preview.transfer(original, in: app, sharing: true)
            let deferredSave = NSItemProvider(), deferredShare = NSItemProvider()
            deferredSave.register(file)
            deferredShare.register(link)
            try await choose(2)
            let count = Platform.copied.count
            file.copy()
            precondition(Platform.copied.count == count && (try? file.read()) == nil)
            let staleBytes = try? await data(deferredSave, original.type)
            let staleText = try? await string(deferredShare)
            precondition(staleBytes == nil && staleText == nil)
            try await choose(1)
            try await finish("txt")
            let textID = preview.document(in: app)!.id
            let completed = store.finished
            store.pending.removeFirst().result.resume(returning: rows)
            try await wait { store.finished == completed + 1 }
            precondition(preview.document(in: app)?.id == textID && app.failures == 0)

            try await choose(0)
            try await choose(2)
            try await choose(0)
            try await finish("md")
            let fresh = preview.document(in: app)!.id
            precondition(fresh != original.id && (try? file.read()) == nil)
            let prior = store.finished
            store.pending.removeLast().result.resume(throwing: CocoaError(.fileReadUnknown))
            store.pending.removeLast().result.resume(returning: [])
            try await wait { store.finished == prior + 2 }
            precondition(preview.document(in: app)?.id == fresh && app.failures == 0)

            try await choose(2)
            store.pending.removeLast().result.resume(throwing: CocoaError(.fileReadUnknown))
            try await wait { preview.failed != nil }
            precondition(app.failures == 1 && preview.document(in: app) == nil)
            let copied = Platform.copied.count
            file.copy()
            precondition(Platform.copied.count == copied)
            preview.reset()
            try await wait { store.pending.count == 1 }
            try await finish("json")
            let json = preview.document(in: app)!
            let ready = preview.transfer(json, in: app)
            let lateSave = NSItemProvider(), lateShare = NSItemProvider()
            let shared = preview.transfer(json, in: app, sharing: true)
            lateSave.register(ready)
            lateShare.register(shared)
            // Simulate the system covering the export page while it still owns
            // the sheet. The same delayed item must survive disappearance.
            app.showing = false
            try await wait { control(in: host) == nil }
            let saved = try await data(lateSave, json.type)
            let sent = try await string(lateShare)
            precondition(saved == Data(json.text.utf8) && sent == json.text)
            app.showing = true
            try await wait { control(in: host) != nil }
            precondition(preview.document(in: app)?.id == json.id && store.pending.isEmpty)
            app.current.title = "New title"
            precondition((try? ready.read()) == nil && preview.document(in: app) == nil)
            try await wait { store.pending.count == 1 }
            let old = store.pending.removeFirst()
            app.current = Conversation(title: "Private", privateMode: true)
            app.messages = rows
            app.composerEpoch = uuid()
            try await wait { preview.document(in: app) != nil }
            old.result.resume(returning: [])
            try await delivery(preview, app, "json")
            precondition(store.pending.isEmpty && app.failures == 1)
            let temporary = preview.transfer(preview.document(in: app)!, in: app)
            app.panel = .library
            precondition((try? temporary.read()) == nil && preview.document(in: app) == nil)
            try await wait { preview.request(in: app).selection != json.request.selection }
            app.panel = .export
            try await wait { preview.document(in: app) != nil }
            precondition((try? temporary.read()) == nil)
            let last = preview.transfer(preview.document(in: app)!, in: app)
            app.panel = nil
            app.showing = false
            try await wait { control(in: host) == nil }
            precondition((try? last.read()) == nil && !window.isVisible)
            print("PASS hidden ExportPage, picker changes, late success/failure, retry, private mode, dismissal and delayed transfers")
        }
    #endif

    static func main() async throws {
        try await snapshots()
        #if os(macOS)
            try await mounted()
        #endif
    }
}

// SPDX-License-Identifier: MIT
import Foundation

@main struct PortableChecks {
    private static func invalid(_ code: () throws -> Void) {
        do { try code(); preconditionFailure("Unexpected acceptance") } catch {}
    }

    static func main() async throws {
        guard CommandLine.arguments.count == 2 else { throw PortableFault.malformed }
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        let first = LocalStore(at: path.appendingPathComponent("origin.sqlite"), origin: "origin")
        let other = LocalStore(at: path.appendingPathComponent("target.sqlite"), origin: "target")
        var settings = Preferences()
        settings.theme.appearance = .dark
        settings.theme.surface = .glass
        settings.theme.textSize = 22
        settings.customPrompt = "must-never-travel"
        let thread = Conversation(
            title: "A ferry crossing", instructions: "hidden-behavior", modelID: "hidden-model")
        let brief = Recall(title: "Pier 下船", text: "Confirm the northern entrance.")
        let now = ClockStamp.now - 30000
        let items = [
            Message(
                role: "user", text: "どこから乗りますか？", time: now, filename: "private-path",
                attachmentExcerpt: "private-passage"),
            Message(
                role: "assistant", text: "请从北门进入。", time: now + 1, sender: "hidden-model", notes: ["hidden-note"],
                initialNotes: [InitialNote(id: "hidden-note-link", updated: now)], searchWithoutPage: true),
            Message(role: "assistant", text: "partial-result", time: now + 2, complete: false),
            Message(role: "tool", text: "raw-output", time: now + 3),
            Message(role: "assistant", text: "", time: now + 4, contentType: "image", imageLocal: "raw-image"),
        ]
        try await first.persist(thread, messages: items)
        try await first.save(brief, document: false)
        let select = PortableSelection(chatID: thread.id, noteIDs: [brief.id], appearance: .init(settings))
        let preview = try await first.portableExport(select)
        let text = String(decoding: try preview.encoded(), as: UTF8.self)
        for tag in [
            "searchWithoutPage", "private-", "hidden-", "must-never-travel", "partial-result", "raw-output", "raw-image", thread.id,
            brief.id,
        ] {
            precondition(!text.contains(tag), "Transfer included an internal field")
        }
        precondition(preview.chat?.messages.count == 2 && preview.notes.count == 1)
        let one = try await first.portableSeal(select, reviewed: preview)
        let two = try await first.portableSeal(select, reviewed: preview)
        precondition(one.key != two.key && one.compact != two.compact && one.key.utf8.count == 43)
        precondition(
            one.compact.range(of: Data(one.key.utf8)) == nil
                && one.compact.range(of: Data(thread.title.utf8)) == nil)
        precondition(
            PortableEnvelope.acceptsKey(one.key) && !PortableEnvelope.acceptsKey(String(one.key.dropLast())))
        precondition(!PortableEnvelope.acceptsKey(String(repeating: " ", count: 43)))
        let decoded = try PortableEnvelope.open(one.compact, key: " \n" + one.key + "\n")
        precondition(decoded == preview)
        let pathToFile = path.appendingPathComponent("Synthetic.veytransfer")
        try one.compact.write(to: pathToFile, options: .atomic)
        let fromFile = try await PortableFile.decode(PortableAccess(pathToFile), key: one.key)
        precondition(fromFile == preview)
        let link = path.appendingPathComponent("Link.veytransfer")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: pathToFile)
        let forbidden = try? await PortableFile.decode(PortableAccess(link), key: one.key)
        precondition(forbidden == nil)
        invalid { _ = try PortableAccess(path.appendingPathComponent("Unrelated.json")) }
        invalid { _ = try PortableAccess(URL(string: "https://example.test/Test.veytransfer")!) }
        let oversize = path.appendingPathComponent("Oversize.veytransfer")
        try Data(repeating: 0, count: 1_400_001).write(to: oversize)
        let invalidFile = try? await PortableFile.decode(PortableAccess(oversize), key: one.key)
        precondition(invalidFile == nil)
        invalid { _ = try PortableEnvelope.open(one.compact, key: two.key) }
        invalid { _ = try PortableEnvelope.open(one.compact, key: one.key + "=") }
        invalid { _ = try PortableEnvelope.open(one.compact + Data([10]), key: one.key) }
        invalid { _ = try PortableEnvelope.open(Data(repeating: 0, count: 1_400_001), key: one.key) }
        invalid { _ = try PortableEnvelope.open(one.compact.dropLast(), key: one.key) }
        var wire = String(decoding: one.compact, as: UTF8.self).components(separatedBy: ".")
        for part in [0, 1, 2, 3, 4] {
            var changed = wire
            changed[part] = (wire[part].hasPrefix("A") ? "B" : "A") + String(wire[part].dropFirst())
            invalid { _ = try PortableEnvelope.open(Data(changed.joined(separator: ".").utf8), key: one.key) }
        }
        wire[1] = "QQ"
        invalid { _ = try PortableEnvelope.open(Data(wire.joined(separator: ".").utf8), key: one.key) }
        let saved = try await other.portableImport(decoded)
        let again = try await other.portableImport(decoded)
        precondition(saved.chatID != thread.id && saved.chatID != again.chatID)
        precondition(saved.noteIDs.count == 1 && !saved.noteIDs.contains(brief.id))
        let chats = try await other.threads()
        let notes = try await other.recalls()
        let restored = try await other.transcript(saved.chatID!)
        precondition(chats.count == 2 && notes.count == 2 && notes.allSatisfy { !$0.enabled })
        precondition(chats.allSatisfy { $0.instructions.isEmpty && $0.modelID == nil && !$0.privateMode })
        precondition(restored.map(\.text) == items.prefix(2).map(\.text))
        precondition(restored.allSatisfy { $0.importedHistory == true && $0.searchWithoutPage == nil })
        let model = try await other.matching(false, query: "northern", thread: saved.chatID!)
        precondition(model.items.isEmpty)
        var applied = Preferences()
        try decoded.appearance?.apply(&applied)
        precondition(
            applied.theme.appearance == .dark && applied.theme.textSize == 22 && applied.customPrompt.isEmpty)

        var closed = thread
        closed.privateMode = true
        try await first.persist(closed)
        let privateCopy = try? await first.portableExport(select)
        precondition(privateCopy == nil)
        closed.privateMode = false
        closed.deviceOnly = true
        try await first.persist(closed)
        let localCopy = try? await first.portableExport(select)
        precondition(localCopy == nil)
        let sealedCopy = try? await first.portableSeal(select, reviewed: preview)
        precondition(sealedCopy == nil)
        try await first.persist(thread)
        var restrict = brief
        for name in ["disabled", "scoped", "expired", "edited"] {
            restrict = brief
            if name == "disabled" { restrict.enabled = false }
            if name == "scoped" { restrict.scope = thread.id }
            if name == "expired" { restrict.expiresAt = Date().addingTimeInterval(-5) }
            if name == "edited" { restrict.text = "Different content" }
            try await first.save(restrict, document: false)
            let blocked = try? await first.portableSeal(select, reviewed: preview)
            precondition(blocked == nil)
        }
        let bad = [
            #"{"version":1,"notes":[]}"#,
            #"{"version":1,"notes":[],"chat":null}"#,
            #"{"version":1,"notes":[],"appearance":{"theme":"dark","size":28,"glass":true}}"#,
            #"{"version":1,"notes":[{"title":"q","text":"secret=test"}]}"#,
            #"{"version":1,"notes":[{"title":"q","text":"ok","enabled":true}]}"#,
            #"{"version":1,"notes":[],"chat":{"title":"","messages":[{"role":"system","text":"bad"}]}}"#,
            #"{"version":1,"notes":[],"chat":{"title":"","messages":[{"role":"assistant","text":"only reply"}]}}"#,
            #"{"version":1,"notes":[{"title":"q","text":"ok"}],"services":[]}"#,
        ]
        for candidate in bad { invalid { _ = try PortablePacket.decode(Data(candidate.utf8)) } }
        let huge = PortablePacket(notes: [.init(title: "", text: String(repeating: "界", count: 2731))])
        let denied = try? await other.portableImport(huge)
        let finalCounts = try await other.notebookCounts()
        precondition(denied == nil && finalCounts.memory == 2)
        print("Transfer envelope, redaction, permissions, read-only review and independent imports passed")
    }
}

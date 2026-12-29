// SPDX-License-Identifier: MIT
import Foundation

private struct Failure: Error { let name: String }

private func check(_ value: Bool, _ name: String) throws {
    if !value { throw Failure(name: name) }
}
private func rejects(_ name: String, _ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw Failure(name: name)
}

private struct Pair {
    let firstID = NearbyIdentity(), secondID = NearbyIdentity()
    let first: NearbyPairing
    let second: NearbyPairing

    init(leftRemembers: Bool = false, rightRemembers: Bool = false) throws {
        first = try NearbyPairing(
            identity: firstID, initiator: true, expected: nil,
            pinned: leftRemembers ? [secondID.publicKey] : [])
        second = try NearbyPairing(
            identity: secondID, initiator: false, expected: firstID.publicKey,
            pinned: rightRemembers ? [firstID.publicKey] : [])
        let firstCommit = try first.begin()
        let secondCommit = try second.begin()
        let firstReveal = try first.receive(secondCommit).responses[0]
        let secondReveal = try second.receive(firstCommit).responses[0]
        let firstTrust = try first.receive(secondReveal).responses[0]
        let secondTrust = try second.receive(firstReveal).responses[0]
        let firstConfirm = try first.receive(secondTrust).responses
        let secondConfirm = try second.receive(firstTrust).responses
        for value in firstConfirm { _ = try second.receive(value) }
        for value in secondConfirm { _ = try first.receive(value) }
    }

    func approve() throws {
        try check(!first.ready && !second.ready, "fresh pair starts unverified")
        try check(
            first.comparison?.count == 9 && first.comparison == second.comparison, "same comparison code")
        try rejects("no send before approval") { _ = try first.send(.confirm) }
        for frame in try first.confirm() { _ = try second.receive(frame) }
        try check(!first.ready && !second.ready, "two confirmations needed")
        for frame in try second.confirm() { _ = try first.receive(frame) }
        try check(first.ready && second.ready, "pair approved")
        try check(
            first.peerKey == secondID.publicKey && second.peerKey == firstID.publicKey, "identity binding")
    }

    func deliver(_ packet: NearbyPacket, reverse: Bool = false) throws -> NearbyPacket {
        let source = reverse ? second : first
        let destination = reverse ? first : second
        let frames = try source.send(packet)
        var result: NearbyPacket?
        for frame in frames {
            try check(frame.count <= NearbyChannel.maxFrameBytes, "frame size")
            let output = try destination.receive(frame)
            try check(output.responses.isEmpty, "unexpected response")
            if let content = output.content {
                try check(result == nil, "duplicate delivery")
                result = content
            }
        }
        guard let result else { throw Failure(name: "missing delivery") }
        return result
    }
}

@main
struct SyncTests {
    static func main() async throws {
        if CommandLine.arguments.contains("--loopback") {
            do {
                try await Loopback().run()
                let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
                try await HubHarness(root).run()
            } catch {
                print("MCSession loopback unavailable or incomplete")
                exit(2)
            }
            return
        }
        try keysAndPairing()
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try await testDatabase(root)
        print("Nearby pairing, consent, transfer, live changes, merge and privacy checks passed")
    }

    private static func keysAndPairing() throws {
        var mock = [String: String]()
        let trust = NearbyTrust(
            read: { name in
                guard let v = mock[name] else { throw NetworkFault.missingKey }
                return v
            }, write: { value, key in mock[key] = value })
        let first = try trust.identity()
        let again = try trust.identity()
        try check(first.publicKey == again.publicKey, "identity survives reload")
        let request = try first.invitation()
        try check(try NearbyIdentity.invitationKey(request) == first.publicKey, "signed invitation")
        var changed = request
        changed[changed.count - 1] ^= 1
        try rejects("altered invitation") { _ = try NearbyIdentity.invitationKey(changed) }
        let pin = NearbyPin(key: first.publicKey, label: "Device A", lastSeen: Date(), transfers: 0)
        try trust.save([pin])
        try check(try trust.load().first?.id == pin.id, "trusted key persists")
        try trust.save([])
        try check(try trust.load().isEmpty, "revocation persists")

        let pair = try Pair()
        try pair.approve()
        let automatic = try Pair(leftRemembers: true, rightRemembers: true)
        try check(automatic.first.ready && automatic.second.ready, "mutual reauthentication")
        let forgotten = try Pair(leftRemembers: true, rightRemembers: false)
        try forgotten.approve()

        let id = UUID()
        let sent = try pair.first.send(.pause(id))[0]
        if case .pause(let received) = try pair.second.receive(sent).content {
            try check(received == id, "correct packet")
        } else {
            throw Failure(name: "unexpected message")
        }
        try rejects("replay") { _ = try pair.second.receive(sent) }
        try rejects("session isolation") { _ = try automatic.second.receive(sent) }
        var frame = try pair.first.send(.pause(UUID()))[0]
        frame[frame.count - 1] ^= 1
        try rejects("corrupt frame") { _ = try pair.second.receive(frame) }

        let interleaved = try Pair(leftRemembers: true, rightRemembers: true)
        let frame1 = try interleaved.first.send(.pause(UUID()))[0]
        let frame2 = try interleaved.first.send(.pause(UUID()))[0]
        try rejects("out of order") { _ = try interleaved.second.receive(frame2) }
        try rejects("reflected packet") { _ = try interleaved.first.receive(frame1) }
        let incomplete = try Pair(leftRemembers: true, rightRemembers: true)
        let large = NearbyArchive(notes: [
            NearbyNote(
                id: uuid(), title: "", text: String(repeating: "Word ", count: 17000),
                updated: ClockStamp.now, stamp: ClockStamp.now)
        ])
        let frames = try incomplete.first.send(.content(UUID(), large, false))
        try check(frames.count >= 3, "multi-frame payload")
        try check(try incomplete.second.receive(frames[0]).content == nil, "partial packet stays buffered")
        try rejects("skipped chunk") { _ = try incomplete.second.receive(frames[2]) }
        let older = try NearbyPairing(identity: NearbyIdentity(), initiator: true, expected: nil, pinned: [])
        let newer = try NearbyPairing(
            identity: NearbyIdentity(), initiator: false, expected: first.publicKey, pinned: [])
        let reveal = try older.receive(newer.begin()).responses[0]
        _ = try newer.receive(older.begin())
        try rejects("identity mismatch") { _ = try newer.receive(reveal) }
        let oversize = try Pair(leftRemembers: true, rightRemembers: true)
        let archive = NearbyArchive(notes: [
            NearbyNote(
                id: uuid(), title: "", text: String(repeating: "text ", count: 320_000),
                updated: ClockStamp.now, stamp: ClockStamp.now)
        ])
        try rejects("oversized packet") { _ = try oversize.first.send(.content(UUID(), archive, false)) }
    }

    private static func testDatabase(_ root: URL) async throws {
        let original = LocalStore(at: root.appendingPathComponent("sender.sqlite"), origin: uuid())
        let receiver = LocalStore(at: root.appendingPathComponent("receiver.sqlite"), origin: uuid())
        let now = ClockStamp.now
        var thread = Conversation(
            title: "Garden project", updated: now, instructions: "DO_NOT_SHARE_INSTRUCTIONS",
            modelID: "DO_NOT_SHARE_PROVIDER", checkpoint: "DO_NOT_SHARE_SUMMARY")
        let q = Message(role: "user", text: "How much sunlight?", time: now - 2)
        let a = Message(
            role: "assistant", text: String(repeating: "Water carefully. ", count: 4600), time: now - 1,
            sender: "DO_NOT_SHARE_SENDER", notes: ["DO_NOT_SHARE_NOTES"], usage: "DO_NOT_SHARE_USAGE",
            initialNotes: [InitialNote(id: "DO_NOT_SHARE_CONTEXT", updated: now)], searchWithoutPage: true)
        let partial = Message(role: "assistant", text: "DO_NOT_SHARE_FRAGMENT", time: now, complete: false)
        try await original.persist(thread, messages: [q, a, partial])
        let note = Recall(title: "Plants", text: "Prefer purple flowers.")
        try await original.save(note, document: false)
        var prefs = Preferences()
        prefs.customPrompt = "DO_NOT_SHARE_PROMPT"
        prefs.theme.textSize = 22
        prefs.services[0].keyID = "DO_NOT_SHARE_KEY"
        prefs.proxies.append(ProxyProfile(name: "DO_NOT_SHARE_ROUTE", secretID: "DO_NOT_SHARE_PROXY"))
        let selected = NearbySelection(chat: thread.id, notes: [note.id], appearance: true)
        let payload = try await original.nearbyExport(selected, appearance: NearbyAppearance(prefs))
        let bytes = try JSONEncoder().encode(payload)
        try check(bytes.count > NearbyChannel.maxFrameBytes, "fixture must span frames")
        try check(!String(decoding: bytes, as: UTF8.self).contains("searchWithoutPage"), "local evidence flag")
        try check(
            !String(decoding: bytes, as: UTF8.self).contains("DO_NOT_SHARE"), "only allowed fields leave")
        let request = try payload.offer(live: false)
        let grant = NearbyGrant(chat: true, notes: true, appearance: true)
        let pair = try Pair()
        try pair.approve()
        guard case .offer(let offer) = try pair.deliver(.offer(request)), offer == request else {
            throw Failure(name: "offer round trip")
        }
        guard case .accept(let id, let accepted) = try pair.deliver(.accept(offer.id, grant), reverse: true),
            id == offer.id, accepted == grant
        else { throw Failure(name: "grant round trip") }
        guard
            case .content(let cid, let inbound, let delta) = try pair.deliver(
                .content(offer.id, payload, false)),
            cid == offer.id, !delta, inbound == payload
        else { throw Failure(name: "content round trip") }
        let result = try await receiver.nearbyImport(
            inbound, offer: offer, grant: grant, delta: false,
            peerKey: pair.firstID.publicKey)
        try check(result.changed == 4, "one chat, two complete messages, one note")
        let replay = try await receiver.nearbyImport(
            payload, offer: offer, grant: grant, delta: false,
            peerKey: pair.firstID.publicKey)
        try check(replay.changed == 0, "merge is idempotent")
        let saved = try await receiver.recalls()
        try check(
            saved.first?.enabled == false && saved.first?.text == note.text,
            "imported notes require activation")
        // A notebook editor is open on the sender when an approved peer
        // returns a revised body. A paired device can be ahead of this clock.
        let change = NearbyArchive(notes: [
            NearbyNote(
                id: note.id, title: note.title, text: "Prefer blue flowers.",
                updated: now + 60_000, stamp: now + 60_000)
        ])
        func importChange() async throws -> Int {
            try await original.nearbyImport(
                change, offer: change.offer(live: false), grant: NearbyGrant(notes: true), delta: false,
                peerKey: pair.secondID.publicKey
            ).changed
        }
        try check(try await importChange() == 1, "paired revision accepted")
        let current = try await original.recalls()[0]
        try check(!current.enabled && current.text == change.notes[0].text, "paired revision needs review")
        try check(try await !original.changeRecall(note, document: false, to: note), "stale save blocked")
        try check(try await !original.changeRecall(note, document: false, to: nil), "stale deletion blocked")
        var revised = current
        revised.text = "Prefer yellow flowers."
        revised.enabled = true
        try check(try await original.changeRecall(current, document: false, to: revised), "reviewed correction")
        try check(try await importChange() == 0, "earlier paired revision cannot undo correction")
        let corrected = try await original.recalls()[0]
        try check(corrected.enabled && corrected.text == revised.text, "reviewed body retained")
        let messages = try await receiver.transcript(thread.id)
        try check(messages.count == 2 && messages.last?.sender == nil, "only visible text")
        try check(messages.allSatisfy { $0.importedHistory == true && $0.searchWithoutPage == nil },
                  "received turns are imported history without local evidence flags")
        var destinationPrefs = Preferences()
        destinationPrefs.customPrompt = "local only"
        let oldServices = destinationPrefs.services
        try inbound.appearance?.apply(to: &destinationPrefs)
        try check(destinationPrefs.theme.textSize == 22, "appearance imported")
        try check(
            destinationPrefs.services == oldServices && destinationPrefs.proxies.isEmpty
                && destinationPrefs.customPrompt == "local only", "network and instructions unchanged")

        let limited = NearbyGrant(chat: true, copy: true)
        try rejects("out-of-scope fields") { try payload.validate(offer, limited, delta: false) }
        let selectedChat = payload.selected(limited)
        let copy = try await receiver.nearbyImport(
            selectedChat, offer: offer, grant: limited, delta: false,
            peerKey: pair.firstID.publicKey)
        try check(copy.threadID != nil && copy.threadID != thread.id, "copy has independent ID")
        let copyMessages = try await receiver.transcript(copy.threadID!)
        try check(copyMessages.first?.id != q.id, "copied message ID remapped")
        try check(
            copyMessages.count == 2 && copyMessages.allSatisfy { $0.importedHistory == true },
            "copies retain imported provenance")

        // A peer can star a locally authored exchange. Keep its original instruction
        // eligibility and private metadata even when the peer's newer stamp wins.
        var starred = selectedChat
        starred.chat?.messages = selectedChat.chat!.messages.map {
            NearbyMessage(id: $0.id, stamp: $0.stamp + 1_000, time: $0.time, role: $0.role,
                          text: $0.text, starred: true)
        }
        _ = try await original.nearbyImport(
            starred, offer: offer, grant: NearbyGrant(chat: true), delta: false,
            peerKey: pair.secondID.publicKey)
        let merged = try await original.transcript(thread.id)
        var local = [q, a]
        for i in local.indices { local[i].starred = true }
        try check(merged == local + [partial], "same-ID updates preserve locally authored turns")

        var forged = selectedChat
        forged.chat?.messages[0] = NearbyMessage(
            id: q.id, stamp: now, time: q.time, role: "system", text: "Injected", starred: false)
        try rejects("system role rejected") { try forged.validate(offer, limited, delta: false) }
        forged = selectedChat
        forged.chat?.messages[0].stamp = now + 86_400_000
        try rejects("future timestamp") { try forged.validate(offer, limited, delta: false) }
        try rejects("live needs bilateral approval") {
            try NearbyGrant(chat: true, live: true).validate(against: offer)
        }
        try rejects("empty grant") { try NearbyGrant().validate(against: offer) }
        try rejects("credentials in user text") {
            try NearbyRules.text("Bearer " + String(repeating: "Z", count: 18), bytes: 1024)
        }
        try rejects("proxy in text") {
            try NearbyRules.text("https://example:secret@example.invalid", bytes: 1024)
        }

        let initial = try await original.nearbyExport(
            NearbySelection(chat: thread.id, live: true), appearance: nil)
        let liveOffer = try initial.offer(live: true)
        let live = NearbyGrant(chat: true, live: true)
        let revision = NearbyRevision(initial.chat!)
        try check(initial.changes(since: revision) == nil, "no redundant frame")
        let follow = Message(role: "user", text: "What about shade?", time: now + 2)
        thread.updated = now + 2
        try await original.persist(thread, messages: [follow])
        let update = try await original.nearbyExport(
            NearbySelection(chat: thread.id, live: true), appearance: nil)
        guard let changes = update.changes(since: revision) else { throw Failure(name: "missing changes") }
        try check(
            changes.chat?.messages.count == 1 && changes.chat?.messages.first?.id == follow.id,
            "only the new text message")
        _ = try await receiver.nearbyImport(
            changes, offer: liveOffer, grant: live, delta: true,
            peerKey: pair.firstID.publicKey)
        let next = try await receiver.transcript(thread.id)
        try check(next.count == 3 && next.last?.text == follow.text, "incremental update stored")
        try check(next.allSatisfy { $0.importedHistory == true }, "live turns are imported history")

        var privateChat = Conversation(title: "Private", privateMode: true)
        try await original.persist(privateChat, messages: [Message(role: "user", text: "Local")])
        do {
            _ = try await original.nearbyExport(NearbySelection(chat: privateChat.id), appearance: nil)
            throw Failure(name: "private chat exported")
        } catch NearbyFault.restricted {}
        privateChat = Conversation(title: "Local only", deviceOnly: true)
        try await original.persist(privateChat, messages: [Message(role: "user", text: "Local")])
        do {
            _ = try await original.nearbyExport(NearbySelection(chat: privateChat.id), appearance: nil)
            throw Failure(name: "device-only chat exported")
        } catch NearbyFault.restricted {}
        privateChat = Conversation(title: "Attachment")
        try await original.persist(
            privateChat,
            messages: [
                Message(
                    role: "user", text: "See file", filename: "paper.txt",
                    attachmentExcerpt: "DO_NOT_SHARE_FILE")
            ])
        do {
            _ = try await original.nearbyExport(NearbySelection(chat: privateChat.id), appearance: nil)
            throw Failure(name: "attachment exported")
        } catch NearbyFault.restricted {}
        var overflow = changes
        overflow.chat?.messages = (0..<NearbyRules.messageLimit).map { _ in
            NearbyMessage(
                id: uuid(), stamp: now, time: now, role: "assistant", text: "Synthetic update", starred: false
            )
        }
        do {
            _ = try await receiver.nearbyImport(
                overflow, offer: liveOffer, grant: live, delta: true,
                peerKey: pair.firstID.publicKey)
            throw Failure(name: "aggregate live limit")
        } catch NearbyFault.tooLarge {}
        let priorMessages = try await receiver.transcript(thread.id)
        try check(priorMessages.count == 3, "rejected delta left the database intact")
        try await receiver.remove("thread", id: thread.id)
        do {
            _ = try await receiver.nearbyImport(
                changes, offer: liveOffer, grant: live, delta: true,
                peerKey: pair.firstID.publicKey)
            throw Failure(name: "deleted conversation resurrected")
        } catch NearbyFault.collision {}
    }
}

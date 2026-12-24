// SPDX-License-Identifier: MIT
import Foundation
@preconcurrency import MultipeerConnectivity

/// Run the observable hub, SQLite storage and real MCSession callbacks against
/// synthetic files and two in-memory credential stores. No Bonjour discovery.
@MainActor
struct HubHarness {
    private let aliceStore: NearbyTrust
    private let bobStore: NearbyTrust
    private let alice: NearbyHub
    private let bob: NearbyHub
    private let source: Session
    private let target: Session

    init(_ root: URL) {
        func temporaryTrust() -> NearbyTrust {
            var records = [String: String]()
            return NearbyTrust(
                read: { account in
                    guard let value = records[account] else { throw NetworkFault.missingKey }
                    return value
                }, write: { value, account in records[account] = value })
        }
        let a = temporaryTrust()
        let b = temporaryTrust()
        aliceStore = a
        bobStore = b
        alice = NearbyHub(trust: a)
        bob = NearbyHub(trust: b)
        source = Session(LocalStore(at: root.appendingPathComponent("demo-a.sqlite"), origin: uuid()))
        target = Session(LocalStore(at: root.appendingPathComponent("demo-b.sqlite"), origin: uuid()))
    }

    private func until(_ step: String, _ condition: () -> Bool) async throws {
        for _ in 0..<250 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        print("Timed out at", step)
        throw NearbyFault.incomplete
    }

    private func connect() async throws {
        let a = try alice.prepare(source)
        let b = try bob.prepare(target)
        let hint = try NearbyIdentity.invitationKey(aliceStore.identity().invitation())
        try alice.selectPeer(b.local, initiating: true, invitedBy: nil)
        try bob.selectPeer(a.local, initiating: false, invitedBy: hint)
        let ad = try await a.session.nearbyConnectionData(forPeer: b.local)
        let bd = try await b.session.nearbyConnectionData(forPeer: a.local)
        a.session.connectPeer(b.local, withNearbyConnectionData: bd)
        b.session.connectPeer(a.local, withNearbyConnectionData: ad)
    }

    func run() async throws {
        defer {
            alice.stop()
            bob.stop()
        }
        var chat = Conversation(title: "Only approved text")
        let word = Message(role: "user", text: "A synthetic message.")
        try await source.store.persist(chat, messages: [word])
        try await connect()
        try await until("manual approval") { alice.comparison != nil && bob.comparison != nil }
        guard alice.comparison == bob.comparison else { throw NearbyFault.untrusted }
        alice.confirm()
        guard !alice.verified && !bob.verified else { throw NearbyFault.untrusted }
        bob.confirm()
        try await until("paired") { alice.verified && bob.verified }

        alice.offer(NearbySelection(chat: chat.id))
        try await until("offer") { bob.reviewing != nil }
        let empty = try await target.store.threads()
        guard empty.isEmpty else { throw NearbyFault.restricted }
        bob.stopReceiving()
        try await until("declined") { alice.outgoing == nil && !alice.busy }

        alice.offer(NearbySelection(chat: chat.id, live: true))
        try await until("live offer") { bob.reviewing?.live == true }
        bob.accept(NearbyGrant(chat: true, live: true))
        try await until("initial receipt") { alice.sendingLive && bob.receivingLive }
        guard try await target.store.transcript(chat.id).count == 1 else { throw NearbyFault.incomplete }
        target.current = target.conversations.first!
        let reply = Message(role: "assistant", text: "First reply", time: word.time + 1000)
        chat.updated = reply.time
        try await source.store.persist(chat, messages: [reply])
        try await until("incremental delivery") { target.messages.last?.id == reply.id }
        guard target.messages.count == 2 else { throw NearbyFault.incomplete }

        alice.stop()
        try await until("disconnect") { !bob.active && !bob.receivingLive }
        try await connect()
        try await until("trusted reconnect") { alice.verified && bob.verified }
        guard !alice.sendingLive, !bob.receivingLive, bob.incoming == nil else {
            throw NearbyFault.restricted
        }
        let later = Message(role: "user", text: "Unshared after reconnect", time: reply.time + 1)
        try await source.store.persist(chat, messages: [later])
        try await Task.sleep(nanoseconds: 700_000_000)
        guard try await target.store.transcript(chat.id).count == 2 else { throw NearbyFault.restricted }
        guard let pin = bob.known.first else { throw NearbyFault.incomplete }
        bob.rename(pin, as: "Desk")
        guard try bobStore.load().first?.label == "Desk" else { throw NearbyFault.incomplete }
        bob.forget(pin)
        try await until("revocation") { !alice.active && !bob.active }
        try await connect()
        try await until("new verification required") { alice.comparison != nil && bob.comparison != nil }
        guard !alice.verified, !bob.verified else { throw NearbyFault.untrusted }
        print("Foreground hub approval, transfer, live update, disconnect, reconnect and revocation passed")
    }
}

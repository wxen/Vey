// SPDX-License-Identifier: MIT
import Foundation
@preconcurrency import MultipeerConnectivity
import Observation

#if os(iOS)
    import UIKit
#endif

/// A foreground, one-peer session. Pairing survives in the Keychain. Sharing
/// grants, selected IDs and in-flight data end when this link is closed.
@Observable @MainActor
final class NearbyHub {
    static let shared = NearbyHub()
    private(set) var active = false
    private(set) var verified = false
    private(set) var localName = ""
    private(set) var peers: [MCPeerID] = []
    private(set) var known: [NearbyPin] = []
    private(set) var selectedPeer: MCPeerID?
    private(set) var invitationName: String?
    private(set) var comparison: String?
    private(set) var status = ""
    private(set) var issue = ""
    private(set) var peerID = ""
    private(set) var changed: Int?
    private(set) var busy = false
    private(set) var incoming: NearbyOffer?
    private(set) var outgoing: NearbyOffer?
    private(set) var receivingLive = false
    private(set) var sendingLive = false
    @ObservationIgnored private let trust: NearbyTrust
    @ObservationIgnored private weak var session: Session?
    @ObservationIgnored private var identity: NearbyIdentity?
    @ObservationIgnored private var radio: NearbyRadio?
    @ObservationIgnored private var invite: ((Bool, MCSession?) -> Void)?
    @ObservationIgnored private var expected: Data?
    @ObservationIgnored private var initiator = false
    @ObservationIgnored private var pairing: NearbyPairing?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var inputTimeout: Task<Void, Never>?
    @ObservationIgnored private var outputTimeout: Task<Void, Never>?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var sendingTask: Task<Void, Never>?
    @ObservationIgnored private var receivingTask: Task<Void, Never>?
    private var incomingGrant: NearbyGrant?
    @ObservationIgnored private var outgoingGrant: NearbyGrant?
    @ObservationIgnored private var contents: NearbyArchive?
    @ObservationIgnored private var revision: NearbyRevision?
    @ObservationIgnored private var waitingReceipt = false
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var incomingStarted = false
    @ObservationIgnored private var retired = Set<UUID>()

    init(trust: NearbyTrust = NearbyTrust()) { self.trust = trust }

    static func friendly(_ peer: MCPeerID) -> String {
        let safe = peer.displayName.filter {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "-")
        }
        return safe.isEmpty ? "Vey" : String(safe.prefix(48))
    }

    func loadPins() {
        do { known = try trust.load() } catch {
            known = []
            issue = L("Could not read trusted devices.")
        }
    }

    func start(_ session: Session) {
        guard !active else { return }
        do { try prepare(session).discover() } catch {
            stop()
            issue = L("Could not read trusted devices.")
        }
    }

    /// Set up a new foreground session. Discovery can use Bonjour or an
    /// in-process exchange of connection data, with identical authentication.
    func prepare(_ session: Session) throws -> NearbyRadio {
        guard !active else { throw NearbyFault.outOfOrder }
        issue = ""
        changed = nil
        let local = try trust.identity()
        known = try trust.load()
        identity = local
        self.session = session
        #if os(macOS)
            let family = "Mac"
        #else
            let family = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
        localName = "Vey \(family)-" + String(UUID().uuidString.prefix(5))
        let link = NearbyRadio(name: localName) { [weak self] radio, event in
            self?.handle(radio, event)
        }
        radio = link
        active = true
        status = L("Looking for nearby devices")
        observeStore()
        return link
    }

    func selectPeer(_ peer: MCPeerID, initiating: Bool, invitedBy: Data?) throws {
        guard active, selectedPeer == nil, peer != radio?.local,
            initiating || invitedBy?.count == 32
        else { throw NearbyFault.outOfOrder }
        selectedPeer = peer
        expected = invitedBy
        initiator = initiating
    }

    private func observeStore() {
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: Notification.Name("vey.localStoreChanged"),
                object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.localChange() }
            })
        #if os(iOS)
            observers.append(
                center.addObserver(
                    forName: UIApplication.didEnterBackgroundNotification,
                    object: nil, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in self?.stop() }
                })
        #endif
    }

    func stop() {
        let handler = invite
        invite = nil
        handler?(false, nil)
        timeout?.cancel()
        timeout = nil
        resetIncoming()
        resetOutgoing()
        retired.removeAll()
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers = []
        radio?.stop()
        radio = nil
        pairing = nil
        identity = nil
        session = nil
        active = false
        verified = false
        issue = ""
        peers = []
        selectedPeer = nil
        expected = nil
        invitationName = nil
        comparison = nil
        peerID = ""
        localName = ""
        status = ""
        busy = false
        changed = nil
    }

    func rename(_ pin: NearbyPin, as name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 60,
            !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
            let index = known.firstIndex(where: { $0.key == pin.key })
        else {
            issue = L("Choose a shorter device name.")
            return
        }
        var next = known
        next[index].label = value
        do {
            try trust.save(next)
            known = next
            issue = ""
        } catch { issue = L("Could not update trusted devices.") }
    }

    func forget(_ pin: NearbyPin) {
        do {
            let next = known.filter { $0.key != pin.key }
            try trust.save(next)
            known = next
            if active { stop() }
            status = L("Device removed. A new code will be required.")
        } catch { issue = L("Could not update trusted devices.") }
    }

    private func arm(_ seconds: UInt64) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            self?.disconnect(L("The pairing request expired."))
        }
    }

    private func disconnect(_ reason: String) {
        stop()
        issue = reason
    }

    func connect(_ peer: MCPeerID) {
        guard let radio, let identity, selectedPeer == nil, peers.contains(peer) else { return }
        do {
            let context = try identity.invitation()
            try selectPeer(peer, initiating: true, invitedBy: nil)
            status = L("Waiting for the other device")
            radio.invite(peer, context: context)
            arm(40)
        } catch { disconnect(L("Pairing could not start.")) }
    }

    func answerInvitation(_ accept: Bool) {
        guard let invite, let radio else { return }
        self.invite = nil
        invitationName = nil
        if accept {
            status = L("Checking the connection")
            invite(true, radio.session)
            arm(40)
        } else {
            invite(false, nil)
            timeout?.cancel()
            selectedPeer = nil
            expected = nil
            status = L("Looking for nearby devices")
        }
    }

    private func handle(_ sender: NearbyRadio, _ event: NearbyRadio.Event) {
        guard let radio, radio === sender else {
            if case .request(_, _, let reply) = event { reply(false, nil) }
            return
        }
        do {
            switch event {
            case .found(let peer):
                if !peers.contains(peer), peers.count < 32 { peers.append(peer) }
            case .lost(let peer):
                peers.removeAll { $0 == peer }
            case .request(let peer, let context, let callback):
                guard selectedPeer == nil, let hint = try? NearbyIdentity.invitationKey(context),
                    hint != identity?.publicKey
                else {
                    callback(false, nil)
                    return
                }
                try selectPeer(peer, initiating: false, invitedBy: hint)
                invite = callback
                if known.contains(where: { $0.key == hint }) {
                    answerInvitation(true)
                } else {
                    invitationName = Self.friendly(peer)
                    status = L("Connection request")
                    arm(30)
                }
            case .state(let peer, let state):
                guard peer == selectedPeer else {
                    if state == .connected { throw NearbyFault.untrusted }
                    return
                }
                if state == .notConnected {
                    disconnect(L("Device disconnected."))
                    return
                }
                if state == .connected {
                    guard pairing == nil, let identity else { throw NearbyFault.untrusted }
                    radio.hide()
                    peers = []
                    let setup = try NearbyPairing(
                        identity: identity, initiator: initiator, expected: expected,
                        pinned: Set(known.map(\.key)))
                    pairing = setup
                    status = L("Checking the connection")
                    try radio.send(setup.begin(), to: peer)
                    arm(90)
                }
            case .packet(let peer, let frame):
                guard peer == selectedPeer, let pairing else { throw NearbyFault.untrusted }
                let result = try pairing.receive(frame)
                for packet in result.responses { try radio.send(packet, to: peer) }
                try advancePairing()
                if let content = result.content { try receive(content) }
            case .failed: disconnect(L("Nearby access failed. Check Local Network permissions."))
            }
        } catch { disconnect(L("The connection could not be verified.")) }
    }

    func confirm() {
        guard let pairing, let selectedPeer, let radio else { return }
        do {
            for packet in try pairing.confirm() { try radio.send(packet, to: selectedPeer) }
            try advancePairing()
        } catch { disconnect(L("The connection could not be verified.")) }
    }

    private func advancePairing() throws {
        guard let pairing, let selectedPeer, !verified else { return }
        comparison = pairing.comparison
        if comparison != nil {
            status = L("Compare the code on both devices")
        } else if pairing.locallyConfirmed {
            status = L("Waiting for the other device")
        }
        guard pairing.ready, let key = pairing.peerKey else { return }
        var next = known.filter { $0.key != key }
        var pin =
            known.first(where: { $0.key == key })
            ?? NearbyPin(key: key, label: Self.friendly(selectedPeer), lastSeen: Date(), transfers: 0)
        pin.lastSeen = Date()
        next.insert(pin, at: 0)
        if next.count > 32 {
            disconnect(L("Forget an old device before pairing another."))
            return
        }
        try trust.save(next)
        known = next
        timeout?.cancel()
        peerID = pin.shortID
        verified = true
        status = L("Verified connection")
    }

    private func recordTransfer() {
        guard let key = pairing?.peerKey, let i = known.firstIndex(where: { $0.key == key }) else { return }
        known[i].transfers += 1
        known[i].lastSeen = Date()
        do { try trust.save(known) } catch { issue = L("Could not update trusted devices.") }
    }

    private func transmit(_ packet: NearbyPacket) throws {
        guard verified, let pairing, let radio, let selectedPeer else { throw NearbyFault.untrusted }
        for frame in try pairing.send(packet) { try radio.send(frame, to: selectedPeer) }
    }

    private func expireOutput() {
        outputTimeout?.cancel()
        outputTimeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 90_000_000_000) } catch { return }
            self?.stopSending()
            self?.issue = L("The transfer expired.")
        }
    }

    private func expireInput() {
        inputTimeout?.cancel()
        inputTimeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 90_000_000_000) } catch { return }
            self?.stopReceiving()
            self?.issue = L("The transfer expired.")
        }
    }

    private func retire(_ id: UUID?) {
        if let id {
            if retired.count >= 64 { retired.removeAll() }
            retired.insert(id)
        }
    }

    private func resetOutgoing() {
        retire(outgoing?.id)
        liveTask?.cancel()
        liveTask = nil
        sendingTask?.cancel()
        sendingTask = nil
        outputTimeout?.cancel()
        outputTimeout = nil
        sendingLive = false
        waitingReceipt = false
        outgoing = nil
        outgoingGrant = nil
        contents = nil
        revision = nil
        dirty = false
        busy = false
    }

    private func resetIncoming() {
        retire(incoming?.id)
        receivingTask?.cancel()
        receivingTask = nil
        inputTimeout?.cancel()
        inputTimeout = nil
        receivingLive = false
        incomingStarted = false
        incomingGrant = nil
        incoming = nil
    }

    func stopSending() {
        if let outgoing { try? transmit(.pause(outgoing.id)) }
        resetOutgoing()
        status = L("Sharing stopped")
    }

    func stopReceiving() {
        if let incoming { try? transmit(.decline(incoming.id)) }
        resetIncoming()
        status = L("Sharing stopped")
    }

    var reviewing: NearbyOffer? { incomingGrant == nil ? incoming : nil }

    func offer(_ selection: NearbySelection) {
        guard let session, verified, !busy, outgoing == nil, !selection.empty else { return }
        issue = ""
        busy = true
        changed = nil
        let settings = selection.appearance ? NearbyAppearance(session.prefs) : nil
        sendingTask = Task { [weak self] in
            do {
                let snapshot = try await session.store.nearbyExport(selection, appearance: settings)
                try Task.checkCancellation()
                guard let self else { return }
                let proposed = try snapshot.offer(live: selection.live)
                self.contents = snapshot
                self.outgoing = proposed
                self.busy = false
                self.status = L("Waiting for the other device")
                try self.transmit(.offer(proposed))
                self.expireOutput()
            } catch is CancellationError { return } catch {
                self?.resetOutgoing()
                self?.report(error)
            }
        }
    }

    func accept(_ grant: NearbyGrant) {
        guard let incoming, incomingGrant == nil else { return }
        do {
            try grant.validate(against: incoming)
            incomingGrant = grant
            issue = ""
            changed = nil
            try transmit(.accept(incoming.id, grant))
            expireInput()
            status = L("Receiving selected items")
        } catch { disconnect(L("The connection could not be verified.")) }
    }

    private func receive(_ packet: NearbyPacket) throws {
        switch packet {
        case .trust, .confirm: throw NearbyFault.outOfOrder
        case .offer(let proposal):
            try proposal.validate()
            guard incoming == nil, !retired.contains(proposal.id), proposal.id != outgoing?.id else {
                try transmit(.decline(proposal.id))
                return
            }
            incoming = proposal
            status = L("Review incoming items")
            expireInput()
        case .accept(let id, let grant):
            if retired.contains(id) { return }
            guard outgoing?.id == id, let outgoing, let contents, outgoingGrant == nil else {
                throw NearbyFault.outOfOrder
            }
            try grant.validate(against: outgoing)
            let snapshot = contents.selected(grant)
            try snapshot.validate(outgoing, grant, delta: false)
            outgoingGrant = grant
            waitingReceipt = true
            status = L("Sending selected items")
            try transmit(.content(id, snapshot, false))
            revision = snapshot.chat.map(NearbyRevision.init)
            self.contents = nil
            expireOutput()
        case .content(let id, let snapshot, let delta):
            if retired.contains(id) { return }
            guard incoming?.id == id, let incoming, let incomingGrant,
                receivingTask == nil, delta == incomingStarted, !delta || receivingLive,
                let session, let key = pairing?.peerKey
            else { throw NearbyFault.outOfOrder }
            inputTimeout?.cancel()
            importSnapshot(
                snapshot, id: id, proposal: incoming, grant: incomingGrant, delta: delta, session: session,
                key: key)
        case .receipt(let id, let count):
            if retired.contains(id) { return }
            guard outgoing?.id == id, waitingReceipt, (0...1024).contains(count) else {
                throw NearbyFault.outOfOrder
            }
            outputTimeout?.cancel()
            waitingReceipt = false
            if !sendingLive { recordTransfer() }
            changed = count
            if outgoingGrant?.live == true {
                let initial = !sendingLive
                sendingLive = true
                status = L("Live updates are on")
                if initial || dirty { localChange() }
            } else {
                status = L("Transfer complete")
                resetOutgoing()
            }
        case .decline(let id):
            if outgoing?.id == id {
                resetOutgoing()
                status = L("Sharing stopped")
            }
        case .pause(let id):
            if incoming?.id == id {
                resetIncoming()
                status = L("Sharing stopped")
            }
        }
    }

    private func importSnapshot(
        _ snapshot: NearbyArchive, id: UUID, proposal: NearbyOffer,
        grant: NearbyGrant, delta: Bool, session: Session, key: Data
    ) {
        receivingTask = Task { [weak self] in
            do {
                let result = try await session.store.nearbyImport(
                    snapshot, offer: proposal, grant: grant,
                    delta: delta, peerKey: key)
                try Task.checkCancellation()
                guard let self, self.incoming?.id == id else { return }
                if let settings = snapshot.appearance {
                    var prefs = session.prefs
                    try settings.apply(to: &prefs)
                    try session.update(prefs)
                }
                await session.refresh()
                if let thread = result.threadID, !session.running, !session.current.privateMode,
                    session.current.id == thread,
                    let entry = session.conversations.first(where: { $0.id == thread })
                {
                    let page = try await session.store.timeline(
                        thread, limit: max(80, min(500, session.messages.count + 20)))
                    if session.current.id == thread, !session.running, !session.current.privateMode {
                        session.current = entry
                        session.messages = page.page
                        session.hasOlder = page.more
                    }
                }
                try Task.checkCancellation()
                guard self.incoming?.id == id else { return }
                let count = result.changed + (snapshot.appearance == nil ? 0 : 1)
                try self.transmit(.receipt(id, count))
                if !delta { self.recordTransfer() }
                self.changed = count
                self.receivingTask = nil
                if grant.live {
                    self.receivingLive = true
                    self.incomingStarted = true
                    self.status = L("Live updates are on")
                } else {
                    self.status = L("Transfer complete")
                    self.resetIncoming()
                }
            } catch is CancellationError { return } catch {
                self?.stopReceiving()
                self?.report(error)
            }
        }
    }

    /// Coalesce a burst of durable writes. Only newly written message IDs and
    /// stamps for the approved chat are eligible for a live update.
    private func localChange() {
        guard sendingLive, let outgoing, let chat = outgoing.chat, let session else { return }
        dirty = true
        if waitingReceipt { return }
        liveTask?.cancel()
        liveTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 500_000_000)
                let snapshot = try await session.store.nearbyExport(
                    NearbySelection(chat: chat, live: true),
                    appearance: nil)
                try Task.checkCancellation()
                guard let self, self.outgoing?.id == outgoing.id, self.sendingLive else { return }
                self.dirty = false
                guard let delta = snapshot.changes(since: self.revision) else { return }
                self.waitingReceipt = true
                try self.transmit(.content(outgoing.id, delta, true))
                self.revision = snapshot.chat.map(NearbyRevision.init)
                self.expireOutput()
            } catch is CancellationError { return } catch {
                self?.stopSending()
                self?.report(error)
            }
        }
    }

    private func report(_ error: Error) {
        switch error as? NearbyFault {
        case .tooLarge: issue = L("Choose a smaller text chat or fewer notes.")
        case .restricted:
            issue = L("This selection contains attachments, restricted data or possible credentials.")
        case .collision: issue = L("Local data conflicts with this transfer. Import a copy instead.")
        case .stopped, .incomplete: issue = L("The chat is unavailable or has no complete messages.")
        default: issue = L("Transfer failed. Review the selected items and reconnect.")
        }
    }
}

// SPDX-License-Identifier: MIT
import Foundation
@preconcurrency import MultipeerConnectivity

/// Delegate callbacks arrive on a framework queue. Pass immutable event snapshots
/// to the main actor before touching any observable state.
final class NearbyRadio: NSObject, @unchecked Sendable {
    static let serviceType = "vey-nearby"

    enum Event: @unchecked Sendable {
        case found(MCPeerID)
        case lost(MCPeerID)
        case request(MCPeerID, Data?, (Bool, MCSession?) -> Void)
        case state(MCPeerID, MCSessionState)
        case packet(MCPeerID, Data)
        case failed
    }

    let local: MCPeerID
    let session: MCSession
    private let browser: MCNearbyServiceBrowser
    private let advertiser: MCNearbyServiceAdvertiser
    private let receive: @MainActor @Sendable (NearbyRadio, Event) -> Void

    init(name: String, receive: @escaping @MainActor @Sendable (NearbyRadio, Event) -> Void) {
        self.receive = receive
        let peer = MCPeerID(displayName: name)
        local = peer
        browser = MCNearbyServiceBrowser(peer: peer, serviceType: Self.serviceType)
        advertiser = MCNearbyServiceAdvertiser(
            peer: peer, discoveryInfo: ["v": "1"], serviceType: Self.serviceType)
        session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        browser.delegate = self
        advertiser.delegate = self
        session.delegate = self
    }

    @MainActor func discover() {
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
    }

    @MainActor func hide() {
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
    }

    @MainActor func invite(_ peer: MCPeerID, context: Data) {
        browser.invitePeer(peer, to: session, withContext: context, timeout: 35)
    }

    @MainActor func send(_ data: Data, to peer: MCPeerID) throws {
        guard data.count <= NearbyChannel.maxFrameBytes else { throw NearbyFault.tooLarge }
        try session.send(data, toPeers: [peer], with: .reliable)
    }

    @MainActor func stop() {
        hide()
        session.disconnect()
    }

    private func emit(_ event: Event) {
        DispatchQueue.main.async { [self] in receive(self, event) }
    }
}

extension NearbyRadio: MCNearbyServiceBrowserDelegate {
    func browser(
        _ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID,
        withDiscoveryInfo info: [String: String]?
    ) {
        if info?["v"] == "1", peerID != local { emit(.found(peerID)) }
    }
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        emit(.lost(peerID))
    }
    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        emit(.failed)
    }
}

extension NearbyRadio: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        guard context?.count == 132 else {
            invitationHandler(false, nil)
            return
        }
        emit(.request(peerID, context, invitationHandler))
    }
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        emit(.failed)
    }
}

extension NearbyRadio: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        emit(.state(peerID, state))
    }
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        if data.count <= NearbyChannel.maxFrameBytes { emit(.packet(peerID, data)) } else { emit(.failed) }
    }
    func session(
        _ session: MCSession, didReceive stream: InputStream, withName streamName: String,
        fromPeer peerID: MCPeerID
    ) { stream.close() }
    func session(
        _ session: MCSession, didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID, with progress: Progress
    ) { progress.cancel() }
    func session(
        _ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?
    ) {}
}

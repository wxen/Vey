// SPDX-License-Identifier: MIT
import Foundation
@preconcurrency import MultipeerConnectivity

/// Two ephemeral MCSession instances. Custom discovery confines connection
/// metadata to this process. The test never browses or advertises Bonjour.
@MainActor
final class Loopback {
    private let first = NearbyIdentity()
    private let second = NearbyIdentity()
    private var a: NearbyPairing!
    private var b: NearbyPairing!
    private lazy var left = NearbyRadio(name: "Vey-Test-A-\(UUID().uuidString.prefix(6))") {
        [weak self] sender, event in self?.receive(sender, event)
    }
    private lazy var right = NearbyRadio(name: "Vey-Test-B-\(UUID().uuidString.prefix(6))") {
        [weak self] sender, event in self?.receive(sender, event)
    }
    private var result: Bool?
    private var offered = false
    private let token = UUID()
    private var started = Set<String>()

    func run() async throws {
        a = try NearbyPairing(
            identity: first, initiator: true, expected: second.publicKey, pinned: [second.publicKey])
        b = try NearbyPairing(
            identity: second, initiator: false, expected: first.publicKey, pinned: [first.publicKey])
        defer {
            left.stop()
            right.stop()
        }
        let leftData = try await left.session.nearbyConnectionData(forPeer: right.local)
        let rightData = try await right.session.nearbyConnectionData(forPeer: left.local)
        left.session.connectPeer(right.local, withNearbyConnectionData: rightData)
        right.session.connectPeer(left.local, withNearbyConnectionData: leftData)
        for _ in 0..<200 {
            if let result {
                if !result { throw NearbyFault.untrusted }
                print("Encrypted MCSession loopback passed")
                return
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw NearbyFault.incomplete
    }

    private func receive(_ radio: NearbyRadio, _ event: NearbyRadio.Event) {
        let peer = radio === left ? right.local : left.local
        let pair = radio === left ? a! : b!
        do {
            switch event {
            case .state(let source, .connected) where source == peer:
                if started.insert(radio.local.displayName).inserted {
                    try radio.send(pair.begin(), to: peer)
                }
            case .packet(let source, let data) where source == peer:
                let step = try pair.receive(data)
                for frame in step.responses { try radio.send(frame, to: peer) }
                if pair.ready && radio === left && !offered {
                    offered = true
                    for frame in try pair.send(.receipt(token, 4)) { try radio.send(frame, to: peer) }
                }
                if case .receipt(let id, let value) = step.content {
                    result = radio === right && id == token && value == 4
                }
            case .failed: result = false
            default: break
            }
        } catch { result = false }
    }
}

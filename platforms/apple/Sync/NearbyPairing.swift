// SPDX-License-Identifier: MIT
import Foundation

/// A single, ordered pairing transcript for one connection. The surrounding
/// session discards this object after any authentication or framing failure.
final class NearbyPairing {
    private var exchange: NearbyHandshake?
    private var channel: NearbyChannel?
    private let expected: Data?
    private let pinned: Set<Data>
    private var remoteKnowsUs: Bool?
    private(set) var locallyConfirmed = false
    private var remotelyConfirmed = false

    var ready: Bool { locallyConfirmed && remotelyConfirmed }
    var peerKey: Data? { channel?.peerKey }
    var comparison: String? {
        guard remoteKnowsUs != nil, !locallyConfirmed else { return nil }
        return channel?.code
    }

    init(identity: NearbyIdentity, initiator: Bool, expected: Data?, pinned: Set<Data>) throws {
        self.expected = expected
        self.pinned = pinned
        self.exchange = try NearbyHandshake(identity: identity, initiator: initiator)
    }

    func begin() throws -> Data {
        guard let exchange else { throw NearbyFault.outOfOrder }
        return exchange.commitment
    }

    private func encrypt(_ packet: NearbyPacket) throws -> [Data] {
        guard let frames = try channel?.frames(for: JSONEncoder().encode(packet)) else {
            throw NearbyFault.untrusted
        }
        return frames
    }

    func confirm() throws -> [Data] {
        guard comparison != nil else { throw NearbyFault.outOfOrder }
        locallyConfirmed = true
        return try encrypt(.confirm)
    }

    func send(_ packet: NearbyPacket) throws -> [Data] {
        guard ready else { throw NearbyFault.untrusted }
        switch packet {
        case .trust, .confirm: throw NearbyFault.outOfOrder
        default: return try encrypt(packet)
        }
    }

    func receive(_ frame: Data) throws -> (responses: [Data], content: NearbyPacket?) {
        switch frame.first {
        case 1:
            guard let reveal = try exchange?.reveal(after: frame) else { throw NearbyFault.outOfOrder }
            return ([reveal], nil)
        case 2:
            guard let value = try exchange?.finish(frame, expectedIdentity: expected) else {
                throw NearbyFault.outOfOrder
            }
            channel = value
            exchange = nil
            return (try encrypt(.trust(pinned.contains(value.peerKey))), nil)
        case 3:
            guard channel != nil else { throw NearbyFault.untrusted }
            guard let bytes = try channel?.open(frame, authorized: ready) else { return ([], nil) }
            let packet = try JSONDecoder().decode(NearbyPacket.self, from: bytes)
            switch packet {
            case .trust(let known):
                guard remoteKnowsUs == nil, let peerKey else { throw NearbyFault.outOfOrder }
                remoteKnowsUs = known
                if known && pinned.contains(peerKey) { return (try confirm(), nil) }
                return ([], nil)
            case .confirm:
                guard remoteKnowsUs != nil, !remotelyConfirmed else { throw NearbyFault.outOfOrder }
                remotelyConfirmed = true
                return ([], nil)
            default:
                guard ready else { throw NearbyFault.untrusted }
                return ([], packet)
            }
        default: throw NearbyFault.malformed
        }
    }
}

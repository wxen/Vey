// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

enum NearbyFault: Error, Equatable {
    case malformed, untrusted, outOfOrder, tooLarge, restricted, incomplete, stopped, collision
}

struct NearbyIdentity {
    private let signing: Curve25519.Signing.PrivateKey
    var publicKey: Data { signing.publicKey.rawRepresentation }
    var encoded: String { signing.rawRepresentation.base64EncodedString() }

    init() { signing = Curve25519.Signing.PrivateKey() }
    init(encoded: String) throws {
        guard let bytes = Data(base64Encoded: encoded), bytes.count == 32 else { throw NearbyFault.malformed }
        signing = try Curve25519.Signing.PrivateKey(rawRepresentation: bytes)
    }

    // The invitation advertises no chat metadata. Its signature is just a discovery hint.
    // Long-term trust is checked again after fresh proof of key ownership.
    func invitation() throws -> Data {
        let token = publicKey + Data(UUID().uuidString.utf8)
        return token + (try sign(Data("Vey invitation v1".utf8) + token))
    }

    static func invitationKey(_ data: Data?) throws -> Data {
        guard let data, data.count == 32 + 36 + 64 else { throw NearbyFault.malformed }
        let key = Data(data.prefix(32))
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key)
        guard
            publicKey.isValidSignature(
                data.suffix(64),
                for: Data("Vey invitation v1".utf8) + data.prefix(68))
        else { throw NearbyFault.untrusted }
        return key
    }

    fileprivate func sign(_ token: Data) throws -> Data { try signing.signature(for: token) }

    static func fingerprint(_ key: Data) -> String {
        SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined()
    }
}

/// One instance per connection. Exchange commitments before exposing the signed
/// ephemeral keys. Do not transfer any application content until both devices agree.
struct NearbyHandshake {
    private let initiator: Bool
    private let identity: Data
    private let ephemeral: Curve25519.KeyAgreement.PrivateKey
    private let localReveal: Data
    private let localCommit: Data
    private var otherCommit: Data?
    private var complete = false

    init(identity: NearbyIdentity, initiator: Bool) throws {
        self.initiator = initiator
        self.identity = identity.publicKey
        ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let keys = identity.publicKey + ephemeral.publicKey.rawRepresentation
        localReveal = keys + (try identity.sign(Self.signedBytes(keys, initiator)))
        localCommit = Data(SHA256.hash(data: localReveal))
    }

    private static func signedBytes(_ keys: Data, _ initiator: Bool) -> Data {
        Data("Vey nearby v1 · ephemeral".utf8) + Data([initiator ? 1 : 0]) + keys
    }

    var commitment: Data { Data([1]) + localCommit }

    mutating func reveal(after frame: Data) throws -> Data {
        guard !complete, otherCommit == nil, frame.first == 1, frame.count == 33 else {
            throw NearbyFault.outOfOrder
        }
        otherCommit = Data(frame.dropFirst())
        return Data([2]) + localReveal
    }

    mutating func finish(_ frame: Data, expectedIdentity: Data?) throws -> NearbyChannel {
        guard !complete, let otherCommit, frame.first == 2, frame.count == 129 else {
            throw NearbyFault.outOfOrder
        }
        let reveal = Data(frame.dropFirst())
        let remote = Data(reveal.prefix(32))
        guard otherCommit == Data(SHA256.hash(data: reveal)), remote != identity,
            expectedIdentity == nil || expectedIdentity == remote
        else { throw NearbyFault.untrusted }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: remote)
        let proof = Self.signedBytes(Data(reveal.prefix(64)), !initiator)
        guard key.isValidSignature(reveal.suffix(64), for: proof) else { throw NearbyFault.untrusted }
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: reveal[32..<64])
        let secret = try ephemeral.sharedSecretFromKeyAgreement(with: peer)
        let transcript = initiator ? localCommit + otherCommit : otherCommit + localCommit
        complete = true
        return NearbyChannel(peerKey: remote, secret: secret, transcript: transcript, initiator: initiator)
    }
}

/// Reliable ordered data only. The per-direction counter is authenticated as
/// associated data. Any invalid frame closes the entire link in NearbyHub.
struct NearbyChannel {
    static let maximum = 1_572_864
    static let maxFrameBytes = 32_768
    private static let chunk = maxFrameBytes - 64
    let peerKey: Data
    let code: String
    private let binding: Data
    private let outgoing: SymmetricKey
    private let incoming: SymmetricKey
    private var writeIndex: UInt64 = 0
    private var readIndex: UInt64 = 0
    private var assembly = Data()
    private var expectedBytes = 0

    fileprivate init(peerKey: Data, secret: SharedSecret, transcript: Data, initiator: Bool) {
        self.peerKey = peerKey
        binding = Data(SHA256.hash(data: transcript))
        func key(_ usage: String) -> SymmetricKey {
            secret.hkdfDerivedSymmetricKey(
                using: SHA256.self, salt: transcript,
                sharedInfo: Data("Vey nearby v1 · \(usage)".utf8), outputByteCount: 32)
        }
        outgoing = key(initiator ? "send" : "reply")
        incoming = key(initiator ? "reply" : "send")
        let digits =
            key("compare").withUnsafeBytes { bytes -> UInt32 in
                bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            } % 100_000_000
        code = String(format: "%04u %04u", digits / 10_000, digits % 10_000)
    }

    private func associated(_ number: UInt64) -> Data {
        withUnsafeBytes(of: number.bigEndian) { binding + Data($0) }
    }

    mutating func frames(for data: Data) throws -> [Data] {
        guard !data.isEmpty, data.count <= Self.maximum else { throw NearbyFault.tooLarge }
        let length = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
        var frames: [Data] = []
        for start in stride(from: 0, to: data.count, by: Self.chunk) {
            guard writeIndex < UInt64.max else { throw NearbyFault.outOfOrder }
            let body = length + data.dropFirst(start).prefix(Self.chunk)
            let sealed = try AES.GCM.seal(body, using: outgoing, authenticating: associated(writeIndex))
            guard let combined = sealed.combined else { throw NearbyFault.malformed }
            frames.append(Data([3]) + combined)
            writeIndex += 1
        }
        return frames
    }

    mutating func open(_ frame: Data, authorized: Bool) throws -> Data? {
        guard frame.first == 3, frame.count <= Self.maxFrameBytes, readIndex < UInt64.max else {
            throw NearbyFault.outOfOrder
        }
        let box = try AES.GCM.SealedBox(combined: frame.dropFirst())
        let body = try AES.GCM.open(box, using: incoming, authenticating: associated(readIndex))
        guard body.count > 4 else { throw NearbyFault.malformed }
        let size = body.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard size > 0, size <= (authorized ? Self.maximum : 1024) else { throw NearbyFault.tooLarge }
        if assembly.isEmpty { expectedBytes = size }
        guard expectedBytes == size,
            body.count - 4 == min(Self.chunk, expectedBytes - assembly.count)
        else {
            throw NearbyFault.outOfOrder
        }
        assembly.append(body.dropFirst(4))
        readIndex += 1
        guard assembly.count == size else { return nil }
        let result = assembly
        assembly = Data()
        expectedBytes = 0
        return result
    }
}

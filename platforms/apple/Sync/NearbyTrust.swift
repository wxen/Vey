// SPDX-License-Identifier: MIT
import Foundation

struct NearbyPin: Codable, Sendable, Identifiable, Equatable {
    let key: Data
    var label: String
    var lastSeen: Date
    var transfers: Int
    var id: String { NearbyIdentity.fingerprint(key) }
    var shortID: String { String(id.prefix(12)).uppercased() }
}

/// Only this module reads the two dedicated Keychain accounts. Service
/// credentials, provider IDs and proxy profiles never enter the transfer format.
struct NearbyTrust {
    private let identityAccount = "nearby.signing.v1"
    private let peersAccount = "nearby.peers.v1"
    private let read: (String) throws -> String
    private let write: (String, String) throws -> Void

    init(
        read: @escaping (String) throws -> String = Vault.read,
        write: @escaping (String, String) throws -> Void = { value, key in
            _ = try Vault.write(value, as: key)
        }
    ) {
        self.read = read
        self.write = write
    }

    func identity() throws -> NearbyIdentity {
        do { return try NearbyIdentity(encoded: read(identityAccount)) } catch NetworkFault.missingKey {
            let value = NearbyIdentity()
            try write(value.encoded, identityAccount)
            return value
        }
    }

    func load() throws -> [NearbyPin] {
        do {
            let data = Data(try read(peersAccount).utf8)
            let peers = try JSONDecoder().decode([NearbyPin].self, from: data)
            guard peers.count <= 32, peers.allSatisfy({ $0.key.count == 32 && $0.label.utf8.count <= 64 })
            else { throw NearbyFault.malformed }
            return peers
        } catch NetworkFault.missingKey { return [] }
    }

    func save(_ peers: [NearbyPin]) throws {
        guard peers.count <= 32 else { throw NearbyFault.tooLarge }
        let data = try JSONEncoder().encode(peers)
        try write(String(decoding: data, as: UTF8.self), peersAccount)
    }
}

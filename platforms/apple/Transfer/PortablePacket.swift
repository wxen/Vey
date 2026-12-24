// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

enum PortableFault: Error, Equatable {
    case malformed, unsupported, empty, tooLarge, secret, openFailed, changed
}

/// The payload has no place for a model, service URL, key, raw tool call,
/// hidden state, system instruction, file attachment or durable record ID.
struct PortablePacket: Codable, Sendable, Equatable {
    struct Message: Codable, Sendable, Equatable {
        let role: String
        let text: String
    }
    struct Chat: Codable, Sendable, Equatable {
        let title: String
        let messages: [Message]
    }
    struct Note: Codable, Sendable, Equatable {
        let title: String
        let text: String
    }
    struct Appearance: Codable, Sendable, Equatable {
        let theme: String
        let glass: Bool
        let size: Int
    }
    var version = 1
    var notes: [Note] = []
    var chat: Chat?
    var appearance: Appearance?
    var empty: Bool { notes.isEmpty && chat == nil && appearance == nil }
    static let maximum = 1_048_576

    private static let sensitive = try? NSRegularExpression(
        pattern:
            #"(?i)(?:https?://[^/\s?#]+@|-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----|(?:^|[^a-z0-9])(?:sk[-_]|gh[pours]_|github_pat_|xox[baprs]-|hf_|rk_live_|AKIA|AIza|glpat-|xapp-|sk_live_|eyJ)[A-Za-z0-9_.-]{10,}|(?:^|[^a-z0-9])(?:api[-_ ]?key|password|passphrase|secret|authorization|private[-_ ]?key|(?:access|refresh|auth|bot)[-_ ]?token|token)["']?\s*[:=]\s*["']?\S+|(?:^|[^a-z0-9])(?:bearer|basic)\s+[A-Za-z0-9_+/=.-]{6,}|(?:密码|密钥|令牌|口令|金钥|パスワード|秘密鍵)\s*[=:：]\s*\S+)"#
    )

    static func canShareText(_ text: String) -> Bool {
        guard let pattern = sensitive, !text.utf8.contains(0) else { return false }
        return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil
    }

    func validate() throws {
        guard version == 1 else { throw PortableFault.unsupported }
        guard !empty else { throw PortableFault.empty }
        guard notes.count <= 64 else { throw PortableFault.tooLarge }
        var total = 0
        func check(_ text: String, _ limit: Int, optional: Bool = false) throws {
            let size = text.utf8.count
            total += size
            guard size <= limit, total <= Self.maximum else { throw PortableFault.tooLarge }
            guard (optional || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
                !text.utf8.contains(0)
            else { throw PortableFault.malformed }
            guard Self.canShareText(text) else { throw PortableFault.secret }
        }
        for note in notes {
            try check(note.title, 1024, optional: true)
            try check(note.text, 8192)
        }
        if let chat {
            try check(chat.title, 1024, optional: true)
            guard (1...500).contains(chat.messages.count),
                chat.messages.contains(where: { $0.role == "user" })
            else { throw PortableFault.malformed }
            for row in chat.messages {
                guard row.role == "user" || row.role == "assistant" else { throw PortableFault.unsupported }
                try check(row.text, 131_072)
            }
        }
        if let appearance {
            guard ["light", "dark", "system"].contains(appearance.theme),
                (14...24).contains(appearance.size)
            else { throw PortableFault.unsupported }
        }
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maximum else { throw PortableFault.tooLarge }
        return bytes
    }

    /// Count members before JSONSerialization collapses duplicate keys. The
    /// schema has no escaped free-form keys or numbers outside version and size.
    private static func memberCount(_ data: Data) throws -> Int {
        var quoted = false, escaped = false, depth = 0, objects = 0, punctuation = 0, count = 0
        let bytes = Array(data)
        var i = 0
        while i < bytes.count {
            let c = bytes[i]
            i += 1
            if quoted {
                if escaped { escaped = false } else if c == 92 { escaped = true } else if c == 34 { quoted = false }
                continue
            }
            switch c {
            case 34: quoted = true
            case 91, 123: depth += 1; objects += 1
            case 93, 125: depth -= 1
            case 58: count += 1; punctuation += 1
            case 44: punctuation += 1
            case 45, 48...57:
                let start = i - 1
                while i < bytes.count, (48...57).contains(bytes[i]) { i += 1 }
                guard i - start <= 2, let number = Int(String(decoding: bytes[start..<i], as: UTF8.self)),
                    number == 1 || (14...24).contains(number)
                else { throw PortableFault.malformed }
                if i < bytes.count, [46, 69, 101].contains(bytes[i]) { throw PortableFault.malformed }
            default: break
            }
            guard depth >= 0, depth <= 4, objects <= 570, punctuation <= 3000 else { throw PortableFault.malformed }
        }
        guard depth == 0, !quoted else { throw PortableFault.malformed }
        return count
    }

    /// JSONDecoder normally ignores unknown properties. Refuse them here, even
    /// in a nested message, before the preview or any data store can see them.
    static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maximum else { throw PortableFault.tooLarge }
        guard String(data: data, encoding: .utf8) != nil, !data.contains(0), data.first != 0xef else {
            throw PortableFault.malformed
        }
        let members = try memberCount(data)
        typealias Fields = [String: Any]
        guard let root = try JSONSerialization.jsonObject(with: data) as? Fields,
            Set(root.keys).isSubset(of: ["version", "notes", "chat", "appearance"]),
            root["version"] != nil, let notes = root["notes"] as? [Fields], notes.count <= 64,
            notes.allSatisfy({ Set($0.keys) == ["title", "text"] })
        else { throw PortableFault.malformed }
        var expected = root.count + 2 * notes.count
        if let candidate = root["chat"] {
            guard let item = candidate as? Fields, Set(item.keys) == ["title", "messages"],
                let messages = item["messages"] as? [Fields], (1...500).contains(messages.count),
                messages.allSatisfy({ Set($0.keys) == ["text", "role"] })
            else { throw PortableFault.malformed }
            expected += 2 + 2 * messages.count
        }
        if let candidate = root["appearance"] {
            expected += 3
            guard let item = candidate as? Fields, Set(item.keys) == ["theme", "size", "glass"]
            else { throw PortableFault.malformed }
        }
        guard expected == members else { throw PortableFault.malformed }
        let packet = try JSONDecoder().decode(Self.self, from: data)
        try packet.validate()
        return packet
    }
}

/// RFC 7516 compact representation with the direct A256GCM profile from RFC 7518.
/// The system implementation supplies the key, random nonce, AEAD and tag checks.
enum PortableEnvelope {
    struct Sealed: Sendable {
        let compact: Data
        let key: String
    }
    static let maximum = 1_400_000
    private static let header = TransferMarker.header

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private static func bytes(_ value: String) throws -> Data {
        let length = value.utf8.count
        guard length > 0, length % 4 != 1,
            value.utf8.allSatisfy({
                $0 == 45 || $0 == 95 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            })
        else { throw PortableFault.malformed }
        let standard = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let decoded = Data(base64Encoded: standard + String(repeating: "=", count: (4 - length % 4) % 4)),
            base64URL(decoded) == value
        else { throw PortableFault.malformed }
        return decoded
    }

    static func acceptsKey(_ input: String) -> Bool {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count == 43 else { return false }
        return (try? bytes(value).count) == 32
    }

    static func seal(_ packet: PortablePacket) throws -> Sealed {
        let plaintext = try packet.encoded()
        let key = SymmetricKey(size: .bits256)
        let encrypted = try AES.GCM.seal(plaintext, using: key, authenticating: Data(header.utf8))
        let compact = [
            header, "", base64URL(Data(encrypted.nonce)), base64URL(encrypted.ciphertext),
            base64URL(encrypted.tag),
        ].joined(separator: ".")
        guard compact.utf8.count <= maximum else { throw PortableFault.tooLarge }
        return Sealed(compact: Data(compact.utf8), key: key.withUnsafeBytes { base64URL(Data($0)) })
    }

    static func open(_ compact: Data, key: String) throws -> PortablePacket {
        guard (100...maximum).contains(compact.count) else { throw PortableFault.tooLarge }
        do {
            let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard key.utf8.count == 43, let input = String(data: compact, encoding: .ascii) else {
                throw PortableFault.malformed
            }
            let parts = input.split(separator: ".", maxSplits: 5, omittingEmptySubsequences: false)
            guard parts.count == 5, parts[0] == header, parts[1].isEmpty, parts[2].count == 16,
                parts[4].count == 22
            else { throw PortableFault.unsupported }
            let ciphertext = try bytes(String(parts[3]))
            guard ciphertext.count <= PortablePacket.maximum else { throw PortableFault.tooLarge }
            let box = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: bytes(String(parts[2]))),
                ciphertext: ciphertext, tag: bytes(String(parts[4])))
            let secret = SymmetricKey(data: try bytes(key))
            let plaintext = try AES.GCM.open(box, using: secret, authenticating: Data(header.utf8))
            return try PortablePacket.decode(plaintext)
        } catch let error as PortableFault where error == .secret || error == .tooLarge {
            throw error
        } catch {
            throw PortableFault.openFailed
        }
    }
}

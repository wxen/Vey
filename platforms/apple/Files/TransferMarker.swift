// SPDX-License-Identifier: MIT
import Foundation

/// A transfer is a dedicated import format, even inside pasted or renamed text.
/// A mention of the extension or a JSON example alone is ordinary chat content.
enum TransferMarker {
    static let header = Data(#"{"alg":"dir","enc":"A256GCM","typ":"vey-transfer+jwe"}"#.utf8)
        .base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")

    static func contains(_ text: String) -> Bool {
        guard text.utf8.count > header.utf8.count + 18 else { return false }
        return text.range(of: header + "..", options: .literal) != nil
    }
}

// SPDX-License-Identifier: MIT
// The in-memory session and vault are shared with the voice boundary suite.
enum Platform {
    static func copy(_ text: String) { fatalError("Clipboard access in a replay test") }
}

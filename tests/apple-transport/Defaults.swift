// SPDX-License-Identifier: MIT
import Foundation

/// Compile the test binary with in-memory counters. Do not access the user's preferences.
final class UserDefaults: @unchecked Sendable {
    static let standard = UserDefaults()
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func data(forKey key: String) -> Data? { lock.withLock { values[key] } }
    func string(forKey key: String) -> String? { key == "vey.locale" ? "en" : nil }
    func set(_ data: Data, forKey key: String) { lock.withLock { values[key] = data } }
    func removeObject(forKey key: String) { lock.withLock { values[key] = nil } }
}

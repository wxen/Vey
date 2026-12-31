// SPDX-License-Identifier: MIT
import Foundation

/// No user-controlled fields. Reject alternate spelling, queries, fragments,
/// credentials, ports and paths rather than decoding them into an action.
enum VeyWidgetAction: String, CaseIterable, Sendable {
    case open, new, voice, search

    #if VEY_INTERNAL
        static let scheme = "vey-internal"
        static let title = "Vey Internal"
    #else
        static let scheme = "vey"
        static let title = "Vey"
    #endif

    var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }

    init?(url: URL) {
        guard url.baseURL == nil,
            let match = Self.allCases.first(where: { $0.url.absoluteString == url.absoluteString })
        else { return nil }
        self = match
    }
}

#if os(iOS)
    import ActivityKit

    enum VeyLivePhase: String, Codable, Sendable, Hashable, CaseIterable {
        case preparing, connecting, waiting, approval, researching, tools, responding, media
        case finished, stopped, failed

        var terminal: Bool { self == .finished || self == .stopped || self == .failed }
    }

    /// Keep the lock-screen payload deliberately small. ActivityKit receives
    /// neither the local request ID nor any text, metadata or service identifier.
    struct VeyActivityAttributes: ActivityAttributes {
        struct ContentState: Codable, Hashable, Sendable {
            let phase: VeyLivePhase
        }
    }
#endif

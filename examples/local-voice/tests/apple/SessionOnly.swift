// SPDX-License-Identifier: MIT
// This file is linked only into the loopback executable, never into the app.
import Foundation
import Security

// These type names resolve inside LiveSocket only. ServiceRoute.accepts and all
// production protocol code are compiled verbatim from the current Vey checkout.
extension LiveSocket {
    typealias Wire = LoopbackWire
    typealias Traffic = MemoryTraffic
}

actor MemoryTraffic {
    static let shared = MemoryTraffic()
    private(set) var leases = 0
    private(set) var releases = 0
    private(set) var bytesOut = 0
    private(set) var bytesIn = 0
    private(set) var code = 0
    private(set) var failed = false
    @discardableResult
    func reserve(_ route: ServiceRoute) throws -> TimeInterval {
        guard leases - releases < 2, route.id == "loopback", route.proxyID == nil, route.proxyURL == nil
        else { throw NetworkFault.originMismatch }
        leases += 1
        return ProcessInfo.processInfo.systemUptime
    }
    func abandon(_ route: ServiceRoute, at ticket: TimeInterval) {
        precondition(route.id == "loopback" && leases > releases)
        leases -= 1
    }
    func release(
        _ route: ServiceRoute, code: Int, sent: Int, received: Int, start: TimeInterval,
        fallback: Bool, failed: Bool, liveSeconds: Double? = nil
    ) {
        releases += 1
        bytesOut += sent
        bytesIn += received
        self.code = code
        self.failed = fallback || failed
    }
}

// The one-shot process has exactly one permitted address, port and CA.
// The explicit server policy requires a certificate for the numeric loopback
// address. Its issuer may only be the temporary CA supplied to this process.
final class LocalTrust: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    struct Snapshot {
        var verified = 0
        var rejected = 0
        var redirects = 0
        var status = 0
        var challenges = 0
    }
    let port: Int
    let root: SecCertificate
    private let lock = NSLock()
    private var summary = Snapshot()

    init(port: Int, root: SecCertificate) {
        self.port = port
        self.root = root
    }

    private func record(_ block: (inout Snapshot) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        block(&summary)
    }

    var snapshot: Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return summary
    }

    private func evaluate(_ challenge: URLAuthenticationChallenge) -> URLCredential? {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            space.host == "127.0.0.1", space.port == port,
            challenge.previousFailureCount == 0, let trust = space.serverTrust,
            SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
            SecTrustSetAnchorCertificates(trust, [root] as CFArray) == errSecSuccess,
            SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
            SecTrustEvaluateWithError(trust, nil),
            let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
            let anchor = chain.last, chain.count >= 2, CFEqual(anchor, root)
        else { return nil }
        // Require the same hostname again under an independent explicit SSL
        // policy. The session's own policies above are never removed or weakened.
        var explicit: SecTrust?
        guard
            SecTrustCreateWithCertificates(
                chain as CFArray, SecPolicyCreateSSL(true, "127.0.0.1" as CFString), &explicit
            ) == errSecSuccess, let explicit,
            SecTrustSetNetworkFetchAllowed(explicit, false) == errSecSuccess,
            SecTrustSetAnchorCertificates(explicit, [root] as CFArray) == errSecSuccess,
            SecTrustSetAnchorCertificatesOnly(explicit, true) == errSecSuccess,
            SecTrustEvaluateWithError(explicit, nil)
        else { return nil }
        return URLCredential(trust: trust)
    }

    private func respond(
        _ challenge: URLAuthenticationChallenge,
        _ finish: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            record { $0.challenges += 1 }
            finish(.cancelAuthenticationChallenge, nil)
            return
        }
        if let credential = evaluate(challenge) {
            record { $0.verified += 1 }
            finish(.useCredential, credential)
        } else {
            record { $0.rejected += 1 }
            finish(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        respond(challenge, completionHandler)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        respond(challenge, completionHandler)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        record { $0.redirects += 1 }
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let code = (task.response as? HTTPURLResponse)?.statusCode {
            record { $0.status = code }
        }
    }

    func urlSession(
        _ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?
    ) {
        record { $0.status = (webSocketTask.response as? HTTPURLResponse)?.statusCode ?? 101 }
    }
}

enum LoopbackWire {
    static let trust: LocalTrust? = {
        let args = CommandLine.arguments
        guard args.count == 4, let port = Int(args[2]), (1024...65535).contains(port),
            let der = try? Data(contentsOf: URL(fileURLWithPath: args[3])),
            let root = SecCertificateCreateWithData(nil, der as CFData)
        else { return nil }
        return LocalTrust(port: port, root: root)
    }()

    static func session(for route: ServiceRoute) throws -> URLSession {
        guard let trust, route.baseURL == "https://127.0.0.1:\(trust.port)/v1",
            route.provider == "openai-live", route.id == "loopback",
            route.proxyID == nil, route.proxyURL == nil, !route.directOnProxyAuth
        else { throw NetworkFault.originMismatch }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.waitsForConnectivity = false
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(configuration: configuration, delegate: trust, delegateQueue: nil)
    }
}

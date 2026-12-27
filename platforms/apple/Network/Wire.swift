import CryptoKit
import Foundation
import Network

enum NetworkFault: Error, Equatable {
    case badEndpoint, invalidProxy, missingKey, originMismatch, redirect, response, overloaded, tooLarge
    case http(Int), contextLimit, insufficientBalance(Int)
}

/// One physical attempt. The zero point is a monotonic clock, never a user timestamp.
/// Transaction intervals come from the system. Missing observations stay nil.
struct WireTiming: Sendable {
    let entered = ProcessInfo.processInfo.systemUptime
    var queuedMS: Int?
    var validationMS: Int?
    var resumed: TimeInterval?
    var headers: TimeInterval?
    var firstBody: TimeInterval?
    var finished: TimeInterval?
    var pooled = false
    var transaction: Transaction?

    struct Transaction: Sendable {
        let reused: Bool
        let proxied: Bool
        let dnsMS: Int?
        let connectMS: Int?
        let tlsMS: Int?
        let uploadMS: Int?
        let waitMS: Int?
    }

    static func ms(_ start: TimeInterval, _ end: TimeInterval) -> Int {
        Int(max(0, end - start) * 1000)
    }
}

struct ServiceRoute: Sendable {
    let id: String
    let provider: String
    let model: String
    let baseURL: String
    let apiKey: String
    var voice: String = ""
    var proxyID: String?
    var proxyURL: String?
    var directOnProxyAuth = false
    var concurrency = 8
    var proxyConcurrency = 8
    var requestsPerMinute = 0
    var timeout: Double = 120
    // The opted-in main operation also has a continuous task deadline.
    var remainingTurnSeconds: Double?
    var webTrial = false
    // Only a non-private chat can opt in. Discovery, media and WebSockets remain independent.
    var poolChat = false
    // Restricted to model traffic by the caller. A match provides an
    // explanation only and never enters HTTP retry or key rotation.
    var balanceRejected: (@Sendable (Int, Data) -> Bool)?
    var onHeaders: (@Sendable () async -> Void)?
    // Only interactive iOS chat opts in. A waiting task has not been sent.
    var networkWait: (@Sendable (Bool) async -> Void)?
    var onTiming: (@Sendable (WireTiming) -> Void)?
    /// Revalidate revocable evidence after waiting for all client rate and concurrency slots.
    var beforeResume: (@Sendable () async throws -> Void)?

    func accepts(_ url: URL) -> Bool {
        guard let base = URL(string: baseURL), Wire.accepts(base),
            let a = base.host?.lowercased(), a == url.host?.lowercased(),
            url.user == nil, url.password == nil, url.fragment == nil
        else { return false }
        let scheme = url.scheme == "wss" ? "https" : url.scheme == "ws" ? "http" : url.scheme
        let port = base.scheme == "https" ? 443 : 80
        return base.scheme == scheme && (base.port ?? port) == (url.port ?? port)
    }
    func publicMirror(_ original: URLRequest, redirect: HTTPURLResponse) -> URL? {
        let expected = "https://gitee.com/wxever/vey-plugins/raw/main/index.json"
        guard provider == "catalog", id == "catalog-gitee", baseURL == expected, apiKey.isEmpty,
            original.url?.absoluteString == expected, original.httpMethod == "GET",
            original.httpBody == nil, original.value(forHTTPHeaderField: "Authorization") == nil,
            original.value(forHTTPHeaderField: "Cookie") == nil,
            [301, 302, 307, 308].contains(redirect.statusCode),
            let location = redirect.value(forHTTPHeaderField: "Location"),
            let target = URLComponents(string: location), target.scheme == "https", target.user == nil,
            target.password == nil, target.port == nil || target.port == 443, target.fragment == nil,
            target.host == "raw.giteeusercontent.com",
            target.percentEncodedPath == "/wxever/vey-plugins/raw/main/index.json"
        else { return nil }
        return target.url
    }
    func direct() -> Self {
        var copy = self
        copy.proxyURL = nil
        copy.proxyID = nil
        copy.directOnProxyAuth = false
        copy.poolChat = false
        return copy
    }
}

struct TrafficCount: Codable, Sendable {
    var requests = 0
    var failures = 0
    var sent = 0
    var received = 0
    var directFallbacks = 0
    var lastCode = 0
    var lastMilliseconds = 0
    var lastDate: Date?
    // Optional fields keep older counter snapshots decodable. A terminal
    // report is one cumulative duration for one session, never an estimate.
    var reportedLiveSeconds: Double?
    var liveReceipts: Int?

    mutating func recordLiveDuration(_ seconds: Double?) {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return }
        let total = (reportedLiveSeconds ?? 0) + seconds
        let (count, overflow) = (liveReceipts ?? 0).addingReportingOverflow(1)
        guard total.isFinite, !overflow else { return }
        reportedLiveSeconds = total
        liveReceipts = count
    }
}

actor Traffic {
    static let shared = Traffic()
    private var counts: [String: TrafficCount] = [:]
    private var inUse: [String: Int] = [:]
    private var starts: [String: [TimeInterval]] = [:]
    // A signal is never a permit. Every waiter must recheck both limits inside this actor.
    private struct Waiter {
        let ids: Set<String>
        let signal: AsyncStream<Void>.Continuation
    }
    private var waiters = [UUID: Waiter]()
    private let key = "vey.traffic.v1"
    init() {
        if let data = UserDefaults.standard.data(forKey: key),
            let restored = try? JSONDecoder().decode([String: TrafficCount].self, from: data)
        {
            counts = restored
        }
    }
    func snapshot() -> [String: TrafficCount] { counts }
    func reset() { counts = [:]; UserDefaults.standard.removeObject(forKey: key) }
    private func notify(_ route: ServiceRoute) {
        guard !waiters.isEmpty else { return }
        let ids = [route.id, route.proxyID].compactMap { $0 }
        for waiter in waiters.values where !waiter.ids.isDisjoint(with: ids) {
            waiter.signal.finish()
        }
    }

    @discardableResult
    func reserve(_ r: ServiceRoute) async throws -> TimeInterval {
        let start = ProcessInfo.processInfo.systemUptime
        while true {
            try Task.checkCancellation()
            let now = ProcessInfo.processInfo.systemUptime
            guard now - start < max(r.timeout, 60) else { throw NetworkFault.overloaded }
            let available = inUse[r.id, default: 0] < min(max(1, r.concurrency), 64)
            var proxyReady = true
            if let p = r.proxyID {
                starts[p]?.removeAll { now - $0 >= 60 }
                proxyReady =
                    inUse[p, default: 0] < min(max(1, r.proxyConcurrency), 64)
                    && (r.requestsPerMinute <= 0 || starts[p, default: []].count < r.requestsPerMinute)
            }
            if available && proxyReady {
                inUse[r.id, default: 0] += 1
                if let p = r.proxyID {
                    inUse[p, default: 0] += 1
                    if r.requestsPerMinute > 0 { starts[p, default: []].append(now) }
                }
                return now
            }
            var next = start + max(r.timeout, 60)
            if let p = r.proxyID, r.requestsPerMinute > 0, let history = starts[p],
                history.count >= r.requestsPerMinute, let oldest = history.first
            {
                next = min(next, oldest + 60)
            }
            // Subscribe before suspending so a concurrent release cannot be missed.
            let id = UUID()
            let (events, signal) = AsyncStream<Void>.makeStream()
            waiters[id] = Waiter(ids: Set([r.id, r.proxyID].compactMap { $0 }), signal: signal)
            let delay = min(60, max(0.001, next - now))
            let timer = Task.detached {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                signal.finish()
            }
            var it = events.makeAsyncIterator()
            _ = await it.next()
            timer.cancel()
            waiters[id] = nil
        }
    }
    /// An abandoned reservation never made a request. Restore its slot and its
    /// rate credit without incrementing usage, failures, or bytes sent.
    func abandon(_ route: ServiceRoute, at ticket: TimeInterval) {
        for id in [route.id, route.proxyID].compactMap({ $0 }) {
            inUse[id] = max(0, (inUse[id] ?? 1) - 1)
        }
        if let proxy = route.proxyID, route.requestsPerMinute > 0,
            let index = starts[proxy]?.firstIndex(of: ticket)
        {
            starts[proxy]?.remove(at: index)
        }
        notify(route)
    }
    func release(
        _ r: ServiceRoute, code: Int, sent: Int, received: Int, start: TimeInterval, fallback: Bool, failed: Bool,
        liveSeconds: Double? = nil
    ) {
        for id in [r.id, r.proxyID].compactMap({ $0 }) {
            inUse[id] = max(0, (inUse[id] ?? 1) - 1)
            var values = counts[id] ?? .init()
            values.requests += 1
            values.failures += (failed || (code != 101 && !(200...299).contains(code))) ? 1 : 0
            values.sent += sent
            values.received += received
            if r.provider == "openai-live", code == 101, !failed {
                values.recordLiveDuration(liveSeconds)
            }
            values.lastDate = .now
            values.lastCode = code
            values.directFallbacks += fallback ? 1 : 0
            values.lastMilliseconds = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            counts[id] = values
        }
        notify(r)
        if let data = try? JSONEncoder().encode(counts) { UserDefaults.standard.set(data, forKey: key) }
    }
}

private final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    // A burst of tiny callbacks can exceed the event count limit while the
    // consumer is drawing the first token. Offer each new packet immediately.
    // Append only while that same packet is still waiting to be taken.
    final class Packet: @unchecked Sendable {
        fileprivate var data: Data
        fileprivate init(_ data: Data) { self.data = data }
    }
    enum Part {
        case response(HTTPURLResponse, TimeInterval), bytes(Packet, TimeInterval)
        case transaction(WireTiming.Transaction)
        case connectivity(Bool)
    }
    let output: AsyncThrowingStream<Part, Error>.Continuation?
    private let lock = NSLock()
    private var pending: Packet?
    private var remaining: Int
    private var waiting = false
    init(_ output: AsyncThrowingStream<Part, Error>.Continuation? = nil, limit: Int = 0) {
        self.output = output
        remaining = max(0, limit)
    }
    func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        guard let output, task.countOfBytesSent == 0,
            lock.withLock({ if waiting { return false }; waiting = true; return true })
        else { return }
        output.yield(.connectivity(true))
        // The first iOS wireless permission sheet can precede the first
        // connection. Keep the original task, never resubmit a paid POST.
        let timeout = min(15.0, max(1, task.originalRequest?.timeoutInterval ?? 15))
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { [weak self, weak task] in
            guard let self, let task, task.state == .running, task.countOfBytesSent == 0,
                  self.finishWaiting() else { return }
            self.output?.finish(throwing: URLError(.notConnectedToInternet))
            task.cancel()
        }
    }
    private func finishWaiting() -> Bool {
        lock.withLock {
            guard waiting else { return false }
            waiting = false
            return true
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        if totalBytesSent > 0 && finishWaiting() { output?.yield(.connectivity(false)) }
    }
    func take(_ packet: Packet) -> Data {
        lock.withLock {
            if pending === packet { pending = nil }
            return packet.data
        }
    }
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let r = response as? HTTPURLResponse else {
            output?.finish(throwing: NetworkFault.response)
            completionHandler(.cancel)
            return
        }
        if output == nil { completionHandler(.allow); return }
        if finishWaiting() { output?.yield(.connectivity(false)) }
        lock.withLock { pending = nil }
        output?.yield(.response(r, ProcessInfo.processInfo.systemUptime))
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let output, !data.isEmpty else { return }
        let arrival = ProcessInfo.processInfo.systemUptime
        let packet: Packet?
        do {
            packet = try lock.withLock {
                guard data.count <= remaining else { throw NetworkFault.tooLarge }
                remaining -= data.count
                if let pending, data.count <= 64 * 1024 - pending.data.count {
                    pending.data.append(data)
                    return nil
                }
                let next = Packet(data)
                pending = next
                return next
            }
        } catch {
            output.finish(throwing: error)
            dataTask.cancel()
            return
        }
        guard let packet else { return }
        if case .dropped = output.yield(.bytes(packet, arrival)) {
            output.finish(throwing: NetworkFault.overloaded)
            dataTask.cancel()
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        // Never retain a metrics object. It includes the URL, headers and endpoint addresses.
        guard let m = metrics.transactionMetrics.last, m.resourceFetchType == .networkLoad,
            m.requestStartDate != nil else { return }
        func elapsed(_ start: Date?, _ end: Date?) -> Int? {
            guard let start, let end, end >= start else { return nil }
            return Int(end.timeIntervalSince(start) * 1000)
        }
        lock.withLock { pending = nil }
        output?.yield(.transaction(.init(
            reused: m.isReusedConnection, proxied: m.isProxyConnection,
            dnsMS: elapsed(m.domainLookupStartDate, m.domainLookupEndDate),
            connectMS: elapsed(m.connectStartDate, m.connectEndDate),
            tlsMS: elapsed(m.secureConnectionStartDate, m.secureConnectionEndDate),
            uploadMS: elapsed(m.requestStartDate, m.requestEndDate),
            waitMS: elapsed(m.requestEndDate, m.responseStartDate))))
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        _ = finishWaiting()
        output?.finish(throwing: error)
    }
}

/// The caller holds this object for the entire transfer. Rotation and eviction drop only the
/// pool's reference. They cannot cancel an in-flight request or invalidate a suspended sibling.
private final class SessionOwner: @unchecked Sendable {
    let session: URLSession
    init(_ configuration: URLSessionConfiguration) {
        session = URLSession(configuration: configuration, delegate: Transfer(), delegateQueue: nil)
    }
    deinit { session.finishTasksAndInvalidate() }
}

private final class ChatSessions: @unchecked Sendable {
    static let shared = ChatSessions()
    private struct Slot {
        let fingerprint: SHA256.Digest
        let owner: SessionOwner
        var expires: ContinuousClock.Instant
        var active = 1
    }
    private let lock = NSLock()
    private var slots: [String: Slot] = [:]
    private var scheduled = false

    private func schedule() {
        guard !scheduled, let deadline = slots.values.filter({ $0.active == 0 }).map(\.expires).min() else { return }
        scheduled = true
        Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            self?.expire()
        }
    }
    private func expire() {
        lock.withLock {
            scheduled = false
            let now = ContinuousClock.now
            slots = slots.filter { $0.value.active > 0 || $0.value.expires > now }
            schedule()
        }
    }
    func reset() { lock.withLock { slots.removeAll() } }

    func release(_ owner: SessionOwner, for id: String) {
        lock.withLock {
            guard var slot = slots[id], slot.owner === owner else { return }
            slot.active -= 1
            slot.expires = ContinuousClock.now.advanced(by: .seconds(60))
            slots[id] = slot
            schedule()
        }
    }

    func acquire(_ route: ServiceRoute, _ request: URLRequest, _ configuration: URLSessionConfiguration)
        -> (SessionOwner, Bool)
    {
        guard route.poolChat, !route.id.isEmpty, route.proxyID != "unsaved-proxy",
            request.httpMethod == "POST", let url = request.url,
            request.value(forHTTPHeaderField: "Cookie") == nil,
            request.value(forHTTPHeaderField: "Proxy-Authorization") == nil
        else { return (SessionOwner(configuration), false) }
        // No request bodies, plaintext credentials or signed URLs in the lookup table. Include
        // all actual headers as well as route credentials, even for providers using query auth.
        var fields = [route.provider, route.model, route.baseURL, route.apiKey, route.proxyID ?? "",
                      route.proxyURL ?? "", String(route.directOnProxyAuth), String(route.timeout),
                      url.absoluteString, String(request.timeoutInterval), String(configuration.waitsForConnectivity)]
        for (name, value) in (request.allHTTPHeaderFields ?? [:]).sorted(by: { $0.key < $1.key }) {
            fields += [name, value]
        }
        guard let data = try? JSONEncoder().encode(fields) else { return (SessionOwner(configuration), false) }
        let signature = SHA256.hash(data: data)
        return lock.withLock {
            let now = ContinuousClock.now
            let until = now.advanced(by: .seconds(60))
            if var prior = slots[route.id], prior.active > 0 || prior.expires > now,
                prior.fingerprint == signature
            {
                prior.active += 1
                prior.expires = until
                slots[route.id] = prior
                return (prior.owner, true)
            }
            let fresh = SessionOwner(configuration)
            slots[route.id] = Slot(fingerprint: signature, owner: fresh, expires: until)
            if slots.count > 8, let oldest = slots.min(by: { $0.value.expires < $1.value.expires }) {
                slots.removeValue(forKey: oldest.key)
            }
            return (fresh, false)
        }
    }
}

enum Wire {
    /// Only structured input-context rejections qualify. The response body
    /// stays in memory and is never used for progress, receipts or diagnostics.
    static func isContextRejection(status: Int, data: Data) -> Bool {
        guard status == 400 || status == 422, !data.isEmpty, data.count <= 32_768,
            let packet = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = packet["error"] as? [String: Any]
        else { return false }
        let codes = ["context_length_exceeded", "context_window_exceeded", "max_context_length_exceeded",
                     "prompt_too_long", "input_too_long", "input_context_length_exceeded"]
        let values = [error["code"], error["type"]].compactMap { ($0 as? String)?.lowercased() }
        if values.contains(where: codes.contains) { return true }
        guard values.contains("invalid_request_error") || (error["status"] as? String) == "INVALID_ARGUMENT",
            let message = error["message"] as? String else { return false }
        let text = message.lowercased()
        return (text.hasPrefix("prompt is too long:") && text.contains("tokens") && text.contains("maximum"))
            || (text.hasPrefix("the input token count") && text.contains("exceeds") && text.contains("maximum"))
    }

    static func accepts(_ url: URL) -> Bool {
        guard let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, url.fragment == nil else {
            return false
        }
        return url.scheme == "https"
            || (url.scheme == "http" && ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host))
    }
    static func validateProxy(_ raw: String) throws -> URLComponents {
        guard raw.utf8.count <= 1024,
            let value = URLComponents(string: raw), value.scheme == "https",
            let host = value.host, !host.isEmpty, (1...65535).contains(value.port ?? 443),
            value.query == nil, value.fragment == nil, ["", "/"].contains(value.path),
            let user = value.user, let password = value.password,
            [user, password].allSatisfy({
                !$0.isEmpty
                    && $0.utf8.allSatisfy {
                        (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45
                            || $0 == 95
                    }
            })
        else { throw NetworkFault.invalidProxy }
        return value
    }
    private static func configuration(_ route: ServiceRoute) throws -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = min(max(5, route.timeout), 1800)
        c.timeoutIntervalForResource = min(max(60, route.timeout * 2), 3600)
        if let remaining = route.remainingTurnSeconds {
            guard remaining.isFinite, remaining > 0, remaining <= 7200 else { throw NetworkFault.response }
            c.timeoutIntervalForRequest = remaining
            c.timeoutIntervalForResource = remaining
        }
        // Avoid delaying revoked evidence and avoid enrolling probes, tools
        // or private requests in the chat-specific connectivity wait.
        c.waitsForConnectivity = route.networkWait != nil && route.poolChat && route.beforeResume == nil
        if let host = URL(string: route.baseURL)?.host?.lowercased(),
            ["127.0.0.1", "[::1]", "::1", "localhost"].contains(host)
        {
            guard route.proxyID == nil, route.proxyURL == nil, !route.directOnProxyAuth else {
                throw NetworkFault.invalidProxy
            }
            c.waitsForConnectivity = false
            // Do not inherit HTTP, HTTPS, SOCKS or PAC settings for a loopback request.
            // This dictionary belongs solely to the new ephemeral URLSession.
            c.connectionProxyDictionary = [
                "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0, "ProxyAutoConfigEnable": 0,
                "ProxyAutoDiscoveryEnable": 0,
            ]
        } else if let raw = route.proxyURL {
            let value = try validateProxy(raw)
            guard let host = value.host, let port = NWEndpoint.Port(rawValue: UInt16(value.port ?? 443)),
                let name = value.user, let secret = value.password
            else { throw NetworkFault.invalidProxy }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
            var proxy = ProxyConfiguration(
                httpCONNECTProxy: .hostPort(host: NWEndpoint.Host(host), port: port), tlsOptions: tls)
            proxy.allowFailover = false
            proxy.applyCredential(username: name, password: secret)
            c.proxyConfigurations = [proxy]
        } else if route.proxyID != nil {
            throw NetworkFault.invalidProxy
        }
        return c
    }
    static func resetChatSessions() { ChatSessions.shared.reset() }

    static func session(for route: ServiceRoute) throws -> URLSession {
        URLSession(configuration: try configuration(route), delegate: Transfer(), delegateQueue: nil)
    }
    private static func isProxyAuth(_ error: Error) -> Bool {
        let ns = error as NSError
        return (ns.domain == NSPOSIXErrorDomain && ns.code == Int(EAUTH))

    }
    static func stream(
        _ request: URLRequest, route: ServiceRoute, limit: Int = 16 * 1024 * 1024,
        receive: (Data) async throws -> Void
    ) async throws -> HTTPURLResponse {
        guard let url = request.url, route.accepts(url) else { throw NetworkFault.originMismatch }
        try Task.checkCancellation()
        var timing = WireTiming()
        defer {
            if timing.finished == nil { timing.finished = ProcessInfo.processInfo.systemUptime }
            route.onTiming?(timing)
        }
        let cfg = try configuration(route)
        let queued = ProcessInfo.processInfo.systemUptime
        let reservation = try await Traffic.shared.reserve(route)
        timing.queuedMS = WireTiming.ms(queued, reservation)
        let pair = AsyncThrowingStream<Transfer.Part, Error>.makeStream(bufferingPolicy: .bufferingOldest(256))
        let delegate = Transfer(pair.continuation, limit: limit)
        let (owner, pooled) = ChatSessions.shared.acquire(route, request, cfg)
        timing.pooled = pooled
        defer { ChatSessions.shared.release(owner, for: route.id) }
        let task = owner.session.dataTask(with: request)
        task.delegate = delegate
        var response: HTTPURLResponse?
        var received = 0
        var rejection = Data()
        let start = ProcessInfo.processInfo.systemUptime
        let sent = request.httpBody?.count ?? 0
        do {
            try Task.checkCancellation()
            if let validate = route.beforeResume {
                let checking = ProcessInfo.processInfo.systemUptime
                try await validate()
                timing.validationMS = WireTiming.ms(checking, ProcessInfo.processInfo.systemUptime)
            }
            try Task.checkCancellation()
        } catch {
            task.cancel()
            await Traffic.shared.abandon(route, at: reservation)
            throw error
        }
        do {
            try await withTaskCancellationHandler {
                timing.resumed = ProcessInfo.processInfo.systemUptime
                task.resume()
                for try await part in pair.stream {
                    try Task.checkCancellation()
                    switch part {
                    case .connectivity(let pending):
                        await route.networkWait?(pending)
                    case .transaction(let observation):
                        timing.transaction = observation
                    case .response(let r, let arrived):
                        timing.headers = arrived
                        response = r
                        if (300...399).contains(r.statusCode) && route.publicMirror(request, redirect: r) == nil {
                            throw NetworkFault.redirect
                        }
                        if r.statusCode == 407 && route.proxyURL != nil { throw NetworkFault.http(407) }
                        if r.expectedContentLength > limit { throw NetworkFault.tooLarge }
                        if (200...299).contains(r.statusCode) { await route.onHeaders?() }
                    case .bytes(let packet, let arrived):
                        let data = delegate.take(packet)
                        if timing.firstBody == nil && !data.isEmpty { timing.firstBody = arrived }
                        received += data.count
                        guard received <= limit else { throw NetworkFault.tooLarge }
                        if let status = response?.statusCode, (200...299).contains(status) {
                            try await receive(data)
                        } else if let status = response?.statusCode,
                            ((status == 400 || status == 422) && received <= 32_768)
                                || (route.balanceRejected != nil && [402, 403, 429].contains(status) && received <= 8192)
                        {
                            rejection.append(data)
                        }
                    }
                }
                try Task.checkCancellation()
            } onCancel: {
                task.cancel()
                pair.continuation.finish(throwing: CancellationError())
            }
            guard let response else { throw NetworkFault.response }
            if received == rejection.count && !rejection.isEmpty && received <= 8192,
                route.balanceRejected?(response.statusCode, rejection) == true
            {
                throw NetworkFault.insufficientBalance(response.statusCode)
            }
            if received == rejection.count && !rejection.isEmpty
                && ["openai", "openai-responses", "anthropic", "google", "deepseek"].contains(route.provider)
                && Self.isContextRejection(status: response.statusCode, data: rejection)
            {
                throw NetworkFault.contextLimit
            }
            await Traffic.shared.release(
                route, code: response.statusCode, sent: sent, received: received, start: start, fallback: false,
                failed: false)
            return response
        } catch {
            task.cancel()
            let fallback =
                route.proxyURL != nil && route.directOnProxyAuth && received == 0
                && response == nil && isProxyAuth(error) && !Task.isCancelled
            await Traffic.shared.release(
                route, code: response?.statusCode ?? 0, sent: received == 0 ? 0 : sent,
                received: received, start: start, fallback: fallback, failed: true)
            if fallback {
                timing.finished = ProcessInfo.processInfo.systemUptime
                return try await stream(request, route: route.direct(), limit: limit, receive: receive)
            }
            if route.proxyURL != nil && isProxyAuth(error) { throw NetworkFault.http(407) }
            throw error
        }
    }
    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int = 8_388_608) async throws -> (
        Data, HTTPURLResponse
    ) {
        var body = Data()
        let response = try await stream(request, route: route, limit: limit) { bytes in body.append(bytes) }
        if let target = route.publicMirror(request, redirect: response) {
            let follow = ServiceRoute(
                id: route.id, provider: "static-mirror", model: "", baseURL: "https://raw.giteeusercontent.com",
                apiKey: "", proxyID: route.proxyID, proxyURL: route.proxyURL,
                directOnProxyAuth: route.directOnProxyAuth, concurrency: route.concurrency,
                proxyConcurrency: route.proxyConcurrency, requestsPerMinute: route.requestsPerMinute,
                timeout: route.timeout)
            return try await data(URLRequest(url: target), route: follow, limit: limit)
        }
        return (body, response)
    }
}

// SPDX-License-Identifier: MIT
import Foundation

/// In-process only. The test runner injects this class into the ephemeral configuration before
/// URLSession construction. No DNS lookup, proxy connection, provider request or TLS override.
final class OfflineProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen = [String:Int]()
    static func count(_ path: String) -> Int { lock.withLock {seen[path] ?? 0} }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.host == "transport.invalid",
              request.value(forHTTPHeaderField: "Proxy-Authorization") == nil,
              request.value(forHTTPHeaderField: "Cookie") == nil else {
            client?.urlProtocol(self,didFailWithError:URLError(.badURL));return
        }
        let path=url.path
        let n=Self.lock.withLock { Self.seen[path,default:0] += 1;return Self.seen[path]! }
        if ["/missing-consent","/approved","/repeat-auth","/revoked"].contains(path) && (n==1 || path=="/repeat-auth") {
            client?.urlProtocol(self,didFailWithError:NSError(domain:NSPOSIXErrorDomain,code:Int(EAUTH)))
            return
        }
        if path=="/trust" || path=="/disconnect" {
            client?.urlProtocol(self,didFailWithError:URLError(path=="/trust" ? .serverCertificateUntrusted : .networkConnectionLost))
            return
        }
        let status=path=="/407" ? 407 : 200
        let response=HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:["Content-Type":"text/plain"])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        if path == "/burst" {
            for i in 0..<2048 {
                let chunk = Data(repeating: UInt8(i % 251), count: 48)
                client?.urlProtocol(self, didLoad: chunk)
            }
        } else {
            client?.urlProtocol(self,didLoad:Data("ok".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class Observations: @unchecked Sendable {
    private let lock=NSLock()
    private var items=[WireTiming]()
    private var approvals=0
    func add(_ x:WireTiming){lock.withLock{items.append(x)}}
    func next()->Int {lock.withLock{approvals+=1;return approvals}}
    var reports:[WireTiming]{lock.withLock{items.sorted{$0.entered<$1.entered}}}
}
private func verify(_ ok:Bool,_ label:String) {
    if !ok {print("Proxy check failed",label);exit(1)}
}
@main struct ProxyChecks {
    static func main() async {
        do {try await run()} catch {print("Mock routing failed", String(describing:type(of:error)),(error as NSError).code);exit(1)}
    }
    static func run() async throws {
        var route=ServiceRoute(id:"test",provider:"deepseek",model:"test",baseURL:"https://transport.invalid",
            apiKey:"no-real-token",proxyID:"one",proxyURL:"https://fixture:pass@127.0.0.1:8081")
        route.poolChat=true
        func probe(_ path:String,_ r:ServiceRoute,header:String="fixture",success:Bool=true) async throws -> [WireTiming] {
            var r=r
            let samples=Observations()
            r.onTiming={samples.add($0)}
            r.beforeResume={
                let index=samples.next()
                if path=="/revoked" && index==2 {throw VeyFault.disabled}
            }
            var request=URLRequest(url:URL(string:r.baseURL+path)!)
            request.httpMethod="POST";request.httpBody=Data("local-only".utf8)
            request.setValue(header,forHTTPHeaderField:"Authorization")
            do {
                let (data,response)=try await Wire.data(request,route:r)
                verify(success && response.statusCode==200 && data==Data("ok".utf8),"successful body")
            } catch {
                verify(!success,"unexpected failure "+path)
                if path=="/repeat-auth"{verify((error as NSError).code==Int(EAUTH),"direct retry failure preserved")}
                if path=="/revoked"{verify((error as? VeyFault) == .disabled,"revocation preserved")}
                if ["/missing-consent","/407"].contains(path) {
                    verify((error as? NetworkFault) == .http(407),"auth boundary "+path)
                }
            }
            return samples.reports
        }
        func pooled(_ r:ServiceRoute,_ expected:Bool,header:String="fixture") async throws {
            let samples=try await probe("/scope",r,header:header)
            verify(samples.count==1 && samples[0].pooled==expected,"session scope")
        }
        // Keep the consumer paused at headers while the delegate receives
        // small packets. The body crosses a full 64 KiB aggregate boundary.
        var burstRoute = route.direct()
        burstRoute.onHeaders = { try? await Task.sleep(for: .milliseconds(120)) }
        let burst = URLRequest(url: URL(string: burstRoute.baseURL + "/burst")!)
        let length = 2048 * 48
        let (bytes, response) = try await Wire.data(burst, route: burstRoute, limit: length)
        verify(response.statusCode == 200 && bytes.count == length, "burst length")
        verify(bytes.enumerated().allSatisfy { $0.element == UInt8(($0.offset / 48) % 251) }, "burst order")
        do {
            _ = try await Wire.data(burst, route: burstRoute, limit: length - 1)
            verify(false, "byte limit during stalled read")
        } catch NetworkFault.tooLarge {}
        try await pooled(route,false);try await pooled(route,true)
        route.proxyURL="https://fixture:changed@127.0.0.1:8081"
        try await pooled(route,false);try await pooled(route,true)
        route.proxyID="another"
        try await pooled(route,false)
        try await pooled(route,false,header:"rotated")
        try await pooled(route,false,header:"fixture")
        route.directOnProxyAuth=true
        try await pooled(route,false)
        try await pooled(route,false,header:"different")
        var direct=route.direct();direct.poolChat=true
        try await pooled(direct,false);try await pooled(direct,true)
        try await pooled(route,false)
        var transient=route;transient.proxyID="unsaved-proxy"
        try await pooled(transient,false);try await pooled(transient,false)
        for path in ["/trust","/disconnect","/407"] {
            let attempts=try await probe(path,route,success:false)
            verify(attempts.count==1 && OfflineProtocol.count(path)==1,"no fallback on "+path)
        }
        var strict=route;strict.directOnProxyAuth=false
        let rejected=try await probe("/missing-consent",strict,success:false)
        verify(rejected.count==1 && OfflineProtocol.count("/missing-consent")==1,"no implicit direct")
        let accepted=try await probe("/approved",route)
        verify(accepted.count==2 && !accepted[1].pooled && OfflineProtocol.count("/approved")==2,"explicit retry only")
        verify(accepted[0].finished!<=accepted[1].entered,"attempts measured separately")
        let repeated=try await probe("/repeat-auth",route,success:false)
        verify(repeated.count==2 && OfflineProtocol.count("/repeat-auth")==2,"one retry maximum")
        let revoked=try await probe("/revoked",route,success:false)
        verify(revoked.count==2 && revoked[1].resumed==nil && OfflineProtocol.count("/revoked")==1,"second validation required")
        Wire.resetChatSessions()
        print("Mock proxy scope, auth change, explicit fallback, second validation, 407, trust and disconnect checks passed")
    }
}

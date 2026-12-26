// SPDX-License-Identifier: MIT
import Foundation

@main struct Benchmark {
    static func main() async throws {
        guard let port=UInt16(CommandLine.arguments[1]),port>0 else {exit(2)}
        let url=URL(string:"http://127.0.0.1:\(port)/bench")!
        var route=ServiceRoute(id:"bench",provider:"deepseek",model:"fixture",baseURL:url.absoluteString,
                               apiKey:"",concurrency:1)
        #if POOLED
        route.poolChat=true
        #endif
        var req=URLRequest(url:url)
        req.httpMethod="POST";req.httpBody=Data("{}".utf8)
        var times=[Double](),ids=[Int](),queue=[Double]()
        for _ in 0..<16 {
            let start=ProcessInfo.processInfo.systemUptime
            let (data,response)=try await Wire.data(req,route:route)
            let elapsed=ProcessInfo.processInfo.systemUptime-start
            guard data==Data("ok".utf8),let id=response.value(forHTTPHeaderField:"X-Connection").flatMap(Int.init) else {exit(2)}
            ids.append(id)
            times.append(elapsed*1000)
        }
        for _ in 0..<8 {
            let first=try await Traffic.shared.reserve(route)
            let waiter=Task { [route] in try await Traffic.shared.reserve(route) }
            try await Task.sleep(for:.milliseconds(25))
            let released=ProcessInfo.processInfo.systemUptime
            await Traffic.shared.abandon(route,at:first)
            let ready=try await waiter.value
            queue.append((ready-released)*1000)
            await Traffic.shared.abandon(route,at:ready)
        }
        let result:[String:Any]=["elapsedMS":times,"connectionIDs":ids,"afterReleaseMS":queue]
        print(String(decoding:try JSONSerialization.data(withJSONObject:result,options:.sortedKeys),as:UTF8.self))
    }
}

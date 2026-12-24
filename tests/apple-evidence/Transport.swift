// SPDX-License-Identifier: MIT
import Foundation

// This deliberately stops before Traffic or URLSession. The host suite tests the
// real queue separately. Preserve evidence validation on the application side.
extension Wire {
    static func stream(
        _ request: URLRequest, route: ServiceRoute, limit: Int = 16 * 1024 * 1024,
        receive: (Data) async throws -> Void
    ) async throws -> HTTPURLResponse {
        guard let url=request.url, url.scheme=="https", url.host=="example.invalid", route.accepts(url),
              route.apiKey.isEmpty, route.proxyID==nil, route.proxyURL==nil,
              request.value(forHTTPHeaderField:"Authorization")==nil,
              request.value(forHTTPHeaderField:"x-api-key")==nil else {
            throw AuditFailure(message:"fixture origin or credential")
        }
        return try await FixtureTransport.shared.receive(request,route:route,emit:receive)
    }

    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int = 8_388_608) async throws
        -> (Data,HTTPURLResponse)
    {
        var body=Data()
        let response=try await stream(request,route:route,limit:limit) { part in
            guard body.count + part.count <= limit else { throw NetworkFault.tooLarge }
            body.append(part)
        }
        return (body,response)
    }
}

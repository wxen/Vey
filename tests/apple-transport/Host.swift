// SPDX-License-Identifier: MIT
import Foundation

struct Service { var extra = ""; var isLocalConnector = false }
struct Preferences {
    let fixture: ServiceRoute
    func route(_ service: Service) throws -> ServiceRoute { fixture }
}
enum Connectors {
    static func fetch(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> Data {
        let (bytes, response) = try await Wire.data(request, route: route, limit: limit)
        guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
        return bytes
    }
}
func uuid() -> String { UUID().uuidString }
enum TurnEvent: Sendable { case caption(String, String) }
typealias EventSink = @Sendable (TurnEvent) async -> Void
struct RequestEvidence: Sendable {}

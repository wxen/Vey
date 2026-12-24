// Standalone host for the bounded document reader and image converter.
import Foundation

enum VeyFault: Error { case invalidFile }
enum NetworkFault: Error { case response, tooLarge }
func L(_ value: String) -> String { value }
enum Native {
    static func tools(_ request: [String: Any]) throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: request)
        let json = String(decoding: data, as: UTF8.self)
        guard let raw = vey_tools(json) else { throw VeyFault.invalidFile }
        defer { vey_tools_free(raw) }
        let result = try JSONSerialization.jsonObject(with: Data(String(cString: raw).utf8))
        guard let o = result as? [String: Any], o["ok"] as? Bool == true else { throw VeyFault.invalidFile }
        return o
    }
}

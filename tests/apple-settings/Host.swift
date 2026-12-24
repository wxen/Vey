// Isolated test substitutes. Never inspect a real keychain or user settings directory.
import Foundation

func uuid()->String {UUID().uuidString.lowercased()}
enum Home {
    static func directory() throws -> URL {
        URL(fileURLWithPath:CommandLine.arguments[1])
    }
}
enum Vault {
    static var secrets=[String:String]()
    static var failOn:Int?
    static func read(_ name:String) throws -> String {
        guard let value=secrets[name] else {throw NetworkFault.missingKey}
        return value
    }
    static func write(_ secret:String,as name:String=uuid()) throws -> String {
        if failOn==secrets.count {throw VeyFault.keychain}
        guard !secret.isEmpty else {throw VeyFault.config}
        secrets[name]=secret
        return name
    }
    static func remove(_ name:String)throws {secrets[name]=nil}
}

import Darwin
import Foundation

/// Synthetic test-only pipe bridge. No secrets in process arguments or diagnostics.
@main struct TestBridge {
    static func pipe(_ fd: Int32) -> Bool {
        var status = stat()
        guard fstat(fd, &status) == 0 else { return false }
        return [S_IFIFO, S_IFSOCK].contains(status.st_mode & S_IFMT)
    }
    static func main() {
        do {
            guard pipe(STDIN_FILENO), pipe(STDOUT_FILENO), CommandLine.arguments.count == 2 else {
                throw PortableFault.unsupported
            }
            var data = Data()
            while let chunk = try FileHandle.standardInput.read(upToCount: 64 * 1024), !chunk.isEmpty {
                data.append(chunk)
                guard data.count <= PortableEnvelope.maximum + 1024 else { throw PortableFault.tooLarge }
            }
            let result: Data
            if CommandLine.arguments[1] == "seal" {
                let sealed = try PortableEnvelope.seal(PortablePacket.decode(data))
                result = try JSONSerialization.data(withJSONObject: [
                    "key": sealed.key, "compact": String(decoding: sealed.compact, as: UTF8.self),
                ])
            } else if CommandLine.arguments[1] == "open" {
                guard let request = try JSONSerialization.jsonObject(with: data) as? [String: String],
                    let file = request["compact"], let key = request["key"]
                else { throw PortableFault.malformed }
                result = try PortableEnvelope.open(Data(file.utf8), key: key).encoded()
            } else {
                throw PortableFault.unsupported
            }
            try FileHandle.standardOutput.write(contentsOf: result)
        } catch { exit(2) }
    }
}

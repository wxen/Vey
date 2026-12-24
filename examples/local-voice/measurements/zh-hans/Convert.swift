// SPDX-License-Identifier: MIT
// Only the paired test harness exchanges strings over these anonymous pipes.
import Darwin
import Foundation

private func pipeOnly(_ descriptor: Int32) -> Bool {
    var info = stat()
    return fstat(descriptor, &info) == 0 && info.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO)
}

private let transform = StringTransform(rawValue: "Traditional-Simplified")

private func mutableSimplification(_ source: String) throws -> String {
    let value = NSMutableString(string: source)
    guard
        value.applyTransform(
            transform, reverse: false, range: NSRange(location: 0, length: value.length), updatedRange: nil)
    else { throw Failure.unsupported }
    return value as String
}

private func simplify(_ source: String) throws -> String {
    if let result = (source as NSString).applyingTransform(transform, reverse: false) {
        return result
    }
    // Apple's documented path for an ICU identifier without a named constant.
    return try mutableSimplification(source)
}

private enum Failure: Error { case unsupported, framing }

private struct Result: Encodable {
    let value: String
    let durationNS: UInt64
}

// Only synthetic strings are used here. This locale guard is an example
// policy for the experiment. Application preference storage is out of scope.
private func controls() throws {
    func render(_ source: String, locale: String, enabled: Bool) throws -> String {
        let tag = locale.lowercased().replacingOccurrences(of: "_", with: "-")
        guard enabled, tag == "zh-hans" || tag.hasPrefix("zh-hans-") else { return source }
        return try simplify(source)
    }
    let source = "體驗與藝術 42 — 🧪\nA/B"
    let target = "体验与艺术 42 — 🧪\nA/B"
    for tag in ["zh-Hans", "zh-Hans-CN", "zh_Hans"] {
        guard try render(source, locale: tag, enabled: true) == target else { throw Failure.unsupported }
    }
    for tag in ["auto", "zh", "zh-Hant", "zh-Hant-TW", "ja", "en", "zh-HansWrong"] {
        guard try render(source, locale: tag, enabled: true) == source else { throw Failure.unsupported }
    }
    guard try render(source, locale: "zh-Hans", enabled: false) == source,
        try simplify(target) == target, try simplify("") == "",
        try mutableSimplification(source) == target
    else { throw Failure.unsupported }
    print("PASS 14 synthetic conversion, preservation and locale controls")
}

do {
    if CommandLine.arguments.dropFirst().elementsEqual(["--test"]) {
        try controls()
        exit(0)
    }
    guard CommandLine.arguments.count == 1, pipeOnly(STDIN_FILENO), pipeOnly(STDOUT_FILENO) else { exit(2) }
    guard try simplify("體驗與藝術") == "体验与艺术" else { throw Failure.unsupported }
    while let line = readLine() {
        if line.utf8.count > 1_048_576 { throw Failure.framing }
        try autoreleasepool {
            let source = try JSONDecoder().decode(String.self, from: Data(line.utf8))
            let started = DispatchTime.now().uptimeNanoseconds
            let value = try simplify(source)
            let result = Result(value: value, durationNS: DispatchTime.now().uptimeNanoseconds - started)
            var payload = try JSONEncoder().encode(result)
            payload.append(10)
            try FileHandle.standardOutput.write(contentsOf: payload)
        }
    }
} catch {
    exit(3)
}

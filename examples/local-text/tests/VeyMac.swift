// SPDX-License-Identifier: MIT
// A local test client. Only the operator's temporary loopback key can enter this process.
import Darwin
import Foundation

enum Vault {
    static var fixture = ""
    static func read(_ id: String) throws -> String {
        guard id == "local" && !fixture.isEmpty else { throw VeyFault.keychain }
        return fixture
    }
}

private actor Output {
    var text = ""
    var first = 0
    var requests = 0
    var ranTool = false
    var finished = true
    let start = ProcessInfo.processInfo.systemUptime
    func receive(_ event: TurnEvent) {
        switch event {
        case .delta(let value):
            if text.isEmpty { first = Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
            text += value
        case .usage: requests += 1
        case .review: ranTool = true
        case .incomplete, .refused: finished = false
        default: break
        }
    }
    func result(_ expected: String) -> Object {
        let visible = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            "firstMs": first, "totalMs": Int((ProcessInfo.processInfo.systemUptime - start) * 1000),
            "complete": finished && !visible.isEmpty, "toolRounds": max(0, requests - 1),
            "toolEvent": ranTool, "exact": visible == expected, "characters": visible.count,
            "targetPresent": visible.replacingOccurrences(of: ",", with: "").localizedCaseInsensitiveContains(
                expected),
            "markupDetected": visible.contains("<think>") || visible.contains("</think>"),
            "credentialDetected": visible.contains(Vault.fixture),
        ]
    }
}

@main struct LocalTrial {
    static func main() async throws {
        guard CommandLine.arguments.count == 3, let port = Int(CommandLine.arguments[1]),
            [19648, 19745].contains(port)
        else { throw VeyFault.config }
        let home = URL(fileURLWithPath: CommandLine.arguments[2])
        guard home.lastPathComponent.hasPrefix("vey-local-test-") else { throw VeyFault.config }
        let key = FileHandle.standardInput.readData(ofLength: 130)
        Vault.fixture = String(decoding: key, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard Vault.fixture.range(of: #"^[0-9A-Za-z_-]{43}$"#, options: .regularExpression) != nil else {
            throw VeyFault.config
        }
        let cases: [(String, String, String, String, String)] = [
            ("city-zh", "", "", "我明天到苏州出差。只回答城市名，不加标点。", "苏州"),
            (
                "city-en", "", "",
                "My parcel goes to Riga on Wednesday. Return the city name alone, no punctuation.", "Riga"
            ),
            ("city-ja", "", "", "明日、京都に行きます。都市名だけ答えてください。句読点は不要です。", "京都"),
            ("memory-zh", "出发地点改成了南门，记住了吗？", "记住了。", "我们从哪里出发？只答地点，不加标点。", "南门"),
            (
                "memory-en", "We meet at the kiosk. Remember it.", "Okay.",
                "Give the meeting spot as one lowercase word only, no punctuation.", "kiosk"
            ),
            ("memory-ja", "集合場所は西口です。", "わかりました。", "集合場所だけを漢字二文字で答えてください。", "西口"),
            (
                "tool", "", "", "Use the calculate tool for 1347 * 29. Reply with only the resulting integer.",
                "39063"
            ),
        ]
        let store = LocalStore(at: home.appendingPathComponent("offline.sqlite"), origin: "fixture")
        var unavailable = false
        for streaming in [true, false] {
            for (name, earlier, answer, question, expected) in cases {
                var settings = Preferences()
                var service = Service.preset(.chat, "openai")
                service.model = "vey-local"
                service.baseURL = "http://127.0.0.1:\(port)/v1"
                service.keyID = "local"
                service.extra = #"{"temperature":0,"max_tokens":180}"#
                service.stream = streaming
                service.useTools = name == "tool"
                settings.enabledTools = service.useTools
                settings.builtInSearch = false
                settings.services = [try service.validated()]
                settings.autoFallback = false
                settings.depth = 0
                settings.maxRounds = 2
                settings.contextBudget = 4096
                let thread = Conversation(title: "", privateMode: true)
                var messages = [Message]()
                if !earlier.isEmpty {
                    messages += [Message(role: "user", text: earlier), Message(role: "assistant", text: answer)]
                }
                messages.append(Message(role: "user", text: question))
                let result = Output()
                var success = true
                var failure = "none"
                let host = Agent(
                    prefs: settings, store: store, events: { event in await result.receive(event) },
                    allow: { _ in false })
                let turn = UserTurn(conversation: thread, history: messages, research: false, image: nil, mime: nil)
                do { try await host.run(turn) } catch {
                    success = false
                    if case NetworkFault.http(let code) = error {
                        failure = "http-\(code)"
                    } else if case VeyFault.native(let label) = error {
                        failure = String(label.prefix(32))
                    } else {
                        failure = "host"
                    }
                }
                var row = await result.result(expected)
                row["case"] = name; row["stream"] = streaming; row["ok"] = success; row["status"] = failure
                if !success || row.flag("credentialDetected") || row.flag("markupDetected") {
                    unavailable = true
                }
                print(try Native.json(row)); fflush(stdout)
            }
        }
        // A wrong answer is an observation. A failed run cannot count as a successful test.
        if unavailable { exit(1) }
    }
}

// SPDX-License-Identifier: MIT
import Foundation

@main
@MainActor
private struct Checks {
    static func routes() async throws {
        let locales = ["en-US": "en-US", "zh-CN": "zh-CN", "zh-HK": "zh-HK", "ja-JP": "ja"]
        for (locale, language) in locales {
            let model = locale == "zh-CN" ? "nova-3-general" : "nova-3"
            let rig = Rig(route(model: model, url: origin + "/"), locale: locale)
            try await rig.start()
            let request = await rig.socket.request!
            let url = request.url!
            try check(url.scheme == "wss" && url.host == "api.deepgram.com" && url.path == "/v1/listen")
            try check(request.httpMethod == "GET" && request.httpBody == nil)
            try check(request.value(forHTTPHeaderField: "Authorization") == "Token fixture")
            try check(!url.absoluteString.contains("fixture"))
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            let expected = [
                "language": language, "model": model, "smart_format": "true", "encoding": "linear16",
                "sample_rate": "16000", "channels": "1", "interim_results": "true",
            ]
            try check(query.count == expected.count)
            try check(expected.allSatisfy { query.contains(URLQueryItem(name: $0.key, value: $0.value)) })
            try check(await rig.audio.starts == 1)
            await rig.source.pauseCapture()
            rig.source.invalidate()
            try await rig.close()
            try check(await rig.socket.actions.isEmpty)
        }
        let rejected = [
            "http://api.deepgram.com", "wss://api.deepgram.com", "https://api.deepgram.com.other",
            "https://speech.example", "https://api.deepgram.com@other", "https://user@api.deepgram.com",
            origin + "//", origin + ":444", origin + "/v1", origin + "?x=1", origin + "#tag",
        ]
        for url in rejected { try check(!NovaSpeech.supports(model: "nova-3", baseURL: url)) }
        for model in ["nova-2", "nova-3-medical", "flux-general-multi", "nova-3?", "Nova-3", ""] {
            try check(!NovaSpeech.supports(model: model, baseURL: origin))
        }
        for rig in [
            Rig(route(url: "https://speech.example")), Rig(route(provider: "other")), Rig(route(key: "")),
            Rig(route(model: "nova-2")), Rig(locale: "auto"), Rig(locale: "unrecognized"),
        ] {
            try await expectError { try await rig.start() }
            try check(await rig.audio.authorizations == 0)
            try check(await rig.socket.attempts == 0)
        }
        let denied = Rig(audioMode: .denied)
        try await expectError { try await denied.start() }
        try check(await denied.socket.attempts == 0)
        let proxyDenied = Rig(socketMode: .reject)
        try await expectError { try await proxyDenied.start() }
        try check(await proxyDenied.socket.attempts == 1)
        try check(await proxyDenied.audio.starts == 0)
        let badAudio = Rig(audioMode: .failed)
        try await expectError { try await badAudio.start() }
        try await badAudio.close(failed: true)
    }

    static func transcript() throws {
        for (parts, expected) in [
            (["We", "go", "go", "again."], "We go go again."),
            (["我", "想去", "东京。", "明天"], "我想去东京。明天"),
            (["これは", "テスト", "です。"], "これはテストです。"),
            (["สวัสดี", "ครับ"], "สวัสดีครับ"),
            (["Give me", "a call", ",", "please."], "Give me a call, please."),
        ] {
            var value = NovaTranscript()
            for (i, part) in parts.enumerated() {
                let packet = try Native.object(Data(result(part, Double(i), final: true).utf8))
                try value.accept(packet)
                try value.accept(packet)
            }
            try value.accept(Native.object(Data(result("stale").utf8)))
            try check(value.text == expected && value.confirmed == expected)
        }
        var value = NovaTranscript()
        func feed(_ words: String, _ start: Double, final: Bool = false) throws {
            try value.accept(Native.object(Data(result(words, start, final: final).utf8)))
        }
        try feed("tomorrow", 0.3)
        try feed("today", 0.3)
        try check(value.text == "today" && value.confirmed.isEmpty)
        try feed("again", 0.1, final: true)
        try feed("see you", 0, final: true)
        try check(value.text == "see you again today" && value.confirmed == "see you again")
        try feed("", 0.3)
        try check(value.text == "see you again")
        try feed("today.", 0.3, final: true)
        try check(value.confirmed == "see you again today.")
    }

    static func conversation(_ root: URL) async throws {
        let take = DictationTake(url: root.appendingPathComponent("conversation.wav"))
        let rig = Rig(take: take)
        try await rig.start()
        try await expectError { try await rig.start() }
        await rig.audio.feed()
        await rig.socket.feed(result("你"))
        try await eventually { rig.words == ["你"] }
        await rig.socket.feed(result("你好", silence: true))
        try await eventually { rig.words.last == "你好" }
        await rig.socket.feed(result("你好，", final: true, silence: true))
        await rig.socket.feed(result("你好，", final: true, silence: true))
        await rig.socket.feed(#"{"type":"UtteranceEnd"}"#)
        await rig.audio.feed(pcm + Data([0, 1]))
        await rig.socket.feed(result("明", 0.1))
        try await eventually { rig.words.last == "你好，明" }
        try check(rig.words == ["你", "你好", "你好，", "你好，明"])
        try check(rig.completions.isEmpty && rig.errors.isEmpty)
        try check(await rig.socket.actions.isEmpty)
        await rig.source.pauseCapture()
        await rig.source.pauseCapture()
        try check(!take.writeFailed)
        try checkWAV(take.url, pcm + pcm + Data([0, 1]))
        try await eventually { await rig.socket.actions == [keepAlive] }
        try check(await rig.socket.bytes == pcm + pcm + Data([0, 1]))
        let finish = try await rig.release()
        try await expectError { _ = try await rig.source.finish() }
        await rig.socket.feed(result("明天见。", 0.1, final: true))
        try await eventually { rig.words.last == "你好，明天见。" }
        await rig.socket.feed(receipt(0.2000625))
        try check(try await finish.value == "你好，明天见。")
        try check(await rig.socket.actions == [keepAlive, closeStream])
        try await rig.close()

        // An explicitly empty final retracts the hypothesis. Returning "" is
        // important because the coordinator treats nil as a request to use partial.
        let empty = Rig()
        try await empty.start()
        await empty.audio.feed()
        await empty.socket.feed(result("maybe"))
        try await eventually { empty.words == ["maybe"] }
        let ending = try await empty.release()
        await empty.socket.feed(result("", final: true))
        await empty.socket.feed(receipt())
        try check(try await ending.value == "")
        try check(empty.words.last == "")
        try await empty.close()
    }

    static func incomplete() async throws {
        for problem in [
            "disconnect", "timeout", "unconfirmed", "mismatched-id", "short", "missing-duration", "provider",
            "bad-flag", "wrong-channel", "oversized", "oversized-text", "invalid-json",
        ] {
            let rig = Rig(route(timeout: 0.4))
            try await rig.start()
            await rig.audio.feed()
            await rig.socket.feed(result("first", final: true, silence: true))
            try await eventually { rig.words == ["first"] }
            let finish = try await rig.release()
            switch problem {
            case "disconnect": await rig.socket.disconnect()
            case "timeout": break
            case "unconfirmed":
                await rig.socket.feed(result("last", 0.1, silence: true))
                await rig.socket.feed(receipt())
            case "mismatched-id":
                await rig.socket.feed(receipt().replacingOccurrences(of: "fixture-id", with: "unrelated"))
            case "short": await rig.socket.feed(receipt(0.01))
            case "missing-duration": await rig.socket.feed(#"{"type":"Metadata","request_id":"fixture-id"}"#)
            case "provider": await rig.socket.feed(#"{"type":"Error","description":"untrusted"}"#)
            case "bad-flag":
                await rig.socket.feed(result("bad", 0.1).replacingOccurrences(of: "false", with: "1"))
            case "wrong-channel":
                await rig.socket.feed(result("bad", 0.1).replacingOccurrences(of: "[0,1]", with: "[1,2]"))
            case "oversized": await rig.socket.feed(String(repeating: "x", count: 512 * 1024 + 1))
            case "oversized-text": await rig.socket.feed(result(String(repeating: "x", count: 65_537), 0.1))
            default: await rig.socket.feed("{")
            }
            try await expectError { _ = try await finish.value }
            try check(rig.errors.isEmpty)
            try await rig.close(failed: true)
            try check(await rig.socket.actions == [closeStream])
        }
        let early = Rig()
        try await early.start()
        await early.audio.feed()
        await early.socket.feed(receipt())
        try await eventually { early.errors.count == 1 }
        try check(!early.cancelledCallback)
        try await expectError { _ = try await early.source.finish() }
        try await early.close(failed: true)
        try check(await early.socket.actions.isEmpty)
    }

    static func races() async throws {
        for waitingForSocket in [false, true] {
            let setup = waitingForSocket ? Rig(socketMode: .stallOpen) : Rig(audioMode: .delayed)
            let launch = Task { try await setup.start() }
            if waitingForSocket {
                try await eventually { await setup.socket.attempts == 1 }
            } else {
                try await eventually { await setup.audio.authorizations == 1 }
            }
            setup.source.invalidate()
            await setup.source.close()
            await setup.audio.grant()
            try await expectError { try await launch.value }
            try check(await setup.audio.starts == 0)
            try check(await setup.socket.actions.isEmpty)
        }
        for mode in [Socket.Mode.stallClose, .rejectClose] {
            let rig = Rig(socketMode: mode)
            try await rig.start()
            await rig.audio.feed()
            let finish = try await rig.release()
            await rig.socket.feed(result("confirmed", final: true))
            await rig.socket.feed(receipt())
            try await eventually { await rig.socket.reads == 2 }
            await rig.socket.resume()
            if mode == .rejectClose { try await expectError { _ = try await finish.value } }
            else { try check(try await finish.value == "confirmed") }
            try await rig.close(failed: mode == .rejectClose)
        }
        let blocked = Rig(route(timeout: 0.2), socketMode: .stallPCM)
        try await blocked.start()
        await blocked.audio.feed()
        try await eventually { await blocked.socket.bytes == pcm }
        try await expectError { _ = try await blocked.source.finish() }
        try await blocked.close(failed: true)
        try check(await blocked.socket.actions.isEmpty)

        let cancelled = Rig()
        try await cancelled.start()
        await cancelled.audio.feed()
        let finish = try await cancelled.release()
        cancelled.source.invalidate()
        await cancelled.socket.feed(result("late", final: true))
        await cancelled.socket.feed(receipt())
        try await expectError { _ = try await finish.value }
        try await cancelled.close()
        try check(cancelled.words.isEmpty && cancelled.errors.isEmpty)

        let interrupted = Rig()
        try await interrupted.start()
        await interrupted.audio.feed()
        let finishing = try await interrupted.release()
        finishing.cancel()
        try await expectError { _ = try await finishing.value }
        try await interrupted.close()
        try check(interrupted.words.isEmpty && interrupted.errors.isEmpty)
    }

    static func sharedCapture(_ root: URL) async throws {
        // The same local relay must leave Flux's 80 ms framing, final partial
        // frame and manual-turn handshake intact.
        let take = DictationTake(url: root.appendingPathComponent("flux.wav"))
        let audio = Audio()
        let socket = Socket()
        var selected = route(model: "flux-general-multi")
        selected.directOnProxyAuth = false
        let source = FluxSpeech(route: selected, locale: "en-US", take: take, device: audio, transport: socket)
        await socket.feed(#"{"type":"Connected"}"#)
        try await source.start { _ in }
        await audio.feed(pcm)
        await audio.feed(Data([3, 9]))
        await source.pauseCapture()
        try checkWAV(take.url, pcm + Data([3, 9]))
        try await eventually { await socket.bytes.count == FluxFrames.bytesPerFrame }
        try check(await socket.actions.isEmpty)
        let ending = Task { try await source.finish() }
        try await eventually { await socket.actions == [#"{"type":"ForceEndTurn"}"#] }
        try check(await socket.bytes == pcm + Data([3, 9]))
        await socket.feed("""
            {"type":"TurnInfo","event":"EndOfTurn","turn_index":0,"trigger":"manual","transcript":"done"}
            """)
        try check(try await ending.value == "done")
        await source.close()
        try check(await socket.finalCommand == closeStream)
        try check(await audio.stops == 1)
    }

    static func interruptedFlux(_ root: URL) async throws {
        for hold in [true, false] {
            let library = RecordingLibrary(root: root.appendingPathComponent(UUID().uuidString, isDirectory: true))
            let mic = Dictation()
            let audio = Audio()
            let socket = Socket()
            var words = [String]()
            var destination: DictationTake?
            await socket.feed(#"{"type":"Connected"}"#)
            mic.open(
                library: library, mode: "flux", language: "zh-CN", temporary: false,
                waitForRelease: hold, boundary: nil,
                make: { take in
                    destination = take
                    return FluxSpeech(route: route(model: "flux-general-multi-v1.5"), locale: "zh-CN",
                                      take: take, device: audio, transport: socket)
                }
            ) { words.append($0) }
            try await eventually { mic.recording }
            await audio.feed()
            try await eventually { await socket.bytes.count == FluxFrames.bytesPerFrame }
            try check(await socket.request?.url?.query?.contains("language_hint=zh-CN") == true)
            await socket.disconnect()
            try await eventually { destination?.liveState == .disconnected }
            try check(mic.recording && !mic.releasePending && words.isEmpty)
            await audio.feed()
            try await eventually { mic.meter.seconds >= 0.2 }
            try check(await audio.stops == 0)
            try check(await socket.bytes.count == FluxFrames.bytesPerFrame)
            mic.finish()
            try await eventually { mic.recent != nil }
            try checkWAV(mic.recent!.url, pcm + pcm)
            try check(mic.recoveryMessage != nil && words.isEmpty && mic.recent?.partial == false)
            try check(await audio.stops == 1)
            try check(await socket.closes == 1)
            try check(await socket.finalCommand == nil)
        }
        print("Flux failed transport did not interrupt local capture or commit a partial reply.")
    }

    static func composer(_ root: URL) async throws {
        let library = RecordingLibrary(root: root.appendingPathComponent("Library", isDirectory: true))
        let mic = Dictation()
        let boundary = VoiceBoundary()
        let audio = Audio()
        let socket = Socket()
        var reply = [String]()
        var clip: URL?
        mic.open(
            library: library, mode: "nova", language: "en-US", temporary: false, waitForRelease: true,
            boundary: boundary,
            make: { take in
                clip = take?.url
                return NovaSpeech(route: route(), locale: "en-US", take: take, device: audio, transport: socket)
            }
        ) { reply.append($0) }
        try await eventually { mic.recording }
        guard let clip else { throw VeyFault.invalidFile }
        try check(boundary.dictating && mic.streaming && !mic.fileMode)
        await socket.watch(clip)
        await audio.feed()
        await socket.feed(result("first", final: true, silence: true))
        await audio.feed()
        await socket.feed(result("draft", 0.1))
        try await eventually { mic.partial == "first draft" }
        try check(mic.recording && reply.isEmpty)
        try check(await socket.actions.isEmpty)
        mic.finish()
        try await eventually { await socket.actions == [closeStream] }
        try check(await socket.published)
        try checkWAV(clip, pcm + pcm)
        await socket.feed(result("sentence.", 0.1, final: true))
        try await eventually { mic.partial == "first sentence." }
        try check(mic.transcribing && reply.isEmpty)
        await socket.feed(receipt(0.2))
        try await eventually { mic.recent != nil }
        try check(reply == ["first sentence."] && mic.recoveryText == reply[0])
        try check(mic.recent?.mode == "nova" && mic.recent?.partial == false)
        try check(!boundary.dictating && mic.partial.isEmpty && !mic.streaming)
        try check(await socket.closes == 1)
        try check(try await library.recordings().count == 1)

        // Losing the socket after release leaves the playable WAV, even if
        // one phrase was already final. The editor must receive no fragment.
        mic.dismissRecovery()
        let nextAudio = Audio()
        let nextSocket = Socket()
        mic.open(
            library: library, mode: "nova", language: "en-US", temporary: false, waitForRelease: false,
            boundary: boundary,
            make: { take in
                NovaSpeech(route: route(), locale: "en-US", take: take, device: nextAudio, transport: nextSocket)
            }
        ) { reply.append($0) }
        try await eventually { mic.recording }
        await nextAudio.feed()
        await nextSocket.feed(result("fragment", final: true, silence: true))
        try await eventually { mic.partial == "fragment" }
        mic.finish()
        try await eventually { await nextSocket.actions == [closeStream] }
        await nextSocket.disconnect()
        try await eventually { mic.recent != nil && mic.recoveryMessage != nil }
        try check(reply == ["first sentence."] && mic.recoveryText.isEmpty && mic.partial.isEmpty)
        try checkWAV(mic.recent!.url, pcm)
        try check(try await library.recordings().count == 2)
        try check(await nextSocket.closes == 1)
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try await routes()
        try transcript()
        try await conversation(root)
        try await incomplete()
        try await races()
        try await ComposerCases.run(root)
        try await sharedCapture(root)
        try await interruptedFlux(root)
        try await composer(root)
        print("PASS Nova v1 routes, hypotheses, receipts, hold, cancellation, PCM recovery and composer retention")
    }
}

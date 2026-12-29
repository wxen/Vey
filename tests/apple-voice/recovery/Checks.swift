// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

@main @MainActor
enum RecoveryChecks {
    static func defaults() throws {
        var prefs = Preferences()
        try check(prefs.dictationRetentionMinutes == 0)
        try check(prefs.dismissKeyboardOnBlank && !prefs.lowerKeyboardOnHold)
        try check(prefs.voiceGesture == "tap" && prefs.voiceLanguage == "auto")
        try check(prefs.speechMode == "quality" && prefs.onDeviceSpeechQuality && !prefs.readAloud)
        var depthChange = prefs
        depthChange.depth = prefs.depth == 3 ? 1 : 3
        try check(depthChange.changedOnlyDepth(from: prefs))
        var routeChange = depthChange
        routeChange.voiceLanguage = "zh-HK"
        try check(!routeChange.changedOnlyDepth(from: prefs))
        routeChange = depthChange
        routeChange.selectedChat = "new-selection"
        try check(!routeChange.changedOnlyDepth(from: prefs))
        routeChange = depthChange
        routeChange.confirmEveryTime.toggle()
        try check(!routeChange.changedOnlyDepth(from: prefs))
        try check(!prefs.changedOnlyDepth(from: prefs))
        prefs.dictationRetentionMinutes = 37
        prefs.lowerKeyboardOnHold = true
        let saved = try JSONEncoder().encode(prefs)
        let restored = try JSONDecoder().decode(Preferences.self, from: saved)
        try check(restored.dictationRetentionMinutes == 37 && restored.lowerKeyboardOnHold)
        for (app, tag) in [("zh", "zh-CN"), ("ja", "ja-JP"), ("en", "en-US"), ("other", "en-US")] {
            try check(Dictation.language("auto", app: app) == tag)
            try check(Dictation.language("zh-HK", app: app) == "zh-HK")
            try check(RecordedSpeech.language("auto", appCode: app) == tag)
        }
        for (amount, scale) in [(37, 1), (11, 60), (4, 1_440)] {
            try check(RecordingPeriod.duration(String(amount), scale: scale) == amount * scale)
            try check(RecordingPeriod.quantity(amount * scale) == (amount, scale))
        }
        for invalid in ["", "0", "-5", "0.5", String(Int.max)] {
            try check(RecordingPeriod.duration(invalid, scale: 1_440) == nil)
        }
        try check(RecordingPeriod.duration("1", scale: 7) == nil)
    }

    static func meterAndDraft() async throws {
        let f = Fixture()
        f.app.draft = "Caf\u{00e9}"
        f.open(mode: "flux", empty: true)
        try check(f.mic.preparing && f.boundary.dictating)
        let source = try await f.listening()
        let meter = f.mic.meter
        try check(f.mic.streaming && !meter.hasFrames && f.mic.startedPulse == 0)
        source.send(.interim("tentative"))
        try check(f.mic.partial == "tentative" && !meter.hasFrames && f.results.isEmpty)

        source.take?.appendPCM16(Capture.packet)
        try await eventually { meter.seconds == 0.1 }
        try check((0.84...0.86).contains(meter.level) && (0.89...0.91).contains(meter.peak))
        let peak = meter.peak
        try check(!meter.stalled && !meter.writeFailed && f.mic.startedPulse == 1)
        // Run the real sampling loop through an input stall. Duration cannot
        // advance with wall time and a silent packet must clear the stall.
        try await eventually { meter.stalled }
        try check(meter.level == 0 && meter.seconds == 0.1 && meter.peak == peak)
        source.take?.appendPCM16(Capture.silence)
        try await eventually { meter.seconds == 0.2 && !meter.stalled }
        try check(meter.level == 0 && meter.peak == peak && f.mic.startedPulse == 1)
        try check(f.mic.stoppedPulse == 0 && f.app.draft == "Caf\u{00e9}")
        f.mic.finish()
        f.mic.finish()
        try check(f.mic.transcribing && f.mic.stoppedPulse == 1 && f.boundary.dictating)
        let clip = try await f.clip(for: source)
        try check(clip.mode == "flux" && !clip.partial && !clip.temporary && clip.seconds == 0.2)
        try check(source.calls == [.start, .pause, .finish, .close] && source.publishedAtFinish)
        let audio = try AVAudioFile(forReading: clip.url, commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 3_200)!
        try audio.read(into: buffer)
        try check(buffer.frameLength == 3_200)
        try check(Data(bytes: buffer.int16ChannelData![0], count: 6_400) == Capture.packet + Capture.silence)
        try check(f.mic.recoveryText == "new text" && f.mic.recoveryMessage == nil)
        try check(f.results == ["new text"] && f.app.draft == "Caf\u{00e9} new text")
        try check(f.mic.stoppedPulse == 1 && f.mic.startedPulse == 1)
        try edit(f)

        f.mic.dismissRecovery()
        try f.noShortcut()
        try check(try await f.library.recordings() == [clip])
        try check(try await f.library.file(for: clip) == source.url)
        try await retention(f, clip: clip)
    }

    private static func edit(_ f: Fixture) throws {
        let propose = DictationInsertion.proposal
        let sent = f.app.draft
        // A completed send clears the draft, but the same recording remains
        // available. A later, explicit retry starts a new insertion.
        let next = propose("again", "", f.insertion, true)
        try check(next?.after == "again" && next?.before == "")
        try check(propose("better", "again", next, true)?.after == "better")
        try check(propose("stale", "new draft", f.insertion, true) == nil)
        try check(propose("empty", " ", f.insertion, true) == nil)
        try check(f.app.draft.utf8.elementsEqual(sent.utf8))
        let replacement = propose(" corrected \n", f.app.draft, f.insertion, true)
        try check(replacement?.after == "Caf\u{00e9} corrected")
        try check(propose("more", f.app.draft, f.insertion, false)?.after == "Caf\u{00e9} new text more")
        try check(propose(" \t\n ", f.app.draft, f.insertion, true) == nil)
        try check(propose("stale", f.app.draft + "!", f.insertion, true) == nil)
        // Swift String equality alone misses a keyboard edit to decomposed text.
        let changed = "Cafe\u{0301} new text"
        try check(changed == f.app.draft && propose("stale", changed, f.insertion, true) == nil)
        f.app.draft = replacement!.after
        try check(propose("again", f.app.draft, replacement, true)?.after == "Caf\u{00e9} again")
        try check(propose("first", "", nil, false)?.after == "first")
    }

    private static func retention(_ f: Fixture, clip: VoiceClip) async throws {
        let library = f.library
        let unlimited = Preferences().dictationRetentionMinutes
        try check(try await library.maintain(minutes: unlimited, now: .distantFuture) == nil)
        try check(try await library.recordings() == [clip])
        let deadline = clip.created.addingTimeInterval(37 * 60)
        try check(try await library.maintain(minutes: 37, now: clip.created) == 37 * 60)
        try check(try await library.maintain(minutes: 37, now: deadline.addingTimeInterval(-28)) == 28)
        try check(try await library.maintain(minutes: 37, now: deadline.addingTimeInterval(-0.25)) == 1)
        try check(try await library.file(for: clip) == clip.url)
        try check(try await library.maintain(minutes: 37, now: deadline) == 37 * 60)
        try check((try? await library.file(for: clip)) == nil)
        try await f.noRecordings()
    }

    static func fileResponses() async throws {
        let cases: [(Result<String?, NetworkFault>, String)] = [
            (.success(""), L("No speech was recognized.")),
            (.success(" \t\n"), L("No speech was recognized.")),
            (.success(nil), L("No speech was recognized.")),
            (.failure(.http(503)), describe(NetworkFault.http(503))),
        ]
        for (reply, issue) in cases {
            let f = Fixture()
            f.app.draft = "typed"
            f.open(mode: "file", hold: true, block: .finish, reply: reply)
            let source = try await f.listening()
            try check(f.mic.fileMode && source.url.pathExtension == "m4a")
            try check(try await f.library.recordings().isEmpty)
            f.mic.finish()
            try await eventually { source.waiting }
            try check(source.calls == [.start, .pause, .finish] && source.publishedAtFinish)
            try check(f.mic.transcribing && f.mic.recent == nil && f.boundary.dictating)
            let pending = try await f.library.recordings()
            try check(pending.count == 1 && !pending[0].partial && pending[0].mode == "file")
            try check(try await f.library.file(for: pending[0]) == source.url)
            try check(try AVAudioFile(forReading: source.url).length > 0)
            f.mic.finish()
            f.open()
            source.resume()
            let clip = try await f.clip(for: source)
            source.send(.complete("late"))
            source.send(.failed(VeyFault.permission))
            f.mic.finish()
            try check(clip == pending[0] && f.mic.recoveryMessage == issue && f.mic.recoveryText.isEmpty)
            try check(f.app.draft == "typed" && f.results.isEmpty && f.mic.failure == nil)
            try check(f.sources.count == 1 && source.calls == [.start, .pause, .finish, .close])
            try check(try await f.library.recordings() == [clip])
            try eligibility(f, clip: clip)
        }
    }

    private static func eligibility(_ f: Fixture, clip: VoiceClip) throws {
        let app = f.app
        var service = Service.preset(.transcription)
        service.baseURL = "https://speech.invalid"
        service.keyID = "synthetic-reference"
        try check(!service.directLocalTranscription)
        var local = service
        local.model = "whisper-local"
        for host in ["127.0.0.1", "localhost", "[::1]"] {
            local.baseURL = "http://\(host):19647"
            try check(local.directLocalTranscription)
        }
        for root in ["https://127.0.0.1.example", "https://other.example",
                     "https://user@127.0.0.1", "http://127.0.0.1:19647?forward=true"] {
            local.baseURL = root
            try check(!local.directLocalTranscription)
        }
        local.baseURL = "http://127.0.0.1:19647"
        local.proxyID = "proxy"
        try check(!local.directLocalTranscription)
        local.proxyID = nil
        local.directOnProxyAuth = true
        try check(!local.directLocalTranscription)
        app.prefs.services = [service]
        try check(RecordingScope(app).allows(clip) && RecordingScope(app).allows(nil))
        try check(RecordingDestination.selected(app, clip: clip) == nil)
        app.prefs.speechMode = "remote"
        try check(RecordingDestination.selected(app, clip: clip)?.service == service)
        app.current.deviceOnly = true
        try check(RecordingDestination.selected(app, clip: clip) == nil)
        app.current.deviceOnly = false
        app.current.privateMode = true
        try check(!RecordingScope(app).allows(clip) && !RecordingScope(app).allows(nil))
        try check(RecordingDestination.selected(app, clip: clip) == nil)
        app.current.privateMode = false
        app.prefs.services[0].model = "flux-general-multi"
        try check(RecordingDestination.selected(app, clip: clip) == nil)
        try check(f.sources.count == 1 && f.results.isEmpty)
    }

    static func noAudio() async throws {
        for mode in ["local", "file"] {
            let f = Fixture()
            f.open(mode: mode, empty: true)
            let source = try await f.listening()
            f.mic.finish()
            try await f.settled(source)
            try check(source.calls == [.start, .pause, .close])
            try check(f.mic.failure == L("No playable audio was captured. Check the microphone and try again."))
            try check(f.mic.startedPulse == 0 && f.mic.stoppedPulse == 0 && f.results.isEmpty)
            try await f.noRecordings()
        }
        // Lose the synthetic file after the stop request and before publication.
        // Neither a positive meter reading nor a confirmed finish permits upload.
        let lost = Fixture()
        lost.open(mode: "file", block: .pause)
        let source = try await lost.listening()
        lost.mic.finish()
        try await eventually { source.waiting }
        try check(lost.mic.meter.hasFrames && exists(source.url))
        try FileManager.default.removeItem(at: source.url)
        source.resume()
        try await lost.settled(source)
        try check(source.calls == [.start, .pause, .close] && lost.results.isEmpty)
        try check(lost.mic.failure == L("Could not save playable audio. Check the available storage."))
        try check(try await lost.library.recordings().isEmpty)
        _ = try await RecordingLibrary(root: lost.root).maintain(minutes: 0)
        try await lost.noRecordings()

        let unavailable = Fixture()
        try Data().write(to: unavailable.root, options: .withoutOverwriting)
        unavailable.open(mode: "file")
        try await eventually { unavailable.mic.failure != nil }
        try check(unavailable.sources.isEmpty && !unavailable.boundary.dictating)
        try check(unavailable.mic.failure == L("Recording storage is unavailable. The microphone did not start."))
    }

    static func temporary() async throws {
        let f = Fixture()
        f.app.current.privateMode = true
        f.open(temporary: true)
        let source = try await f.listening()
        f.mic.finish()
        let clip = try await f.clip(for: source)
        try check(clip.temporary && !clip.partial && f.results == ["new text"])
        try check(!source.publishedAtFinish && !exists(source.url.appendingPathExtension("json")))
        try check(try await f.library.recordings().isEmpty)
        try check(RecordingScope(f.app).allows(clip) && !RecordingScope(f.app).allows(nil))
        f.app.current.privateMode = false
        try check(!RecordingScope(f.app).allows(clip))
        f.app.prefs.speechMode = "remote"
        var service = Service.preset(.transcription)
        service.keyID = "synthetic-reference"
        f.app.prefs.services = [service]
        try check(RecordingDestination.selected(f.app, clip: clip) == nil)
        _ = try await f.library.maintain(minutes: 1, now: .distantFuture)
        try check(try await f.library.file(for: clip) == source.url)
        f.mic.dismissRecovery()
        try f.noShortcut()
        try await eventually { !exists(source.url) }
        try check((try? await f.library.file(for: clip)) == nil)
        try await f.noRecordings()
        try check(f.app.draft == "new text")
    }

    static func main() async {
        do { try await run() } catch {
            FileHandle.standardError.write(Data("FAIL dictation recovery. \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func run() async throws {
        try defaults()
        try await meterAndDraft()
        try await fileResponses()
        try await noAudio()
        try await temporary()
        try await preparation()
        try await heldResults()
        try await limitAndSwipe()
        try await cancelFinishing()
        try await interruption()
        try await revoke()
        try await pendingAndExpired()
        try await quickReplacement()
        try await delayedError()
        print("PASS dictation meter, editable results, file recovery, eligibility, defaults and retention")
        print("PASS early release, swipe, deadline, interruption, stale callbacks and scope revocation")
    }
}

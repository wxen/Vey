// SPDX-License-Identifier: MIT
import Foundation

@MainActor
private extension Fixture {
    func swipe(line: Int = #line) throws {
        let owner = DictationHold.Owner(thread: app.current.id, epoch: "draft", revision: boundary.revision)
        var press = DictationHold(owner: owner, origin: CGPoint(x: 120, y: 450))
        try check(press.activate(for: owner), line: line)
        let point = CGPoint(x: 120, y: 370)
        try check(press.move(to: point) && press.discard, line: line)
        try check(press.release(at: point, valid: true, preparing: mic.preparing) == .discard, line: line)
        mic.cancel()
    }

    func discarded(_ source: Capture, calls: [Capture.Call], line: Int = #line) async throws {
        try check(source.invalidated, line: line)
        source.send(.interim("stale"))
        source.send(.complete("stale"))
        source.send(.failed(VeyFault.permission))
        mic.finish()
        try await settled(source, line: line)
        try check(source.calls == calls && sources.count == 1, line: line)
        try check(results.isEmpty && app.draft.isEmpty && mic.failure == nil, line: line)
        try await noRecordings(line: line)
    }
}

extension RecoveryChecks {
    static func preparation() async throws {
        for release in [true, false] {
            let f = Fixture()
            f.open(hold: true)
            f.mic.finish()  // The reservation task has not run yet.
            try check(!f.boundary.dictating && !f.mic.preparing && f.sources.isEmpty)
            f.open(hold: true, block: .start)
            try await eventually { f.sources.last?.waiting == true }
            let source = f.sources[0]
            try check(f.mic.preparing && f.boundary.dictating && !exists(source.url))
            f.open()
            if release { f.mic.finish() } else { f.mic.cancel() }
            try check(source.invalidated && !f.boundary.dictating)
            source.resume()
            try await f.discarded(source, calls: [.start, .close])
            try check(f.mic.startedPulse == 0 && f.mic.stoppedPulse == 0)
        }
        let denied = Fixture()
        denied.open(block: .start)
        try await eventually { denied.sources.first?.waiting == true }
        let source = denied.sources[0]
        source.send(.failed(VeyFault.permission))
        source.resume()
        try await denied.settled(source)
        try check(source.calls == [.start, .close] && denied.results.isEmpty)
        try check(denied.mic.failure == L("Allow microphone access in system settings to dictate."))
        try await denied.noRecordings()
    }

    static func heldResults() async throws {
        for failed in [true, false] {
            for discard in [true, false] {
                let f = Fixture()
                f.open(hold: true)
                let source = try await f.listening()
                source.send(.interim("tentative"))
                source.send(failed ? .failed(VeyFault.unavailable) : .complete("recognized"))
                source.send(.complete("duplicate"))
                try check(f.mic.releasePending && f.mic.recording && f.boundary.dictating)
                let status = DictationStatus(mic: f.mic, holding: true, discard: false, reduceMotion: true)
                try check(f.mic.interruptedWhileHolding == failed)
                try check(status.title == (failed ? L("Recording interrupted.") : L("Recording stopped")))
                try check(status.guidance == L("Release to keep · Slide up to discard"))
                try check(f.results.isEmpty && f.mic.recent == nil && f.mic.failure == nil)
                try check(try await f.library.recordings().isEmpty)
                if discard {
                    try f.swipe()
                    try await f.discarded(source, calls: [.start, .close])
                } else {
                    f.mic.finish()
                    let clip = try await f.clip(for: source)
                    try check(source.calls == [.start, .close] && clip.partial == failed)
                    try check(f.results == (failed ? [] : ["recognized"]))
                    try check(f.mic.recoveryMessage == (failed ? describe(VeyFault.unavailable) : nil))
                }
                try check(!f.mic.interruptedWhileHolding)
            }
        }
    }

    static func limitAndSwipe() async throws {
        let active = Fixture()
        active.open(mode: "file", hold: true)
        let writing = try await active.listening()
        try active.swipe()
        try await active.discarded(writing, calls: [.start, .close])

        // Trigger the normal 55-second deadline without waiting nearly a minute.
        for discard in [true, false] {
            let f = Fixture()
            f.open(mode: "file", hold: true, limit: .milliseconds(20))
            try await eventually { f.mic.releasePending && f.sources.last?.calls.last == .pause }
            let source = f.sources[0]
            try check(f.mic.limited && f.mic.recording && f.boundary.dictating)
            try check(f.mic.startedPulse == 1 && f.mic.stoppedPulse == 1)
            try check(source.calls == [.start, .pause] && f.results.isEmpty)
            try check(try await f.library.recordings().isEmpty)
            if discard {
                try f.swipe()
                try await f.discarded(source, calls: [.start, .pause, .close])
            } else {
                f.mic.finish()
                let clip = try await f.clip(for: source)
                try check(!clip.partial && source.publishedAtFinish && f.results == ["new text"])
                try check(source.calls.filter { $0 == .finish }.count == 1)
                try check(f.mic.startedPulse == 1 && f.mic.stoppedPulse == 1)
            }
        }

        let tap = Fixture()
        tap.open(limit: .milliseconds(20))
        try await eventually { !tap.sources.isEmpty }
        let source = tap.sources[0]
        let clip = try await tap.clip(for: source)
        try check(tap.mic.limited && !clip.partial && tap.results == ["new text"])
        try check(source.calls == [.start, .pause, .finish, .close])
    }

    static func cancelFinishing() async throws {
        let stopping = Fixture()
        stopping.open(mode: "file", block: .pause)
        let source = try await stopping.listening()
        stopping.mic.finish()
        try await eventually { source.waiting }
        try check(stopping.mic.transcribing && source.calls == [.start, .pause])
        try check(try await stopping.library.recordings().isEmpty)
        stopping.mic.cancel()
        source.resume()
        try await stopping.discarded(source, calls: [.start, .pause, .close])

        for success in [true, false] {
            let f = Fixture()
            f.open(mode: "file", block: .finish, reply: success ? .success("stale") : .failure(.http(503)))
            let old = try await f.listening()
            f.mic.finish()
            try await eventually { old.waiting }
            try check(old.publishedAtFinish && f.boundary.dictating)
            f.mic.cancel()
            try check(old.invalidated && !f.boundary.dictating)
            f.boundary.revoke()
            f.app.current.id = "new-thread"
            f.open()
            let fresh = try await f.listening()
            try check(!exists(old.url) && !exists(old.url.appendingPathExtension("json")))
            fresh.send(.interim("current"))
            old.resume()
            old.send(.interim("old"))
            old.send(.complete("wrong conversation"))
            old.send(.failed(VeyFault.permission))
            try await eventually { old.returned && old.take == nil }
            try check(f.mic.partial == "current" && f.results.isEmpty && f.mic.failure == nil)
            try f.noShortcut()
            f.mic.finish()
            let clip = try await f.clip(for: fresh)
            try check(f.results == ["new text"] && f.app.draft == "new text")
            try check(try await f.library.recordings() == [clip])
            try check(old.calls == [.start, .pause, .finish, .close] && f.sources.count == 2)
        }
    }

    static func interruption() async throws {
        for event in [true, false] {
            let f = Fixture()
            f.open(mode: "flux")
            let source = try await f.listening()
            source.send(.interim("unfinished"))
            if event { source.send(.failed(VeyFault.unavailable)) } else { f.mic.interrupt() }
            source.send(.complete("late result"))
            let clip = try await f.clip(for: source)
            try check(clip.partial && source.calls == [.start, .close] && f.results.isEmpty)
            let issue = event ? describe(VeyFault.unavailable) : L("Recording interrupted.")
            try check(f.mic.recoveryText.isEmpty && f.mic.recoveryMessage == issue)
            try check(try await f.library.recordings() == [clip])
        }
        let finishing = Fixture()
        finishing.open(mode: "file", block: .finish)
        let pending = try await finishing.listening()
        finishing.mic.finish()
        try await eventually { pending.waiting }
        finishing.mic.interrupt()
        pending.resume()
        let retained = try await finishing.clip(for: pending)
        try check(!retained.partial && finishing.results.isEmpty && finishing.mic.recoveryText.isEmpty)
        try check(finishing.mic.recoveryMessage == L("Transcription stopped."))
        try check(pending.calls == [.start, .pause, .finish, .close])

        let f = Fixture()
        f.open()
        let source = try await f.listening()
        source.take?.markIncomplete()
        try await eventually { f.mic.meter.writeFailed }
        f.mic.finish()
        let clip = try await f.clip(for: source)
        try check(clip.partial && f.results == ["new text"] && clip.seconds == 0.1)
    }

    static func revoke() async throws {
        for temporary in [true, false] {
            let f = Fixture()
            f.open(temporary: temporary, hold: true)
            let source = try await f.listening()
            source.send(.interim("not committed"))
            f.boundary.revoke()
            try check(f.boundary.revision == 1 && !f.boundary.dictating && source.invalidated)
            f.mic.finish()
            source.send(.failed(VeyFault.permission))
            source.send(.complete("late result"))
            try await f.settled(source)
            try check(source.calls == [.start, .close] && f.results.isEmpty && f.mic.failure == nil)
            try f.noShortcut()
            if temporary {
                try await f.noRecordings()
            } else {
                let saved = try await f.library.recordings()
                try check(saved.count == 1 && saved[0].partial && saved[0].url == source.url)
                try check(try await f.library.file(for: saved[0]) == source.url)
            }
        }

        let f = Fixture()
        f.open(mode: "file", block: .pause)
        let source = try await f.listening()
        f.mic.finish()
        try await eventually { source.waiting }
        f.boundary.revoke()
        source.resume()
        try await f.settled(source)
        try f.noShortcut()
        try check(source.calls == [.start, .pause, .close] && f.results.isEmpty)
        let saved = try await f.library.recordings()
        try check(saved.count == 1 && !saved[0].partial && saved[0].url == source.url)
    }

    static func pendingAndExpired() async throws {
        let f = Fixture()
        f.app.draft = "original"
        f.open(mode: "local", reply: .success(nil))
        let source = try await f.listening()
        source.send(.interim("not yet final"))
        f.mic.finish()
        let local = try await f.clip(for: source)
        try check(f.results.isEmpty && f.app.draft == "original" && f.mic.insertionOwner == nil)
        try check(f.mic.recoveryMessage == L("No final transcript arrived.") && f.mic.unconfirmed == "not yet final")
        let editor = RecordedSpeech(clip: local, scope: RecordingScope(f.app), app: f.app,
                                    library: f.library, preview: f.mic.unconfirmed)
        editor.open()
        await editor.verify()
        try check(editor.unconfirmed && editor.words == "not yet final" && f.app.draft == "original")
        editor.edit("kept only for review")
        try check(editor.unconfirmed && f.app.draft == "original")
        editor.close()
        try check(editor.transcript == nil && !editor.unconfirmed)
        f.mic.dismissRecovery()
        try check(f.mic.unconfirmed.isEmpty)
        let expired = Fixture()
        expired.open(mode: "file", block: .finish, reply: .failure(.http(504)))
        let job = try await expired.listening()
        expired.mic.finish()
        try await eventually { job.waiting }
        try check(try await expired.library.prune(olderThan: .distantFuture) == 1)
        job.resume()
        try await expired.settled(job)
        try check(expired.mic.recent == nil && !exists(job.url))
        try check(expired.mic.failure == L("This recording is no longer available."))
        try check(Dictation.fluxHint("auto", app: "zh", model: "flux-general-multi-v1.5") == "zh-CN")
        try check(Dictation.fluxHint("auto", app: "zh", model: "flux-general-multi") == "auto")
        try check(Dictation.fluxHint("auto", app: "ja", model: "flux-general-multi") == "ja-JP")
        try check(Dictation.fluxHint("zh-HK", app: "en", model: "flux-general-multi-v1.5") == "zh-HK")
        try check(Dictation.recognitionFailure(NSError(domain: "kAFAssistantErrorDomain", code: 1110))
                  == .native("speech_empty"))
        try check(Dictation.recognitionFailure(NSError(domain: "kAFAssistantErrorDomain", code: 1700))
                  == .native("speech_permission"))
        try check(Dictation.recognitionFailure(NSError(domain: "kLSRErrorDomain", code: 201))
                  == .native("local_speech"))
        try check(Dictation.recognitionFailure(NSError(domain: "unrelated", code: 1110)) == .unavailable)
        print("Unconfirmed words require explicit review. Expired audio leaves no shortcut.")
    }

    static func quickReplacement() async throws {
        for temporary in [false, true] {
            for earlyResult in [false, true] {
                let f = Fixture()
                f.app.current.privateMode = temporary
                f.open(temporary: temporary, reply: .success("first"))
                let first = try await f.listening()
                f.mic.finish()
                let firstClip = try await f.clip(for: first)
                f.open(temporary: temporary, block: .close, reply: .success("second"))
                let second = try await f.listening()
                if earlyResult { second.send(.complete("second")) } else { f.mic.finish() }
                try await eventually { second.waiting }
                try check(f.results == ["first", "second"])
                // The old clip can never be offered for replacement of the new words.
                try check(f.mic.recent?.id != firstClip.id)
                f.open(temporary: temporary)
                second.resume()
                let third = try await f.listening()
                f.mic.cancel()
                try await f.settled(third)
                guard let clip = f.mic.recent else { throw CheckFailure(description: "Lost the preceding clip") }
                try check(clip.url == second.url && exists(second.url) && !exists(third.url))
                try check(f.mic.insertionOwner == clip.id)
                try check(f.mic.recoveryText == "second" && f.mic.recoveryMessage == nil)
                let owned = f.insertion
                let draft = DictationInsertion.proposal(text: "corrected", draft: f.app.draft,
                                                        previous: owned, replace: true)
                try check(draft?.after == "first corrected")
                try check(try await f.library.recordings().count == (temporary ? 0 : 2))
                f.mic.dismissRecovery()
                if temporary { try await eventually { !exists(second.url) && !exists(first.url) } }
            }
        }
        print("Fast successive takes keep the last accepted words and matching audio together.")
    }

    static func delayedError() async throws {
        // The provider has failed, but close() still owns the capture. A scope
        // change here must suppress both shortcut publication and bare errors.
        for (temporary, empty) in [(false, false), (true, false), (false, true)] {
            let f = Fixture()
            f.open(temporary: temporary, empty: empty, block: .close, reply: .failure(.http(503)))
            let source = try await f.listening()
            f.mic.finish()
            try await eventually { source.waiting }
            try check(source.invalidated && f.mic.recent == nil && f.mic.failure == nil)
            let previous = f.app.current.id
            f.app.current.id = "another-thread"
            f.boundary.revoke()
            f.app.current.id = previous
            source.resume()
            try await f.settled(source)
            try f.noShortcut()
            try check(f.results.isEmpty && f.mic.failure == nil)
            if temporary || empty {
                try await f.noRecordings()
            } else {
                let saved = try await f.library.recordings()
                try check(saved.count == 1 && saved[0].url == source.url)
            }
        }
    }
}

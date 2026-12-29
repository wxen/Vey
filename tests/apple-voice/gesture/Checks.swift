// SPDX-License-Identifier: MIT
import Foundation
import Observation

// The production view reads only this surface. No microphone, coordinator,
// permissions, model, network, app session or app window is constructed.
@MainActor @Observable
final class Dictation {
    @MainActor @Observable
    final class Meter {
        var seconds = 0.0
        var level = 0.0
        var peak = 0.0
        var stalled = false
        var writeFailed = false
        enum LiveState { case connecting, streaming, disconnected }
        var liveState: LiveState?
        var hasFrames: Bool { seconds > 0 }
    }

    let meter = Meter()
    var preparing = false
    var recording = true
    var transcribing = false
    var releasePending = false
    var limited = false
    var fileMode = false
    var partial = ""
    var startedPulse: UInt64 = 0
    var stoppedPulse: UInt64 = 0
}

func L(_ english: String) -> String { english }

@main
enum Checks {
    @MainActor
    static func main() {
        gestures()
        geometry()
        status()
        print("PASS dictation hold, release, cancellation, HUD geometry and status")
    }

    static func gestures() {
        let owner = DictationHold.Owner(thread: "chat-a", epoch: "editor-a", revision: 2)
        let point = CGPoint(x: 250, y: 510)
        var hold = DictationHold(owner: owner, origin: point)
        precondition(hold.release(at: point, valid: true, preparing: false) == .tap)
        precondition(hold.release(at: point, valid: false, preparing: false) == .ignore)
        precondition(!hold.move(to: CGPoint(x: 276, y: 510)))
        precondition(!hold.activate(for: owner))
        precondition(hold.release(at: point, valid: true, preparing: false) == .ignore)

        for next in [
            DictationHold.Owner(thread: "chat-b", epoch: owner.epoch, revision: owner.revision),
            .init(thread: owner.thread, epoch: "editor-b", revision: owner.revision),
            .init(thread: owner.thread, epoch: owner.epoch, revision: 3),
        ] {
            var pending = DictationHold(owner: owner, origin: point)
            precondition(!pending.activate(for: next))
            pending.invalidate()
            precondition(!pending.activate(for: owner))
            precondition(pending.release(at: point, valid: true, preparing: false) == .ignore)
        }

        hold = DictationHold(owner: owner, origin: point)
        precondition(hold.activate(for: owner))
        precondition(!hold.activate(for: owner))
        precondition(hold.release(at: point, valid: true, preparing: true) == .discard)
        precondition(hold.release(at: point, valid: false, preparing: false) == .interrupt)
        let edge = CGPoint(x: 24, y: point.y - 55)
        let above = CGPoint(x: 24, y: point.y - 56)
        precondition(!hold.move(to: edge))
        precondition(hold.release(at: edge, valid: true, preparing: false) == .finish)
        precondition(hold.release(at: above, valid: true, preparing: false) == .discard)
        precondition(hold.move(to: above))
        precondition(!hold.move(to: CGPoint(x: 200, y: 20)))
        precondition(hold.discard)
        precondition(!hold.move(to: edge))
        precondition(!hold.discard)
        precondition(hold.move(to: above))
        // The last coordinate wins if the last drag callback was coalesced.
        precondition(hold.release(at: point, valid: true, preparing: false) == .finish)
        hold.invalidate()
        precondition(!hold.activate(for: owner))
        precondition(hold.release(at: point, valid: true, preparing: false) == .ignore)
    }

    static func geometry() {
        let point = CGPoint(x: 270, y: 500)
        let owner = DictationHold.Owner(thread: "chat", epoch: "field", revision: 1)
        var hold = DictationHold(owner: owner, origin: point)
        precondition(hold.activate(for: owner))
        // Both keyboard positions refer to the very same window-space touch.
        for keyboard in stride(from: CGFloat(315), through: 0, by: -5) {
            let height = 880 - keyboard
            let bottom = DictationOverlay.bottom(height: height, composerTop: height - 95, fingerY: point.y)
            precondition(bottom <= point.y - 40 && bottom <= height - 105)
            precondition(!hold.move(to: point))
            precondition(hold.release(at: point, valid: true, preparing: false) == .finish)
        }
        precondition(DictationOverlay.bottom(height: 240, composerTop: 150, fingerY: nil) == 140)
        precondition(DictationOverlay.bottom(height: 160, composerTop: -15, fingerY: 100) == 42)
        for height in 0...1024 {
            let bottom = DictationOverlay.bottom(
                height: CGFloat(height), composerTop: CGFloat(height) - 98, fingerY: .zero)
            precondition(bottom >= 0 && bottom <= CGFloat(height))
        }
    }

    @MainActor
    static func status() {
        let mic = Dictation()
        let status = DictationStatus(mic: mic, holding: true, discard: false, reduceMotion: true)
        let manual = DictationStatus(mic: mic, holding: false, discard: false, reduceMotion: false)
        let discard = DictationStatus(mic: mic, holding: true, discard: true, reduceMotion: false)
        mic.recording = false
        mic.preparing = true
        mic.transcribing = true
        precondition(status.title == "Preparing…" && status.guidance == "Release to cancel")
        precondition(manual.guidance.isEmpty)
        mic.transcribing = false
        mic.preparing = false
        mic.recording = true
        precondition(status.title == "Waiting for audio…" && status.detail.isEmpty)
        mic.meter.stalled = true
        precondition(status.title == "No audio input")
        mic.meter.stalled = false
        mic.meter.seconds = 2.7
        precondition(status.title == "Quiet input")
        mic.meter.level = 0.5
        precondition(status.title == "Listening…" && status.detail.isEmpty)
        mic.meter.stalled = true
        precondition(status.title == "No audio input")
        mic.meter.stalled = false
        mic.fileMode = true
        precondition(status.detail == "Text appears after you finish")
        mic.meter.writeFailed = true
        precondition(status.detail == "Recording may be incomplete")
        mic.meter.writeFailed = false
        mic.fileMode = false
        mic.meter.liveState = .connecting
        precondition(status.detail == "Recording locally while connecting…")
        mic.partial = "temporary"
        mic.meter.liveState = .disconnected
        precondition(status.detail == "Live transcription stopped. Audio is still being recorded on this device.")
        mic.meter.liveState = .streaming
        precondition(status.detail == "temporary")
        mic.meter.liveState = nil
        mic.partial = "今日の予定を"
        precondition(status.detail == mic.partial)
        mic.releasePending = true
        precondition(status.title == "Release to keep")
        precondition(discard.title == "Release to discard" && discard.detail == "Slide back to keep")
        mic.limited = true
        precondition(status.title == "Paused at 55 seconds")
        mic.recording = false
        mic.transcribing = true
        precondition(manual.title == "Transcribing…")
        precondition(DictationSignal.segments(.nan) == 0)
        precondition(DictationSignal.segments(0) == 0)
        precondition(DictationSignal.segments(0.01) == 1)
        precondition(DictationSignal.segments(0.5) == 6)
        precondition(DictationSignal.segments(1.25) == 12)
        precondition(DictationSignal.elapsed(-1) == "0:00")
        precondition(DictationSignal.elapsed(.nan) == "0:00")
        precondition(DictationSignal.elapsed(9.99) == "0:09")
        precondition(DictationSignal.elapsed(54.99) == "0:54")
        precondition(DictationSignal.elapsed(65) == "1:05")
    }
}

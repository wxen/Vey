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
    var interruptedWhileHolding = false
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
            let region = DictationOverlay.placement(height: height, composerTop: height - 95, fingerY: point.y)
            precondition(!region.belowFinger && region.top == 0)
            precondition(region.height <= point.y - 40 && region.height <= height - 105)
            precondition(!hold.move(to: point))
            precondition(hold.release(at: point, valid: true, preparing: false) == .finish)
        }
        precondition(DictationOverlay.placement(height: 240, composerTop: 150, fingerY: nil).height == 140)
        precondition(DictationOverlay.placement(height: 160, composerTop: -15, fingerY: 100).height == 42)
        // A slide to the top used to leave the release action under the finger.
        // Exercise tiny landscape viewports and larger accessibility sizes too.
        for minimum: CGFloat in [42, 65, 96] {
            for height in stride(from: CGFloat(0), through: 1024, by: 4) {
                for y in stride(from: CGFloat(-12), through: height + 12, by: 3) {
                    let region = DictationOverlay.placement(
                        height: height, composerTop: height - 98, fingerY: y, compactHeight: minimum)
                    let end = region.top + region.height
                    precondition(region.top >= 0 && region.height >= 0 && end <= height)
                    if height >= minimum + 4 { precondition(region.height >= minimum) }
                    if y >= minimum + 40 {
                        precondition(!region.belowFinger && end <= y - 40)
                    } else if height - 4 >= y + 40 + minimum {
                        precondition(region.belowFinger && region.top >= y + 40)
                    }
                }
            }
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
        precondition(discard.title == "Preparing…" && discard.guidance == "Release to cancel")
        precondition(discard.detail.isEmpty)
        precondition(manual.guidance.isEmpty)
        mic.transcribing = false
        mic.preparing = false
        mic.recording = true
        precondition(status.title == "Waiting for audio…" && status.detail.isEmpty)
        mic.meter.stalled = true
        precondition(status.title == "No audio input")
        mic.meter.stalled = false
        mic.meter.seconds = 2.7
        precondition(status.title == "Recording · Quiet input")
        mic.meter.level = 0.5
        precondition(status.title == "Recording…" && status.detail.isEmpty)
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
        mic.meter.seconds = 49.99
        precondition(!status.nearingLimit)
        mic.meter.seconds = 50
        precondition(status.nearingLimit && status.detail == mic.partial)
        mic.meter.stalled = true
        precondition(!status.nearingLimit)
        mic.meter.stalled = false
        mic.releasePending = true
        precondition(!status.nearingLimit && status.title == "Recording stopped")
        precondition(status.guidance == "Release to keep · Slide up to discard")
        mic.interruptedWhileHolding = true
        precondition(status.title == "Recording interrupted." && status.detail == mic.partial)
        precondition(discard.title == "Release to discard" && discard.detail == "Slide back to keep")
        mic.interruptedWhileHolding = false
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

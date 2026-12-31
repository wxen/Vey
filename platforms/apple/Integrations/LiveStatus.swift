// SPDX-License-Identifier: MIT
import Foundation

#if os(iOS) && !targetEnvironment(macCatalyst)
    import ActivityKit
#endif

#if !os(iOS)
    // The desktop app has the same lifecycle calls and no ActivityKit extension.
    enum VeyLivePhase: String, CaseIterable, Sendable {
        case preparing, connecting, waiting, approval, researching, tools, responding, media
        case finished, stopped, failed
        var terminal: Bool { self == .finished || self == .stopped || self == .failed }
    }
#endif

@MainActor
protocol LiveActivityDriver: AnyObject {
    var enabled: Bool { get }
    func restore()
    func begin(_ phase: VeyLivePhase) -> Bool
    func update(_ phase: VeyLivePhase)
    func end(_ phase: VeyLivePhase, immediately: Bool)
}

/// The run identifier never leaves the app. Both the public and internal builds
/// pass only an enum to ActivityKit. Normal chat works without an available driver.
@MainActor
final class LiveStatus {
    #if os(iOS) && !targetEnvironment(macCatalyst)
        static let shared = LiveStatus(driver: AppleActivityDriver())
    #else
        static let shared = LiveStatus(driver: nil)
    #endif

    private let driver: LiveActivityDriver?
    private let delay: UInt64
    private let interval: UInt64
    private var restored = false
    private var owner: String?
    private var requested = VeyLivePhase.preparing
    private var displayed: VeyLivePhase?
    private var pendingStart: Task<Void, Never>?
    private var pendingUpdate: Task<Void, Never>?

    init(driver: LiveActivityDriver?, delay: UInt64 = 1_200_000_000, interval: UInt64 = 500_000_000) {
        self.driver = driver
        self.delay = delay
        self.interval = interval
    }

    func restore() {
        guard !restored else { return }
        restored = true
        driver?.restore()
    }

    func start(id: String, phase: VeyLivePhase = .preparing, privateMode: Bool) {
        reset()
        restore()
        guard !privateMode, !id.isEmpty, !phase.terminal, driver?.enabled == true else { return }
        owner = id
        requested = phase
        // Skip short replies. The initial state reflects the latest observed phase.
        pendingStart = Task { [weak self, delay] in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            guard let self, self.owner == id, !Task.isCancelled else { return }
            self.pendingStart = nil
            guard let driver = self.driver, driver.enabled, driver.begin(self.requested) else {
                self.owner = nil
                return
            }
            self.displayed = self.requested
        }
    }

    func update(id: String, phase: VeyLivePhase) {
        guard owner == id else { return }
        if phase.terminal {
            finish(id: id, phase: phase)
            return
        }
        guard requested != phase else { return }
        requested = phase
        guard pendingStart == nil, pendingUpdate == nil else { return }
        // Streaming text never produces one ActivityKit update per token.
        pendingUpdate = Task { [weak self, interval] in
            do { try await Task.sleep(nanoseconds: interval) } catch { return }
            guard let self, self.owner == id, !Task.isCancelled else { return }
            self.pendingUpdate = nil
            guard let driver = self.driver, driver.enabled else {
                self.reset()
                return
            }
            guard self.displayed != self.requested else { return }
            driver.update(self.requested)
            self.displayed = self.requested
        }
    }

    func finish(id: String, phase: VeyLivePhase = .finished) {
        guard owner == id else { return }
        let last: VeyLivePhase = phase.terminal ? phase : .finished
        close(last, immediately: last != .finished)
    }

    func reset() { close(.stopped, immediately: true) }

    private func close(_ phase: VeyLivePhase, immediately: Bool) {
        pendingStart?.cancel()
        pendingUpdate?.cancel()
        pendingStart = nil
        pendingUpdate = nil
        owner = nil
        if displayed != nil { driver?.end(phase, immediately: immediately) }
        displayed = nil
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
    @MainActor
    private final class AppleActivityDriver: LiveActivityDriver {
        private typealias Progress = Activity<VeyActivityAttributes>
        private var running: Progress?
        private var tail: Task<Void, Never>?

        var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

        func restore() {
            // Capture prior handles once. A later request must never be swept up here.
            let prior = Progress.activities
            guard !prior.isEmpty else { return }
            enqueue {
                for activity in prior { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }

        private func content(_ phase: VeyLivePhase) -> ActivityContent<VeyActivityAttributes.ContentState> {
            ActivityContent(
                state: .init(phase: phase),
                staleDate: phase.terminal ? nil : Date().addingTimeInterval(120))
        }

        func begin(_ phase: VeyLivePhase) -> Bool {
            guard enabled, running == nil else { return false }
            do {
                running = try Progress.request(
                    attributes: VeyActivityAttributes(), content: content(phase), pushType: nil)
                return true
            } catch {
                // The user may have disabled activities or left the foreground.
                return false
            }
        }

        func update(_ phase: VeyLivePhase) {
            guard let activity = running else { return }
            let next = content(phase)
            enqueue {
                guard activity.activityState == .active || activity.activityState == .stale else { return }
                await activity.update(next)
            }
        }

        func end(_ phase: VeyLivePhase, immediately: Bool) {
            guard let activity = running else { return }
            running = nil
            let final = content(phase)
            let policy: ActivityUIDismissalPolicy =
                immediately ? .immediate : .after(Date().addingTimeInterval(5))
            enqueue { await activity.end(final, dismissalPolicy: policy) }
        }

        private func enqueue(_ work: @escaping @MainActor () async -> Void) {
            let previous = tail
            tail = Task { @MainActor in
                await previous?.value
                await work()
            }
        }
    }
#endif

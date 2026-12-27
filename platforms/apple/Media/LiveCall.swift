// SPDX-License-Identifier: MIT
import Combine
import Foundation

/// A selected image is valid only for the connection where the picker was opened.
struct LiveImageTicket: Identifiable, Equatable, Sendable {
    let id = UUID()
    let serviceID: String
}
/// A call owns one provider and one microphone. Switching routes always starts a fresh session.
@MainActor
final class LiveCall: ObservableObject {
    @Published private(set) var status = "idle"
    @Published private(set) var transcript = ""
    @Published private(set) var imageTicket: LiveImageTicket?

    private func activate(_ route: ServiceRoute) {
        status = "active"
        if route.provider == "google-live" && ["gemini-live-duplex-1", "gemini-live-1"].contains(route.model) {
            imageTicket = LiveImageTicket(serviceID: route.id)
        } else {
            imageTicket = nil
        }
    }

    private let makeAudio: @Sendable () -> any LiveAudioDevice
    private let makeTransport: @Sendable () -> any LiveTransport
    private var session: LiveSession?
    private var generation: UInt64 = 0
    private var opening: Task<Void, Error>?
    private var monitoring: Task<Void, Never>?
    private var cleanup: Task<Void, Never>?

    init(
        makeAudio: @escaping @Sendable () -> any LiveAudioDevice = { SystemLiveAudio() },
        makeTransport: @escaping @Sendable () -> any LiveTransport = { LiveSocket() }
    ) {
        self.makeAudio = makeAudio
        self.makeTransport = makeTransport
    }

    /// Returns once the provider is ready and the audio graph is running.
    func start(route: ServiceRoute) async throws {
        try Task.checkCancellation()
        stop()
        let ticket = generation
        let previous = cleanup
        let channel = LiveSession(route: route, audio: makeAudio(), makeTransport: makeTransport)
        session = channel
        status = "connecting"
        transcript = ""
        let setup = Task {
            await previous?.value
            try Task.checkCancellation()
            try await channel.connect()
        }
        opening = setup
        do {
            try await withTaskCancellationHandler {
                try await setup.value
            } onCancel: {
                setup.cancel()
            }
            try Task.checkCancellation()
            guard ticket == generation else { throw CancellationError() }
        } catch {
            let cancelled = error is CancellationError || Task.isCancelled
            await channel.shutdown(failed: !cancelled)
            if ticket == generation {
                opening = nil
                session = nil
                status = cancelled ? "idle" : "failed"
            }
            if cancelled { throw CancellationError() }
            throw error
        }
        opening = nil
        activate(route)
        monitoring = Task { [weak self] in
            var failed = false
            do {
                try await channel.pump { [weak self] signal in
                    guard let self, ticket == self.generation else { return }
                    switch signal {
                    case .caption(let text): self.transcript = text
                    case .connecting:
                        self.imageTicket = nil
                        self.status = "connecting"
                    case .connected: self.activate(route)
                    }
                }
            } catch {
                failed = !(error is CancellationError) && !Task.isCancelled
            }
            await channel.shutdown(failed: failed)
            guard let self, ticket == self.generation else { return }
            self.session = nil
            self.imageTicket = nil
            self.monitoring = nil
            self.status = failed ? "failed" : "idle"
        }
    }

    /// Optional, user-initiated camera or screen frame for a Gemini Live session.
    func sendJPEG(_ image: Data, ticket: LiveImageTicket) async throws {
        guard status == "active", imageTicket == ticket, let session else { throw VeyFault.unavailable }
        try await session.sendJPEG(image)
    }

    /// A route change revokes capture and pending writes immediately. Do not
    /// wait for the graceful end-of-call cleanup or retain the former captions.
    func revoke() {
        monitoring?.cancel()
        stop()
        transcript = ""
    }

    func stop() {
        generation &+= 1
        imageTicket = nil
        opening?.cancel()
        opening = nil
        let monitor = monitoring
        monitoring = nil
        if let channel = session {
            session = nil
            let previous = cleanup
            cleanup = Task {
                await previous?.value
                await channel.shutdown(failed: false)
                monitor?.cancel()
            }
        } else {
            monitor?.cancel()
        }
        status = "idle"
    }

    deinit {
        opening?.cancel()
        monitoring?.cancel()
        if let channel = session {
            Task { await channel.shutdown(failed: false) }
        }
    }
}

private enum LiveSignal: Sendable {
    case caption(String)
    case connecting, connected
}

private actor LiveSession {
    private enum Exit: Sendable { case ended, reconnect }
    private let route: ServiceRoute
    private let audio: any LiveAudioDevice
    private let makeTransport: @Sendable () -> any LiveTransport
    private var socket: (any LiveTransport)?
    private var frames: MicrophoneFrames?
    private var interactionID: String?
    private var captions = LiveCaptions()
    private var ready = false
    private var stopped = false
    private var cleanup: Task<Void, Never>?
    private var lastFrame: ContinuousClock.Instant?

    init(
        route: ServiceRoute, audio: any LiveAudioDevice,
        makeTransport: @escaping @Sendable () -> any LiveTransport
    ) {
        self.route = route
        self.audio = audio
        self.makeTransport = makeTransport
    }

    private func checkActive() throws {
        try Task.checkCancellation()
        if stopped { throw CancellationError() }
    }

    func connect() async throws {
        try checkActive()
        let plan = try LiveCodec.plan(route, attaching: interactionID)
        guard await audio.authorized() else { throw VeyFault.permission }
        try checkActive()
        let connection = makeTransport()
        socket = connection
        try await connection.open(plan.request, route: route)
        try checkActive()
        // Do not capture a single microphone frame until the provider acknowledges its session.
        let provider = route.provider
        let timeout = min(45, max(5, route.timeout))
        let first = try await withThrowingTaskGroup(of: LiveFrame.self) { group -> LiveFrame in
            group.addTask {
                try await connection.send(plan.initial)
                for _ in 0..<16 {
                    let packet = try await connection.next()
                    let frame = try LiveCodec.decode(provider, data: packet, duringSetup: true)
                    if frame.ready { return frame }
                    if frame.done { throw NetworkFault.response }
                }
                throw NetworkFault.response
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let frame = try await group.next() else { throw NetworkFault.response }
            return frame
        }
        try checkActive()
        ready = true
        if !first.interactionID.isEmpty { interactionID = first.interactionID }
        frames = try await audio.start(inputRate: plan.inputRate, outputRate: plan.outputRate)
        try checkActive()
    }

    func pump(_ update: @escaping @MainActor @Sendable (LiveSignal) -> Void) async throws {
        var reconnects = 0
        while !stopped {
            try checkActive()
            guard let socket, let frames, ready else { throw VeyFault.unavailable }
            let exit = try await withThrowingTaskGroup(of: Exit.self) { group -> Exit in
                group.addTask { try await self.transmit(frames, socket: socket) }
                group.addTask { try await self.receive(socket, update: update) }
                defer { group.cancelAll() }
                return try await group.next() ?? .ended
            }
            guard exit == .reconnect, !stopped else { return }
            guard route.provider == "google-live", interactionID != nil, reconnects < 3 else {
                throw NetworkFault.response
            }
            reconnects += 1
            ready = false
            await update(.connecting)
            await audio.stop()
            try checkActive()
            await socket.close(event: "{\"event_type\":\"interaction.disconnect\"}", failed: false)
            try await connect()
            await update(.connected)
        }
    }

    private func transmit(_ input: MicrophoneFrames, socket: any LiveTransport) async throws -> Exit {
        for try await packet in input {
            try checkActive()
            guard !packet.isEmpty, packet.count % 2 == 0 else { throw VeyFault.malformed }
            // The tap also yields silence while the microphone is active, maintaining duplex timing.
            try await socket.send(LiveCodec.encode(route.provider, action: "audio", bytes: packet))
        }
        try checkActive()
        return .ended
    }

    private func receive(
        _ socket: any LiveTransport,
        update: @escaping @MainActor @Sendable (LiveSignal) -> Void
    ) async throws -> Exit {
        while !stopped {
            try checkActive()
            let bytes = try await socket.next()
            try checkActive()
            let frame = try LiveCodec.decode(route.provider, data: bytes)
            if frame.done {
                ready = false   // The peer already ended the session.
                return .ended
            }
            if frame.reconnect { return .reconnect }
            if frame.interrupted { await audio.flush() }
            if let audioBytes = frame.audio { try await audio.play(audioBytes) }
            if let text = captions.append(frame) { await update(.caption(text)) }
        }
        return .ended
    }

    func sendJPEG(_ bytes: Data) async throws {
        try checkActive()
        guard ready, route.provider == "google-live", let socket else { throw VeyFault.unavailable }
        let now = ContinuousClock.now
        if let lastFrame, lastFrame.duration(to: now) < .seconds(1) { throw NetworkFault.overloaded }
        guard bytes.count <= 1_048_576 else { throw NetworkFault.tooLarge }
        guard bytes.starts(with: [0xff, 0xd8, 0xff]) else { throw VeyFault.invalidFile }
        try MediaBytes.validateImage(bytes)
        lastFrame = now
        try await socket.send(LiveCodec.encode(route.provider, action: "video", bytes: bytes))
    }

    func shutdown(failed: Bool) async {
        if let cleanup {
            await cleanup.value
            return
        }
        if !failed && ready { socket?.prepareToClose() }
        stopped = true
        frames = nil
        let channel = socket
        socket = nil
        let event = ready ? try? LiveCodec.encode(route.provider, action: "close") : nil
        ready = false
        let device = audio
        let task = Task {
            await device.stop()
            await channel?.close(event: event, failed: failed)
        }
        cleanup = task
        await task.value
    }
}

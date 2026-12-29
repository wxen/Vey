// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

typealias MicrophoneFrames = AsyncThrowingStream<Data, Error>

protocol LiveAudioDevice: Sendable {
    func authorized() async -> Bool
    func start(inputRate: Int, outputRate: Int) async throws -> MicrophoneFrames
    func play(_ bytes: Data) async throws
    func flush() async
    func stop() async
}

/// The audio tap owns this converter for its entire lifetime. It is never
/// shared between calls. Only the tap callback accesses the reusable buffer.
private final class MicrophoneEncoder: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private let stream: MicrophoneFrames.Continuation
    private var consecutiveDrops = 0
    private let dropBudget: Int
    // AVFoundation in SDK 26 marks the converter callback Sendable. Keep the
    // borrowed input in this tap's one-shot slot for the synchronous conversion.
    // The callback captures the encoder only and never a mutable stack variable.
    private let inputLock = NSLock()
    private var pendingInput: AVAudioPCMBuffer?

    private func takeInput() -> AVAudioPCMBuffer? {
        inputLock.lock()
        defer { inputLock.unlock() }
        let value = pendingInput
        pendingInput = nil
        return value
    }

    init(format: AVAudioFormat, rate: Int, stream: MicrophoneFrames.Continuation, dropBudget: Int) throws {
        self.dropBudget = dropBudget
        guard
            let target = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Double(rate), channels: 1, interleaved: true),
            let converter = AVAudioConverter(from: format, to: target),
            let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(rate / 2))
        else { throw VeyFault.unavailable }
        converter.primeMethod = .none
        self.converter = converter
        self.output = output
        self.stream = stream
    }

    func receive(_ input: AVAudioPCMBuffer) {
        guard input.frameLength > 0 else { return }
        guard input.format == converter.inputFormat,
            Double(input.frameLength) <= input.format.sampleRate * 0.45
        else {
            stream.finish(throwing: VeyFault.unavailable)
            return
        }
        var error: NSError?
        inputLock.lock()
        pendingInput = input
        inputLock.unlock()
        output.frameLength = 0
        let status = converter.convert(to: output, error: &error) { [self] _, state in
            let chunk = takeInput()
            state.pointee = chunk == nil ? .noDataNow : .haveData
            return chunk
        }
        _ = takeInput()
        guard status != .error, let samples = output.int16ChannelData?[0] else {
            stream.finish(throwing: VeyFault.unavailable)
            return
        }
        guard output.frameLength > 0 else { return }
        let packet = Data(bytes: samples, count: Int(output.frameLength) * 2)
        // A transient network stall should not grow an unbounded microphone queue.
        switch stream.yield(packet) {
        case .enqueued: consecutiveDrops = 0
        case .dropped:
            consecutiveDrops += 1
            if consecutiveDrops > dropBudget { stream.finish(throwing: NetworkFault.overloaded) }
        case .terminated: break
        @unknown default: break
        }
    }
}

/// The actor owns the audio graph, interruption observers and playback budget.
actor SystemLiveAudio: LiveAudioDevice {
    private let inputOnly: Bool
    private let allowHaptics: Bool
    init(inputOnly: Bool = false, allowHaptics: Bool = false) {
        self.inputOnly = inputOnly
        self.allowHaptics = allowHaptics
    }
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var playerFormat: AVAudioFormat?
    private var microphone: MicrophoneFrames.Continuation?
    private var observers = [NSObjectProtocol]()
    private var queuedFrames = 0
    private var playbackEpoch: UInt64 = 0
    private var installedTap = false
    #if os(iOS)
        private var previousSession: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
        private var previousHaptics: Bool?
    #endif

    func authorized() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start(inputRate: Int, outputRate: Int) throws -> MicrophoneFrames {
        try Task.checkCancellation()
        guard engine == nil, [16_000, 24_000].contains(inputRate), outputRate == 24_000 else {
            throw VeyFault.config
        }
        do {
            #if os(iOS)
                let session = AVAudioSession.sharedInstance()
                previousSession = (session.category, session.mode, session.categoryOptions)
                if inputOnly {
                    if allowHaptics { previousHaptics = session.allowHapticsAndSystemSoundsDuringRecording }
                    try session.setCategory(.record, mode: .measurement)
                    if allowHaptics { try? session.setAllowHapticsAndSystemSoundsDuringRecording(true) }
                } else {
                    try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker])
                }
                try session.setActive(true)
            #endif
            let graph = AVAudioEngine()
            engine = graph
            let input = graph.inputNode
            // Voice processing provides echo cancellation on supported routes.
            // Some USB and Bluetooth devices supply their own processing.
            if !inputOnly { try? input.setVoiceProcessingEnabled(true) }
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate.isFinite, (8_000...192_000).contains(format.sampleRate),
                format.channelCount > 0,
                let output = AVAudioFormat(standardFormatWithSampleRate: Double(outputRate), channels: 1)
            else { throw VeyFault.unavailable }
            if !inputOnly {
                let speaker = AVAudioPlayerNode()
                player = speaker
                playerFormat = output
                graph.attach(speaker)
                #if compiler(>=6.4)
                    if #available(iOS 27, macOS 27, *) {
                        try graph.connectNode(speaker, to: graph.mainMixerNode, format: output)
                    } else {
                        graph.connect(speaker, to: graph.mainMixerNode, format: output)
                    }
                #else
                    graph.connect(speaker, to: graph.mainMixerNode, format: output)
                #endif
            }
            let pair = MicrophoneFrames.makeStream(
                bufferingPolicy: inputOnly ? .bufferingOldest(16) : .bufferingNewest(5))
            microphone = pair.continuation
            let encoder = try MicrophoneEncoder(
                format: format, rate: inputRate, stream: pair.continuation, dropBudget: inputOnly ? 0 : 8)
            let frames = AVAudioFrameCount(format.sampleRate * 0.1)
            #if compiler(>=6.4)
                if #available(iOS 27, macOS 27, *) {
                    try input.installAudioTap(onBus: 0, bufferSize: frames, format: nil) { buffer, _ in
                        encoder.receive(AVAudioPCMBuffer(copying: buffer))
                    }
                } else {
                    input.installTap(onBus: 0, bufferSize: frames, format: nil) { buffer, _ in
                        encoder.receive(buffer)
                    }
                }
            #else
                input.installTap(onBus: 0, bufferSize: frames, format: nil) { buffer, _ in
                    encoder.receive(buffer)
                }
            #endif
            installedTap = true
            graph.prepare()
            try graph.start()
            try Task.checkCancellation()
            observe(.AVAudioEngineConfigurationChange, object: graph, sink: pair.continuation)
            #if os(iOS)
                observe(AVAudioSession.interruptionNotification, object: nil, sink: pair.continuation)
            #endif
            return pair.stream
        } catch {
            stop()
            throw error
        }
    }

    private func observe(_ name: Notification.Name, object: AnyObject?, sink: MicrophoneFrames.Continuation) {
        let token = NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { _ in
            // Fail closed after an interruption or device change. A new call
            // renegotiates the actual sample rate and permissions.
            sink.finish(throwing: VeyFault.unavailable)
        }
        observers.append(token)
    }

    func play(_ bytes: Data) throws {
        try Task.checkCancellation()
        guard let player, let format = playerFormat, engine?.isRunning == true else {
            throw VeyFault.unavailable
        }
        guard !bytes.isEmpty, bytes.count % 2 == 0 else { throw NetworkFault.response }
        let count = bytes.count / 2
        guard count + queuedFrames <= Int(format.sampleRate) * 4 else { throw NetworkFault.overloaded }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
            let out = buffer.floatChannelData?[0]
        else { throw VeyFault.unavailable }
        buffer.frameLength = AVAudioFrameCount(count)
        bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for index in 0..<count {
                let sample = raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                out[index] = Float(Int16(littleEndian: sample)) / 32_768
            }
        }
        queuedFrames += count
        let epoch = playbackEpoch
        let complete: @Sendable () -> Void = { [weak self] in
            Task { await self?.played(count, epoch: epoch) }
        }
        #if compiler(>=6.4)
            if #available(iOS 27, macOS 27, *) {
                player.scheduleBuffer(
                    buffer, completionCallbackType: .dataPlayedBack, completionHandler: complete)
            } else {
                player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in complete() }
            }
        #else
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in complete() }
        #endif
        if !player.isPlaying {
            #if compiler(>=6.4)
                if #available(iOS 27, macOS 27, *) { try player.playAudio() } else { player.play() }
            #else
                player.play()
            #endif
        }
    }

    private func played(_ count: Int, epoch: UInt64) {
        if epoch == playbackEpoch { queuedFrames = max(0, queuedFrames - count) }
    }

    func flush() {
        playbackEpoch &+= 1
        queuedFrames = 0
        player?.stop()
        player?.reset()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        microphone?.finish()
        microphone = nil
        if installedTap { engine?.inputNode.removeTap(onBus: 0) }
        installedTap = false
        flush()
        engine?.stop()
        engine = nil
        player = nil
        playerFormat = nil
        #if os(iOS)
            if let previous = previousSession {
                previousSession = nil
                let session = AVAudioSession.sharedInstance()
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                if let previousHaptics {
                    self.previousHaptics = nil
                    try? session.setAllowHapticsAndSystemSoundsDuringRecording(previousHaptics)
                }
                try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
            }
        #endif
    }
}

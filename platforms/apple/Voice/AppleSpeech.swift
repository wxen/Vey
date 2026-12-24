// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation
import Speech

/// Require a matching installed Apple voice. Never leave the utterance's
/// voice unset, which would allow a different default voice or extension.
enum InstalledVoice {
    static func matches(identifier: String, language: String, requested: String) -> Bool {
        func tag(_ text: String) -> String {
            text.lowercased().replacingOccurrences(of: "_", with: "-")
        }
        return identifier.hasPrefix("com.apple.") && !language.isEmpty && tag(language) == tag(requested)
    }

    @MainActor static func resolve(_ language: String) -> AVSpeechSynthesisVoice? {
        func installed(_ voice: AVSpeechSynthesisVoice) -> AVSpeechSynthesisVoice? {
            guard !voice.voiceTraits.contains(.isPersonalVoice),
                matches(identifier: voice.identifier, language: voice.language, requested: language)
            else {
                return nil
            }
            return AVSpeechSynthesisVoice(identifier: voice.identifier)
        }
        if let preferred = AVSpeechSynthesisVoice(language: language),
            let voice = installed(preferred)
        {
            return voice
        }
        for voice in AVSpeechSynthesisVoice.speechVoices() {
            if let value = installed(voice) { return value }
        }
        return nil
    }
}

/// The audio callback and the recognition shutdown can arrive on different queues.
private final class LocalSpeechSink: @unchecked Sendable {
    private let lock = NSLock()
    private var input: SFSpeechAudioBufferRecognitionRequest?
    init(_ input: SFSpeechAudioBufferRecognitionRequest) { self.input = input }
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        input?.append(buffer)
    }
    func end() {
        lock.lock()
        let previous = input
        input = nil
        lock.unlock()
        previous?.endAudio()
    }
}

/// Local recognition never falls back to a network endpoint. A file-mode upload
/// starts only after finish, so a discarded recording stays on the device.
actor AppleSpeech: DictationSource {
    enum Mode: Sendable {
        case local(language: String, quality: Bool)
        case file(ServiceRoute)
    }

    private nonisolated let gate = DictationGate()
    private let mode: Mode
    private var engine: AVAudioEngine?
    private var sink: LocalSpeechSink?
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var recorder: AVAudioRecorder?
    private var audioFile: URL?
    private var installed = false
    private var closed = false
    private var observers = [NSObjectProtocol]()
    #if os(iOS)
        private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    #endif

    init(mode: Mode) { self.mode = mode }

    nonisolated func invalidate() { gate.invalidate() }

    private func check() throws {
        try gate.check()
        try Task.checkCancellation()
        if closed { throw CancellationError() }
    }

    func start(update: @escaping DictationUpdate) async throws {
        try check()
        if case .local(let language, _) = mode {
            guard SFSpeechRecognizer(locale: Locale(identifier: language))?.supportsOnDeviceRecognition == true
            else { throw VeyFault.native("local_speech") }
        }
        guard await AVAudioApplication.requestRecordPermission() else { throw VeyFault.permission }
        try check()
        if case .local = mode {
            let granted = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
            try check()
            guard granted else { throw VeyFault.native("speech_permission") }
        }
        do {
            #if os(iOS)
                let audio = AVAudioSession.sharedInstance()
                previous = (audio.category, audio.mode, audio.categoryOptions)
                try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
                try audio.setActive(true)
                observe(AVAudioSession.interruptionNotification, object: nil, update: update)
            #endif
            switch mode {
            case .file:
                let path = FileManager.default.temporaryDirectory.appendingPathComponent(
                    UUID().uuidString + ".m4a")
                audioFile = path
                let capture = try AVAudioRecorder(
                    url: path,
                    settings: [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: 24_000.0,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                    ])
                recorder = capture
                guard capture.record() else { throw VeyFault.unavailable }
            case .local(let language, let quality):
                try beginLocal(language: language, quality: quality, update: update)
            }
            try check()
        } catch {
            close()
            throw error
        }
    }

    private func beginLocal(language: String, quality: Bool, update: @escaping DictationUpdate) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)),
            recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
        else {
            throw VeyFault.native("local_speech")
        }
        self.recognizer = recognizer
        let audio = AVAudioEngine()
        engine = audio
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = quality
        request.taskHint = quality ? .dictation : .unspecified
        let node = audio.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, (8_000...192_000).contains(format.sampleRate),
            format.channelCount > 0
        else { throw VeyFault.unavailable }
        let frames = AVAudioFrameCount(format.sampleRate * (quality ? 0.1 : 0.24))
        let input = LocalSpeechSink(request)
        sink = input
        #if compiler(>=6.4)
            if #available(iOS 27, macOS 27, *) {
                try node.installAudioTap(onBus: 0, bufferSize: frames, format: nil) { buffer, _ in
                    input.append(AVAudioPCMBuffer(copying: buffer))
                }
            } else {
                node.installTap(onBus: 0, bufferSize: frames, format: nil) { buffer, _ in input.append(buffer) }
            }
        #else
            node.installTap(onBus: 0, bufferSize: frames, format: nil) { buffer, _ in input.append(buffer) }
        #endif
        installed = true
        recognition = recognizer.recognitionTask(with: request) { result, error in
            let value = result?.bestTranscription.formattedString ?? ""
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                if failed {
                    update(.failed(VeyFault.native("local_speech")))
                } else if final {
                    update(.complete(value))
                } else if !value.isEmpty {
                    update(.interim(value))
                }
            }
        }
        audio.prepare()
        try audio.start()
        observe(.AVAudioEngineConfigurationChange, object: audio, update: update)
    }

    private func observe(_ name: Notification.Name, object: AnyObject?, update: @escaping DictationUpdate) {
        let entry = NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { _ in
            Task { @MainActor in update(.failed(VeyFault.unavailable)) }
        }
        observers.append(entry)
    }

    private func stopInput() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        if installed {
            engine?.inputNode.removeTap(onBus: 0)
            installed = false
        }
        engine?.stop()
        engine = nil
        recorder?.stop()
        recorder = nil
        sink?.end()
        sink = nil
        #if os(iOS)
            if let previous {
                self.previous = nil
                let session = AVAudioSession.sharedInstance()
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
            }
        #endif
    }

    func pauseCapture() { stopInput() }

    func finish() async throws -> String? {
        try check()
        stopInput()
        switch mode {
        case .file(let route):
            guard let audioFile else { throw VeyFault.invalidFile }
            try check()
            let result = try await MediaEngine.transcribe(audioFile, route: route)
            try check()
            return result
        case .local:
            // The final recognition callback normally commits first and cancels this timeout.
            try await Task.sleep(for: .milliseconds(1_500))
            try check()
            return nil
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        stopInput()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        if let audioFile { try? FileManager.default.removeItem(at: audioFile) }
        audioFile = nil
    }
}

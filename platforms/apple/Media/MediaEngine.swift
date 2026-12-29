// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Single-use clients keep credentials, pending jobs and decoded data scoped to one action.
enum MediaEngine {
    static func image(_ prompt: String, input: Data?, route: ServiceRoute) async throws -> Data {
        try await MediaClient(route: route).image(prompt, input: input)
    }

    static func video(_ prompt: String, route: ServiceRoute) async throws -> Data {
        try await video(prompt, route: route, hosted: false)
    }

    /// The caller must obtain consent for temporary storage at the provider before setting hosted.
    static func video(_ prompt: String, route: ServiceRoute, hosted: Bool) async throws -> Data {
        try await MediaClient(route: route).video(prompt, hosted: hosted)
    }

    /// Dictation resolves App language before upload. Callers without a preference retain SDK detection.
    static func transcriptionLanguage(model: String, language: String) -> String? {
        // Custom adapters such as whisper-local require the original detect_language query.
        guard ["nova-3", "nova-3-general", "nova-2", "nova-2-general"].contains(model) else { return nil }
        switch language.replacingOccurrences(of: "_", with: "-").lowercased() {
        case "zh", "zh-cn", "zh-hans": return "zh-CN"
        case "zh-hk": return "zh-HK"
        case "en", "en-us": return "en-US"
        case "ja", "ja-jp": return "ja"
        default: return nil
        }
    }

    // Only the bundled, same-machine file service documents 422 as a
    // successful decode with no recognized words. Preserve generic errors for
    // hosted APIs, custom paths and adapters using another protocol.
    static func localWhisperFile(_ route: ServiceRoute) -> Bool {
        guard route.provider == "deepgram", route.model == "whisper-local",
            route.proxyID == nil, route.proxyURL == nil, !route.directOnProxyAuth,
            let port = URLComponents(string: route.baseURL)?.port, (1024...65535).contains(port)
        else { return false }
        return route.baseURL == "http://127.0.0.1:\(port)"
    }

    static func transcribe(_ file: URL, route: ServiceRoute, language: String = "auto") async throws -> String {
        try await MediaClient(route: route).transcribe(file, language: language)
    }

    static func speak(_ text: String, route: ServiceRoute) async throws -> Data {
        try await MediaClient(route: route).speak(text)
    }
}

/// Both the network and polling clock can be replaced by deterministic test fixtures.
protocol MediaTransport: Sendable {
    func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse)
    func wait(seconds: Int) async throws
}

struct MediaWire: MediaTransport {
    func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse) {
        try await Wire.data(request, route: route, limit: limit)
    }

    func wait(seconds: Int) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}

/// Media processing runs on this actor, including file access, transcoding, and JSON decoding.
actor MediaClient {
    private let route: ServiceRoute
    private let transport: any MediaTransport
    private static let mib = 1_048_576
    private static let generatedImageLimit = 24 * mib
    private static let videoLimit = 48 * mib
    private static let clipLimit = 24 * mib

    init(route: ServiceRoute, transport: any MediaTransport = MediaWire()) {
        self.route = route
        self.transport = transport
    }

    private func build(_ expected: String, fields: Object, op: String = "request") throws -> URLRequest {
        try Task.checkCancellation()
        guard route.provider == expected else { throw VeyFault.config }
        var args = fields
        args["op"] = op
        args["provider"] = route.provider
        args["model"] = route.model
        args["baseURL"] = route.baseURL
        args["apiKey"] = route.apiKey
        args["allowLocalHTTP"] = true
        return try Native.request(Native.provider(args), for: route)
    }

    private func fetch(_ request: URLRequest, limit: Int) async throws -> Data {
        try Task.checkCancellation()
        guard let url = request.url, route.accepts(url) else { throw NetworkFault.originMismatch }
        let (bytes, response) = try await transport.data(request, route: route, limit: limit)
        try Task.checkCancellation()
        guard response.url == url else { throw NetworkFault.originMismatch }
        guard (200...299).contains(response.statusCode) else { throw NetworkFault.http(response.statusCode) }
        guard bytes.count <= limit else { throw NetworkFault.tooLarge }
        guard !bytes.isEmpty else { throw NetworkFault.response }
        return bytes
    }

    private func prompt(_ text: String) throws -> String {
        try Task.checkCancellation()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw VeyFault.malformed }
        return trimmed
    }

    func image(_ prompt: String, input: Data?) async throws -> Data {
        let request: URLRequest = try autoreleasepool {
            var fields: Object = ["prompt": try self.prompt(prompt), "format": "png"]
            if let input {
                let part = try MediaBytes.prepareImage(input)
                fields["images"] = [["mimeType": part.mime, "data": part.bytes.base64EncodedString()]]
            }
            return try build("openai-image", fields: fields)
        }
        let response = try await fetch(request, limit: Self.generatedImageLimit)
        // Direct decoding avoids copying a multi-megabyte base64 string into the C ABI.
        return try autoreleasepool {
            guard let encoded = try Native.object(response).objects("data").first?["b64_json"] as? String,
                let image = Data(base64Encoded: encoded)
            else { throw NetworkFault.response }
            try MediaBytes.validateImage(image)
            return image
        }
    }

    func video(_ prompt: String, hosted: Bool) async throws -> Data {
        let request = try build(
            "google-video",
            fields: [
                "prompt": try self.prompt(prompt), "hosted": hosted,
            ])
        let body = try await fetch(request, limit: Self.videoLimit)
        let first = try MediaVideoStep.decode(body)
        return try await resolveVideo(first, hosted: hosted || route.model.hasPrefix("veo-"))
    }

    private func resolveVideo(_ first: MediaVideoStep, hosted: Bool) async throws -> Data {
        var item = first
        var pause = 1
        let deadline = ContinuousClock.now.advanced(by: .seconds(900))
        // Poll an existing resource only. A failed poll must never create another billable job.
        for _ in 0..<96 {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            switch item {
            case .inline(let bytes):
                return try MediaBytes.video(bytes)
            case .location(let uri):
                guard hosted else { throw NetworkFault.response }
                item = .pending(try fileHandle(uri))
            case .available(let name):
                let file = try fileHandle(name)
                guard hosted else { throw NetworkFault.response }
                let request = try build("google-video", fields: ["name": file, "download": true], op: "poll")
                return try MediaBytes.video(await fetch(request, limit: Self.videoLimit))
            case .pending(let name):
                guard hosted else { throw NetworkFault.response }
                let request = try build("google-video", fields: ["name": name], op: "poll")
                try await transport.wait(seconds: pause)
                pause = min(pause * 2, 12)
                do {
                    let next = try MediaVideoStep.decode(await fetch(request, limit: 2 * Self.mib))
                    // A status response must refer to the resource that was queried.
                    switch next {
                    case .pending(let echoed), .available(let echoed):
                        guard name == echoed else { throw NetworkFault.originMismatch }
                    default: break
                    }
                    item = next
                } catch NetworkFault.http(let status) where [429, 502, 503, 504].contains(status) {
                    continue
                }
            }
        }
        throw URLError(.timedOut)
    }

    /// Extract only the logical file handle. The SDK rebuilds a URL under the original API root.
    private func fileHandle(_ resource: String) throws -> String {
        var name = resource
        if !resource.hasPrefix("files/") {
            guard let url = URL(string: resource), route.accepts(url), url.scheme == "https",
                let base = URL(string: route.baseURL),
                let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                !parts.percentEncodedPath.contains("%")
            else { throw NetworkFault.originMismatch }
            let root = base.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let path = parts.percentEncodedPath
            let prefixes = ["/" + root + "/files/", "/download/" + root + "/files/"]
            guard let prefix = prefixes.first(where: { path.hasPrefix($0) }) else {
                throw NetworkFault.originMismatch
            }
            name = "files/" + path.dropFirst(prefix.count)
            if name.hasSuffix(":download") { name.removeLast(":download".count) }
        }
        let id = name.dropFirst("files/".count)
        guard !id.isEmpty, id.utf8.count <= 256, id != ".", id != "..",
            id.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                    || [45, 46, 95].contains($0)
            })
        else {
            throw NetworkFault.originMismatch
        }
        return name
    }

    func speak(_ text: String) async throws -> Data {
        let voice = route.voice.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = try build(
            "elevenlabs",
            fields: [
                "text": try prompt(text),
                "voice": voice.isEmpty ? "JBFqnCBsd6RMkjVDRZzb" : voice,
                "format": "mp3_44100_128",
            ])
        let audio = try await fetch(request, limit: Self.clipLimit)
        guard MediaBytes.isMP3(audio) else { throw NetworkFault.response }
        return audio
    }

    func transcribe(_ file: URL, language: String = "auto") async throws -> String {
        try Task.checkCancellation()
        guard route.provider == "deepgram", file.isFileURL else { throw VeyFault.config }
        let bytes: Data = try autoreleasepool {
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            let properties = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard properties.isRegularFile == true else { throw VeyFault.invalidFile }
            guard let size = properties.fileSize, size > 0, size <= Self.clipLimit else {
                throw NetworkFault.tooLarge
            }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: Self.clipLimit + 1),
                data.count == size
            else { throw VeyFault.invalidFile }
            return data
        }
        let mime = try MediaBytes.audioMIME(bytes, extension: file.pathExtension)
        var fields: Object = ["mimeType": mime, "stream": false]
        fields["language"] = MediaEngine.transcriptionLanguage(model: route.model, language: language)
        var request = try build("deepgram", fields: fields)
        request.httpBody = bytes
        let response: Data
        do {
            response = try await fetch(request, limit: 4 * Self.mib)
        } catch NetworkFault.http(422) where MediaEngine.localWhisperFile(route) {
            try Task.checkCancellation()
            throw VeyFault.native("speech_empty")
        }
        let payload = try Native.object(response)
        let results = try Native.provider(["op": "parse", "provider": route.provider, "data": payload])
        guard results.flag("done"), let text = results["text"] as? String else { throw NetworkFault.response }
        let transcript = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if transcript.isEmpty {
            // The SDK also normalizes a missing or null transcript to an empty string.
            guard let channel = payload.object("results").objects("channels").first,
                let alternative = channel.objects("alternatives").first,
                alternative["transcript"] is String,
                alternative["words"] == nil || (alternative["words"] as? [Object])?.isEmpty == true
            else { throw NetworkFault.response }
            throw VeyFault.native("speech_empty")
        }
        return transcript
    }
}

private enum MediaVideoStep {
    case inline(Data)
    case location(String)
    case pending(String)
    case available(String)

    static func decode(_ data: Data) throws -> Self {
        try autoreleasepool {
            let json = try Native.object(data)
            guard json["error"] == nil || json["error"] is NSNull else { throw NetworkFault.response }
            var video = json.object("output_video")
            if let steps = json["steps"] as? [Object] {
                video = [:]
                for step in steps {
                    if step.string("type") == "user_input" { video = [:] }
                    if step.string("type") == "model_output",
                        let clip = step.objects("content").last(where: { $0.string("type") == "video" })
                    {
                        video = clip
                    }
                }
            }
            if let encoded = video["data"] as? String, let bytes = Data(base64Encoded: encoded) {
                return .inline(bytes)
            }
            if let uri = video["uri"] as? String { return .location(uri) }
            let name = json.string("name")
            guard !name.isEmpty else { throw NetworkFault.response }
            if name.hasPrefix("files/") {
                switch json.string("state") {
                case "ACTIVE": return .available(name)
                case "PROCESSING": return .pending(name)
                default: throw NetworkFault.response
                }
            }
            if !json.flag("done") { return .pending(name) }
            let output = json.object("response").object("generateVideoResponse")
            guard let sample = output.objects("generatedSamples").first else { throw NetworkFault.response }
            let uri = sample.object("video").string("uri")
            guard !uri.isEmpty else { throw NetworkFault.response }
            return .location(uri)
        }
    }
}

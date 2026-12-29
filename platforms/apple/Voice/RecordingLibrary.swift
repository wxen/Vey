// SPDX-License-Identifier: MIT
import AVFoundation
import Darwin
import Foundation

struct VoiceClip: Equatable, Identifiable, Sendable {
    let id: String
    let url: URL
    let created: Date
    let seconds: Double
    let bytes: Int
    let language: String
    let mode: String
    let temporary: Bool
    let partial: Bool
}

/// Device-local dictation takes. Only this actor publishes a capture, and
/// neither publication nor expiration moves a recorder's destination.
actor RecordingLibrary {
    static let shared = RecordingLibrary()

    private enum Failure: Error { case invalid, unavailable }

    private static let maxBytes = 24 * 1_048_576
    private static let maxSeconds = 3_600.0
    private static let maxMetadata = 2_048
    private static let formats = ["wav", "m4a"]
    private static let modes = ["local", "file", "flux", "nova"]

    private struct Folders {
        let root: URL
        let history: URL
        let temporary: URL
        let pending: URL

        init(_ root: URL) {
            self.root = root
            history = root.appendingPathComponent("History", isDirectory: true)
            temporary = root.appendingPathComponent("Temporary", isDirectory: true)
            pending = root.appendingPathComponent("Pending", isDirectory: true)
        }

        var all: [URL] { [root, history, temporary, pending] }

        func marker(for url: URL) -> URL {
            pending.appendingPathComponent(url.lastPathComponent).appendingPathExtension("pending")
        }

        func isTemporary(_ url: URL) throws -> Bool {
            let name = url.lastPathComponent
            guard Self.isTake(name) else { throw Failure.invalid }
            if url == temporary.appendingPathComponent(name) { return true }
            guard url == history.appendingPathComponent(name) else { throw Failure.invalid }
            return false
        }

        static func isTake(_ name: String) -> Bool {
            let id = String(name.prefix(36))
            return UUID(uuidString: id)?.uuidString == id && formats.contains { name == id + "." + $0 }
        }
    }

    // Persist file identity so that a different recording substituted at the
    // same path cannot be mistaken for the take selected by the user.
    private struct Stamp: Codable, Equatable {
        let inode: UInt64
        let bytes: Int
        let modified: Int
        let nanoseconds: Int

        init(_ info: stat) {
            inode = info.st_ino
            bytes = Int(info.st_size)
            modified = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    /// The filename supplies the ID. Metadata never contains an absolute
    /// path, transcript, chat identifier, account or provider configuration.
    private struct Record: Codable {
        let created: Date
        let seconds: Double
        let stamp: Stamp
        let language: String
        let mode: String
        let partial: Bool

        func clip(_ url: URL, temporary: Bool) -> VoiceClip {
            VoiceClip(
                id: url.deletingPathExtension().lastPathComponent, url: url, created: created,
                seconds: seconds, bytes: stamp.bytes, language: language, mode: mode,
                temporary: temporary, partial: partial)
        }
    }

    private let override: URL?
    private var folders: Folders?
    private var historyRevision: UInt64 = 0
    private var cleanupWaiters: [CheckedContinuation<Void, Never>]?
    private var reservations = [URL: Date]()
    private var ephemeral = [URL: Record]()

    init(root: URL? = nil) { override = root }

    func reserve(fileExtension: String, temporary: Bool) throws -> URL {
        guard Self.formats.contains(fileExtension) else { throw Failure.invalid }
        let folders = try prepare()
        let name = UUID().uuidString + "." + fileExtension
        let url = (temporary ? folders.temporary : folders.history).appendingPathComponent(name)
        guard try info(url) == nil, try info(sidecar(url)) == nil else { throw Failure.invalid }
        if !temporary {
            // A crash can strand audio before keep(). This tiny marker lets
            // launch cleanup inspect unfinished takes without reading history.
            let marker = folders.marker(for: url)
            try Data().write(to: marker, options: .withoutOverwriting)
            try protect(marker)
        }
        reservations[url] = Date()
        return url
    }

    func keep(_ url: URL, mode: String, language: String, partial: Bool) async throws -> VoiceClip {
        await waitForCleanup()
        let folders = try prepare()
        let temporary = try folders.isTemporary(url)
        guard let created = reservations[url] else {
            return try verified(url, temporary: temporary)
        }
        guard Self.modes.contains(mode), let original = try stamp(url),
            (1...Self.maxBytes).contains(original.bytes)
        else { throw Failure.invalid }
        try protect(url)
        let seconds = try probe(url)
        guard try stamp(url) == original else { throw Failure.invalid }
        let record = Record(
            created: created, seconds: seconds, stamp: original, language: Self.languageTag(language),
            mode: mode, partial: partial)
        if temporary {
            ephemeral[url] = record
        } else {
            let marker = folders.marker(for: url)
            let metadata = sidecar(url)
            guard try stamp(marker) != nil, try info(metadata) == nil else { throw Failure.invalid }
            let data = try JSONEncoder().encode(record)
            guard data.count <= Self.maxMetadata else { throw Failure.invalid }
            #if os(iOS)
                try data.write(to: marker, options: [.atomic, .completeFileProtection])
            #else
                try data.write(to: marker, options: .atomic)
            #endif
            // Publish only fully protected metadata. The same-volume rename
            // commits the take and clears its pending marker in one operation.
            try protect(marker)
            try FileManager.default.moveItem(at: marker, to: metadata)
        }
        reservations[url] = nil
        if !temporary { changed() }
        return record.clip(url, temporary: temporary)
    }

    func discard(_ url: URL) throws {
        let folders = try prepare()
        let temporary = try folders.isTemporary(url)
        if reservations[url] != nil || ephemeral[url] != nil {
            if let saved = ephemeral[url], let actual = try stamp(url), actual != saved.stamp {
                throw Failure.invalid
            }
            try remove(url)
            if !temporary { try remove(folders.marker(for: url)) }
            reservations[url] = nil
            ephemeral[url] = nil
            return
        }
        guard !temporary, try info(sidecar(url)) != nil else {
            guard try info(url) == nil else { throw Failure.invalid }
            return
        }
        let record = try readRecord(url)
        if let actual = try stamp(url) {
            guard actual == record.stamp else { throw Failure.invalid }
            try remove(url)
        }
        defer { changed() }
        try remove(sidecar(url))
    }

    func recordings() async throws -> [VoiceClip] {
        while true {
            try Task.checkCancellation()
            await waitForCleanup()
            try Task.checkCancellation()
            let revision = historyRevision
            var clips = [VoiceClip]()
            try await visitHistory(reading: revision) { clips.append($0) }
            guard historyRevision == revision, cleanupWaiters == nil else { continue }
            try Task.checkCancellation()
            clips.sort { $0.created == $1.created ? $0.id > $1.id : $0.created > $1.created }
            try Task.checkCancellation()
            return clips
        }
    }

    func file(for clip: VoiceClip) async throws -> URL {
        if !clip.temporary { await waitForCleanup() }
        let temporary = try prepare().isTemporary(clip.url)
        guard temporary == clip.temporary, try verified(clip.url, temporary: temporary) == clip else {
            throw Failure.invalid
        }
        return clip.url
    }

    /// Clean abandoned reservations on first use even for the default
    /// unlimited policy. A long-lived session sleeps until the next expiry.
    func maintain(minutes: Int, now: Date = Date()) async throws -> TimeInterval? {
        await waitForCleanup()
        _ = try prepare()
        guard minutes > 0 else { return nil }
        try Task.checkCancellation()
        cleanupWaiters = []
        defer { finishCleanup() }
        let lifetime = Double(minutes) * 60
        var next = now.addingTimeInterval(lifetime)
        var changedHistory = false
        defer { if changedHistory { changed() } }
        try await visitHistory { clip in
            let deadline = clip.created.addingTimeInterval(lifetime)
            if deadline <= now {
                try remove(clip.url)
                changedHistory = true
                try remove(sidecar(clip.url))
            } else {
                next = min(next, deadline)
            }
        }
        // A new take cannot expire before the current policy period.
        // Check again on foregrounding or when the policy changes.
        return max(1, min(next.timeIntervalSince(now), 86_400))
    }

    func prune(olderThan date: Date) async throws -> Int {
        await waitForCleanup()
        cleanupWaiters = []
        defer { finishCleanup() }
        var removed = 0
        defer { if removed > 0 { changed() } }
        try await visitHistory { clip in
            guard clip.created < date else { return }
            try remove(clip.url)
            removed += 1
            try remove(sidecar(clip.url))
        }
        return removed
    }

    func endTemporary() throws {
        let folder = try prepare().temporary
        let active = reservations.keys.filter { $0.deletingLastPathComponent() == folder }
        var failure: Error?
        for url in active + ephemeral.keys {
            do { try discard(url) } catch { failure = error }
        }
        if let failure { throw failure }
    }

    // Do not let a read return an expired take between cleanup batches.
    // Reserving a new take and ending temporary capture still proceed.
    private func waitForCleanup() async {
        while cleanupWaiters != nil {
            await withCheckedContinuation { waiter in cleanupWaiters?.append(waiter) }
        }
    }

    private func finishCleanup() {
        let readers = cleanupWaiters
        cleanupWaiters = nil
        readers?.forEach { $0.resume() }
    }

    private func changed() {
        historyRevision &+= 1
        NotificationCenter.default.post(name: Notification.Name("vey.recordingsChanged"), object: nil)
    }

    private static func languageTag(_ value: String) -> String {
        guard value != "auto", value.utf8.count <= 16,
            value.range(
                of: #"\A[a-zA-Z]{2,3}(?:[-_][a-zA-Z]{4})?(?:[-_](?:[a-zA-Z]{2}|[0-9]{3}))?\z"#,
                options: .regularExpression) != nil
        else { return "auto" }
        return value
    }

    private func sidecar(_ url: URL) -> URL { url.appendingPathExtension("json") }

    private func readRecord(_ url: URL) throws -> Record {
        try readMetadata(sidecar(url))
    }

    private func readMetadata(_ metadata: URL) throws -> Record {
        guard let saved = try stamp(metadata), (1...Self.maxMetadata).contains(saved.bytes) else {
            throw Failure.invalid
        }
        let data = try prefix(metadata, limit: Self.maxMetadata + 1)
        guard data.count == saved.bytes, let record = try? JSONDecoder().decode(Record.self, from: data),
            (1...Self.maxBytes).contains(record.stamp.bytes), record.seconds > 0,
            record.seconds <= Self.maxSeconds, (Date.distantPast...Date.distantFuture).contains(record.created),
            Self.modes.contains(record.mode), Self.languageTag(record.language) == record.language
        else { throw Failure.invalid }
        return record
    }

    private func verified(_ url: URL, temporary: Bool) throws -> VoiceClip {
        let record: Record
        if temporary {
            guard let value = ephemeral[url] else { throw Failure.invalid }
            record = value
        } else {
            record = try readRecord(url)
        }
        guard try stamp(url) == record.stamp, try probe(url) == record.seconds,
            try stamp(url) == record.stamp
        else { throw Failure.invalid }
        return record.clip(url, temporary: temporary)
    }

    // Only inspect sidecars and stat the corresponding audio. Playback and
    // retries independently re-open and probe the specific selected take.
    private func visitHistory(reading revision: UInt64? = nil, _ visit: (VoiceClip) throws -> Void) async throws {
        let history = try prepare().history
        guard let anchor = try info(history) else { throw Failure.unavailable }
        var failure: Error?
        guard let entries = FileManager.default.enumerator(
            at: history, includingPropertiesForKeys: [],
            options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles],
            errorHandler: { _, error in failure = error; return false }
        ) else { throw Failure.unavailable }
        // Iterate incrementally. A full array of names can block the first
        // reservation and grows with every saved take.
        var index = 0
        while let entry = autoreleasepool(invoking: { (entries.nextObject() as? URL)?.lastPathComponent }) {
            index += 1
            if index.isMultiple(of: 32) {
                await Task.yield()
                try Task.checkCancellation()
                if let revision {
                    await waitForCleanup()
                    // The caller discards this pass if the library changed.
                    guard revision == historyRevision else { return }
                }
                try checkDirectory(history)
                guard let current = try info(history), current.st_ino == anchor.st_ino,
                    current.st_dev == anchor.st_dev
                else { throw Failure.invalid }
            }
            try Task.checkCancellation()
            guard entry.hasSuffix(".json") else { continue }
            // Bind every name to the verified sandbox folder.
            let name = String(entry.dropLast(5))
            guard Folders.isTake(name) else { continue }
            let url = history.appendingPathComponent(name)
            let record: Record
            do {
                record = try readRecord(url)
                guard try stamp(url) == record.stamp else { continue }
            } catch Failure.invalid {
                continue
            }
            try visit(record.clip(url, temporary: false))
        }
        if let failure { throw failure }
    }

    private func probe(_ url: URL) throws -> Double {
        let header = try prefix(url, limit: 12)
        let wav = url.pathExtension == "wav"
        guard header.count == 12,
            wav
                ? header.starts(with: "RIFF".utf8) && header.suffix(4).elementsEqual("WAVE".utf8)
                : header.dropFirst(4).starts(with: "ftyp".utf8)
        else { throw Failure.invalid }
        let audio = try AVAudioFile(forReading: url)
        let format = audio.processingFormat
        let seconds = Double(audio.length) / format.sampleRate
        let encoding = audio.fileFormat.streamDescription.pointee.mFormatID
        guard encoding == (wav ? kAudioFormatLinearPCM : kAudioFormatMPEG4AAC),
            (8_000...192_000).contains(format.sampleRate), (1...2).contains(format.channelCount),
            seconds > 0, seconds <= Self.maxSeconds,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)
        else { throw Failure.invalid }
        try audio.read(into: buffer, frameCount: buffer.frameCapacity)
        guard buffer.frameLength > 0 else { throw Failure.invalid }
        return seconds
    }

    private func prepare() throws -> Folders {
        if let folders {
            for folder in folders.all { try checkDirectory(folder) }
            return folders
        }
        let root: URL
        if let override {
            guard override.isFileURL, override.baseURL == nil, [nil, ""].contains(override.host),
                !override.pathComponents.contains(".."), !override.path.contains("\0"),
                !override.lastPathComponent.isEmpty, override.path != "/"
            else { throw Failure.invalid }
            root = override.deletingLastPathComponent().resolvingSymlinksInPath()
                .appendingPathComponent(override.lastPathComponent, isDirectory: true)
        } else {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let app = support.resolvingSymlinksInPath()
                .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Vey", isDirectory: true)
            try createDirectory(app)
            root = app.appendingPathComponent("DictationAudio", isDirectory: true)
        }
        let paths = Folders(root)
        for folder in paths.all {
            try createDirectory(folder)
            try protect(folder, directory: true)
        }
        try enumerate(paths.temporary) { url in
            guard Folders.isTake(url.lastPathComponent) else { return }
            do { try remove(url) } catch Failure.invalid { return }
        }
        try enumerate(paths.pending) { entry in
            guard entry.pathExtension == "pending" else { return }
            let name = entry.deletingPathExtension().lastPathComponent
            guard Folders.isTake(name) else { return }
            let url = paths.history.appendingPathComponent(name)
            let marker = paths.marker(for: url)
            do {
                guard let marked = try stamp(marker) else { return }
                if try info(sidecar(url)) != nil {
                    try remove(marker)
                    return
                }
                // A zero-length reservation never reached keep(). In
                // particular, a cancelled gesture cannot be recovered.
                if marked.bytes == 0 {
                    try remove(url)
                    try remove(marker)
                    return
                }
                // Only keep() writes a complete record here. A process exit
                // between that write and the final rename must not erase it.
                let record = try readMetadata(marker)
                guard try stamp(url) == record.stamp, (try? probe(url)) == record.seconds,
                    try stamp(url) == record.stamp, try stamp(marker) == marked
                else { return }
                try protect(url)
                try protect(marker)
                try FileManager.default.moveItem(at: marker, to: sidecar(url))
            } catch Failure.invalid { return }
        }
        folders = paths
        return paths
    }

    private func enumerate(_ directory: URL, _ visit: (URL) throws -> Void) throws {
        var failure: Error?
        guard
            let entries = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: [],
                options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles],
                errorHandler: { _, error in
                    failure = error; return false
                })
        else { throw Failure.unavailable }
        for case let url as URL in entries { try autoreleasepool { try visit(url) } }
        if let failure { throw failure }
    }

    private func createDirectory(_ url: URL) throws {
        if try info(url) == nil {
            try FileManager.default.createDirectory(
                at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try checkDirectory(url)
    }

    private func checkDirectory(_ url: URL) throws {
        guard let item = try info(url), item.st_mode & S_IFMT == S_IFDIR,
            item.st_uid == geteuid(), url.resolvingSymlinksInPath().path == url.path
        else { throw Failure.invalid }
    }

    private func protect(_ url: URL, directory: Bool = false) throws {
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: directory ? 0o700 : 0o600]
        #if os(iOS)
            attributes[.protectionKey] = FileProtectionType.complete
        #endif
        try FileManager.default.setAttributes(attributes, ofItemAtPath: url.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        try target.setResourceValues(values)
    }

    private func info(_ url: URL) throws -> stat? {
        var value = stat()
        if lstat(url.path, &value) == 0 { return value }
        if errno == ENOENT { return nil }
        throw Failure.unavailable
    }

    private func stamp(_ url: URL) throws -> Stamp? {
        guard let item = try info(url) else { return nil }
        guard item.st_mode & S_IFMT == S_IFREG, item.st_nlink == 1, item.st_uid == geteuid() else {
            throw Failure.invalid
        }
        return Stamp(item)
    }

    private func remove(_ url: URL) throws {
        guard try stamp(url) != nil else { return }
        guard unlink(url.path) == 0 || errno == ENOENT else { throw Failure.unavailable }
    }

    private func prefix(_ url: URL, limit: Int) throws -> Data {
        // A system-owned component of the iOS sandbox path can be an alias
        // (e.g. /var). Validate the app directory and its open descriptor,
        // then apply no-follow to the entire relative path beneath it.
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        try checkDirectory(parent)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0"),
              let expected = try stamp(url), let container = try info(parent)
        else { throw Failure.invalid }
        let directory = Darwin.open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard directory >= 0 else { throw Failure.unavailable }
        defer { Darwin.close(directory) }
        var opened = stat()
        guard fstat(directory, &opened) == 0, opened.st_mode & S_IFMT == S_IFDIR,
              opened.st_uid == geteuid(), opened.st_ino == container.st_ino, opened.st_dev == container.st_dev
        else { throw Failure.invalid }
        let fd = Darwin.openat(directory, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var item = stat()
        guard fstat(fd, &item) == 0, item.st_mode & S_IFMT == S_IFREG, item.st_nlink == 1,
            item.st_uid == geteuid(), item.st_dev == opened.st_dev, Stamp(item) == expected,
            let data = try handle.read(upToCount: limit)
        else { throw Failure.invalid }
        return data
    }
}

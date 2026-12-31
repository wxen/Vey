import Foundation

enum Home {
    static func directory(_ component: String? = nil) throws -> URL {
        let manager = FileManager.default
        var base = try manager.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        base.appendPathComponent(Bundle.main.bundleIdentifier ?? "Vey", isDirectory: true)
        if let component { base.appendPathComponent(component, isDirectory: true) }
        try manager.createDirectory(
            at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try base.setResourceValues(options)
        return base
    }
    static func asset(_ name: String) throws -> URL {
        guard name.count <= 96, !name.isEmpty, !name.hasPrefix("."),
            name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) })
        else { throw VeyFault.invalidFile }
        let folder = name.hasPrefix("tmp-") ? try temporaryMedia() : try directory("media")
        return folder.appendingPathComponent(name)
    }
    private static func temporaryMedia() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent((Bundle.main.bundleIdentifier ?? "Vey") + ".transient", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }
    static func purgeTemporaryMedia() {
        guard let folder = try? temporaryMedia(),
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return }
        for file in files where file.lastPathComponent.hasPrefix("tmp-") {
            try? FileManager.default.removeItem(at: file)
        }
    }
    static func discardAsset(_ name: String) {
        guard let url = try? asset(name) else { return }
        try? FileManager.default.removeItem(at: url)
    }
    static func save(_ data: Data, extension ext: String, temporary: Bool = false) throws -> String {
        try Task.checkCancellation()
        let name = (temporary ? "tmp-" : "") + uuid() + "." + ext
        try data.write(to: asset(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if Task.isCancelled { discardAsset(name); throw CancellationError() }
        return name
    }
}
/// Local confirmation snapshot. Never part of a message or a transfer packet.
struct NoteCorrectionReview: Identifiable, Sendable {
    let thread: String
    let original: Recall
    let id: String
    let restore: Bool

    var originalPreview: String {
        let text = original.text.prefix(121).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(text.prefix(120)) + (original.text.count > 120 ? "…" : "")
    }
}

actor LocalStore {
    let origin: String
    private let handle: OpaquePointer?
    init(at file: URL? = nil, origin: String) {
        self.origin = origin
        let url = file ?? (try? Home.directory().appendingPathComponent("chats.sqlite"))
        handle = url.flatMap { vey_store_open($0.path) }
    }
    deinit { if let handle { vey_store_close(handle) } }
    struct WindowPage: Decodable {
        struct Row: Decodable { let data: Message; let order: Int }
        let ok: Bool
        let error: String?
        let more: Bool?
        let records: [Row]?
    }

    /// Parse the native model window directly into typed rows. Re-encoding
    /// every Foundation dictionary is costly for thousands of small messages.
    func messageWindow(thread: String, endingAt: String, extended: Bool, bytes: Int) throws -> WindowPage {
        guard let handle else { throw VeyFault.database }
        let request: Object = [
            "op": "window", "parent": thread, "id": endingAt, "extended": extended,
            "limit": extended ? 12_288 : 512, "bytes": bytes, "localPageNotices": true,
        ]
        guard let reply = vey_store_call(handle, try Native.json(request)) else { throw VeyFault.database }
        defer { vey_store_release(reply) }
        return try autoreleasepool {
            let data = Data(bytesNoCopy: reply, count: strlen(reply), deallocator: .none)
            return try JSONDecoder().decode(WindowPage.self, from: data)
        }
    }

    private func call(_ json: @autoclosure () throws -> String) throws -> Object {
        guard let handle else { throw VeyFault.database }
        return try Native.unpack(vey_store_call(handle, try json()), vey_store_release)
    }
    func request(_ args: Object) throws -> Object {
        let reply = try call(Native.json(args))
        let op = args.string("op")
        let notebookChange = ["change_recall", "correct_note_here", "finish_note_correction"].contains(op)
        if op == "write" || op == "fork" || op == "delete" || (notebookChange && reply.flag("changed")) {
            notifyChange()
        }
        return reply
    }
    private func notifyChange() {
        NotificationCenter.default.post(name: Notification.Name("vey.localStoreChanged"), object: nil)
    }
    private func record<T: Encodable>(_ kind: String, _ id: String, _ parent: String, _ time: Int, _ data: T) throws
        -> Object
    {
        [
            "kind": kind, "id": id, "parent": parent, "stamp": ClockStamp.now, "origin": origin,
            "order": time, "data": try Encode.object(data),
        ]
    }
    private func write(_ rows: [Object]) throws {
        guard !rows.isEmpty else { return }
        _ = try request(["op": "write", "records": rows])
    }
    // Encode the entire write once. Bridging long replies through Foundation
    // dictionaries duplicates the message body before the native transaction.
    private struct ConversationWrite: Encodable {
        let thread: Conversation
        let messages: [Message]
        let origin: String

        private enum CodingKeys: CodingKey { case op, records }
        private struct Row<T: Encodable>: Encodable {
            let kind, id, parent, origin: String
            let order: Int
            let stamp = ClockStamp.now
            let data: T
        }
        func encode(to encoder: Encoder) throws {
            var packet = encoder.container(keyedBy: CodingKeys.self)
            try packet.encode("write", forKey: .op)
            var rows = packet.nestedUnkeyedContainer(forKey: .records)
            try rows.encode(Row(
                kind: "thread", id: thread.id, parent: "", origin: origin, order: thread.updated, data: thread))
            for item in messages {
                try rows.encode(Row(
                    kind: "message", id: item.id, parent: thread.id, origin: origin, order: item.time, data: item))
            }
        }
    }
    func persist(_ t: Conversation, messages: [Message] = []) throws {
        let batch = ConversationWrite(thread: t, messages: messages, origin: origin)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        _ = try call(String(decoding: encoder.encode(batch), as: UTF8.self))
        notifyChange()
    }
    func save(_ item: Recall, document: Bool) throws {
        try write([record(document ? "document" : "memory", item.id, "", item.updated, item)])
    }

    /// A nil original requests a fresh ID, never an upsert. Compare the
    /// editor's snapshot and commit in one transaction across store handles.
    func changeRecall(_ original: Recall?, document: Bool, to replacement: Recall?) throws -> Bool {
        try commitRecall(original, document: document, to: replacement, automatic: false)
    }
    private func commitRecall(_ original: Recall?, document: Bool, to replacement: Recall?, automatic: Bool) throws -> Bool {
        guard let entry = original ?? replacement, InitialNote.valid(entry.id),
            replacement == nil || replacement?.id == entry.id
        else { return false }
        var change: Object = [
            "op": "change_recall", "kind": document ? "document" : "memory", "id": entry.id,
            "stamp": ClockStamp.now, "origin": origin, "original": NSNull(), "data": NSNull(), "automatic": automatic,
        ]
        if let original { change["original"] = try Encode.object(original) }
        if let replacement { change["data"] = try Encode.object(replacement) }
        return try request(change).flag("changed")
    }

    /// Re-check the current scope on every open. A previously shared note may now
    /// belong to a different conversation. Tombstones must never disclose old text.
    func referencedNote(_ id: String, in thread: String) throws -> Recall? {
        guard InitialNote.valid(id), InitialNote.valid(thread) else { return nil }
        let page = try request(["op": "list", "kind": "memory", "id": id, "limit": 1])
        guard let row = page.objects("records").first, row.string("id") == id else { return nil }
        let current = try Encode.read(Recall.self, row.object("data"))
        guard current.id == id, current.scope.isEmpty || current.scope == thread else { return nil }
        return current
    }

    /// Device-only choices follow a note across edits. They grant no access
    /// to its contents, which still require a fresh scope check on open.
    func ignoredNotes(in thread: String) throws -> Set<String> {
        try noteChoices(in: thread, includeCorrections: false).ignored
    }

    func noteChoices(in thread: String, includeCorrections: Bool = true) throws
        -> (ignored: Set<String>, corrections: Set<String>, originals: [String: String])
    {
        guard InitialNote.valid(thread) else { return ([], [], [:]) }
        let result = try request(["op": "ignored_notes", "parent": thread, "includeCorrections": includeCorrections])
        guard let ids = result["ids"] as? [String], ids.allSatisfy(InitialNote.valid) else {
            throw VeyFault.database
        }
        let ignored = Set(ids)
        guard includeCorrections else { return (ignored, [], [:]) }
        guard let links = result["corrections"] as? [String], ignored.isSuperset(of: links),
            let originals = result["originals"] as? [String: String], originals.count == links.count,
            originals.keys.allSatisfy(InitialNote.valid), Set(originals.values) == Set(links)
        else { throw VeyFault.database }
        return (ignored, Set(links), originals)
    }

    /// A separate, scoped note and the source exclusion are committed together.
    func correctNoteHere(_ original: Recall, in thread: String, reply: String, title: String, text: String) throws -> Bool {
        guard InitialNote.valid(thread), InitialNote.valid(reply), InitialNote.valid(original.id),
            original.scope.isEmpty, original.available(in: thread), title.utf8.count <= 1024,
            text.utf8.count <= 8192, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            text != original.text, !Task.isCancelled else { return false }
        let change: Object = [
            "op": "correct_note_here", "parent": thread, "reply": reply, "id": uuid(),
            "original": try Encode.object(original), "title": title, "text": text,
            "origin": origin, "stamp": ClockStamp.now,
        ]
        try Task.checkCancellation()
        return try request(change).flag("changed")
    }

    func reviewCorrection(_ original: Recall, in thread: String) throws -> NoteCorrectionReview? {
        guard InitialNote.valid(thread), InitialNote.valid(original.id) else { return nil }
        let status = try request([
            "op": "note_correction", "parent": thread, "original": try Encode.object(original),
        ])
        let id = status.string("replacement")
        guard InitialNote.valid(id), let restore = status["restore"] as? Bool else { return nil }
        return NoteCorrectionReview(thread: thread, original: original, id: id, restore: restore)
    }

    /// An ID from the sheet is a locator only. Recheck both records and
    /// the current link before showing a restore from the newer reply.
    func reviewOriginal(for correction: Recall, originalID: String, in thread: String) throws -> NoteCorrectionReview? {
        guard correction.scope == thread, correction.id != originalID,
            try referencedNote(correction.id, in: thread) == correction,
            let source = try referencedNote(originalID, in: thread), source.scope.isEmpty,
            let decision = try reviewCorrection(source, in: thread), decision.id == correction.id
        else { return nil }
        return decision
    }

    func finishCorrection(_ review: NoteCorrectionReview) throws -> Bool {
        try Task.checkCancellation()
        return try request([
            "op": "finish_note_correction", "parent": review.thread, "original": try Encode.object(review.original),
            "replacement": review.id, "restore": review.restore, "origin": origin, "stamp": ClockStamp.now,
        ]).flag("changed")
    }

    func setNote(_ original: Recall, ignored: Bool, in thread: String) throws -> Bool {
        guard InitialNote.valid(thread), InitialNote.valid(original.id),
            original.scope.isEmpty || original.scope == thread
        else { return false }
        return try request([
            "op": "set_note_ignored", "parent": thread, "ignored": ignored,
            "original": try Encode.object(original),
        ]).flag("changed")
    }

    /// A reference may only change a note still shared with this chat.
    /// Reassigning a note to a different chat requires the notebook editor.
    func changeReferencedNote(_ original: Recall, in thread: String, to replacement: Recall?) throws -> Bool {
        guard InitialNote.valid(thread), original.scope.isEmpty || original.scope == thread else { return false }
        if let replacement {
            guard replacement.text.utf8.count <= 8192,
                !replacement.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                replacement.scope == original.scope
            else { return false }
        }
        return try changeRecall(original, document: false, to: replacement)
    }
    func save(_ task: SavedTask) throws {
        try write([record("task", task.id, "", Int(task.date.timeIntervalSince1970 * 1000), task)])
    }
    func remove(_ kind: String, id: String) throws {
        _ = try request(["op": "delete", "kind": kind, "id": id, "stamp": ClockStamp.now, "origin": origin])
    }
    private func read<T: Decodable>(
        _ type: T.Type, _ kind: String, parent: String = "", offset: Int = 0, limit: Int = 500, query: String = ""
    ) throws -> ([T], Bool) {
        let list = try request([
            "op": "list", "kind": kind, "parent": parent, "offset": offset, "limit": limit, "query": query,
        ])
        return (try list.objects("records").map { try Encode.read(type, $0.object("data")) }, list.flag("more"))
    }
    func threads(offset: Int = 0) throws -> [Conversation] {
        try read(Conversation.self, "thread", offset: offset).0
    }
    func recalls(_ documents: Bool = false, offset: Int = 0) throws -> [Recall] {
        try read(Recall.self, documents ? "document" : "memory", offset: offset).0
    }
    func notebookCounts() throws -> (memory: Int, documents: Int) {
        let result = try request(["op": "notebook_counts"])
        return (result.integer("memory"), result.integer("document"))
    }

    // SQLite owns the duplicate check even when two callers open separate handles.
    func insertAutomaticNote(_ item: Recall) throws -> Bool {
        try Task.checkCancellation()
        return try commitRecall(nil, document: false, to: item, automatic: true)
    }
    func alreadySaved(_ text: String) throws -> Bool {
        try request(["op": "has_note", "text": text]).flag("present")
    }

    func notebookPage(documents: Bool, query: String, offset: Int, unscoped: Bool = false) throws
        -> (items: [Recall], more: Bool)
    {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.utf8.count <= 1024 else { throw VeyFault.config }
        let result = try request([
            "op": "list", "kind": documents ? "document" : "memory", "offset": offset,
            "limit": 24, "query": term, "unscoped": unscoped,
        ])
        let rows = try result.objects("records").map { try Encode.read(Recall.self, $0.object("data")) }
        return (rows, result.flag("more"))
    }

    func tasks() throws -> [SavedTask] { try read(SavedTask.self, "task").0 }
    func timeline(_ thread: String, offset: Int = 0, limit: Int = 80) throws -> Timeline {
        let rows = try read(Message.self, "message", parent: thread, offset: offset, limit: limit)
        return Timeline(page: rows.0.reversed(), more: rows.1)
    }
    func transcript(_ thread: String, until messageID: String? = nil) throws -> [Message] {
        var offset = 0, pages = [[Message]]()
        repeat {
            let page = try timeline(thread, offset: offset, limit: 400)
            pages.append(page.page)
            offset += page.page.count
            if !page.more || page.page.isEmpty { break }
        } while true
        var answer = pages.reversed().flatMap { $0 }
        if let messageID, let i = answer.firstIndex(where: { $0.id == messageID }) {
            answer = Array(answer.prefix(through: i))
        }
        return answer
    }
    func historyPage(_ raw: String, starred: Bool, after: HistoryCursor?) async throws -> HistoryPage {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty || starred else { return HistoryPage(hits: [], next: nil) }
        guard term.utf8.count <= 1024, !term.utf8.contains(0) else { throw VeyFault.config }
        var cursor = after
        var hits = [HistoryHit]()
        repeat {
            try Task.checkCancellation()
            var input: Object = ["op": "message_hits", "query": term, "starred": starred, "limit": 60 - hits.count]
            if let cursor { input["before"] = ["id": cursor.id, "order": cursor.order] as Object }
            let result = try request(input)
            for row in result.objects("records") {
                try Task.checkCancellation()
                let first: String, match: String, last: String
                if let text = row["starredText"] as? String {
                    guard let range = text.range(of: term, options: .caseInsensitive, locale: .current) else { continue }
                    let start = text.index(range.lowerBound, offsetBy: -20, limitedBy: text.startIndex) ?? text.startIndex
                    let end = text.index(range.upperBound, offsetBy: 140, limitedBy: text.endIndex) ?? text.endIndex
                    first = (start > text.startIndex ? "…" : "") + text[start..<range.lowerBound]
                    match = String(text[range])
                    last = text[range.upperBound..<end] + (end < text.endIndex ? "…" : "")
                } else {
                    first = row.string("prefix")
                    match = row.string("match")
                    last = row.string("suffix")
                }
                hits.append(HistoryHit(id: row.string("id"), threadID: row.string("parent"),
                    title: row.string("title"), prefix: first, match: match, suffix: last))
            }
            guard result.flag("more") else { cursor = nil; break }
            let next = result.object("before")
            let value = HistoryCursor(id: next.string("id"), order: next.integer("order"))
            guard !value.id.isEmpty, value != cursor else { throw VeyFault.database }
            cursor = value
            await Task.yield()
        } while hits.count < 60
        try Task.checkCancellation()
        return HistoryPage(hits: hits, next: cursor)
    }

    /// A nil preview is reserved for a verified hit on the newest page.
    func historyInspection(_ hit: HistoryHit, starred: Bool) throws -> HistoryInspection? {
        try Task.checkCancellation()
        let result = try request(["op": "inspect_message", "id": hit.id, "parent": hit.threadID,
                                  "match": hit.match, "starred": starred])
        try Task.checkCancellation()
        if result.flag("recent") { return nil }
        let rows = result.objects("records").map { item in
            HistoryInspection.Row(id: item.string("id"), role: item.string("role"),
                                  prefix: item.string("prefix"), match: item.string("match"),
                                  suffix: item.string("suffix"), time: item.integer("order"),
                                  complete: item.flag("complete"), notice: item.flag("notice"))
        }
        guard (1...3).contains(rows.count), rows.contains(where: { $0.id == hit.id && $0.match == hit.match })
        else { throw VeyFault.database }
        return HistoryInspection(id: hit.id, threadID: hit.threadID, title: result.string("title"), rows: rows)
    }
    func search(_ q: String) async throws -> [HistoryHit] {
        try await historyPage(q, starred: false, after: nil).hits
    }
    func claim(_ call: String) throws -> Bool {
        try request(["op": "claim", "id": call, "stamp": ClockStamp.now]).flag("granted")
    }
    func pruneLedger() throws {
        _ = try request(["op": "prune", "stamp": ClockStamp.now - 60 * 24 * 3600 * 1000])
    }
    func statistics() throws -> (Int, [String: Int]) {
        let v = try request(["op": "stats"])
        return (v.integer("bytes"), v.object("counts") as? [String: Int] ?? [:])
    }
}
extension LocalStore {
    func references(_ filename: String) throws -> Bool {
        var offset = 0
        while true {
            let batch = try request(["op": "list", "kind": "message", "offset": offset, "limit": 400])
            let records = batch.objects("records")
            if records.contains(where: { $0.object("data").string("imageLocal") == filename }) { return true }
            if !batch.flag("more") || records.isEmpty { return false }
            offset += records.count
        }
    }
    func fork(_ thread: Conversation, messages: [Message]) throws {
        var batch = [try record("thread", thread.id, "", thread.updated, thread)]
        var size = 0, created = false
        func commit() throws {
            _ = try request(["op": "fork", "id": thread.id, "records": batch])
            created = true
            batch.removeAll(keepingCapacity: true)
            size = 0
        }
        do {
            for item in messages {
                let n = item.promptText.utf8.count + 2048
                if size + n > 4_000_000 || batch.count >= 500 { try commit() }
                batch.append(try record("message", item.id, thread.id, item.time, item))
                size += n
            }
            try commit()
        } catch {
            if created { try? remove("thread", id: thread.id) }
            throw error
        }
    }
}

// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Local evidence for just the preceding exchange. These types are deliberately
/// non-Codable. Neither a translated notice nor a model utterance is a receipt.
struct ToolContinuity: Sendable {
    let previous: Bound?
    var reportCounts = true
    let receive: @MainActor @Sendable (Log) -> Void

    /// The site of a returned page is separate from the reading service,
    /// a search excerpt and any citation in the assistant's visible text.
    struct PageSite: Sendable, Equatable {
        let call: Int
        let host: String
        let shortened: Bool

        // Restrict disclosure further than dispatch. Keep institutional names
        // and at most one publication section. Never keep a tenant subdomain.
        fileprivate static func publicHost(_ address: String) -> String? {
            guard address.utf8.count <= 512, address.hasPrefix("https://"),
                address.utf8.allSatisfy({ (33...126).contains($0) }),
                let url = URLComponents(string: address), let host = url.host?.lowercased(),
                host.utf8.count <= 40, url.port == nil, url.user == nil, url.password == nil,
                url.query == nil, url.fragment == nil,
                address.dropFirst(8).lowercased() == host + url.percentEncodedPath.lowercased(),
                PublicReadTrail.publicLink(address) else { return nil }
            let path = url.percentEncodedPath.lowercased()
            guard !path.contains("//"), !path.contains(".."),
                path.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) ||
                    [45,46,47,95].contains($0) }) else { return nil }
            let denied: Set<Substring> = [
                "private","internal","intranet","localhost","local","admin","login","mail","email",
                "profile","user","users","uid","id","account","accounts","auth","access","share",
                "member","members","client","customer","session","token","key","api","cdn","proxy",
                "track","tracking","analytics","pixel","beacon","click","redirect","utm","gclid","fbclid",
                "u","me","my","download","invite","ref","personal","localdomain",
                "test","example","invalid","corp","inbox","notify","signin","tracker","opaque"
            ]
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            let parts = path.split(separator: "/")
            for (i, part) in parts.enumerated() where part.contains(".") {
                let file = part.split(separator: ".", omittingEmptySubsequences: false)
                guard i == parts.count - 1, file.count == 2, !file[0].isEmpty,
                    ["html","htm","shtml","pdf","txt"].contains(file[1]) else { return nil }
            }
            let pieces = path.split(whereSeparator: { "/-._".contains($0) })
            guard labels.allSatisfy({ (2...14).contains($0.utf8.count) &&
                $0.utf8.allSatisfy { (97...122).contains($0) } }),
                denied.isDisjoint(with: labels), denied.isDisjoint(with: pieces),
                !pieces.contains(where: { $0.hasPrefix("utm") || $0.utf8.count > 24 }),
                !labels.contains(where: { $0.count >= 8 && $0.allSatisfy { "abcdef".contains($0) } }) else { return nil }
            for part in parts where part.contains(where: \.isNumber) {
                // Use the same headline check as first-party reading. An
                // isolated alphanumeric path or numeric ID is still excluded.
                if PublicReadTrail.publicationSlug(part) { continue }
                guard part.split(whereSeparator: { "-._".contains($0) }).allSatisfy({
                    !$0.contains(where: \.isNumber) || ($0.count <= 4 && $0.allSatisfy(\.isNumber))
                }) else { return nil }
            }
            let base = labels.last?.count == 2 ? 3 : 2
            guard (base...base+1).contains(labels.count) else { return nil }
            let spaces: Set<String> = ["gov","edu","int","gov.cn","edu.cn","go.jp","ac.jp",
                "gov.uk","ac.uk","gov.au","edu.au","gc.ca","gouv.fr","gov.hk","gov.tw","edu.tw"]
            guard spaces.contains(labels.suffix(base-1).joined(separator: ".")) else { return nil }
            if labels.count > base {
                let name = labels[0]
                let publication: Set<Substring> = ["www","news","data","press","science","research",
                    "reports","publications","library","archive","archives","docs","public","stats","en","ja","zh"]
                guard publication.contains(name) else { return nil }
            }
            return host
        }
    }

    /// Only lives until the current batch is projected. Nothing from this
    /// object is serialized, including the local content check.
    struct PageCandidate {
        fileprivate let site: PageSite
        fileprivate let digest: Data
        fileprivate let identity: Data
    }

    /// Display only. These counts never contribute to a prompt, permission,
    /// spill file, transcript, tool-use claim or synchronized record.
    struct Counts: Equatable, Sendable {
        let offered: Int
        fileprivate(set) var proposed = 0
        fileprivate(set) var started = 0
        fileprivate(set) var unapproved = 0
        fileprivate(set) var webDelivery: WebDelivery?
        fileprivate(set) var localResult = false
        fileprivate(set) var closedWithResults = false
    }

    /// Separate addresses in the answer from public results available to the
    /// model. Neither category can establish that a claim is true.
    struct ReplyLink: Sendable, Equatable {
        enum Source: Int, Sendable { case unmatched, search, excerpt, page }
        let address: String
        let source: Source
        let mentioned: Bool
    }

    fileprivate struct WebIndex: Sendable {
        private var observed = [Data: ReplyLink.Source]()
        private var display = [(Data, String)]()
        private var overflow = false

        mutating func observe(_ address: String, _ source: ReplyLink.Source, visible: Bool) {
            guard !overflow, address.hasPrefix("https://"), address.utf8.count <= 512 else { return }
            let bytes = Array(address.utf8)
            let key = Data(SHA256.hash(data: Data(bytes)))
            if let earlier = observed[key] {
                if source.rawValue > earlier.rawValue { observed[key] = source }
            } else if observed.count < 48 { observed[key] = source }
            else { overflow = true; display.removeAll(); return }
            // Only exact, ordinary public results may contribute an address
            // absent from the reply. No pasted credentials or reviewed routes.
            if visible, !display.contains(where: { $0.0 == key }),
                vey_public_result_path(bytes, bytes.count) != 0, PublicReadTrail.publicLink(address) {
                display.append((key, address))
            }
        }

        func links(in text: String, limited: inout Bool) -> [ReplyLink] {
            guard !overflow, !observed.isEmpty, text.utf8.count <= 65_536 else { return [] }
            var used = Set<Data>(), links = [ReplyLink]()
            if text.contains("https://") {
                let utf8 = Array(text.utf8)
                var ranges = Array(repeating: vey_reply_link(), count: 16)
                var omitted: CInt = 0
                let count = vey_reply_link_ranges(utf8, utf8.count, &ranges, 16, &omitted)
                limited = omitted != 0
                for item in ranges.prefix(count) {
                    let value = utf8[item.offset..<(item.offset + item.length)]
                    let address = String(decoding: value, as: UTF8.self)
                    guard PublicReadTrail.publicLink(address) else { limited = true; continue }
                    let key = Data(SHA256.hash(data: Data(value)))
                    used.insert(key)
                    links.append(ReplyLink(address: address, source: observed[key] ?? .unmatched, mentioned: true))
                }
            }
            // A model can give an accurate answer but omit all URLs. Show
            // the public pages before uncited search hits, preserving ties.
            for tier in [ReplyLink.Source.page, .excerpt, .search] {
                for (key, address) in display where links.count < 16 && observed[key] == tier && !used.contains(key) {
                    links.append(ReplyLink(address: address, source: tier, mentioned: false))
                }
            }
            return links
        }
    }

    /// Counts remain independent of the separate, transient link list.
    struct WebDelivery: Equatable, Sendable {
        var searches = 0
        var pages = 0

        private static func address(_ value: String) -> Bool {
            guard let link = URLComponents(string: value), let scheme = link.scheme?.lowercased(),
                scheme == "https" || scheme == "http", link.host?.isEmpty == false,
                link.user == nil, link.password == nil else { return false }
            return true
        }

        // The local excerpt divider and an ellipsis are not source text.
        private static func readable(_ text: String) -> Bool {
            guard !text.isEmpty else { return false }
            return text.components(separatedBy: "[excerpt shortened locally]").contains { part in
                part.unicodeScalars.contains {
                    !$0.properties.isWhitespace && $0 != "…" && $0.properties.generalCategory != .control
                        && $0.properties.generalCategory != .format
                }
            }
        }

        private static func search(_ text: String, count: Int, builtin: Bool, excerpt: inout Bool,
                                   visible: Bool, index: inout WebIndex) -> Bool? {
            guard text.utf8.count <= 16_000 else { return nil }
            if builtin {
                // The on-device HTML search emits its result URLs first.
                guard (1...8).contains(count) else { return nil }
                let lines = text.split(separator: "\n", maxSplits: count, omittingEmptySubsequences: false)
                guard lines.count == count + 1, lines.prefix(count).allSatisfy({
                    $0.hasPrefix("https://") && $0.utf8.count <= 512 && address(String($0))
                }) else { return nil }
                for line in lines.prefix(count) { index.observe(String(line), .search, visible: visible) }
                return true
            }
            guard (0...5).contains(count),
                let rows = WebEvidence.searchRows(text)?.rows,
                rows.count == count else { return nil }
            var found = false
            for row in rows {
                guard !row.isEmpty, row.allSatisfy({ key, item in
                    switch key {
                    case "shortened": return CFGetTypeID(item as CFTypeRef) == CFBooleanGetTypeID()
                    case "url", "title", "publishedDate", "text", "ref": return item is String
                    default: return false
                    }
                }) else { return nil }
                index.observe(row.string("url"), .search, visible: visible)
                if !excerpt && readable(row.string("text")) { excerpt = true }
                if excerpt || address(row.string("url")) || readable(row.string("title")) { found = true }
            }
            return found
        }

        /// Authentication, denial and dispatch state come from the handler.
        /// Only the post-budget content can establish a positive count.
        fileprivate mutating func include(_ result: ToolDelivery, text: String, source: WebEndpoint,
                                          excerpt: inout Bool, reduced: Bool, index: inout WebIndex) -> Bool {
            guard PublicReadTrail.standard(source), source.service?.pluginID == nil,
                result.evidence.memories.isEmpty, result.evidence.documents.isEmpty,
                !text.isEmpty else { return false }
            if result.outcome.failed {
                return (result.web == nil || result.web == .unread) && result.localPageURL == nil
            }
            guard result.enteredHandler else { return false }
            let visible = result.automaticPublicRead && !result.approvalMissing
            switch (result.name, result.web) {
            case ("web_search", .results(let count, _)):
                let expected = source == .builtin ? ToolOutcome.completed : .found(count)
                guard result.outcome == expected, result.localPageURL == nil,
                    let useful = Self.search(text, count: count, builtin: source == .builtin, excerpt: &excerpt,
                                             visible: visible, index: &index)
                else { return false }
                if useful { searches += 1 }
            case ("page_read", .page(let shortened)):
                guard result.outcome == .completed, let link = result.localPageURL,
                    link.hasPrefix("https://"), Self.address(link) else { return false }
                var body = text
                if body.hasPrefix("Source URL\n") {
                    let header = "Source URL\n" + link + "\n\n"
                    guard body.hasPrefix(header) else { return false }
                    body.removeFirst(header.count)
                }
                var excerpted = reduced || shortened
                for marker in [WebEvidence.partialMarker, WebEvidence.excerptMarker] where body.hasPrefix(marker) {
                    excerpted = true
                    body.removeFirst(marker.count)
                }
                guard Self.readable(body) else { return false }
                index.observe(link, excerpted ? .excerpt : .page, visible: visible)
                pages += 1
            default: return false
            }
            return true
        }
    }

    struct Log: Sendable {
        private enum Name: String { case local_time, calculate, web_search, page_read }
        private var entries = [String]()
        private var complete = true
        fileprivate var counts: Counts?
        private var webUncertain = false
        fileprivate var webIndex = WebIndex()
        // A zero page count alone can mean no read, a refusal or a duplicate.
        // Only a verified handler outcome can qualify a completed answer.
        fileprivate var unreadPages = 0
        fileprivate var blockedSearches = 0

        // A result can be just a title or URL. Only post-budget source text
        // from every proposed tool qualifies for an answer-failure notice.
        private var excerptSearches = 0
        var onlySearchExcerpts: Bool {
            guard complete, !accountingLost, !webUncertain, let counts, excerptSearches > 0 else { return false }
            return counts.proposed == excerptSearches && counts.started == excerptSearches
                && counts.webDelivery == WebDelivery(searches: excerptSearches, pages: 0)
        }

        /// The host calls this once per fitted batch. Only completed answers
        /// publish the summary. Failures can use the transient excerpt check.
        mutating func projectWeb(_ items: [(Int, ToolDelivery)], messages: [Object], calls: [Object],
                                 bench: ToolBench, fitted: FollowUpBatch) {
            guard !items.isEmpty, !webUncertain, !accountingLost, let counts else { return }
            var next = counts.webDelivery ?? WebDelivery()
            var seen = Set<String>()
            for (offset, item) in items {
                let method = item.name
                let binding = bench.bindings.object(method)
                guard (method == "web_search" || method == "page_read"),
                    binding["source"] as? String == "", binding.string("name") == method,
                    bench.selected.contains(where: { $0.string("name") == method })
                else { continue }
                var excerpt = false
                let index = offset + 1
                let reduced = method == "page_read" ? fitted.shortenedPageIndices.contains(index)
                    : fitted.shortenedSearchIndices.contains(index) && !item.outcome.failed
                guard !bench.privateMode, !bench.researchTurn, !bench.externalContext,
                    messages.count == calls.count + 1, messages.first?.string("role") == "assistant",
                    calls.indices.contains(offset), !item.id.isEmpty, seen.insert(item.id).inserted,
                    calls[offset].string("id") == item.id, calls[offset].string("name") == method,
                    messages[index].string("role") == "tool", messages[index].string("name") == method,
                    messages[index].string("tool_call_id") == item.id,
                    let text = messages[index]["content"] as? String,
                    reduced || text.utf8.elementsEqual(item.content.utf8),
                    next.include(item, text: text, source: method == "web_search" ? bench.searchSource : bench.pageSource,
                                 excerpt: &excerpt, reduced: reduced, index: &webIndex),
                    next.searches + next.pages <= counts.started
                else {
                    webUncertain = true
                    webIndex = WebIndex()
                    self.counts?.webDelivery = nil
                    return
                }
                if excerpt && item.automaticPublicRead && !item.approvalMissing { excerptSearches += 1 }
                if method == "web_search", item.blockedSearchAtLimit, !item.enteredHandler,
                   item.outcome == .unavailable, !item.approvalMissing, item.web == nil,
                   bench.searchSource.service?.includesDeepSeekWeb == true {
                    blockedSearches += 1
                }
                if method == "page_read", item.enteredHandler, !item.approvalMissing,
                    item.outcome == .unavailable, item.web == .unread, item.localPageURL == nil {
                    unreadPages += 1
                }
            }
            if !seen.isEmpty { self.counts?.webDelivery = next }
        }

        mutating func recordResponse(offered: Int, proposed: Int, closedWithResults: Bool = false) {
            if counts == nil { counts = Counts(offered: offered) }
            if let previous = counts {
                let webResult = previous.webDelivery.map { $0.searches > 0 || $0.pages > 0 } ?? false
                counts?.closedWithResults = closedWithResults && proposed == 0
                    && previous.offered > 0 && previous.proposed > 0 && previous.started > 0
                    && (previous.localResult || webResult)
            }
            counts?.proposed += proposed
        }

        mutating func loseAccounting() {
            // A speculative job was not reconciled with its final proposal.
            // A later round cannot make the earlier turn count trustworthy.
            counts = nil
            accountingLost = true
            webIndex = WebIndex()
            invalidate()
        }
        fileprivate var accountingLost = false
        fileprivate var pages = [PageSite]()

        mutating func invalidate() {
            entries.removeAll()
            pages.removeAll()
            complete = false
        }

        @discardableResult
        mutating func record(_ delivery: ToolDelivery, bindings: Object,
                             standardReader: Bool = false) -> PageCandidate? {
            if delivery.enteredHandler { counts?.started += 1 }
            else if delivery.approvalMissing && delivery.outcome == .declined { counts?.unapproved += 1 }
            let binding = bindings.object(delivery.name)
            // A returned calendar row is a result too. Retain one bit for
            // local presentation. No event or method enters the next turn.
            if delivery.enteredHandler, binding["source"] as? String == "",
               binding.string("name") == delivery.name, !delivery.content.isEmpty {
                switch (delivery.name, delivery.outcome) {
                case ("calculate", .completed), ("local_time", .completed): counts?.localResult = true
                case ("calendar_list", .matches(let n)) where n > 0: counts?.localResult = true
                default: break
                }
            }
            guard complete else { return nil }
            guard entries.count < 8, let name = Name(rawValue: delivery.name),
                binding["source"] as? String == "", binding.string("name") == name.rawValue,
                delivery.evidence.memories.isEmpty, delivery.evidence.documents.isEmpty
            else { invalidate(); return nil }
            let state: String
            if !delivery.enteredHandler { state = "not_dispatched" }
            else if delivery.outcome.failed { state = "failed" }
            else { state = delivery.outcome == .empty ? "empty" : "completed" }
            // Both values are closed vocabularies. Never insert raw tool names,
            // arguments, results, exception strings, call IDs or provider metadata.
            entries.append(#"["\#(name.rawValue)","\#(state)"]"#)
            guard standardReader, name == .page_read, delivery.automaticPublicRead,
                !delivery.id.isEmpty, delivery.id.utf8.count <= 256,
                delivery.enteredHandler, delivery.outcome == .completed, case .page(let shortened) = delivery.web,
                let link = delivery.localPageURL, let host = PageSite.publicHost(link),
                !delivery.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let site = PageSite(call: entries.count, host: host, shortened: shortened || delivery.content.count >= 16000)
            return PageCandidate(site: site, digest: Data(SHA256.hash(data: Data(delivery.content.utf8))),
                                 identity: Data(SHA256.hash(data: Data(delivery.id.utf8))))
        }

        /// FollowUpBatch has already checked each call ID and native binding.
        /// The session receives this log only after a successful later response.
        mutating func project(_ candidates: [PageCandidate], calls: [Object], messages: [Object],
                              shortened: Set<Int>) {
            guard complete, !candidates.isEmpty, !calls.isEmpty, messages.count == calls.count + 1,
                messages.first?.string("role") == "assistant" else { return }
            for item in candidates where pages.count < 3 {
                let site = item.site, index = site.call - entries.count + calls.count
                guard (1...calls.count).contains(index),
                    calls[index-1].string("name") == "page_read",
                    messages[index].string("role") == "tool", messages[index].string("name") == "page_read",
                    Data(SHA256.hash(data: Data(calls[index-1].string("id").utf8))) == item.identity,
                    messages[index].string("tool_call_id") == calls[index-1].string("id"),
                    let text = messages[index]["content"] as? String,
                    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    shortened.contains(index) || Data(SHA256.hash(data: Data(text.utf8))) == item.digest
                else { continue }
                pages.append(PageSite(call: site.call, host: site.host,
                                      shortened: site.shortened || shortened.contains(index)))
            }
        }

        fileprivate var value: String {
            guard complete else { return #""unknown""# }
            return entries.isEmpty ? #""none""# : "[" + entries.joined(separator: ",") + "]"
        }
    }

    struct Bound: Sendable {
        private struct Stamp: Equatable, Sendable {
            let id: String, time: Int, digest: Data
            init(_ message: Message) {
                id = message.id
                time = message.time
                digest = Data(SHA256.hash(data: Data(message.text.utf8)))
            }
        }
        private let thread: String, recipient: String
        private let user: Stamp, reply: Stamp
        fileprivate let log: Log
        private let links: [ReplyLink]
        let limitedLinks: Bool

        fileprivate static func eligible(_ item: Message, _ role: String) -> Bool {
            item.role == role && item.complete && !item.id.isEmpty && !item.text.isEmpty &&
                item.importedHistory != true && item.attachmentExcerpt == nil && item.filename == nil &&
                item.imageLocal == nil && item.contentType == nil && item.reference == nil &&
                item.initialNotes?.isEmpty != false
        }

        init?(_ log: Log?, thread: Conversation, user: Message?, reply: Message?) {
            guard let log, !thread.privateMode, let route = thread.chatRecipientRevision, !route.isEmpty,
                let user, let reply, Self.eligible(user, "user"), Self.eligible(reply, "assistant")
            else { return nil }
            self.thread = thread.id
            recipient = route
            self.user = Stamp(user)
            self.reply = Stamp(reply)
            var retained = log
            var limited = false
            links = retained.counts?.webDelivery == nil ? [] : retained.webIndex.links(in: reply.text, limited: &limited)
            limitedLinks = limited && !links.isEmpty
            // The log used by the next turn retains no URL or lookup index.
            retained.webIndex = WebIndex()
            self.log = retained
        }

        // Session uses this only while binding the one reply that just finished.
        // Do not publish the live tool log, site, count or failure reason with it.
        var searchWithoutPage: Bool {
            // Account for the whole turn, including searches in the same
            // assistant message and separate unsuccessful reads. A missing,
            // skipped or unrelated operation cannot stand in for a failed read.
            // A verified local search cap cannot erase an earlier failed read.
            guard !log.accountingLost, let counts = log.counts, counts.offered > 0,
                counts.unapproved == 0, counts.started + log.blockedSearches == counts.proposed,
                let delivery = counts.webDelivery, delivery.pages == 0,
                log.blockedSearches == 0 || (delivery.searches == 2 && counts.proposed <= 8),
                (1...2).contains(delivery.searches), (1...2).contains(log.unreadPages)
            else { return false }
            return counts.started == delivery.searches + log.unreadPages
        }

        func activity(_ chat: Conversation, user: Message, reply: Message) -> Counts? {
            guard !chat.privateMode, Self.eligible(user, "user"), Self.eligible(reply, "assistant"),
                matches(chat, user, reply), !log.accountingLost, let counts = log.counts,
                counts.started <= counts.proposed, counts.unapproved <= counts.proposed - counts.started else { return nil }
            return counts
        }

        func replyLinks(_ chat: Conversation, user: Message, reply: Message) -> [ReplyLink] {
            guard !links.isEmpty, let counts = activity(chat, user: user, reply: reply),
                counts.offered > 0, let web = counts.webDelivery, web.searches + web.pages > 0,
                web.searches + web.pages <= counts.started else { return [] }
            return links
        }

        func pageSites(_ chat: Conversation, user: Message, reply: Message) -> [PageSite] {
            guard !chat.privateMode, Self.eligible(user, "user"), Self.eligible(reply, "assistant"),
                matches(chat, user, reply) else { return [] }
            return log.pages
        }

        fileprivate func matches(_ chat: Conversation, _ question: Message, _ answer: Message) -> Bool {
            thread == chat.id && recipient == chat.chatRecipientRevision &&
                user == Stamp(question) && reply == Stamp(answer)
        }
    }

    /// Check both the displayed transcript and the actual retained messages.
    /// A dropped, edited or imported exchange can never inherit a positive fact.
    func receipt(_ turn: UserTurn, stored: [Message], projected: [Object], siteRoom: Int = 0) -> String {
        guard !turn.conversation.privateMode, !turn.research, turn.image == nil,
            turn.history.count >= 3, stored.count >= 3, projected.count >= 3,
            turn.history.suffix(3).elementsEqual(stored.suffix(3))
        else { return "" }
        let user = stored[stored.count - 3], reply = stored[stored.count - 2]
        let q = projected[projected.count - 3], a = projected[projected.count - 2]
        guard Bound.eligible(user, "user"), Bound.eligible(reply, "assistant"),
            q.string("role") == "user", q.string("content") == user.text,
            a.string("role") == "assistant", a.string("content") == reply.text
        else { return "" }
        let retained = previous.flatMap { $0.matches(turn.conversation, user, reply) ? $0.log : nil }
        let value = retained?.value ?? #""unknown""#
        let prefix = "\n\n[End of user input]\nVey metadata on the previous reply. Unknown differs from none. "
            + "Do not repeat a call just to report past use.\n" + #"{"client_tools":\#(value)"#
        let suffix = "}"
        if siteRoom > 0, let pages = retained?.pages, !pages.isEmpty {
            let items = pages.map { page in
                let state = page.shortened ? "excerpt" : "page_text"
                return #"[\#(page.call),"\#(page.host)","\#(state)"]"#
            }
            for count in (1...items.count).reversed() {
                let addition = #","page_returns":["# + items.prefix(count).joined(separator: ",")
                    + #"],"scope":"Calls start at 1. Search gives snippets. Full coverage, citations and unlisted sites are unknown.""#
                let detail = prefix + addition + suffix
                if addition.utf8.count <= 240, detail.utf8.count <= 576,
                    let bytes = try? Native.json([addition]).utf8.count, bytes <= 256 + 4,
                    let encoded = try? Native.json([detail]).utf8.count, encoded <= 640 + 4,
                    let cost = try? ContextPlan.toolAllowance([["role": "user", "content": detail]]),
                    cost <= min(siteRoom, 352) { return detail }
            }
        }
        return prefix + suffix
    }

    /// The transient receipt disappears when this message returns from storage.
    /// Append it so the original user text stays in the common prefix of the next request.
    static func attach(_ receipt: String, to messages: inout [Object], room: Int) -> Int {
        guard !receipt.isEmpty, let last = messages.last, last.string("role") == "user",
            let text = last["content"] as? String,
            let cost = try? ContextPlan.toolAllowance([["role": "user", "content": receipt]]),
            cost <= room else { return 0 }
        messages[messages.count - 1]["content"] = text + receipt
        return cost
    }
}

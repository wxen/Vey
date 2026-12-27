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
    }

    struct Log: Sendable {
        private enum Name: String { case local_time, calculate, web_search, page_read }
        private var entries = [String]()
        private var complete = true
        fileprivate var counts: Counts?

        mutating func recordResponse(offered: Int, proposed: Int) {
            if counts == nil { counts = Counts(offered: offered) }
            counts?.proposed += proposed
        }

        mutating func loseAccounting() {
            // A speculative job was not reconciled with its final proposal.
            // A later round cannot make the earlier turn count trustworthy.
            counts = nil
            accountingLost = true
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
            guard complete else { return nil }
            let binding = bindings.object(delivery.name)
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
            self.log = log
        }

        func activity(_ chat: Conversation, user: Message, reply: Message) -> Counts? {
            guard !chat.privateMode, Self.eligible(user, "user"), Self.eligible(reply, "assistant"),
                matches(chat, user, reply), !log.accountingLost, let counts = log.counts,
                counts.started <= counts.proposed else { return nil }
            return counts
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
    func header(_ turn: UserTurn, stored: [Message], projected: [Object], siteRoom: Int = 0) -> String {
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
        let prefix = "Vey context for the preceding reply only. Unknown differs from none. "
            + "Do not repeat a call just to report past use.\n" + #"{"client_tools":\#(value)"#
        let suffix = "}\n\nCurrent input\n"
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

    /// Only the outgoing copy of this user's turn may change. The system,
    /// schemas and earlier messages retain their original cacheable bytes.
    static func attach(_ header: String, to messages: inout [Object], room: Int) -> Int {
        guard !header.isEmpty, let last = messages.last, last.string("role") == "user",
            let text = last["content"] as? String,
            let cost = try? ContextPlan.toolAllowance([["role": "user", "content": header]]),
            cost <= room else { return 0 }
        messages[messages.count - 1]["content"] = header + text
        return cost
    }
}

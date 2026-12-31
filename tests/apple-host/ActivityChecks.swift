// SPDX-License-Identifier: MIT
import Foundation

private actor CaptionLog {
    private(set) var captions = [String]()
    private(set) var updates = [String]()
    private(set) var attempts = 0
    private var waiters = [CheckedContinuation<Void, Never>]()
    func started() {
        attempts += 1
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
    func waitForStart() async {
        if attempts == 0 { await withCheckedContinuation { waiters.append($0) } }
    }
    func record(_ event: TurnEvent) {
        if case .caption(_, let text) = event { captions.append(text) }
        switch event {
        case .notice(let text), .phase(let text): updates.append(text)
        default: break
        }
    }
}

extension Checks {
    static func activityChecks(_ path: URL) async throws {
        // No provider is necessary for this suite. The visible status comes from typed outcomes.
        let store = LocalStore(at: path.appendingPathExtension(uuid()), origin: "activity")
        var prefs = Preferences()
        prefs.services = [Service.preset(.chat, "deepseek")]
        prefs.narrator = prefs.services.first?.id
        prefs.description = "delegate"
        prefs.theme.showToolActivity = true
        let snapshot = CaptionLog()
        let event: EventSink = { e in await snapshot.record(e) }
        var bench = ToolBench(
            prefs: prefs, store: store, memories: [],
            documents: [Recall(title: "Confidential-local-fixture", text: "harbor crane")],
            events: event, allow: { _ in false }, exchangeID: uuid())
        bench.attachmentCount = 1
        try await bench.setup("Calculate 11 * 17 and find documents", research: false)
        let call: Object = ["id": "private-call-id", "name": "calculate", "arguments": ["expression": "11 * 17"]]
        let first = try await bench.run(call)
        precondition(first.outcome == .completed && first.message.string("content") == "187")
        let retry = try await bench.run(call)
        precondition(retry.outcome == .duplicate)
        let menuBefore = try Native.json(bench.selected)
        precondition(!menuBefore.contains("calculation_hint") && !menuBefore.contains("12345.6"))
        let faults = [("1,234.5", "12345.6"), ("1 + SENTINEL", "grouping"), ("sqrt(-1)", "negative sqrt"),
                      ("1/0", "divisor is zero"), ("1e9999", "within range"), ("sum(1, 2)", "min/max")]
        for (expression, clue) in faults {
            let id = uuid()
            let bad: Object = ["id": id, "name": "calculate", "arguments": ["expression": expression]]
            let failure = try await bench.run(bad)
            precondition(failure.outcome == .unavailable && failure.enteredHandler && !failure.approvalMissing)
            precondition(failure.message.string("tool_call_id") == id)
            precondition(failure.content.contains(clue) && !failure.content.contains("SENTINEL"))
            precondition(failure.content.utf8.count <= 160)
            let repeated = try await bench.run(bad)
            precondition(repeated.outcome == .duplicate && !repeated.enteredHandler)
        }
        let blocked = try await bench.run(["id": uuid(), "name": "secret-remote-tool", "arguments": Object()])
        precondition(blocked.outcome == .declined)
        let empty = try await bench.run([
            "id": uuid(), "name": "document_find", "arguments": ["query": "quartz"],
        ])
        precondition(empty.outcome == .empty)
        let found = try await bench.run([
            "id": uuid(), "name": "document_find", "arguments": ["query": "harbor"],
        ])
        precondition(found.outcome == .matches(1))
        // Keep three distinct decisions within the same 3,000-byte response
        // budget, including one beyond the old clipped final passage.
        var text = ""
        func add(_ line: String, at offset: Int) {
            text += String(repeating: " ", count: offset - text.utf8.count)
            text += line
        }
        add("RB-9072 | February | Candidate", at: 125)
        add("RB-9072 | March | Under review", at: 1205)
        add("RB-9072 | April | Release denied", at: 2911)
        text += String(repeating: " unchanged", count: 157)
        let sample = Recall(title: "Ledger", text: text)
        var docs = ToolBench(prefs: prefs, store: store, memories: [], documents: [sample],
                             events: { _ in }, allow: { _ in false }, exchangeID: uuid())
        docs.attachmentCount = 1
        try await docs.setup("Check the decision.", research: false)
        let menu = try Native.json(docs.selected)
        precondition(!menu.contains("anchor_matches") && !menu.contains("RB-9072"))
        let match = try await docs.run(["id":uuid(),"name":"document_find","arguments":["query":"RB-9072"]])
        let delivered = match.message.string("content")
        precondition(match.outcome == .matches(1) && delivered.utf8.count <= 3000 + "[Ledger]\n".utf8.count)
        precondition(delivered.components(separatedBy: "RB-9072").count == 4)
        precondition(delivered.contains("Candidate") && delivered.contains("Under review") && delivered.contains("Release denied"))
        let title = String(repeating: "第七地区", count: 8) + "審査議事録"
        let source = String(repeating: " ", count: 945) + title + "\n本年度の着工は見送り。\n" + String(repeating: "備考", count: 300)
        let result = try Research.passages([Recall(title: "Record", text: source)], question: title,
                                           attachedID: nil, scope: "local")
        precondition(result.count == 1 && result[0].1.contains(title + "\n本年度の着工は見送り。"))
        precondition(result[0].1.utf8.count <= 3200)
        print("Document search preserved the final decision and an uninterrupted multilingual title.")
        let failed = try MCPPeer.delivery(["structuredContent": ["issue": "test"], "isError": true])
        precondition(failed.failed && failed.text.contains("Tool error.") && failed.text.contains("test"))
        let mixed = ActivityReview([first.outcome, retry.outcome, blocked.outcome, empty.outcome, found.outcome])
        let denied = ActivityReview([blocked.outcome])
        let serialized = try Native.json(mixed.request(locale: "en"))
        for sentinel in [
            "Confidential-local-fixture", "harbor", "187", "quartz", "secret-remote-tool", "private-call-id",
        ] {
            precondition(!serialized.contains(sentinel))
        }
        precondition(serialized.contains("2/5"))
        let refusal = try Native.json(denied.request(locale: "zh"))
        precondition(refusal.contains("error") && !refusal.contains("The tool returned a result"))
        let results = ActivityReview([.matches(3)], web: .results(3, shortened: false))
        let page = ActivityReview([.completed], web: .page(shortened: true))
        let report = try Native.json(page.request(locale: "en"))
        precondition(report == (try? Native.json(ActivityReview([.completed]).request(locale: "en"))))
        let opening = WebProgress.opening(resultCount: 3)
        let direct = WebProgress.opening(resultCount: nil)
        for style in ["native", "guided", "delegate"] {
            precondition(results.caption(style: style, visible: true).contains("3"))
            precondition(!results.caption(style: style, visible: true).contains(L("Opening a search result")))
            precondition(opening.caption(style: style, visible: true).contains("3") == (style != "native"))
            precondition(direct.caption(style: style, visible: true) == L("Opening a web page"))
            precondition(page.caption(style: style, visible: true) == L("Only part of the page was received."))
            precondition(opening.caption(style: style, visible: false) == L("Working on your request"))
            precondition(results.caption(style: style, visible: false) == L("Working on your request"))
        }
        let batch = ActivityReview([.unavailable, .completed], web: .page(shortened: false))
        precondition(batch.caption(style: "guided", visible: true).contains("1/2"))
        let trail = PublicReadTrail()
        let address = "https://example.com/news"
        await trail.record([address])
        let original = await trail.resultCount(for: address)
        await trail.record([address], resultCount: 3)
        let exact = await trail.resultCount(for: address)
        let similar = await trail.resultCount(for: address + "/more")
        precondition(original == nil && exact == 3 && similar == nil)
        let updates = await snapshot.updates.joined(separator: "\n")
        precondition(!updates.contains("secret-remote-tool") && !updates.contains("harbor"))
        var cursor = ActivityCursor()
        cursor.begin(mixed)
        precondition(cursor.accepts(mixed.id))
        cursor.begin(denied)
        precondition(!cursor.accepts(mixed.id))
        cursor.clear()
        precondition(!cursor.accepts(denied.id))

        let privateAgent = Agent(prefs: prefs, store: store, events: event, allow: { _ in false })
        precondition(privateAgent.startReporter(mixed, privateMode: true) == nil)
        prefs.description = "native"
        let nativeAgent = Agent(prefs: prefs, store: store, events: event, allow: { _ in false })
        precondition(nativeAgent.startReporter(mixed, privateMode: false) == nil)
        prefs.description = "delegate"
        prefs.theme.showToolActivity = false
        let silent = Agent(prefs: prefs, store: store, events: event, allow: { _ in false })
        precondition(silent.startReporter(mixed, privateMode: false) == nil)

        let early = mixed.describeWhenNeeded(
            delay: .seconds(60),
            { _ in
                await snapshot.started()
                return "early"
            }, events: event)
        early.cancel()
        await early.value
        let attempts = await snapshot.attempts
        precondition(attempts == 0)

        let late = mixed.describeWhenNeeded(
            delay: .zero,
            { _ in
                await snapshot.started()
                try? await Task.sleep(for: .seconds(60))
                return "stale"
            }, events: event)
        await snapshot.waitForStart()
        late.cancel()
        await late.value
        await mixed.describeWhenNeeded(delay: .zero, { _ in throw VeyFault.unavailable }, events: event).value
        await mixed.describeWhenNeeded(delay: .zero, { _ in String(repeating: "x", count: 301) }, events: event)
            .value
        await mixed.describeWhenNeeded(delay: .zero, { _ in "  usable\ncaption  " }, events: event).value
        let captions = await snapshot.captions
        precondition(captions == ["usable caption"])
        print("Activity status, redaction, cancellation, supersession and delayed description checks passed")
    }
}

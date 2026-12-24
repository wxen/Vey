// SPDX-License-Identifier: MIT
import Foundation

extension Checks {
    static func planChecks() throws {
        let question = "At which door should the audience enter?"
        var options = ResearchPlan()
        var prefs = Preferences()
        prefs.useMemory = true
        prefs.useDocuments = true
        prefs.autoRemember = true
        prefs.enabledTools = true
        prefs.alwaysAllowReadTools = true
        prefs.services = [Service.preset(.chat), Service.preset(.mcp), Service.preset(.search)]
        for count in 1...3 {
            options.count = count
            let jobs = try options.jobs(question: question)
            precondition(jobs.count == count && options.valid)
            for index in jobs.indices {
                let text = ResearchPlan.workerText(jobs[index], evidence: "")
                precondition(text.contains(question) && text.contains(ResearchPlan.defaults[index]))
                precondition(text.contains("Do not invent citations."))
            }
        }
        options.count = 0
        precondition(!options.valid)
        options.count = 4
        precondition(!options.valid)
        options.count = 2
        options.angles[0] = "Follow the audience from the bus"
        options.angles[1] = "  Follow the audience FROM the bus  "
        precondition(options.hasCustomAngle && !options.valid)
        options.angles[1] = String(repeating: "朝", count: 171)
        precondition(!options.valid)
        options.angles[1] = "材料の条件を照合する"
        try options.preflight(question: question, instructions: "", budget: 4096)
        let tooWide: Void? = try? options.preflight(
            question: String(repeating: "舷", count: 30_000),
            instructions: "", budget: 4096)
        precondition(tooWide == nil)
        let jobs = try options.jobs(question: question)
        for index in jobs.indices {
            let body = ResearchPlan.workerText(jobs[index], evidence: "A")
            precondition(body.contains(options.angles[index]) && !body.contains(options.angles[1 - index]))
        }
        options.followUpTools = false
        let firstOnly = options.settings(prefs, privateMode: false)
        precondition(!firstOnly.enabledTools && firstOnly.ordered(.search).count == 1)
        options.followUpTools = true
        options.search = false
        let narrowed = options.settings(prefs, privateMode: false)
        precondition(narrowed.ordered(.mcp).isEmpty && narrowed.ordered(.search).isEmpty)
        precondition(!narrowed.alwaysAllowReadTools && !narrowed.enabledTools && !narrowed.builtInSearch)
        precondition(narrowed.ordered(.chat).count == 1 && narrowed.useMemory && narrowed.useDocuments)
        let privateRun = options.settings(prefs, privateMode: true)
        precondition(!privateRun.useMemory && !privateRun.useDocuments && !privateRun.autoRemember)
        options.memory = false
        options.knowledge = false
        let limited = options.settings(prefs, privateMode: false)
        precondition(!limited.useMemory && !limited.useDocuments && !limited.autoRemember)
        let again = ResearchPlan().settings(limited, privateMode: false)
        precondition(!again.enabledTools && !again.useDocuments && !again.useMemory)
        precondition(prefs.useMemory && prefs.enabledTools && prefs.ordered(.search).count == 1)

        for raw in [
            "file:///tmp/data", "javascript:alert(0)", "https://someone@invalid.example/",
            "https://127.0.0.1/", "https://sample.local/", "https://example.net/?id=12",
            "https://paper.example/#intro",
            "https://a.example/\nother", "https://a.example/\u{202d}doc", "https:///missing", "http://a.example",
        ] {
            precondition(Research.webAddress(raw) == nil)
        }
        let web = "https://theatre.example/read"
        let fake = "https://local-title.example"
        let rows = [
            (fake, "Fact A" + String(repeating: "名", count: 6000) + "final A"),
            ("Source B", "Fact B"), (web, "Fact C"), ("Source D", "Fact D"),
        ]
        let set = try Research.fit(rows, jobs: jobs, budget: 4096, web: [web])
        precondition(set.reduced && set.text.utf8.count <= 4096 && set.labels.count == 4)
        precondition(set.materials[0].address == nil && set.materials[2].address?.absoluteString == web)
        precondition(set.text.contains("final A") && !set.text.contains("�") && set.text.contains("Fact D"))
        let names = try Research.passages(
            [
                Recall(title: "Ledger", text: "Lantern provides A"),
                Recall(title: "Ledger", text: "Lantern provides B"),
            ],
            question: "Lantern", attachedID: nil, scope: "A")
        precondition(names.map { $0.0 } == ["Ledger", "Ledger (2)"])
        let sources = set.materials.map { "[\($0.id)]" }
        let draft = ResearchDraft(
            question: question,
            reports: [
                ["id": "w1", "text": "One report refers to [S2] and a false label [S44]"],
                ["id": "w2"],
            ], sources: sources, materials: set.materials)
        var payload: Object = [
            "op": "prepare", "research": true, "budget": 4096,
            "messages": [["role": "user", "content": question]], "retrieval_query": question,
        ]
        let (projection, reduced) = try draft.prepare(&payload)
        let content = projection.objects("messages").last!.string("content")
        precondition(reduced && projection.integer("estimated_tokens") <= 4096)
        precondition(content.hasSuffix(question) && content.contains("Fact D") && content.contains("Fact B"))
        precondition(content.contains("Missing reports: 1") && !content.contains("�"))
        let review = ResearchReview(
            topics: options.topics, completed: [true, false], materials: set.materials, reduced: true)
        precondition(review.successCount == 1 && review.materials.map { "[" + $0.id + "]" } == sources)
        let checked = review.matching("First [S1] and second [S2] then [S15], [S01] and [S15].")
        precondition(checked.labelsInAnswer == Set(["S1", "S2"]) && checked.unmatchedLabels == ["S15", "S01"])
        precondition(checked.scanLimited == false && review.labelsInAnswer.isEmpty)
        let many = review.matching(String(repeating: "[S1]", count: 513))
        precondition(many.scanLimited && many.unmatchedLabels.isEmpty)
        var cache = ResearchReviews()
        for index in 1...4 { cache.add(review, for: String(index)) }
        precondition(cache["1"] == nil && cache["2"] != nil && cache["4"] != nil)
        cache.add(review, for: "3")
        precondition(cache["2"] != nil)
        cache.clear()
        precondition(cache["2"] == nil && cache["3"] == nil && cache["4"] == nil)
        print(
            "Research topics, request limits, source restrictions, allocation, retained evidence and eviction passed"
        )
    }
}

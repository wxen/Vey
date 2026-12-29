// SPDX-License-Identifier: MIT
import Foundation

extension Checks {
    static func planChecks() throws {
        try workerChecks()
        let question = "At which door should the audience enter?"
        var options = ResearchPlan()
        precondition(options.countChoice == 0 && options.automatic && options.canChooseAutomatic)
        options.countChoice = 3
        precondition(options.countChoice == 3 && !options.automatic && options.resolved(for: "Hello").count == 3)
        options.search = false
        options.memory = false
        options.countChoice = 0
        precondition(options.automatic && options.resolved(for: "Hello").count == 0)
        precondition(!options.search && !options.memory)
        options.countChoice = 2
        options.angles[1] = "Private angle"
        options.countChoice = 1
        options.countChoice = 0
        precondition(!options.canChooseAutomatic && options.countChoice == 1 && options.angles[1] == "Private angle")
        options.angles[1] = ""
        options.worker = .extended
        options.countChoice = 0
        precondition(options.worker == .extended && options.countChoice == 1)
        options = ResearchPlan()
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
        precondition(firstOnly.enabledTools == prefs.enabledTools && firstOnly.maxRounds == 0
                     && firstOnly.endpoint(.read, privateMode: false) == .disabled
                     && firstOnly.ordered(.search).count == 1)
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
        // Local titles, including duplicates, must not inherit the warning
        // belonging to a web result when source indices are reassigned.
        let candidates = [("Local", "Keep"), ("  Local ", "Duplicate"), (web, "Public excerpt")]
        let limits = Research.SearchLimits(batch: true, fields: [2: (title: true, excerpt: false)])
        let marked = Research.evidence(candidates, maxBytes: 4096, web: [web], search: limits)
        precondition(marked.labels == ["Local", web])
        precondition(marked.materials.map(\.shortened) == [false, true])
        precondition(marked.text.hasPrefix("provider_search_batch_shortened=true\nS2.search_title_shortened=true\n"))
        precondition(!marked.text.contains("S1.search_") && !marked.text.contains("Duplicate"))
        let hidden = marked.search.metadata(for: ["[S1]"])
        precondition(hidden.isEmpty)
        let parent = ResearchDraft(question: question, reports: [], sources: ["[S1]", "[S2]"],
                                   materials: marked.materials, search: marked.search)
        let rendered = try parent.render(maxBytes: 384)
        precondition(rendered.text.contains("provider_search_batch_shortened=true\nS2.search_title_shortened=true\n"))
        let noRoom = Research.evidence(candidates, maxBytes: 154, web: [web], search: limits)
        precondition(noRoom.labels == ["Local"] && noRoom.search.fields.isEmpty)
        precondition(!noRoom.text.contains("shortened=true"))
        let input = Research.SearchLimits(batch: true, fields: [2: (title: false, excerpt: false)])
        let original = Research.evidence(candidates, maxBytes: 4096, web: [web], search: input)
        precondition(!original.reduced && !original.materials.contains(where: \.shortened))
        let batch = original.search.metadata()
        precondition(batch == "provider_search_batch_shortened=true\n")
        let sourceReview = ResearchReview(topics: ["Context"], completed: [true], materials: original.materials,
                                    reduced: false, searchBatchShortened: true).matching("See [S2]")
        precondition(sourceReview.searchBatchShortened && !sourceReview.reduced && sourceReview.labelsInAnswer == ["S2"])
        for budget in [0, 48, 100, 256, 384, 510, 1200] {
            let fit = Research.evidence(candidates, maxBytes: budget, web: [web], search: limits)
            precondition(fit.text.utf8.count <= budget)
            precondition(fit.text.contains("S2.search_title_shortened=true") == fit.labels.contains(web))
        }
        print("Research search limits reached only the admitted worker and synthesis labels")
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
        let listing = try Native.json(sources)
        precondition(content.contains("Allowed citation labels: " + listing + "\n"))
        precondition(!content.contains(#"Allowed citation labels: ["[S2]"]"#))
        // Host evidence is authoritative. Missing, empty and budget-excluded
        // passages never become citable from a worker's text alone.
        let bounds = ResearchDraft(
            question: question,
            reports: [["id": "w1", "text": "Only [S3] is mentioned."]],
            sources: ["[S1]", "[S2]", "[S3]", "[S4]"],
            materials: [
                ResearchExcerpt(id: "S1", label: "First", text: "Front door"),
                ResearchExcerpt(id: "S2", label: "Empty", text: "  \n"),
                ResearchExcerpt(id: "S3", label: "Third", text: "Side door"),
            ])
        let uncut = try bounds.render(maxBytes: 192)
        precondition(uncut.reduced && uncut.text.contains(#"Allowed citation labels: ["[S1]","[S3]"]"#))
        let clipped = try bounds.render(maxBytes: 10)
        precondition(clipped.reduced && clipped.text.contains(#"Allowed citation labels: ["[S1]"]"#))
        precondition(!clipped.text.contains("Side door") && !clipped.text.contains("Empty"))
        let noExcerpt = try bounds.render(maxBytes: 3)
        precondition(noExcerpt.text.contains("No original source labels") && !noExcerpt.text.contains("Allowed citation labels:"))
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

    static func workerChecks() throws {
        var model = Service.preset(.chat, "deepseek")
        model.keyID = "must-not-read"
        let standard = try ResearchWorkerReceipt(.standard, for: model)
        let extended = try ResearchWorkerReceipt(.extended, for: model)
        let fast = try ResearchWorkerReceipt(.fast, for: model)
        precondition(standard.choices == [.standard, .extended, .fast])
        precondition(standard.limit == 2048 && standard.effort == "reasoning_effort = high")
        precondition(standard.summary(count: 3).contains("thinking.type = enabled"))
        precondition(fast.summary(count: 1).components(separatedBy: "thinking.type = disabled").count == 2)
        precondition(extended.limit == 8192 && extended.effort == standard.effort)
        precondition(fast.limit == 2048 && fast.effort == "thinking.type = disabled")
        let keys = [standard, extended, fast].map(\.fingerprint)
        precondition(Set(keys).count == 3 && !keys.joined().contains("must-not-read"))
        precondition(extended.summary(count: 2).contains("8192") && extended.summary(count: 2).contains("· 2 ·"))
        var plan = ResearchPlan()
        precondition(plan.worker == .standard && !plan.requiresReview)
        plan.worker = .fast
        precondition(plan.requiresReview)
        plan.search = false
        plan.memory = false
        plan.angles[0] = "Confidential angle"
        plan.changeModel(from: model, to: model)
        precondition(plan.worker == .fast)
        var next = model
        next.model = "deepseek-v4-pro"
        plan.changeModel(from: model, to: next)
        precondition(plan.worker == .standard && plan.angles[0] == "Confidential angle" && !plan.search && !plan.memory)
        precondition(plan.requiresReview && (try? ResearchWorkerReceipt(.fast, for: next)) == nil)
        let pro = try ResearchWorkerReceipt(.extended, for: next)
        precondition(pro.choices == [.standard, .extended] && pro.restriction != nil)
        next.model = "deepseek-v4-flash"
        let v4 = try ResearchWorkerReceipt(.fast, for: next)
        precondition(v4.effort == fast.effort && v4.limit == 2048)

        for field in ["max_tokens", "max_completion_tokens"] {
            var custom = model
            custom.extra = "{\"\(field)\":3210}"
            let original = try ResearchWorkerReceipt(.standard, for: custom)
            precondition(original.limit == 3210 && original.choices == [.standard] && original.restriction != nil)
            precondition((try? ResearchWorkerReceipt(.fast, for: custom)) == nil)
            precondition((try? ResearchWorkerReceipt(.extended, for: custom)) == nil)
            custom.extra = "{\"\(field)\":3211}"
            let changed = try ResearchWorkerReceipt(.standard, for: custom)
            precondition(original.fingerprint != changed.fingerprint && original.fingerprint != standard.fingerprint)
        }
        var changed = model
        changed.extra = #"{"max_tokens":123,"max_completion_tokens":456}"#
        precondition((try? ResearchWorkerReceipt(.standard, for: changed)) == nil)
        changed.extra = #"{"temperature":0.3}"#
        let sampling = try ResearchWorkerReceipt(.extended, for: changed)
        precondition(sampling.limit == 8192 && changed.extra == #"{"temperature":0.3}"#)
        changed.baseURL = "https://gateway.invalid/v1"
        changed.extra = #"{"max_completion_tokens":2345}"#
        let custom = try ResearchWorkerReceipt(.standard, for: changed)
        let wire = custom.summary(count: 1)
        precondition(custom.limit == nil && wire.contains("max_tokens = 2048") && wire.contains("max_completion_tokens = 2345"))
        changed.extra = ""
        var local = model
        local.baseURL = "http://127.0.0.1:12345/v1"
        var unknown = model
        unknown.model = "deepseek-flash-private"
        var connector = Service.preset(.chat, "openai")
        connector.baseURL = Service.localRoot
        connector.model = "vey-local"
        connector.pluginID = "official:local-text"
        for service in [local, connector, changed, unknown] {
            let receipt = try ResearchWorkerReceipt(.standard, for: service)
            precondition(receipt.limit == 2048 && receipt.choices == [.standard] && receipt.restriction != nil)
            precondition((try? ResearchWorkerReceipt(.extended, for: service)) == nil)
            precondition((try? ResearchWorkerReceipt(.fast, for: service)) == nil)
        }
        for provider in ["openai-responses", "anthropic", "google"] {
            var other = Service.preset(.chat, provider)
            if provider == "google" { other.model = "gemini-3.8-flash" }
            let choice = try ResearchWorkerReceipt(.extended, for: other)
            precondition(choice.limit == 8192 && choice.choices == [.standard, .extended])
            precondition((try? ResearchWorkerReceipt(.fast, for: other)) == nil)
        }
        let clipped = ["failure": "length"]
        let refused = ["failure": "refused"]
        let missing = ["id": "missing"]
        try Research.requireReport([clipped, ["text": "complete"]])
        for (reports, fault) in [
            ([clipped, clipped], VeyFault.native("research_output_limit")),
            ([clipped, refused], .native("provider_refused")),
            ([refused, missing], .native("provider_refused")),
            ([clipped, missing], .unavailable), ([], .unavailable),
        ] {
            do {
                try Research.requireReport(reports)
                preconditionFailure("An incomplete run must stop before synthesis")
            } catch let error as VeyFault { precondition(error == fault) }
        }
        print("Worker limits, approved settings, model switches, local restrictions and failure classification passed")
    }
}

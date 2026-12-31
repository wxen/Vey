import Foundation

extension Message {
    // Resolve the language on display. Never modify promptText or the saved answer.
    var pageNotice: String? {
        showsPageNotice ? L("This search returned results. The page reader returned no usable text.") : nil
    }
    var qualifiedText: String {
        guard let pageNotice else { return text }
        return pageNotice + "\n\n" + text
    }
}

extension Session {
    func maintain(_ thread: Conversation, approved: Preferences) async {
        guard current.id == thread.id, !thread.privateMode else { return }
        let snapshot = messages.suffix(16)
        guard let index = snapshot.lastIndex(where: { $0.role == "user" }) else { return }
        let user = snapshot[index]
        let previous = TurnContextPolicy.previous(in: snapshot[..<index])
        guard !TurnContextPolicy(user.text, previous: previous).noRecord else { return }
        let inspectedTurn = approved.diagnostics && prefs.diagnostics && !current.privateMode ? token : nil
        let lastMessage = snapshot.last?.id
        if prefs.singleTimeline || thread.id == prefs.longID {
            let topics = conversations.filter { $0.id != thread.id }.prefix(60).map {
                ["id": $0.id, "text": $0.title]
            }
            if let packet = try? Native.agent(["op": "topic", "query": user.text, "topics": topics]),
                let words = packet["keywords"] as? [String]
            {
                let updated = Array(
                    (words + current.tags).reduce(into: [String]()) { out, word in
                        if !out.contains(word) && word.count > 1 { out.append(word) }
                    }.prefix(12))
                current.tags = updated
                try? await store.persist(current)
            }
        }
        guard !Task.isCancelled, !localChatOnly, thread.deviceOnly != true, current.id == thread.id,
            let service = approved.approvedMemoryService(current: prefs)
        else { return }
        // Do not replay older turns such as a local calculation or a message
        // sent before the user enabled automatic extraction.
        guard user.complete, user.text.utf8.count <= 4096, PortablePacket.canShareText(user.text) else { return }
        // This work can outlive the visible turn. Only the inspector follows the
        // current screen. The original permission checks still govern storage.
        func mayReport() -> Bool {
            inspectedTurn == token && prefs.diagnostics && !Task.isCancelled && !running
                && current.id == thread.id && !current.privateMode && !localChatOnly
                && current.modelID == thread.modelID && prefs.selectedChat == approved.selectedChat
                && (thread.chatRecipientRevision == nil || selected.map(prefs.chatRevision) == thread.chatRecipientRevision)
                && messages.last?.id == lastMessage
                && messages.suffix(16).last(where: { $0.role == "user" }) == user
                && approved.approvedMemoryService(current: prefs) == service
                && conversations.contains { $0.id == thread.id && !$0.privateMode }
        }
        func report(_ line: @autoclosure () -> String) {
            if mayReport() { record(line()) }
        }
        let prompt =
            "Keep only a durable preference or stable fact explicitly stated by the user. Prefer a later correction. Exclude guesses, one-off tasks, codes, secrets and temporary plans. Output one brief note in the user's language, or exactly NONE."
        let note: String
        do {
            note = try await ChatTransport.short(
                service, prefs: approved, system: prompt, messages: [["role": "user", "content": user.text]],
                limit: 280, reportStopReason: inspectedTurn != nil)
        } catch {
            switch error {
            case is CancellationError, URLError.cancelled: break
            case VeyFault.native("model_output_limit"): report(L("Automatic memory · Output limit reached"))
            case VeyFault.native("no_text"): report(L("Automatic memory · No text returned"))
            case VeyFault.native("provider_refused"): report(L("Automatic memory · Request declined"))
            default: report(L("Automatic memory · Extraction failed"))
            }
            return
        }
        guard !note.isEmpty,
            note.range(of: #"(?i)(?<![a-z])none(?![a-z])"#, options: .regularExpression) == nil,
            note.count < 420, note.utf8.count <= 8192
        else {
            guard mayReport(), PortablePacket.canShareText(note) else { return }
            if note.trimmingCharacters(in: .whitespacesAndNewlines) == "NONE" {
                record(L("Automatic memory · No note proposed"))
            } else {
                record(L("Automatic memory · Failed local checks"))
            }
            return
        }
        guard PortablePacket.canShareText(note),
            approved.approvedMemoryService(current: prefs) == service, !Task.isCancelled,
            conversations.contains(where: { $0.id == thread.id })
        else { return }
        do {
            if try await store.insertAutomaticNote(Recall(text: note, source: thread.id)) {
                await refreshNotebook()
                report(L("Automatic memory · Note saved"))
            } else if mayReport() {
                // A declined insert can also be an ID collision. Confirm the text locally.
                if (try? await store.alreadySaved(note)) == true {
                    report(L("Automatic memory · Note already exists"))
                } else {
                    report(L("Automatic memory · Note not saved"))
                }
            }
        } catch {
            fail(error)
            if !(error is CancellationError) { report(L("Automatic memory · Note not saved")) }
        }
    }
    func addRecall(_ value: Recall, document: Bool) async {
        do {
            guard try await store.changeRecall(nil, document: document, to: value) else {
                throw VeyFault.database
            }
            await refreshNotebook()
        } catch { fail(error) }
    }
    func changeRecall(_ original: Recall?, document: Bool, to replacement: Recall?) async throws -> Bool {
        let changed = try await store.changeRecall(original, document: document, to: replacement)
        await refreshNotebook()
        return changed
    }
    // A conflict also invalidates the visible list. A failed count refresh
    // must never turn an already committed save into a second attempt.
    func refreshNotebook() async {
        notebookRevision &+= 1
        do { notebookCounts = try await store.notebookCounts() } catch { fail(error) }
    }
    // Only committed conversations can own local exclusions. Use the existing
    // pending-library gate to keep Send from racing a choice in another window.
    var canOwnChatNoteChoices: Bool {
        // Editing the initial message creates a saved branch with no rows.
        !current.privateMode && (!messages.isEmpty || (current.parentThread != nil && current.rootMessage != nil))
    }

    var canChangeChatNoteUse: Bool {
        canOwnChatNoteChoices && !running && !preparing && !navigationPending
            && reviewingLibrary == nil && delivery == nil && decision == nil
    }

    func changeChatNoteUse(_ original: Recall, ignored: Bool, thread: String) async throws -> Bool {
        try await updateNoteChoice(original, thread: thread) {
            try await store.setNote(original, ignored: ignored, in: thread)
        }
    }

    func correctChatNote(_ original: Recall, thread: String, reply: String, title: String, text: String) async throws -> Bool {
        guard current.deviceOnly != true, original.scope.isEmpty, original.available(in: thread),
            let message = messages.first(where: { $0.id == reply }),
            message.role == "assistant", message.complete, message.importedHistory != true,
            message.initialNotes?.contains(InitialNote(id: original.id, updated: original.updated)) == true
        else { return false }
        return try await updateNoteChoice(original, thread: thread) {
            try await store.correctNoteHere(original, in: thread, reply: reply, title: title, text: text)
        }
    }

    func finishChatCorrection(_ review: NoteCorrectionReview) async throws -> Bool {
        try await updateNoteChoice(review.original, thread: review.thread) {
            try await store.finishCorrection(review)
        }
    }

    private func updateNoteChoice(_ original: Recall, thread: String, save: () async throws -> Bool) async throws -> Bool {
        guard canChangeChatNoteUse, current.id == thread, !Task.isCancelled,
            original.scope.isEmpty || original.scope == thread else { return false }
        let ticket = uuid()
        reviewingLibrary = ticket
        defer {
            if reviewingLibrary == ticket { reviewingLibrary = nil }
            noteUseRevision &+= 1
        }
        return try await save()
    }
    func compress() async throws {
        guard !running, let service = selected else { throw VeyFault.noProvider }
        let thread = current
        let words = messages.suffix(40).filter(\.complete).map { $0.role + ": " + $0.text.prefixString(1400) }
            .joined(separator: "\n")
        let prompt =
            "Create a short factual checkpoint in the user's language. Include original goals, constraints, decisions, corrections and open questions. Mark uncertainties. Keep source names and exact units. Do not invent missing details."
        let result = try await ChatTransport.short(
            service, prefs: chatPreferences, system: prompt,
            messages: [["role": "user", "content": words]], limit: 1500)
        guard current.id == thread.id, !running else { return }
        current.checkpoint = result
        await persist(current)
    }
    // A title edit or a star toggle can change an export without changing
    // the thread timestamp. The epoch also distinguishes a return to this chat.
    struct ExportSource: Equatable {
        let thread: String
        let epoch: String
        let title: String
        let updated: Int
        let temporary: Bool
        let language: String
        let visible: [Message]
    }

    var exportSource: ExportSource? {
        guard !navigationPending else { return nil }
        return ExportSource(thread: current.id, epoch: composerEpoch, title: current.title, updated: current.updated,
                            temporary: current.privateMode, language: prefs.language, visible: messages)
    }

    func exported(_ format: String) async throws -> String {
        try Task.checkCancellation()
        guard let source = exportSource else { throw CancellationError() }
        let rows = source.temporary ? source.visible : try await store.transcript(source.thread)
        try Task.checkCancellation()
        guard source == exportSource else { throw CancellationError() }
        if format == "json" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return String(decoding: try encoder.encode(rows.map(\.portableCopy)), as: UTF8.self)
        }
        let md = format == "md"
        var text = (md ? "# " : "") + source.title + "\n\n"
        for item in rows {
            let name = item.role == "user" ? L("You") : item.sender ?? "Vey"
            text += (md ? "## " : "") + name + "\n\n" + item.qualifiedText + "\n\n"
            if let file = item.filename { text += "[\(file)]\n\n" }
        }
        return text
    }
    func saveService(
        _ input: Service, key: String, alternate: String, inlineProxy: String = "", removeKey: Bool = false,
        removeAlternate: Bool = false
    ) throws {
        var service = try input.validated(), next = prefs
        if service.webTrial == true && (!key.isEmpty || !alternate.isEmpty) { throw VeyFault.config }
        let original = next.services.first(where: { $0.id == service.id })
        try next.checkBinding(service)
        if let original, original.isLocalChat && !service.isLocalChat { throw NetworkFault.originMismatch }
        if service.isLocalChat && (!inlineProxy.isEmpty || !alternate.isEmpty) { throw NetworkFault.invalidProxy }
        var created = [String](), retired = [String]()
        func secret(_ text: String, old: String?, drop: Bool) throws -> String? {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                let id = try Vault.write(value)
                created.append(id)
                if let old { retired.append(old) }
                return id
            }
            if drop { if let old { retired.append(old) }; return nil }
            if old != nil, let original, !service.sharesCredentialScope(with: original) { throw NetworkFault.originMismatch }
            return old
        }
        do {
            service.keyID = try secret(key, old: original?.keyID, drop: removeKey)
            service.alternateKeyID = try secret(alternate, old: original?.alternateKeyID, drop: removeAlternate)
            if let original, original.messageCache != nil || service.messageCache != nil,
                !service.sharesCredentialScope(with: original) || service.keyID != original.keyID || service.model != original.model {
                service.messageCache = .off
            }
            if service.isLocalConnector && service.keyID == nil { throw NetworkFault.missingKey }
            if !inlineProxy.isEmpty {
                let address = try Wire.validateProxy(inlineProxy)
                let id = try Vault.write(inlineProxy)
                created.append(id)
                let profile = ProxyProfile(name: address.host ?? L("Proxy"), secretID: id)
                next.proxies.append(profile); service.proxyID = profile.id
            }
            if let i = next.services.firstIndex(where: { $0.id == service.id }) {
                next.services[i] = service
            } else {
                next.services.append(service)
            }
            if let original, original.kind == .catalog, original.baseURL != service.baseURL,
                let i = next.services.firstIndex(where: { $0.id == service.id })
            {
                // A different publisher cannot update installed packages from a previous URL.
                next.services[i].id = uuid()
            }
            next.clearStaleCatalogs()
            if service.kind == .chat && next.selectedChat == nil { next.selectedChat = service.id }
            try update(next)
            for id in retired { try? Vault.remove(id) }
        } catch {
            for id in created { try? Vault.remove(id) }
            throw error
        }
    }
    func deleteService(_ service: Service) throws {
        var next = prefs
        next.services.removeAll { $0.id == service.id }
        next.clearStaleCatalogs()
        if next.selectedChat == service.id { next.selectedChat = nil }
        if next.memoryModel == service.id { next.memoryModel = nil; next.autoRemember = false }
        if next.narrator == service.id { next.narrator = nil; next.description = "native" }
        try update(next)
        for key in [service.keyID, service.alternateKeyID].compactMap({ $0 }) { try? Vault.remove(key) }
    }
    func saveProxy(_ input: ProxyProfile, url: String) throws {
        var next = prefs, proxy = input
        let old = next.proxies.first(where: { $0.id == input.id })
        let raw = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            let profile = try Wire.validateProxy(raw)
            proxy.secretID = try Vault.write(raw)
            if proxy.name.isEmpty { proxy.name = profile.host ?? L("Proxy") }
        } else if old == nil || proxy.name.isEmpty {
            throw VeyFault.config
        }
        if let i = next.proxies.firstIndex(where: { $0.id == proxy.id }) {
            next.proxies[i] = proxy
        } else {
            next.proxies.append(proxy)
        }
        do { try update(next) } catch {
            if !raw.isEmpty { try? Vault.remove(proxy.secretID) }
            throw error
        }
        if let old, old.secretID != proxy.secretID { try? Vault.remove(old.secretID) }
    }
    func removeProxy(_ profile: ProxyProfile) throws {
        guard !prefs.proxyBindings.contains(where: { $0.proxyID == profile.id }) else { throw VeyFault.config }
        var next = prefs
        next.proxies.removeAll { $0.id == profile.id }
        try update(next)
        try Vault.remove(profile.secretID)
    }
}

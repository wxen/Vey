import Foundation
import SwiftUI
import Observation

enum Panel: String, Identifiable {
    case settings, services, proxies, memory, documents, library, live, theme, advanced, export, integrations,
        plugins, shortcuts, tasks, sync, invite, canvas, instructions, inspector, compare, transfer,
        chatTools, toolSettings, sustained
    var id: String { rawValue }
}
enum Composition: String, CaseIterable, Identifiable {
    case chat, research, image, video, speech, calculate, canvas
    var id: String { rawValue }
    var name: String {
        switch self {
        case .chat: "Chat"
        case .research: "Deep research"
        case .image: "Create image"
        case .video: "Create video"
        case .speech: "Read aloud"
        case .calculate: "Calculator"
        case .canvas: "Canvas"
        }
    }
    var icon: String {
        switch self {
        case .chat: "bubble.left"
        case .research: "globe"
        case .image: "photo"
        case .video: "video"
        case .speech: "speaker.wave.2"
        case .calculate: "function"
        case .canvas: "rectangle.and.pencil.and.ellipsis"
        }
    }
    var toolName: String? {
        switch self {
        case .image: "image_generate"
        case .video: "video_generate"
        case .speech: "speech_synthesize"
        case .calculate: "calculate"
        default: nil
        }
    }
    var kind: ServiceKind? {
        switch self {
        case .chat, .research, .canvas: .chat;
        case .image: .image;
        case .video: .video;
        case .speech: .speech;
        case .calculate: nil
        }
    }
}
struct Attachment: Identifiable, Sendable {
    var id = uuid()
    var name: String
    var text: String?
    var image: Data?
    var mime: String?

    /// One local undo target. Never pass the unselected text to a turn.
    struct Original: Sendable {
        let name: String
        let text: String
        let selection: NSRange
        var focus: NSRange?
    }
    var original: Original?
    var outbound: Self {
        var result = self
        result.original = nil
        return result
    }
}

/// Ephemeral UI state only. A denied preflight must not create a durable user row.
struct PendingPrompt {
    let id: String
    let thread: Conversation
    let user: Message
    let draft: String
    let attachmentID: String?
    let mode: Composition
    let ordinaryText: Bool

    // On blur a software keyboard can commit edge whitespace after the
    // button has already staged the request. Only the bytes of an ordinary,
    // nonempty outgoing question may be compared after the same trim as Send.
    func matchesDraft(_ current: String) -> Bool {
        if current.utf8.elementsEqual(draft.utf8) { return true }
        guard ordinaryText, attachmentID == nil, !thread.privateMode, mode == .chat else { return false }
        let next = current.trimmingCharacters(in: .whitespacesAndNewlines)
        return !next.isEmpty && next.utf8.elementsEqual(user.text.utf8)
    }
}

/// A display cursor over the accepted reply. The full text is authoritative
/// for completion, stop, history, sharing and speech, even during a burst.
@MainActor @Observable
final class ReplyStream {
    @ObservationIgnored private(set) var text = ""
    @ObservationIgnored private var shown = 0
    @ObservationIgnored private var deadline = 0.0
    @ObservationIgnored private var allowance = 24
    @ObservationIgnored private var lastArrival = 0.0
    @ObservationIgnored private var packetGap = 0.0
    @ObservationIgnored private var drainBy = 0.0
    @ObservationIgnored private var priorEnd = 0
    @ObservationIgnored private var pulse: Task<Void, Never>?
    struct Block: Identifiable, Equatable {
        let id: Int
        let value: String
        let continuedCode: Bool
    }
    private(set) var blocks = [Block]()
    private(set) var continuedCode = false
    private(set) var tail = ""
    private(set) var showingOnlyPrefix = false

    func reset(_ value: String = "") {
        cancelPreview()
        text = ""
        shown = 0
        allowance = 24
        deadline = 0
        lastArrival = 0
        packetGap = 0
        drainBy = 0
        priorEnd = 0
        blocks = []
        continuedCode = false
        tail = ""
        append(value)
    }

    // Resolve a copied open fence only on demand, including later visible
    // fragments. Do not hand out the not-yet-displayed reply.
    func codeRemainder(after index: Int) -> String {
        guard index < blocks.count else { return "" }
        let remaining = blocks.dropFirst(index + 1).map(\.value).joined() + tail
        return remaining.components(separatedBy: "```").first ?? ""
    }

    func cancelPreview() {
        pulse?.cancel()
        pulse = nil
        if showingOnlyPrefix { showingOnlyPrefix = false }
    }

    func append(_ value: String) {
        guard !value.isEmpty else { return }
        // Save the exact prefix without waking the display for invisible packets.
        if shown == 0, !ReplyVisibility.hasText(value) {
            text.append(value)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        // Learn packet spacing, not a fixed character speed. Release the
        // previous burst on the next pulse if a fresh batch arrives early.
        let gap = min(0.5, now - lastArrival)
        if lastArrival == 0 {
            packetGap = value.utf8.count >= 48 ? 0.32 : 0
        } else {
            packetGap = packetGap == 0 ? gap : 0.6 * packetGap + 0.4 * gap
        }
        lastArrival = now
        if packetGap < 0.12 || value.utf8.count > 256 {
            drainBy = 0
        } else if gap >= 0.10 || shown == text.utf8.count {
            priorEnd = text.utf8.count
            drainBy = now + min(0.32, packetGap * 0.85)
        }
        text.append(value)
        if pulse == nil { tick() }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let pending = text.utf8.count - shown
        guard pending > 0 else { return }
        if now >= deadline {
            let pulseLimit = 1536
            let sparse = drainBy > 0 && pending <= 384
            let period = sparse ? 1.0 / 20 : 1.0 / 60
            if sparse {
                // Recompute from time remaining. A missed deadline catches
                // up in one pulse, not a train of late timer callbacks.
                let steps = 1 + Int((max(0, drainBy - now) / period).rounded())
                allowance = max(3, priorEnd - shown, (pending + steps - 1) / steps)
            } else {
                allowance = min(pulseLimit, max(allowance, (pending + 2) / 3))
                if now - deadline > 0.080 && shown > 0 && pending > 4096 { allowance = pulseLimit }
            }
            let source = text.utf8
            let start = source.index(source.startIndex, offsetBy: shown)
            var end = source.index(start, offsetBy: min(allowance, pending))
            // The first printable delta clears the progress label. Include its
            // first character within the byte cap, even after split indentation.
            if shown == 0, let lead = text.unicodeScalars.first, !ReplyVisibility.countsAsText(lead) {
                let prefix = pending <= pulseLimit ? text : String(decoding: source.prefix(pulseLimit), as: UTF8.self)
                if let first = prefix.firstIndex(where: { $0.unicodeScalars.contains(where: ReplyVisibility.countsAsText) }) {
                    let bytes = prefix[..<prefix.index(after: first)].utf8.count
                    if bytes <= pulseLimit { end = max(end, source.index(start, offsetBy: bytes)) }
                }
            }
            // Prefer whole extended graphemes. Unusual, unbounded combining
            // sequences still advance by a complete UTF-8 scalar.
            func isBoundary(_ i: String.Index) -> Bool {
                if i == source.endIndex || i == source.startIndex { return true }
                guard source[i] & 0xc0 != 0x80 else { return false }
                // Two adjacent extending scalars have no grapheme break (GB9).
                // Avoid a full cluster lookup at each byte of a long mark run.
                let scalars = text.unicodeScalars
                if scalars[i].properties.isGraphemeExtend,
                    scalars[scalars.index(before: i)].properties.isGraphemeExtend { return false }
                return i.samePosition(in: text) != nil
            }
            let intended = end
            for _ in 0..<32 {
                if end == start || isBoundary(end) { break }
                source.formIndex(before: &end)
            }
            // A small pulse may be shorter than the first complete emoji.
            if end == start && allowance < 64 {
                end = intended
                for _ in 0..<32 {
                    if end == source.endIndex || isBoundary(end) { break }
                    source.formIndex(after: &end)
                }
            }
            if end == start || !isBoundary(end) {
                end = intended
                while end < source.endIndex && source[end] & 0xc0 == 0x80 { source.formIndex(after: &end) }
            }
            let next = String(decoding: source[start..<end], as: UTF8.self)
            // An indentation longer than the byte budget can span pulses.
            // Keep the progress row until a preview can actually show text.
            if shown == 0 || showingOnlyPrefix {
                let blank = !ReplyVisibility.hasText(next)
                if blank != showingOnlyPrefix { showingOnlyPrefix = blank }
            }
            shown += next.utf8.count
            push(next)
            deadline = now + (shown == text.utf8.count ? 1.0 / 60 : period)
        }
        guard shown < text.utf8.count else { allowance = 24; return }
        let wake = deadline
        pulse = Task { [weak self] in
            // The main actor may have missed this deadline before this task started.
            let pause = wake - ProcessInfo.processInfo.systemUptime
            if pause > 0 {
                do { try await Task.sleep(for: .seconds(pause), tolerance: .milliseconds(1)) } catch { return }
            }
            guard !Task.isCancelled, let self else { return }
            self.pulse = nil
            self.tick()
        }
    }

    // Every fragment is parsed as a fresh line. Prefer a word or sentence
    // boundary in prose, keeping recent inline markup with the next packet.
    // A letter cannot turn into a list marker or heading when more text arrives.
    private static func proseBreak(in text: String) -> String.Index? {
        // Search at most 512 bytes. Only keep extra context near delimiters
        // so long stretches of plain text can still fill a complete block.
        let bytes = text.utf8
        let lower = bytes.index(bytes.endIndex, offsetBy: -512)
        let markers = "#*+-[\\]_`~".utf8
        let keep = bytes.suffix(96).contains(where: markers.contains)
        let upper = keep ? bytes.index(bytes.endIndex, offsetBy: -96) : bytes.endIndex
        var fallback: String.Index?
        for index in text.indices.reversed() {
            if index < lower { break }
            guard index <= upper, text[index].isLetter else { continue }
            let previous = text[text.index(before: index)]
            if previous.isWhitespace || "。！？；".contains(previous) { return index }
            if fallback == nil && previous.isLetter { fallback = index }
        }
        return fallback
    }

    // Seal stable paragraphs. Bound layout work even for a single huge
    // paragraph or open code fence. The final message uses the original text.
    private func push(_ piece: String) {
        let active = tail + piece
        guard active.utf8.count >= 384 else { tail = active; return }
        func insideCode(_ end: String.Index) -> Bool {
            continuedCode != active[..<end].components(separatedBy: "```").count.isMultiple(of: 2)
        }
        var split: String.Index?
        if let gap = active.range(of: "\n\n", options: .backwards),
            active[gap.upperBound...].utf8.count <= 1024, !insideCode(gap.upperBound) {
            split = gap.upperBound
        } else if active.utf8.count > 1024 {
            let start = active.dropLast()
            let line = start.lastIndex(where: { $0.isNewline })
            if let line, active[line...].utf8.count <= 1024 {
                split = active.index(after: line)
            } else if !continuedCode, !active.contains("```"), let safe = Self.proseBreak(in: active) {
                split = safe
            } else if line == nil, let gap = start.lastIndex(where: { $0.isWhitespace }),
                      active[gap...].utf8.count <= 1024 {
                split = active.index(after: gap)
            } else {
                // One trailing grapheme can itself exceed the tail budget.
                split = active[start.endIndex...].utf8.count > 1024 ? active.endIndex : start.endIndex
            }
        }
        if var split {
            // Leave a partial opening or closing delimiter in the active tail.
            if split < active.endIndex, active[split] == "`" {
                let count = active[..<split].reversed().prefix { $0 == "`" }.count
                split = active.index(split, offsetBy: -(count % 3))
            }
            if split == active.startIndex { split = active.endIndex }
            let nextCode = insideCode(split)
            blocks.append(Block(id: blocks.count, value: String(active[..<split]), continuedCode: continuedCode))
            continuedCode = nextCode
            tail = String(active[split...])
        } else {
            tail = active
        }
    }
}

@Observable @MainActor
final class Session {
    @ObservationIgnored private var activity = ActivityCursor()
    @ObservationIgnored private(set) var noteLookupRevision: UInt64 = 0
    #if VEY_INTERNAL
        // Only the empty chat present at the first import gets the switch hint.
        var presetHintThread: String?
    #endif
    var prefs: Preferences {
        didSet {
            if prefs.language != oldValue.language {
                VoiceReader.shared.stop()
                UserDefaults.standard.set(prefs.language, forKey: "vey.locale")
            }
            if oldValue.readAloud && !prefs.readAloud { VoiceReader.shared.stopAutomatic() }
            if running && oldValue.theme.showToolActivity && !prefs.theme.showToolActivity {
                activity.clear()
                if !phase.isEmpty { phase = L("Working on your request") }
            }
            let routesChanged = prefs.services != oldValue.services || prefs.proxies != oldValue.proxies
                || prefs.contextBudget != oldValue.contextBudget || prefs.routeLonger != oldValue.routeLonger
                || prefs.disabledChatTools != oldValue.disabledChatTools || prefs.maxRounds != oldValue.maxRounds
                || prefs.sustainedTokens != oldValue.sustainedTokens || prefs.sustainedMinutes != oldValue.sustainedMinutes
                || prefs.sustainedRounds != oldValue.sustainedRounds || prefs.depth != oldValue.depth
                || prefs.webChoices != oldValue.webChoices || prefs.webRouting != oldValue.webRouting
                || prefs.builtInSearch != oldValue.builtInSearch || prefs.alwaysAllowReadTools != oldValue.alwaysAllowReadTools
                || prefs.confirmEveryTime != oldValue.confirmEveryTime || prefs.autoFallback != oldValue.autoFallback
            // A local lookup change invalidates the pending scope. It does not
            // change the model connection, MCP catalog or microphone session.
            let lookupChanged = prefs.searchNotesDuringReply != oldValue.searchNotesDuringReply
            if lookupChanged {
                noteLookupRevision &+= 1
                delivery = nil
            }
            if running && (routesChanged || (lookupChanged && oldValue.searchNotesDuringReply
                && oldValue.useMemory && mode.kind == .chat && !current.privateMode)
                || (oldValue.useMemory && !prefs.useMemory)
                || (oldValue.useDocuments && !prefs.useDocuments) || (oldValue.enabledTools && !prefs.enabledTools))
            {
                // Revoking global access invalidates even records that are still individually enabled.
                stop()
            }
            if routesChanged {
                Wire.resetChatSessions()
                Task { await ToolCatalogCache.shared.reset() }
                let previous = oldValue.forChat(preferred: current.modelID ?? oldValue.selectedChat)
                if previous.isLocalTurn, previous.services.first != nil, (!messages.isEmpty || !draft.isEmpty || attachment != nil),
                    current.deviceOnly != true
                {
                    current.deviceOnly = true
                    current.modelID = previous.services.first?.id
                }
                delivery = nil
            }
            if routesChanged || prefs.selectedChat != oldValue.selectedChat {
                let previous = oldValue.ordered(.chat, preferred: current.modelID ?? oldValue.selectedChat).first
                researchPlan.changeModel(from: previous, to: selected)
                if previous != selected { delivery = nil }
                // A manually selected destination is sufficient for a new ordinary chat.
                // A changed recipient must not inherit the previous account's conversation.
                if !messages.isEmpty || !draft.isEmpty || attachment != nil, let prior = previous {
                    let profile = oldValue.proxies.first { $0.id == prior.proxyID }
                    let next = selected
                    let revised = prefs.proxies.first { $0.id == next?.proxyID }
                    if prior.id != next?.id || prior.provider != next?.provider || prior.model != next?.model
                        || prior.baseURL != next?.baseURL || prior.keyID != next?.keyID
                        || prior.alternateKeyID != next?.alternateKeyID || prior.proxyID != next?.proxyID
                        || prior.directOnProxyAuth != next?.directOnProxyAuth || profile?.secretID != revised?.secretID
                    {
                        current.reviewNextModel = true
                    }
                }
            }
            if routesChanged || prefs.selectedChat != oldValue.selectedChat
                || prefs.speechMode != oldValue.speechMode || prefs.voiceLanguage != oldValue.voiceLanguage
                || prefs.voiceGesture != oldValue.voiceGesture
                || prefs.liveDictationReceipt != oldValue.liveDictationReceipt
                || prefs.lowerKeyboardOnHold != oldValue.lowerKeyboardOnHold
                || prefs.language != oldValue.language
            {
                if !voiceBoundary.dictating || !prefs.changedOnlyDepth(from: oldValue) { stopVoice() }
            }
            scheduleSave()
        }
    }
    var incomingTransfer: PortableAccess?
    // Pass a submitted sidebar query to its sheet without putting it in
    // settings, a draft, a conversation or any model input.
    private(set) var libraryQuery = ""
    func openLibrary(matching text: String) {
        guard panel == nil, !navigationPending else { return }
        libraryQuery = text.trimmingCharacters(in: .whitespacesAndNewlines)
        panel = .library
    }
    var panel: Panel? {
        didSet {
            if panel != .transfer { incomingTransfer = nil }
            if panel != .library { libraryQuery = "" }
        }
    }
    var conversations = [Conversation]()
    var current = Conversation(title: "")
    var messages = [Message]()
    var notebookCounts = (memory: 0, documents: 0)
    var notebookRevision = 0
    var noteUseRevision = 0
    var tasks = [SavedTask]()
    /// Text stays in this Session. Conversations, settings and transfer snapshots never contain a parked draft.
    struct ParkedDraft: Identifiable {
        let id: String
        let changed: Date
        let unsentChat: Bool
        fileprivate let text: String
        fileprivate let modelID: String?
        fileprivate let recipient: String?
        fileprivate let needsReview: Bool
    }
    static let parkedDraftCount = 12
    static let parkedDraftBytes = 512 * 1024
    private(set) var parkedDrafts = [ParkedDraft]()
    private(set) var departure: Departure?
    private var deferredLibrarySelection: Departure?
    private(set) var changingChat = false
    var navigationPending: Bool { changingChat || departure != nil || deferredLibrarySelection != nil }
    var canNavigate: Bool {
        !navigationPending && decision == nil && delivery == nil && panel == nil
            && DraftInbox.shared.owner == nil
    }
    private(set) var editorRevision: UInt64 = 0
    var draftChangedBeforeSend = false
    var draft = "" {
        didSet {
            editorRevision &+= 1
            if draftChangedBeforeSend { draftChangedBeforeSend = false }
        }
    }

    // A text-input callback queued by an old field must not update another
    // conversation, even after returning to the original thread.
    var composerEpoch: String { loadingToken }
    func editDraft(_ text: String, from epoch: String) {
        // A keyboard may commit the same value again as an alert takes focus.
        // This is not a new edit and must not invalidate an open choice.
        guard composerEpoch == epoch, !changingChat else { return }
        if draft.utf8.count == text.utf8.count && draft.utf8.elementsEqual(text.utf8) { return }
        draft = text
    }
    var mode = Composition.chat {
        didSet { if mode != .research { researchPlan = ResearchPlan() } }
    }
    var researchPlan = ResearchPlan()
    var researchReviews = ResearchReviews()
    @ObservationIgnored private var pendingReview: ResearchReview?
    var attachment: Attachment?
    var error: String?
    private(set) var responseDataAt: ContinuousClock.Instant? {
        didSet { if responseDataAt == nil && moreResponseData { moreResponseData = false } }
    }
    private(set) var moreResponseData = false
    var phase = "" {
        didSet { if responseDataAt != nil { responseDataAt = nil } }
    }
    var notices = [String]()
    let streamed = ReplyStream()
    private var response: String {
        get { streamed.text }
        set { streamed.reset(newValue) }
    }
    var responseModel = ""
    var running = false
    var preparing = false
    var reviewingLibrary: String?
    var delivery: DeliveryReview?
    var fileTicket = uuid()
    var decision: Decision?
    @ObservationIgnored private var pendingPrompt: PendingPrompt?
    var hasOlder = false
    var canvasText = ""
    var inspector = [String]()
    var focusedMessage: String?
    var keyboardFocus = 0
    var syncVersion = 0
    var manifestPreview: String?
    let store: LocalStore
    let installationID: String
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var resume: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private(set) var token = uuid()
    @ObservationIgnored private var loadingToken = uuid()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var safeToWrite = true
    @ObservationIgnored private var metrics = TurnUsage()
    @ObservationIgnored private var generated: [(String, String)] = []
    @ObservationIgnored private var initialNotes: [InitialNote]?
    @ObservationIgnored private var previousTools: ToolContinuity.Bound?
    @ObservationIgnored private var finishedTools: ToolContinuity.Log?
    @ObservationIgnored private var clippedAnswer = false
    @ObservationIgnored private var declinedBy: String?
    @ObservationIgnored private var originalSelection: String?
    var chatPreferences: Preferences {
        prefs.forChat(preferred: current.modelID ?? prefs.selectedChat, requireLocal: current.deviceOnly == true)
    }
    var selected: Service? {
        chatPreferences.ordered(.chat, preferred: current.modelID ?? prefs.selectedChat).first
    }
    var localChatOnly: Bool {
        let preferred = current.modelID ?? prefs.selectedChat
        return current.deviceOnly == true || selected?.isLocalChat == true
            || prefs.services.contains { $0.id == preferred && $0.isLocalChat }
    }
    var protectedLocalContent: Bool {
        current.deviceOnly == true || (localChatOnly && (!messages.isEmpty || !draft.isEmpty || attachment != nil))
    }
    var chatReady: Bool {
        guard let selected else { return false }
        return prefs.configured(selected)
    }
    var voiceReady: Bool { chatReady || !localChatOnly && prefs.actionService(.duplex) != nil }
    var hasChatControls: Bool { mode.kind == .chat && chatReady }
    var permitsChatTools: Bool {
        guard hasChatControls, let selected, selected.useTools, prefs.enabledTools, prefs.maxRounds > 0 else {
            return false
        }
        return (try? ModelCapacity.canStartTools(selected, preferences: prefs)) == true
    }
    /// A cheap check for the presence of at least one configured source.
    /// Only opening the sheet should inspect instructions or query the library.
    var showToolSummary: Bool {
        guard permitsChatTools else { return false }
        let settings = chatPreferences
        if settings.allowsChatTool("calculate") || settings.allowsChatTool("local_time") { return true }
        if !current.privateMode && settings.useMemory && settings.allowsChatTool("memory_search") { return true }
        if settings.allowsChatTool("document_find") && (attachment?.text != nil
            || !current.privateMode && settings.useDocuments
            || messages.suffix(11).contains(where: { $0.attachmentExcerpt?.isEmpty == false })) { return true }
        guard !settings.isLocalTurn else { return false }
        if settings.allowsChatTool("calendar_list") { return true }
        if settings.allowsChatTool("mcp") && settings.ordered(.mcp).contains(where: settings.hasRoute) { return true }
        for use in [mode == .research ? WebUse.research : .search, .read] {
            if settings.endpoint(use, privateMode: current.privateMode, chat: selected).offered { return true }
        }
        return [Composition.image, .video, .speech].contains(where: offersShortcut)
    }
    func offersShortcut(_ action: Composition) -> Bool {
        if let name = action.toolName, prefs.disabledChatTools?.contains(name) == true { return false }
        switch action {
        case .chat: return true
        case .canvas, .research: return chatReady
        case .calculate: return true
        case .image, .video, .speech:
            guard !localChatOnly, let kind = action.kind else { return false }
            return prefs.actionService(kind) != nil
        }
    }
    var deliveryQuestion: String {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? L("Describe the attached file.") : typed
    }
    var activeResearchPlan: ResearchPlan { resolvedResearchPlan(TurnContextPolicy(deliveryQuestion)) }
    func resolvedResearchPlan(_ policy: TurnContextPolicy) -> ResearchPlan {
        var result = researchPlan
        if current.privateMode || !prefs.useDocuments || !result.knowledge ||
            prefs.disabledChatTools?.contains("document_find") == true { result.documents = nil }
        if localChatOnly { result.search = false; result.followUpTools = false }
        return result.resolved(for: policy)
    }
    struct ToolPreview {
        var names = [String]()
        var destinations = [String: String]()
        var servers = [String]()
    }

    /// Snapshot only on opening the tools sheet. The normal send path owns
    /// actual discovery and checks the draft, route and budgets again.
    func toolPreview() async throws -> ToolPreview {
        guard permitsChatTools, let model = selected else { return ToolPreview() }
        let question = deliveryQuestion, scope = current.id, temporary = current.privateMode
        let input = deliveryInput(mode, question: question)
        let settings = input.settings
        guard let policy = input.policy, policy.valid, policy.permitsTools, settings.enabledTools,
              settings.maxRounds > 0 else { return ToolPreview() }
        let previous = TurnContextPolicy.previous(in: messages[...])
        var bench = ToolBench(prefs: settings, store: store, memories: [], documents: [],
                              events: { _ in }, allow: { _ in false }, exchangeID: "",
                              privateMode: temporary, scope: scope)
        bench.chat = model
        bench.researchTurn = input.plan != nil
        if let plan = input.plan { bench.researchCanReadLinks = plan.search && plan.followUpTools && plan.readLinks }
        let attached = attachment?.text?.isEmpty == false
        let past = !policy.currentOnly && messages.suffix(11).contains { $0.attachmentExcerpt?.isEmpty == false }
        bench.attachmentCount = attached || past ? 1 : 0
        if !temporary && settings.useMemory && settings.allowsChatTool("memory_search") {
            bench.hasNotes = try await store.matching(false, query: question, thread: scope).hasEligibleRecords
        }
        if !temporary && settings.useDocuments && bench.attachmentCount == 0 {
            if let documents = input.plan?.documents {
                bench.hasFiles = try await store.selectedDocuments(documents, thread: scope).hasEligibleRecords
            } else {
                bench.hasFiles = try await store.matching(true, query: question, thread: scope).hasEligibleRecords
            }
        }
        try Task.checkCancellation()
        let entries = try bench.localDefinitions(policy)
        let packet = try ToolDiscovery.selection(question, from: entries, previous: previous)
        let names = packet.objects("tools").map { $0.string("name") }
        var preview = ToolPreview(names: names)
        for (name, endpoint) in [("web_search", bench.searchSource), ("page_read", bench.pageSource)]
            where names.contains(name) {
            if let service = endpoint.service {
                preview.destinations[name] = settings.webRecipient(service)
            } else {
                preview.destinations[name] = name == "web_search" ? "DuckDuckGo" : L("Read directly on this device")
            }
        }
        for action in [Composition.image, .video, .speech] {
            if let name = action.toolName, names.contains(name), let kind = action.kind {
                preview.destinations[name] = settings.actionService(kind)?.title
            }
        }
        if policy.permitsNetwork { preview.servers = settings.toolServers(for: question).map(\.title) }
        return preview
    }
    let voiceBoundary = VoiceBoundary()

    private func stopVoice() {
        voiceBoundary.revoke()
        VoiceReader.shared.stop()
    }
    var maySend: Bool {
        !running && !navigationPending && !preparing && reviewingLibrary == nil
            && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachment != nil)
    }
    init() {
        let identity = UserDefaults.standard.string(forKey: "vey.installation") ?? uuid()
        installationID = identity
        UserDefaults.standard.set(identity, forKey: "vey.installation")
        store = LocalStore(origin: identity)
        do { prefs = try Preferences.load() } catch {
            prefs = Preferences(); safeToWrite = false;
            self.error = L("Settings could not be read. The original file has been preserved.")
        }
        UserDefaults.standard.set(prefs.language, forKey: "vey.locale")
    }
    func start() async {
        guard !started else { return }
        started = true
        let startup = navigationSource
        #if os(iOS)
            LiveStatus.shared.restore()
        #endif
        Home.purgeTemporaryMedia()
        await refresh()
        try? await store.pruneLedger()
        #if VEY_INTERNAL
            if InternalImport.available && !prefs.services.contains(where: { $0.kind == .chat }) { panel = .invite }
        #endif
        if canNavigate, navigationSource == startup, !running, draft.isEmpty, attachment == nil,
           prefs.singleTimeline, let id = prefs.longID,
            let saved = conversations.first(where: { $0.id == id && !$0.archived })
        {
            await choose(saved)?.value
        }
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview-appearance") { panel = .theme }
        #endif
    }
    func refresh() async {
        do {
            conversations = try await store.threads()
            notebookCounts = try await store.notebookCounts()
            notebookRevision &+= 1
            tasks = try await store.tasks()
        } catch { fail(error) }
    }
    func scheduleSave() {
        guard safeToWrite else { return }
        writer?.cancel()
        writer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 220_000_000) } catch { return }
            self?.flush()
        }
    }
    func flush() {
        guard safeToWrite else { return }
        do { try prefs.save() } catch { fail(error) }
    }
    func update(_ next: Preferences) throws {
        guard safeToWrite else { throw VeyFault.config }
        writer?.cancel()
        try next.save()
        prefs = next
    }
    func fail(_ fault: Error) {
        if !(fault is CancellationError) { error = describe(fault) }
    }
    func record(_ text: String) {
        if prefs.diagnostics && !current.privateMode {
            inspector.insert(Date.now.formatted(date: .omitted, time: .standard) + "   " + text, at: 0)
            if inspector.count > 160 { inspector.removeLast(inspector.count - 160) }
        }
    }
    func stop() {
        run?.cancel()
        streamed.cancelPreview()
        activity.clear()
        phase = ""
        if let decision { resolve(decision.id, allowed: false) }
    }
    /// Local text is transient. Only a matching review can accept a delayed description.
    func updateActivity(_ event: TurnEvent) {
        switch event {
        case .phase(let text):
            activity.clear()
            phase = text
        case .web(let progress):
            activity.clear()
            phase = progress.caption(style: prefs.description, visible: prefs.theme.showToolActivity)
        case .review(let review):
            activity.begin(review)
            phase = review.caption(style: prefs.description, visible: prefs.theme.showToolActivity)
        case .caption(let id, let value):
            guard activity.accepts(id), prefs.theme.showToolActivity, prefs.description == "delegate" else { return }
            phase = value
        case .delta(let value):
            if !phase.isEmpty && ReplyVisibility.hasText(value) {
                activity.clear()
                phase = ""
            }
        case .responseData, .responseDataMore:
            guard running, !current.privateMode, mode == .chat, decision == nil,
                  phase == L("Working on your request") else { return }
            if case .responseData = event {
                guard responseDataAt == nil else { return }
                responseDataAt = .now
                #if os(iOS)
                    if prefs.liveProgress { LiveStatus.shared.update(id: token, phase: .waiting) }
                #endif
            } else if responseDataAt != nil && !moreResponseData {
                moreResponseData = true
            }
        case .route:
            activity.clear()
            if responseDataAt != nil { responseDataAt = nil }
            let waiting = L("Working on your request")
            if phase != waiting { phase = waiting }
        default: break
        }
    }
    func ask(_ approval: Decision) async -> Bool {
        guard running, !Task.isCancelled, decision == nil else { return false }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { pending in
                if Task.isCancelled { pending.resume(returning: false); return }
                if responseDataAt != nil { responseDataAt = nil }
                resume = pending; decision = approval
                #if os(iOS)
                    if prefs.liveProgress && !current.privateMode && mode == .chat {
                        LiveStatus.shared.update(id: token, phase: .approval)
                    }
                #endif
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.resolve(approval.id, allowed: false) }
        }
    }
    /// A late cancellation or a dismissed sheet can never resolve the next request.
    func resolve(_ id: String, allowed: Bool) {
        guard decision?.id == id, let pending = resume else { return }
        decision = nil
        resume = nil
        #if os(iOS)
            if running && run?.isCancelled != true && prefs.liveProgress && !current.privateMode && mode == .chat {
                LiveStatus.shared.update(id: token, phase: .preparing)
            }
        #endif
        pending.resume(returning: allowed)
    }
    private func resetTurn() {
        reviewingLibrary = nil
        pendingPrompt = nil
        draftChangedBeforeSend = false
        #if os(iOS)
            LiveStatus.shared.finish(id: token, phase: .stopped)
        #endif
        token = uuid()
        activity.clear()
        running = false; response = ""; phase = ""; notices = []; generated = []; responseModel = ""
        metrics = TurnUsage()
        finishedTools = nil
        initialNotes = nil
        pendingReview = nil
        clippedAnswer = false
        declinedBy = nil
        originalSelection = nil
    }
    private func leaveCurrent(retaining: Set<String> = []) {
        previousTools = nil
        finishedTools = nil
        researchReviews.clear()
        researchPlan = ResearchPlan()
        if current.privateMode {
            for name in messages.compactMap(\.imageLocal) where name.hasPrefix("tmp-") && !retaining.contains(name)
            { Home.discardAsset(name) }
            canvasText = ""
        }
        stopVoice()
        if running { for (name, _) in generated { Home.discardAsset(name) } }
        delivery = nil
        stop()
        resetTurn()
    }
    func older() async {
        let thread = current.id, load = loadingToken, offset = messages.count
        do {
            let page = try await store.timeline(thread, offset: offset)
            guard current.id == thread, load == loadingToken, messages.count == offset else { return }
            hasOlder = page.more
            messages.insert(contentsOf: page.page, at: 0)
        } catch {
            if current.id == thread && load == loadingToken { fail(error) }
        }
    }
    func persist(_ entry: Conversation, messages batch: [Message] = []) async {
        guard !entry.privateMode else { return }
        do {
            try await store.persist(entry, messages: batch)
            let values = try await store.threads()
            conversations = values
        } catch { fail(error) }
    }
    func modify(_ entry: Conversation, _ change: (inout Conversation) -> Void) {
        var new = entry
        change(&new)
        if current.id == entry.id { current = new }
        if let ix = conversations.firstIndex(where: { $0.id == entry.id }) { conversations[ix] = new }
        Task { await persist(new) }
    }
    func toggleStar(_ message: Message) async {
        guard let i = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages[i].starred.toggle()
        await persist(current, messages: [messages[i]])
    }
    func chooseModel(_ id: String) {
        guard !running, !navigationPending, let choice = prefs.ordered(.chat).first(where: { $0.id == id }) else { return }
        guard choice.isLocalChat || !protectedLocalContent else {
            error = L("Start a new chat to use an online model. This chat stays on this device.")
            return
        }
        if current.modelID != id {
            if !messages.isEmpty && selected?.id != id { current.reviewNextModel = true }
            stopVoice()
            delivery = nil
        }
        #if VEY_INTERNAL
            presetHintThread = nil
        #endif
        researchPlan.changeModel(from: selected, to: choice)
        prefs.selectedChat = id
        current.modelID = id
        if choice.isLocalChat && !messages.isEmpty { current.deviceOnly = true }
        if choice.isLocalChat, let kind = mode.kind, kind != .chat { mode = .chat }
        if !messages.isEmpty { let saved = current; Task { await persist(saved) } }
    }
    /// On-demand local projection for the latest visible reply only.
    func recentToolActivity(for replyID: String) -> ToolContinuity.Counts? {
        guard !running, !current.privateMode, messages.count >= 2, let reply = messages.last,
            reply.id == replyID, let selected, current.chatRecipientRevision == prefs.chatRevision(selected)
        else { return nil }
        return previousTools?.activity(current, user: messages[messages.count - 2], reply: reply)
    }

    func recentReplyLinks(for replyID: String) -> (links: [ToolContinuity.ReplyLink], limited: Bool) {
        guard !running, !current.privateMode, messages.count >= 2, let reply = messages.last,
            reply.id == replyID, let selected, current.chatRecipientRevision == prefs.chatRevision(selected),
            prefs.allowsChatTool("web_search") || prefs.allowsChatTool("page_read")
        else { return ([], false) }
        let links = previousTools?.replyLinks(current, user: messages[messages.count - 2], reply: reply) ?? []
        let visible = links.filter { link in
            if link.mentioned { return true }
            return prefs.alwaysAllowReadTools && !prefs.confirmEveryTime
                && prefs.allowsChatTool(link.source == .search ? "web_search" : "page_read")
        }
        return (visible, !visible.isEmpty && previousTools?.limitedLinks == true)
    }

    func recentPageSites(for replyID: String) -> [ToolContinuity.PageSite] {
        guard !running, !current.privateMode, messages.count >= 2, let reply = messages.last,
            reply.id == replyID, let selected, current.chatRecipientRevision == prefs.chatRevision(selected),
            prefs.allowsChatTool("page_read"), prefs.alwaysAllowReadTools, !prefs.confirmEveryTime else { return [] }
        return previousTools?.pageSites(current, user: messages[messages.count - 2], reply: reply) ?? []
    }

    func accept(_ event: TurnEvent, for runID: String) {
        guard token == runID, running else {
            if case .media(let name, _) = event { Home.discardAsset(name) }
            return
        }
        if run?.isCancelled == true || Task.isCancelled {
            switch event {
            case .phase, .web, .review, .caption, .route, .responseData, .responseDataMore, .delta: return
            default: break
            }
        }
        #if os(iOS)
            if prefs.liveProgress && !current.privateMode {
                switch event {
                case .route: LiveStatus.shared.update(id: runID, phase: .preparing)
                case .delta(let value):
                    if !phase.isEmpty && ReplyVisibility.hasText(value) {
                        LiveStatus.shared.update(id: runID, phase: .responding)
                    }
                case .review, .web:
                    if prefs.theme.showToolActivity { LiveStatus.shared.update(id: runID, phase: .tools) }
                case .phase(let stage):
                    if stage.contains(L("Running tool")) || stage == L("Reading tool results") {
                        LiveStatus.shared.update(id: runID, phase: .tools)
                    } else if mode == .research {
                        LiveStatus.shared.update(id: runID, phase: .researching)
                    }
                case .media: LiveStatus.shared.update(id: runID, phase: .media)
                default: break
                }
            }
        #endif
        updateActivity(event)
        switch event {
        case .phase, .review: record(phase)
        case .web, .caption, .responseData, .responseDataMore: break
        case .delta(let value): streamed.append(value)
        case .notice(let value): notices.append(value); record(value)
        case .route(let value):
            // A selected route does not imply that a socket is being opened.
            responseModel = value
            record(value)
        case .detail(let value): record(value)
        case .usage(let usage): metrics.add(usage)
        case .media(let file, let kind): generated.append((file, kind))
        case .initialNotes(let references):
            if !current.privateMode { initialNotes = references }
        case .incomplete: clippedAnswer = true
        case .refused(let service): declinedBy = service
        case .researchReview(let review): pendingReview = review
        }
    }
    private func appendPrompt(_ prompt: PendingPrompt) {
        current = prompt.thread
        if prefs.singleTimeline && prefs.longID == nil && !current.privateMode { prefs.longID = current.id }
        messages.append(prompt.user)
        pendingPrompt = nil
        draft = ""
        attachment = nil
    }

    func commitPrompt(_ id: String) async throws {
        try Task.checkCancellation()
        guard let prompt = pendingPrompt, prompt.id == id, token == id, running,
            current.id == prompt.thread.id, current.privateMode == prompt.thread.privateMode,
            attachment?.id == prompt.attachmentID, mode == prompt.mode
        else { throw CancellationError() }
        guard prompt.matchesDraft(draft) else {
            draftChangedBeforeSend = true
            throw CancellationError()
        }
        appendPrompt(prompt)
        if !prompt.thread.privateMode {
            try await store.persist(prompt.thread, messages: [prompt.user])
            guard token == id else { throw CancellationError() }
            conversations = try await store.threads()
        }
    }

    /// No assistant placeholder or user entry is created if capacity approval was cancelled.
    @discardableResult
    func discardPending(_ id: String) -> Bool {
        guard let prompt = pendingPrompt, prompt.id == id, token == id else { return false }
        pendingPrompt = nil
        response = ""
        phase = ""
        running = false
        run = nil
        return true
    }

    /// A saved but unfinished official preset is an editing destination.
    /// Keep the draft local until its own route is ready.
    func submitDraft() {
        guard maySend, delivery == nil else { return }
        if mode.kind == .chat, selected != nil, !chatReady {
            panel = .services
            return
        }
        send()
    }

    func send(approved: String? = nil, correction: ReplyCorrection? = nil) {
        guard maySend, delivery == nil else { return }
        #if VEY_INTERNAL
            presetHintThread = nil
        #endif
        let text = deliveryQuestion
        let attach = attachment?.outbound
        var action = mode
        if action == .chat && selected == nil && offersShortcut(.calculate) {
            if text.range(of: #"^[0-9\s\+\-*/^().%×÷−]+$"#, options: .regularExpression) != nil {
                action = .calculate
            }
        }
        if localChatOnly, let kind = action.kind, kind != .chat {
            error = L("Start a new chat to use an online service.")
            return
        }
        if action.toolName != nil && !offersShortcut(action) {
            error = L("This shortcut is unavailable. Your draft is still here.")
            return
        }
        if selected?.isLocalConnector == true && attach?.image != nil {
            error = L("This model accepts text only. Remove the image or attach a text document.")
            return
        }
        if action == .research && !researchPlan.valid {
            error = L("Use distinct angles of up to 512 bytes each.")
            return
        }
        guard text.utf8.count <= (action == .research ? 65_536 : 200_000) else { fail(NetworkFault.tooLarge); return }
        if TransferMarker.contains(text) || attach?.text.map(TransferMarker.contains) == true {
            error = L("Use the transfer option in Settings to import this file.")
            return
        }
        let input = deliveryInput(action, question: text)
        let snapshot = input.settings
        if let kind = action.kind, snapshot.ordered(kind).isEmpty {
            panel = .services
            return
        }
        let review: DeliveryReview?
        do { review = try disclosure(for: input) } catch { fail(error); return }
        if let correction {
            guard action == .chat, let review, !review.changedRecipient, review.fingerprint == approved,
                  snapshot.useMemory, selected == correction.service, !current.privateMode,
                  current.id == correction.note.scope, attach?.text?.isEmpty == false, attach?.image == nil
            else { fail(VeyFault.native("memory_changed")); return }
        }
        if let review, approved != review.fingerprint,
            review.needsConfirmation(strict: prefs.confirmEveryTime,
                                     nextModel: action.kind == .chat && current.reviewNextModel == true,
                                     remembered: prefs.approvals)
        {
            delivery = review
            return
        }
        resetTurn()
        let runID = token
        // Research can contact separate workers before the final reply. Keep
        // it on the reviewed service and validate its budgets before this point.
        let staged = action == .chat || action == .canvas
            || (action == .research && review?.research?.runsAnalyses == false)
        var proposed = current
        if localChatOnly {
            proposed.deviceOnly = true
            if let selected { proposed.modelID = selected.id }
        }
        if action.kind == .chat {
            originalSelection = selected?.id
            let isolated = input.policy?.currentOnly == true && !messages.isEmpty
            if let selected {
                // An isolated send authorizes only this message. It cannot
                // silently approve transferring the older thread on the next turn.
                proposed.modelID = selected.id
                if !isolated { proposed.chatRecipientRevision = prefs.chatRevision(selected) }
            }
            if !isolated { proposed.reviewNextModel = nil }
        }
        let time = max(ClockStamp.now, (messages.last?.time ?? 0) + 1)
        if proposed.title.isEmpty {
            proposed.title = String(text.prefix(52)).replacingOccurrences(of: "\n", with: " ")
        }
        proposed.updated = time
        let user = Message(
            role: "user", text: text, time: time, filename: attach?.name, attachmentExcerpt: attach?.text)
        let thread = proposed
        let prompt = PendingPrompt(
            id: runID, thread: thread, user: user, draft: draft, attachmentID: attach?.id, mode: mode,
            ordinaryText: approved == nil && review?.automaticText == true && action == .chat)
        let selectedPlan = review?.research ?? ResearchPlan()
        let verifyBackup = review.map { $0.automaticText && approved != $0.fingerprint
            && !prefs.approvals.contains($0.fingerprint) } ?? false
        if staged { pendingPrompt = prompt }
        else { appendPrompt(prompt) }
        if action == .research { researchPlan.worker = .standard }
        let visible = messages + (staged ? [user] : [])
        running = true
        phase = action == .chat || action == .canvas ? L("Working on your request") : L("Preparing your request")
        #if os(iOS)
            if snapshot.liveProgress && action != .calculate && !thread.privateMode {
                let state: VeyLivePhase =
                    action == .research
                    ? .researching : ([.image, .video, .speech].contains(action) ? .media : .preparing)
                LiveStatus.shared.start(id: runID, phase: state, privateMode: thread.privateMode)
            }
        #endif
        let store = self.store
        run = Task { [weak self] in
            guard let self else { return }
            var searchHTTP: Int?
            var budgetAdvice: ReplyBudgetAdvice?
            do {
                if !staged && !thread.privateMode { try await store.persist(thread, messages: [user]) }
                guard runID == self.token else { return }
                if !staged && !thread.privateMode { self.conversations = try await store.threads() }
                try Task.checkCancellation()
                let events: EventSink = { [weak self] event in await self?.accept(event, for: runID) }
                let allow: Permission = { [weak self] decision in await self?.ask(decision) ?? false }
                switch action {
                case .chat, .research, .canvas:
                    var context = thread
                    if action == .canvas {
                        context.instructions +=
                            "\nReturn a self-contained accessible HTML artifact in one html code block. Use inline CSS and local data only."
                    }
                    let agent = Agent(prefs: snapshot, store: store, events: events, allow: allow)
                    var turn = UserTurn(
                        conversation: context, history: visible, research: action == .research,
                        image: attach?.image, mime: attach?.mime, researchPlan: selectedPlan, staged: staged,
                        verifyBackup: verifyBackup, correction: correction)
                    if action == .chat, !thread.privateMode, input.policy?.currentOnly != true, attach == nil {
                        turn.toolContinuity = ToolContinuity(
                            previous: self.previousTools, reportCounts: input.policy?.noRecord == false
                        ) { [weak self] log in
                            guard let self, self.token == runID, self.running, !Task.isCancelled else { return }
                            self.finishedTools = log
                        }
                        turn.searchAnswerFailure = { searchHTTP = $0 }
                        turn.exhaustedReply = { budgetAdvice = $0 }
                    }
                    try await agent.run(turn) { [weak self] in
                        guard let self else { throw CancellationError() }
                        try await self.commitPrompt(runID)
                    }
                case .calculate:
                    let expression = text.replacingOccurrences(of: "×", with: "*").replacingOccurrences(
                        of: "÷", with: "/"
                    ).replacingOccurrences(of: "−", with: "-")
                    let answer = try Native.tools([
                        "op": "local", "name": "calculate", "arguments": ["expression": expression],
                    ])
                    self.response = answer.string("text"); self.responseModel = L("On this device")
                case .image, .video, .speech:
                    guard let kind = action.kind else { throw VeyFault.unavailable }
                    self.phase = L(action.name)
                    let routes = snapshot.ordered(kind)
                    guard let service = routes.first else { throw VeyFault.noProvider }
                    self.responseModel = service.title
                    let name = try await ToolBench.media(
                        kind, prompt: text, image: attach?.image, route: snapshot.route(service),
                        temporary: thread.privateMode)
                    await events(.media(name, kind.rawValue))
                }
                try Task.checkCancellation()
                await self.finish(id: runID, action: action, approved: snapshot, failure: nil)
            } catch {
                let sameTurn = self.current.id == thread.id && self.messages.last?.id == user.id
                await self.finish(id: runID, action: action, approved: snapshot, failure: error,
                                  searchHTTP: sameTurn ? searchHTTP : nil,
                                  budgetAdvice: sameTurn ? budgetAdvice : nil)
            }
        }
    }
    private func finish(id: String, action: Composition, approved: Preferences, failure: Error?,
                        searchHTTP: Int? = nil, budgetAdvice: ReplyBudgetAdvice? = nil) async {
        guard token == id else { return }
        if let decision { resolve(decision.id, allowed: false) }
        let wasCancelled = Task.isCancelled || failure is CancellationError
        #if os(iOS)
            LiveStatus.shared.finish(
                id: id, phase: wasCancelled ? .stopped : (failure == nil ? .finished : .failed))
        #endif
        if wasCancelled { notices.append(L("Stopped")) }
        if let failure, !wasCancelled {
            if let budgetAdvice, (failure as? VeyFault) == .native("model_output_limit"),
                running, action == .chat, mode == .chat, !navigationPending, panel == nil,
                !current.privateMode, !localChatOnly, response.isEmpty,
                let selected, selected.id == originalSelection, current.modelID == selected.id,
                current.chatRecipientRevision == prefs.chatRevision(selected),
                approved.services.first(where: { $0.id == selected.id }) == selected,
                approved.effort == prefs.effort, approved.boundedInput == prefs.boundedInput,
                approved.longTokenLimit == prefs.longTokenLimit
            {
                error = budgetAdvice.message
            } else if let code = searchHTTP, (failure as? NetworkFault) == .http(code),
                running, action == .chat, mode == .chat, !navigationPending, panel == nil,
                !current.privateMode, !localChatOnly, response.isEmpty,
                let selected, selected.id == originalSelection, current.modelID == selected.id,
                current.chatRecipientRevision == prefs.chatRevision(selected)
            {
                error = L("Search returned results. The model service failed while generating the answer.")
                    + "\n" + describe(failure)
            } else { fail(failure) }
        }
        if discardPending(id) {
            activity.clear()
            initialNotes = nil
            pendingReview = nil
            return
        }
        let summary = metrics.summary
        let nextTime = max(ClockStamp.now, (messages.last?.time ?? 0) + 1)
        var new = [Message]()
        let complete = failure == nil && !wasCancelled && !clippedAnswer
        let followUp = complete && declinedBy == nil && !current.privateMode && action.kind == .chat
        if complete, let id = declinedBy, selected?.id == originalSelection,
            let next = approved.nextSelection(after: id, current: prefs)
        {
            stopVoice()
            current.modelID = next.id
            current.reviewNextModel = true
            notices.append(L("Selected for your next message") + " · " + next.title)
        }
        if !response.isEmpty || wasCancelled {
            new.append(
                Message(
                    role: "assistant", text: response, time: nextTime, sender: responseModel,
                    notes: notices, complete: complete, usage: summary,
                    initialNotes: complete && !current.privateMode ? initialNotes : nil))
        }
        for (file, content) in generated {
            new.append(
                Message(
                    role: "assistant", text: "", time: nextTime + new.count, sender: responseModel,
                    contentType: content, notes: notices, imageLocal: file))
        }
        let completeText = response
        if let review = pendingReview, complete, action == .research, !response.isEmpty, let answer = new.first {
            researchReviews.add(review.matching(answer.text), for: answer.id)
        }
        pendingReview = nil
        activity.clear()
        response = ""; phase = ""; running = false; run = nil
        previousTools = followUp && action == .chat && new.count == 1
            ? ToolContinuity.Bound(finishedTools, thread: current, user: messages.last, reply: new.first) : nil
        if previousTools?.searchWithoutPage == true { new[0].searchWithoutPage = true }
        finishedTools = nil
        messages += new
        if !current.privateMode && messages.count > 240 {
            messages = Array(messages.suffix(160)); hasOlder = true
        }
        current.updated = nextTime + new.count
        let thread = current
        if action == .canvas && !completeText.isEmpty { canvasText = completeText; panel = .canvas }
        initialNotes = nil
        if complete, approved.readAloud, prefs.readAloud, let answer = new.first, !answer.text.isEmpty {
            VoiceReader.shared.say(
                answer.text, messageID: answer.id, prefs: approved,
                forceLocal: !followUp || localChatOnly || !approved.approvedSpeechRoute(current: prefs),
                automatic: true, localNotice: answer.pageNotice)
        }
        if !new.isEmpty { await persist(thread, messages: new) }
        if followUp && !thread.title.isEmpty && current.id == thread.id && token == id && !running {
            await maintain(thread, approved: approved)
        }
    }
}

// MARK: - Chat navigation

extension Session {
    fileprivate enum Destination {
        case new(Bool)
        case history(String, String?)
        case fork(String, Bool)
        case delete(String)

        var thread: String? {
            if case .history(let id, _) = self { return id }
            return nil
        }
    }

    /// Delayed choices carry identity and revision only. Neither draft nor attachment bytes are retained here.
    struct NavigationSource: Equatable {
        let thread: String
        let token: String
        let revision: UInt64
        let attachment: String?
        let fileTicket: String
        let dictating: Bool
        let privateChat: Bool
        let local: Bool
        let recipient: String?
        let mode: Composition
    }

    struct Departure: Identifiable {
        let id = uuid()
        fileprivate let target: Destination
        fileprivate let source: NavigationSource
        fileprivate let park: Bool
        fileprivate let running: Bool
        fileprivate let preparing: Bool
        fileprivate let review: String?
        let title: String
        let details: String
        let action: String
    }

    var navigationSource: NavigationSource {
        NavigationSource(thread: current.id, token: token, revision: editorRevision, attachment: attachment?.id,
               fileTicket: fileTicket, dictating: voiceBoundary.dictating, privateChat: current.privateMode, local: localChatOnly,
               recipient: selected.map(prefs.chatRevision), mode: mode)
    }

    /// Editing text while an attachment loads is safe. Replacing the
    /// destination, attachment, operation or current turn invalidates the read.
    func acceptsAttachment(from old: NavigationSource) -> Bool {
        let now = navigationSource
        return !changingChat && old.thread == now.thread && old.token == now.token
            && old.attachment == now.attachment && old.fileTicket == now.fileTicket
            && old.privateChat == now.privateChat && old.local == now.local
            && old.recipient == now.recipient && old.mode == now.mode
    }

    /// Only an explicit selection can replace an attachment. Changing the
    /// destination or revisiting the same conversation retires the old sheet.
    struct TextReview: Identifiable {
        let id = uuid()
        let source: NavigationSource
        let epoch: String
        let name: String
        let text: String
        let attached: String
        let selection: NSRange?
        let focus: NSRange?
        var isExcerpt: Bool { selection != nil }
    }

    func reviewAttachment() -> TextReview? {
        guard let item = attachment, item.image == nil, let body = item.text, !body.isEmpty,
            !TransferMarker.contains(body) else { return nil }
        let review = TextReview(source: navigationSource, epoch: composerEpoch, name: item.name,
                                text: item.original?.text ?? body, attached: body,
                                selection: item.original?.selection, focus: item.original?.focus)
        return canUpdateAttachment(review) ? review : nil
    }

    func canUpdateAttachment(_ review: TextReview) -> Bool {
        !running && !preparing && !navigationPending && delivery == nil && decision == nil && panel == nil
            && !voiceBoundary.dictating && acceptsAttachment(from: review.source)
            && composerEpoch == review.epoch && attachment?.image == nil && attachment?.name == review.name
            && attachment?.original?.selection == review.selection && attachment?.original?.focus == review.focus
            && attachment?.text?.utf8.elementsEqual(review.attached.utf8) == true
            && (attachment?.original?.text ?? review.attached).utf8.elementsEqual(review.text.utf8)
    }

    /// The native editors count UTF-16 units. Use String boundaries so a
    /// selected span cannot split an emoji, a combining sequence or CRLF.
    func keepAttachmentSelection(_ selection: NSRange, in review: TextReview, focus: NSRange? = nil) -> Bool {
        guard canUpdateAttachment(review), let item = attachment, selection.location >= 0,
              selection.length > 0, selection.location <= review.text.utf16.count,
              selection.length <= review.text.utf16.count - selection.location,
              let range = Range(selection, in: review.text),
              range.lowerBound.samePosition(in: review.text) != nil,
              range.upperBound.samePosition(in: review.text) != nil else { return false }
        let span = review.text[range]
        guard span.contains(where: { !$0.isWhitespace }) else { return false }
        let excerpt = String(span)
        guard !TransferMarker.contains(excerpt) else { return false }
        if review.text.utf8.elementsEqual(excerpt.utf8) {
            return !review.isExcerpt || restoreAttachment(review)
        }
        // A manual adjustment can move the match outside the excerpt. Only
        // keep a single whole character as a scroll target, in original coordinates.
        let target = (focus ?? review.focus).flatMap { hit -> NSRange? in
            guard hit.location >= selection.location, hit.location < NSMaxRange(selection),
                  let start = String.Index(utf16Offset: hit.location, in: review.text).samePosition(in: review.text),
                  NSRange(start..<review.text.index(after: start), in: review.text) == hit else { return nil }
            return hit
        }
        if review.selection == selection {
            if review.focus != target { attachment?.original?.focus = target }
            return true
        }
        // Use a fresh attachment ID for the new approval and keep the full
        // original, never an intermediate excerpt, as the local undo target.
        let original = Attachment.Original(name: item.original?.name ?? item.name,
                                           text: review.text, selection: selection, focus: target)
        attachment = Attachment(name: L("Attachment excerpt"), text: excerpt, original: original)
        return true
    }

    func restoreAttachment(_ review: TextReview) -> Bool {
        guard canUpdateAttachment(review), review.isExcerpt, let original = attachment?.original,
              !TransferMarker.contains(original.text) else { return false }
        attachment = Attachment(name: original.name, text: original.text)
        return true
    }

    private func canPark(replacing id: String?) -> Bool {
        guard draft.contains(where: { !$0.isWhitespace }), mode == .chat, attachment == nil, !preparing, !localChatOnly, !current.privateMode,
              draft.utf8.count <= SharedDraft.composerLimit, !TransferMarker.contains(draft) else { return false }
        let retained = parkedDrafts.filter { $0.id != id && $0.id != current.id }
        return retained.count < Self.parkedDraftCount
            && retained.reduce(draft.utf8.count, { $0 + $1.text.utf8.count }) <= Self.parkedDraftBytes
    }

    private func proposal(_ target: Destination) -> Departure {
        let deleting: String?
        if case .delete(let id) = target { deleting = id } else { deleting = nil }
        let leaving = deleting == nil || deleting == current.id
        let same = target.thread == current.id
        let park = leaving && !same && deleting == nil && canPark(replacing: target.thread)
        let stopWork = leaving && !same && (running || preparing || reviewingLibrary != nil || voiceBoundary.dictating)
        var details = [String]()
        if let deleting {
            let name = conversations.first { $0.id == deleting }?.title ?? ""
            details.append(name.isEmpty ? L("New chat") : name)
            if parkedDrafts.contains(where: { $0.id == deleting }) {
                details.append(L("The draft in this chat will also be deleted."))
            }
        }
        if stopWork { details.append(L("This will stop the current task.")) }
        if leaving && !same {
            let hasText = draft.contains { !$0.isWhitespace }
            let content = !messages.isEmpty || hasText || attachment != nil
            if current.privateMode && content {
                details.append(L("The current private chat and its draft will be cleared."))
            } else if protectedLocalContent && (hasText || attachment != nil) {
                details.append(L("Local chat history stays on this device. Unsent changes will be discarded."))
            } else if attachment != nil || preparing {
                details.append(L("The attachment and unsent changes will be discarded."))
            } else if (hasText && !park) || (mode == .research && researchPlan.hasCustomAngle) {
                details.append(L("These unsent changes cannot be kept. Leaving will discard them."))
            } else if stopWork && park {
                details.append(L("This draft will stay in memory until Vey closes."))
            }
        }
        return Departure(target: target, source: navigationSource, park: park, running: running, preparing: preparing,
                         review: reviewingLibrary,
                         title: L(deleting != nil ? "Delete this chat?" : "Leave this chat?"),
                         details: details.joined(separator: "\n"),
                         action: L(deleting != nil ? "Delete" : (stopWork ? "Stop and leave" : "Leave chat")))
    }

    /// A tapped history result can live in a sheet. Present any warning only once that sheet has dismissed.
    func openFromLibrary(_ entry: Conversation, message: String?) {
        guard panel == .library, !navigationPending, !entry.privateMode else { return }
        deferredLibrarySelection = proposal(.history(entry.id, message))
        panel = nil
    }

    func navigationPanelDismissed() {
        guard let choice = deferredLibrarySelection else { return }
        deferredLibrarySelection = nil
        navigate(choice)
    }

    func fresh(privateMode: Bool = false) {
        navigate(proposal(.new(privateMode)))
    }

    @discardableResult
    func choose(_ entry: Conversation, scrollTo: String? = nil) -> Task<Void, Never>? {
        guard !entry.privateMode else { return nil }
        return navigate(proposal(.history(entry.id, scrollTo)))
    }

    func restoreDraft(_ id: String) {
        guard parkedDrafts.contains(where: { $0.id == id }) else { return }
        navigate(proposal(.history(id, nil)))
    }

    @discardableResult
    func branch(_ message: Message, editing: Bool = false) -> Task<Void, Never>? {
        guard !running, messages.contains(message) else { return nil }
        return navigate(proposal(.fork(message.id, editing)))
    }

    func delete(_ entry: Conversation) {
        guard conversations.contains(where: { $0.id == entry.id }) else { return }
        navigate(proposal(.delete(entry.id)))
    }

    func cancelDeparture(_ id: String) {
        if departure?.id == id { departure = nil }
    }

    @discardableResult
    func confirmDeparture(_ id: String) -> Task<Void, Never>? {
        guard let choice = departure, choice.id == id else { return nil }
        departure = nil
        return navigate(choice, confirmed: true)
    }

    @discardableResult
    private func navigate(_ choice: Departure, confirmed: Bool = false) -> Task<Void, Never>? {
        guard canNavigate, choice.source == navigationSource, choice.running == running, choice.preparing == preparing,
              choice.review == reviewingLibrary, !Task.isCancelled else { return nil }
        if !confirmed && !choice.details.isEmpty {
            departure = choice
            return nil
        }
        if case .history(let thread, let message) = choice.target, thread == current.id {
            // Jumping to a hit in this thread must not reset the composer or cancel its reply.
            guard let message else { return nil }
            let ticket = loadingToken
            return Task { await focus(message, in: thread, ticket: ticket) }
        }
        if case .new(let temporary) = choice.target {
            arrive(Conversation(title: "", privateMode: temporary), park: choice.park)
            keyboardFocus += 1
            return nil
        }
        let deletingAnother: Bool
        if case .delete(let id) = choice.target { deletingAnother = id != current.id } else { deletingAnother = false }
        if !deletingAnother && confirmed {
            if voiceBoundary.dictating { stopVoice() }
            if running { stop() }
            reviewingLibrary = nil
            fileTicket = uuid()
            preparing = false
        }
        changingChat = true
        let ticket = navigationSource
        return Task { [weak self] in
            guard let self else { return }
            defer { self.changingChat = false }
            guard self.matches(ticket) else { return }
            do {
                switch choice.target {
                case .history(let id, let message):
                    try await self.openHistory(id, message: message, park: choice.park, ticket: ticket)
                case .fork(let id, let edit):
                    try await self.makeBranch(id, editing: edit, park: choice.park, ticket: ticket)
                case .delete(let id):
                    try await self.eraseChat(id, ticket: ticket)
                case .new: break
                }
            } catch {
                if self.matches(ticket) { self.fail(error) }
            }
        }
    }

    private func matches(_ ticket: NavigationSource) -> Bool {
        !Task.isCancelled && navigationSource == ticket && delivery == nil && decision == nil
            && panel == nil && DraftInbox.shared.owner == nil
    }

    private func arrive(_ entry: Conversation, rows: [Message] = [], more: Bool = false, park: Bool,
                        retaining: Set<String> = []) {
        let saved = parkedDrafts.first { $0.id == entry.id }
        parkedDrafts.removeAll { $0.id == entry.id || $0.id == current.id }
        if park && canPark(replacing: nil) {
            let unsent = messages.isEmpty && current.title.isEmpty && !conversations.contains { $0.id == current.id }
            parkedDrafts.insert(ParkedDraft(id: current.id, changed: .now, unsentChat: unsent,
                                            text: draft, modelID: selected?.id,
                                            recipient: selected.map(prefs.chatRevision),
                                            needsReview: current.reviewNextModel == true), at: 0)
        }
        leaveCurrent(retaining: retaining)
        loadingToken = uuid()
        fileTicket = uuid()
        preparing = false
        current = entry
        messages = rows
        hasOlder = more
        focusedMessage = nil
        attachment = nil
        mode = .chat
        draft = ""
        if let saved, !entry.privateMode {
            if current.modelID == nil && current.deviceOnly != true { current.modelID = saved.modelID }
            if saved.needsReview || (saved.recipient != nil && selected.map(prefs.chatRevision) != saved.recipient) {
                current.reviewNextModel = true
            }
            draft = saved.text
        }
    }

    private func openHistory(_ id: String, message: String?, park: Bool, ticket: NavigationSource) async throws {
        if parkedDrafts.contains(where: { $0.id == id && $0.unsentChat }) {
            arrive(Conversation(id: id, title: ""), park: park)
            keyboardFocus += 1
            return
        }
        let (entry, page) = try await store.openChat(id)
        guard matches(ticket) else { return }
        arrive(entry, rows: page.page, more: page.more, park: park)
        if let message {
            let ticket = loadingToken
            Task { await focus(message, in: id, ticket: ticket) }
        }
    }

    private func focus(_ messageID: String, in id: String, ticket: String) async {
        while ticket == loadingToken && current.id == id && hasOlder && !messages.contains(where: { $0.id == messageID }) {
            let before = messages.count
            await older()
            if before == messages.count { break }
        }
        if !Task.isCancelled, ticket == loadingToken, current.id == id { focusedMessage = messageID }
    }

    private func eraseChat(_ id: String, ticket: NavigationSource) async throws {
        let rows = try await store.transcript(id)
        guard matches(ticket) else { return }
        try await store.remove("thread", id: id)
        parkedDrafts.removeAll { $0.id == id }
        conversations.removeAll { $0.id == id }
        if current.id == id { arrive(Conversation(title: ""), park: false) }
        if prefs.longID == id { prefs.longID = nil }
        for file in Set(rows.compactMap(\.imageLocal)) {
            if try await !store.references(file) {
                try? FileManager.default.removeItem(at: Home.asset(file))
            }
        }
    }

    private func makeBranch(_ id: String, editing: Bool, park: Bool, ticket: NavigationSource) async throws {
        guard !running, let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let message = messages[index]
        let parent = current
        var rows = parent.privateMode ? Array(messages.prefix(through: index))
            : try await store.transcript(parent.id, until: id)
        guard matches(ticket), current == parent, rows.last == message else { return }
        if editing { rows.removeLast() }
        var thread = Conversation(
            title: L("Branch") + " · " + parent.title, privateMode: parent.privateMode,
            parentThread: parent.id, rootMessage: id)
        thread.modelID = parent.modelID
        thread.instructions = parent.instructions
        thread.reviewNextModel = parent.reviewNextModel
        thread.chatRecipientRevision = parent.chatRecipientRevision
        if protectedLocalContent {
            thread.deviceOnly = true
            thread.modelID = parent.modelID ?? selected?.id
        }
        rows = rows.map {
            var m = $0.portableCopy
            m.id = uuid()
            m.importedHistory = $0.importedHistory
            if !thread.privateMode && $0.showsPageNotice { m.searchWithoutPage = true }
            return m
        }
        if !thread.privateMode { try await store.fork(thread, messages: rows) }
        guard matches(ticket), current == parent else { return }
        arrive(thread, rows: Array(rows.suffix(80)), more: rows.count > 80, park: park,
               retaining: Set(rows.compactMap(\.imageLocal)))
        if editing { draft = message.text; keyboardFocus += 1 }
        await refresh()
    }
}

private extension LocalStore {
    /// Refresh metadata with the page so a stale sidebar row cannot select a removed destination.
    func openChat(_ id: String) throws -> (Conversation, Timeline) {
        let packet = try request(["op": "list", "kind": "thread", "id": id, "limit": 1])
        guard let record = packet.objects("records").first, record.string("id") == id else {
            throw VeyFault.unavailable
        }
        let thread = try Encode.read(Conversation.self, record.object("data"))
        guard id == thread.id, !thread.privateMode else { throw VeyFault.unavailable }
        return (thread, try timeline(id))
    }
}

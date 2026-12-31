import SwiftUI
import AVKit

struct MessageCell: View {
    @Environment(Session.self) var app
    let message: Message
    var revealLastReceipt: (() -> Void)?
    @State private var details = false
    @State private var copied = false
    @State private var showInitialNotes = false
    @State private var showingActivity = false
    @State private var showResearch = false
    @State private var selection: MessageSelection?
    private var outgoing: Bool { message.role == "user" }
    var body: some View {
        VStack(alignment: outgoing ? .trailing : .leading, spacing: 8) {
            if let name = message.filename {
                Label(name, systemImage: "doc.text").font(.caption).lineLimit(1)
                    .padding(9).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
            }
            if !outgoing && app.prefs.theme.showToolActivity && !message.notes.isEmpty {
                DisclosureGroup(L("Activity"), isExpanded: $showingActivity) {
                    ForEach(message.notes.indices, id: \.self) { i in
                        Text(verbatim: displayedActivity(message.notes[i]))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if showingActivity {
                        let sites = app.recentPageSites(for: message.id)
                        if !sites.isEmpty {
                            Divider()
                            ForEach(sites, id: \.call) { site in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: site.host).fontWeight(.medium).textSelection(.enabled)
                                    Text(L(site.shortened ? "Only part of the page was received." : "Page text received"))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("returned-page-site")
                            }
                            Text(L("Only eligible sites that returned page text are shown. Search snippets are separate."))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.foregroundStyle(.secondary).font(.caption)
                .accessibilityIdentifier("message-activity")
            }
            if outgoing {
                Text(verbatim: message.text).font(
                    .system(size: app.prefs.theme.textSize, design: app.prefs.theme.design)
                )
                .lineSpacing(app.prefs.theme.lineGap).textSelection(.enabled)
                .padding(.horizontal, 17).padding(.vertical, 11)
                .background(
                    app.prefs.theme.tintedMessages
                        ? app.prefs.theme.actionColor.opacity(0.135) : Color.primary.opacity(0.061),
                    in: RoundedRectangle(cornerRadius: app.prefs.theme.radius, style: .continuous)
                )
                .padding(.leading, 36)
            } else {
                if let file = message.imageLocal, let url = try? Home.asset(file) {
                    MediaView(url: url, type: message.contentType ?? "")
                }
                if !message.text.isEmpty {
                    if message.role == "assistant", message.complete {
                        if let notice = message.pageNotice {
                            Label(notice, systemImage: "info.circle")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("page-text-unavailable")
                        }
                        CompletedReply(messageID: message.id, text: message.text)
                        if app.messages.last?.id == message.id {
                            ReplyLinks(messageID: message.id, text: message.text)
                        }
                    } else {
                        RichText(value: message.text)
                    }
                }
            }
            if !outgoing, let research = app.researchReviews[message.id] {
                Button {
                    showResearch = true
                } label: {
                    Label(
                        L("Review research") + " · \(research.successCount)/\(research.topics.count)",
                        systemImage: "doc.text.magnifyingglass"
                    )
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.primary.opacity(0.055), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("review-research")
                .sheet(isPresented: $showResearch) {
                    ResearchReviewPage(report: research, thread: app.current.id)
                }
            }
            if !outgoing, !app.current.privateMode, let notes = message.initialNotes, !notes.isEmpty {
                Button {
                    showInitialNotes = true
                } label: {
                    Label(L("Saved notes included") + " · \(notes.count)", systemImage: "brain.head.profile")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.primary.opacity(0.055), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("review-initial-notes")
                .sheet(isPresented: $showInitialNotes) {
                    IncludedNotes(thread: app.current.id, reply: message.id, references: notes)
                }
            }
            HStack(spacing: 12) {
                if !outgoing {
                    Button {
                        copy()
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    }
                    .accessibilityLabel(L("Copy"))
                    if !message.text.isEmpty { ReadAloudButton(messageID: message.id) }
                    Button {
                        app.branch(message)
                    } label: {
                        Image(systemName: "arrow.triangle.branch")
                    }.accessibilityLabel(L("Branch"))
                }
                if message.starred { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                if outgoing && app.messages.last?.id == message.id && !app.running {
                    Button(L("Edit")) { app.branch(message, editing: true) }
                }
                if !outgoing, let from = message.sender, app.prefs.diagnostics { Text(from).lineLimit(1) }
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis").frame(width: Platform.desktop ? 26 : 40,
                                                         height: Platform.desktop ? 25 : 44).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
                    L("Message actions"))
                    .accessibilityIdentifier(outgoing ? "user-actions" : "assistant-actions")
            }
            .font(.system(size: Platform.desktop ? 13 : 15))
            .buttonStyle(.plain).foregroundStyle(.secondary)
            if details {
                VStack(alignment: .leading, spacing: 5) {
                    Text(message.date.formatted())
                    if let source = message.sender { Text(source) }
                    if let usage = message.usage {
                        Text(usage).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("message-usage")
                    }
                    if !outgoing, let tools = app.recentToolActivity(for: message.id) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("Tools in the first request") + " · " + String(tools.offered))
                            Text(L("Tool calls proposed") + " · " + String(tools.proposed))
                            Text(L("Tool calls started") + " · " + String(tools.started))
                            if tools.unapproved > 0 {
                                Text(L("Calls skipped without approval") + " · " + String(tools.unapproved))
                            }
                            if tools.started == 0 && (tools.unapproved == 0 || tools.unapproved < tools.proposed) {
                                if tools.proposed > 0 {
                                    Text(L("Vey received a tool call. No tool started. Check availability, arguments and permissions."))
                                } else if tools.offered > 0 {
                                    Text(L("Vey offered tools. The model sent no structured call. Tool names in a reply are only text."))
                                } else {
                                    Text(L("Vey sent the first request without tools. Check the selected model and tool settings."))
                                }
                            }
                            if tools.closedWithResults {
                                Text(L("The final request used tool results without the tool list. This changes the prefix used for caching."))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let web = tools.webDelivery {
                                Text(L("Searches with results") + " · " + String(web.searches))
                                Text(L("Reads with page text") + " · " + String(web.pages))
                                Text(L("Counts include excerpts sent to the model. A search result alone does not confirm a page was read."))
                            } else if tools.started > 0 && !tools.localResult && !tools.closedWithResults {
                                Text(L("A tool can start without returning a result."))
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("message-tool-activity")
                    }
                    Text(message.id)
                }.textSelection(.enabled).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: outgoing ? .trailing : .leading)
        .contextMenu { actions }
        .sheet(item: $selection) { MessageSelectionSheet(selection: $0) }
    }
    @ViewBuilder var actions: some View {
        if !message.text.isEmpty {
            Button(L("Copy"), systemImage: "doc.on.doc") { copy() }
            Button(L("Select text"), systemImage: "text.cursor") {
                selection = MessageSelection(message, in: app)
            }
            .accessibilityIdentifier("select-message-text")
            ShareLink(item: message.qualifiedText) { Label(L("Share"), systemImage: "square.and.arrow.up") }
        }
        Button(L("Branch"), systemImage: "arrow.triangle.branch") { app.branch(message) }.disabled(
            app.running)
        if outgoing {
            Button(L("Edit in a branch"), systemImage: "pencil") {
                app.branch(message, editing: true)
            }.disabled(app.running)
        }
        Button(L(message.starred ? "Remove star" : "Star"), systemImage: "star") {
            Task { await app.toggleStar(message) }
        }
        if !app.current.privateMode && !message.text.isEmpty {
            Button(L("Save to memory"), systemImage: "brain.head.profile") {
                Task {
                    await app.addRecall(
                        Recall(
                            title: app.current.title, text: message.text.prefixString(4000), source: app.current.id),
                        document: false)
                }
            }
        }
        if VoiceReader.shared.readingID == message.id {
            Button(L("Stop reading"), systemImage: "speaker.slash") { VoiceReader.shared.stop() }
        }
        Button(L("Details"), systemImage: "info.circle") {
            details.toggle()
            if details { revealLastReceipt?() }
        }.accessibilityIdentifier("message-details")
    }
    func copy() {
        Platform.copy(message.text); copied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_300_000_000); copied = false
        }
    }
}

private struct ReplyLinks: View {
    @Environment(Session.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var showing = false
    let messageID: String
    let text: String

    var body: some View {
        let (links, limited) = app.recentReplyLinks(for: messageID)
        if !links.isEmpty, app.messages.last?.text.utf8.elementsEqual(text.utf8) == true {
            Button { showing = true } label: {
                Label(L("Web sources") + " · \(links.count)", systemImage: "link")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.primary.opacity(0.055), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reply-links")
            .sheet(isPresented: $showing) {
                NavigationStack {
                    Form {
                        if limited {
                            Text(L("Some links in the reply are missing from this list. Check the original reply for all citations."))
                                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("reply-links-limited")
                        }
                        section(links.filter(\.mentioned), title: L("Links in this reply"))
                        section(links.filter { !$0.mentioned },
                                title: links.contains(where: \.mentioned)
                                    ? L("Other sources sent to the model") : L("Sources sent to the model"))
                        Section {
                            Text(L("Vey shows up to 16 public links for this turn. A matching URL shows what the model received. It does not verify the claim."))
                                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .formStyle(.grouped).privacySensitive()
                    .navigationTitle(L("Web sources"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L("Done")) { showing = false }.accessibilityIdentifier("close-reply-links")
                        }
                    }
                }
                #if os(macOS)
                .frame(width: 520, height: min(565, (limited ? 300 : 236) + CGFloat(links.count) * 69))
                #endif
            }
            .onChange(of: phase) { _, value in if value == .background { showing = false } }
        }
    }

    @ViewBuilder private func section(_ items: [ToolContinuity.ReplyLink], title: String) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items, id: \.address) { link in
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            status(link.source).font(.callout.weight(.medium))
                            Text(verbatim: link.address)
                                .font(.footnote).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: 0)
                        Button {
                            Platform.copy(link.address)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .frame(minWidth: Platform.desktop ? 26 : 40, minHeight: Platform.desktop ? 26 : 40)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(L("Copy link") + " · " + link.address)
                    }
                }
            } header: { Text(title) }
        }
    }

    private func status(_ source: ToolContinuity.ReplyLink.Source) -> Label<Text, Image> {
        switch source {
        case .page: return Label(L("Page text received"), systemImage: "doc.text")
        case .excerpt: return Label(L("Page excerpt received"), systemImage: "text.quote")
        case .search: return Label(L("Search result only"), systemImage: "magnifyingglass")
        case .unmatched: return Label(L("No exact match this turn"), systemImage: "link")
        }
    }
}

private struct CompletedReply: View {
    @Environment(Session.self) private var app
    let messageID: String
    let text: String
    @State private var scanned: String?
    @State private var sources = [String]()

    var body: some View {
        RichText(value: text)
            .task(id: text) {
                guard scanned != text else { return }
                let result = await Task.detached(priority: .utility) { [text] in
                    CanvasHTML.sources(in: text)
                }.value
                guard !Task.isCancelled else { return }
                scanned = text
                sources = result
            }
        if scanned == text, let first = sources.first {
            let title = L("Open in Canvas")
            let icon = "rectangle.and.pencil.and.ellipsis"
            if sources.count == 1 {
                Button(title, systemImage: icon) { open(first) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("open-in-canvas")
            } else {
                Menu {
                    ForEach(sources.indices, id: \.self) { index in
                        let source = sources[index]
                        Button(L("HTML source") + " \(index + 1)") { open(source) }
                            .accessibilityIdentifier("canvas-item-\(index + 1)")
                    }
                } label: {
                    Label(title + " · \(sources.count)", systemImage: icon)
                }
                .accessibilityIdentifier("choose-canvas-source")
            }
        }
    }

    private func open(_ source: String) {
        guard let message = app.messages.first(where: { $0.id == messageID }),
            message.role == "assistant", message.complete, message.text == text
        else { return }
        app.canvasText = source
        app.panel = .canvas
    }
}

private struct ReadAloudButton: View {
    @Environment(Session.self) private var app
    let messageID: String

    var body: some View {
        let reader = VoiceReader.shared
        let active = reader.readingID == messageID
        let label = active ? L("Stop reading") : L("Read aloud")
        Button {
            // Resolve against the current thread in case a previous row is still disappearing.
            guard let message = app.messages.first(where: { $0.id == messageID }),
                message.role != "user", !message.text.isEmpty
            else { return }
            reader.say(
                message.text, messageID: message.id, prefs: app.chatPreferences,
                forceLocal: app.current.privateMode || app.localChatOnly, localNotice: message.pageNotice
            ) {
                app.error = L("No installed system voice is available for this language.")
            }
        } label: {
            Image(systemName: active ? "stop.circle.fill" : "speaker.wave.2")
                .foregroundStyle(active ? app.prefs.theme.actionColor : Color.secondary)
                .frame(width: Platform.desktop ? 26 : 44, height: Platform.desktop ? 25 : 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .help(label)
    }
}

struct MediaView: View {
    let url: URL
    let type: String
    @State private var image: Image?
    var body: some View {
        VStack(alignment: .leading) {
            if type == "image" {
                if let image {
                    image.resizable().scaledToFit().frame(maxHeight: 420).clipShape(
                        RoundedRectangle(cornerRadius: 17))
                } else {
                    ProgressView().task {
                        if let data = try? Data(contentsOf: url) { image = Platform.image(data) }
                    }
                }
            } else if type == "video" {
                VideoPlayer(player: AVPlayer(url: url)).frame(minHeight: 220, maxHeight: 400)
            } else {
                Button(L("Play"), systemImage: "play.fill") { try? VoiceReader.shared.play(Data(contentsOf: url)) }
            }
            ShareLink(item: url) { Label(L("Share file"), systemImage: "square.and.arrow.up") }.font(.caption)
        }
    }
}

struct RichText: View {
    @Environment(Session.self) var app
    let value: String
    var streaming = false
    var continuedCode = false
    var streamIndex: Int? = nil
    var seam = ReplyMarkdown.Seam.start
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 17
    var body: some View {
        let parts = streaming ? value.components(separatedBy: "```") : ReplyMarkdown.fenced(value)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(parts.indices, id: \.self) { i in
                if (i % 2 == 0) != continuedCode {
                    content(parts[i].trimmingCharacters(in: .newlines), seam: i == 0 ? seam : .start)
                } else {
                    let rows = parts[i].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                    let continuation = continuedCode && i == 0
                    let source = !continuation && rows.count > 1 ? String(rows[1]) : parts[i]
                    VStack(alignment: .leading, spacing: 10) {
                        if !continuation {
                            HStack {
                                Text(rows.count > 1 ? String(rows[0]) : L("Code")).font(.caption.monospaced())
                                Spacer()
                                Button(L("Copy")) {
                                    let rest = i + 1 == parts.count
                                        ? streamIndex.map { app.streamed.codeRemainder(after: $0) } : nil
                                    Platform.copy(source + (rest ?? ""))
                                }.buttonStyle(.borderless).font(.caption)
                            }.foregroundStyle(.secondary)
                        }
                        ScrollView(.horizontal) {
                            Text(verbatim: source.trimmingCharacters(in: .newlines)).font(
                                .system(.callout, design: .monospaced)
                            )
                            .textSelection(.enabled).fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, continuation ? 0 : 14)
                    .padding(.bottom, streaming && i + 1 == parts.count ? 0 : 14)
                    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 15))
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, seam != .start && parts.count > 1 && parts[0].trimmingCharacters(in: .newlines).isEmpty
                 ? (seam == .paragraph ? 12 : app.prefs.theme.lineGap) : 0)
    }
    @ViewBuilder private func content(_ text: String, seam: ReplyMarkdown.Seam) -> some View {
        if !text.isEmpty {
            let size = app.prefs.theme.textSize * Double(scale) / 17.0
            if !streaming {
                ReplyBlocks(text: text, size: size, design: app.prefs.theme.design,
                            gap: app.prefs.theme.lineGap, radius: app.prefs.theme.radius,
                            emphasis: app.prefs.theme.replyEmphasis).equatable()
            } else {
                ReplyProse(text: text, size: size, design: app.prefs.theme.design,
                           gap: app.prefs.theme.lineGap, streaming: true,
                           emphasis: app.prefs.theme.replyEmphasis, seam: seam).equatable()
            }
        }
    }
}

// MARK: - Reply layout

private struct ReplyProse: View, Equatable {
    let text: String
    let size: Double
    let design: Font.Design
    let gap: Double
    let streaming: Bool
    let emphasis: ReplyEmphasis
    var seam = ReplyMarkdown.Seam.start

    var body: some View {
        let paragraphs = ReplyMarkdown.paragraphs(text, streaming: streaming, seam: seam)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(paragraphs.indices, id: \.self) { index in
                let part = paragraphs[index]
                ReplyLine(part: part, size: size, design: design, emphasis: emphasis)
                    .equatable()
                    .lineSpacing(gap)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, spacing(before: part, at: index))
            }
        }
        .font(.system(size: size, weight: .regular, design: design))
    }

    private func spacing(before part: ReplyMarkdown.Paragraph, at index: Int) -> CGFloat {
        if index == 0 {
            if seam == .start { return 0 }
            if seam == .withinLine { return gap }
        }
        if case .heading = part.style { return 16 }
        if part.separated || (index == 0 && seam == .paragraph) { return 12 }
        if case .item = part.style { return 5 }
        return 7
    }
}

// A streamed list may change every frame. Reparse only the item whose
// text changed, even while the surrounding paragraph is still growing.
private struct ReplyLine: View, Equatable {
    let part: ReplyMarkdown.Paragraph
    let size: Double
    let design: Font.Design
    let emphasis: ReplyEmphasis

    @ViewBuilder var body: some View {
        switch part.style {
        case .heading(let level):
            let extra = level == 1 ? 0.18 : level == 2 ? 0.12 : level == 3 ? 0.06 : 0
            let pointSize = size * (1 + extra)
            Text(ReplyTypography.display(part.text, size: pointSize, design: design))
                .font(.system(size: pointSize, weight: .semibold, design: design))
                .accessibilityAddTraits(.isHeader)
        case .item(let marker):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: marker == "•" && part.listDepth > 0 ? "◦" : marker)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(marker == "•")
                    .frame(minWidth: size * 0.85, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
                Text(ReplyTypography.display(part.text, size: size, design: design, emphasis: emphasis))
            }
            .padding(.leading, min(26, size * 1.18) * Double(part.listDepth))
        case .body:
            Text(ReplyTypography.display(part.text, size: size, design: design, emphasis: emphasis))
                .padding(.leading, part.quoted ? 14 : 0)
                .overlay(alignment: .leading) {
                    if part.quoted {
                        Capsule().fill(.primary.opacity(0.24)).frame(width: 3).accessibilityHidden(true)
                    }
                }
        case .literal:
            Text(verbatim: part.text)
        }
    }
}

/// A completed paragraph has no dependency on token, status or speech updates.
private struct ReplyBlocks: View, Equatable {
    let text: String
    let size: Double
    let design: Font.Design
    let gap: Double
    let radius: Double
    let emphasis: ReplyEmphasis

    var body: some View {
        let sections = ReplyMarkdown.blocks(text)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(sections.indices, id: \.self) { index in
                switch sections[index] {
                case .prose(let source):
                    ReplyProse(text: source, size: size, design: design,
                               gap: gap, streaming: false, emphasis: emphasis).equatable()
                case .table(let data): table(data)
                }
            }
        }
    }

    private func table(_ data: ReplyMarkdown.Table) -> some View {
        let rows = data.rows.enumerated().map { index, row in
            row.map { ReplyTypography.display($0, size: size, design: design,
                                              emphasis: index == 0 ? .standard : emphasis) }
        }
        let shape = RoundedRectangle(cornerRadius: min(radius, 12), style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(rows.indices, id: \.self) { i in
                        GridRow(alignment: .top) {
                            ForEach(data.columns.indices, id: \.self) { j in
                                let col = data.columns[j]
                                let align: Alignment = col == .center ? .center : col == .trailing ? .trailing : .leading
                                Text(rows[i][j])
                                    .font(.system(size: size, weight: i == 0 ? .semibold : .regular, design: design))
                                    .lineSpacing(gap)
                                    .multilineTextAlignment(col == .center ? .center : col == .trailing ? .trailing : .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(minWidth: size * 2.5, maxWidth: size * 16, alignment: align)
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    #if os(macOS)
                                        // Give the accessibility tree an independent value.
                                        // Resolving an override on a reused selectable cell
                                        // can re-enter SwiftUI's label lookup on macOS.
                                        .accessibilityRepresentation {
                                            Text(ReplyMarkdown.spokenValue(
                                                rows[i][j], under: i == 0 ? nil : rows[0][j]))
                                                .textSelection(.disabled)
                                                .accessibilityAddTraits(i == 0 ? .isHeader : [])
                                        }
                                    #else
                                        .accessibilityAddTraits(i == 0 ? .isHeader : [])
                                        .accessibilityLabel(Text(verbatim: ReplyMarkdown.spoken(
                                            rows[i][j], under: i == 0 ? nil : rows[0][j])))
                                    #endif
                            }
                        }
                        .background { Rectangle().fill(.primary.opacity(i == 0 ? 0.055 : 0)) }
                        if i + 1 < rows.count { Divider().gridCellUnsizedAxes(.horizontal) }
                    }
                }
                .textSelection(.enabled)
                .background(.primary.opacity(0.018), in: shape)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.14)).allowsHitTesting(false))
                .accessibilityElement(children: .contain)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            HStack(spacing: 18) {
                ReplyTableButton(cells: rows)
                Button(L("Copy table"), systemImage: "doc.on.doc") { Platform.copy(data.source) }
                    .accessibilityIdentifier("copy-reply-table")
            }
            .font(.callout).buttonStyle(.borderless).foregroundStyle(.primary.opacity(0.72))
            .controlSize(.regular)
        }
    }
}

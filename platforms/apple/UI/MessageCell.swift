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
                    IncludedNotes(thread: app.current.id, references: notes)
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
    }
    @ViewBuilder var actions: some View {
        if !message.text.isEmpty {
            Button(L("Copy"), systemImage: "doc.on.doc") { copy() }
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
                            gap: app.prefs.theme.lineGap, radius: app.prefs.theme.radius).equatable()
            } else {
                ReplyProse(text: text, size: size, design: app.prefs.theme.design,
                           gap: app.prefs.theme.lineGap, streaming: true, seam: seam).equatable()
            }
        }
    }
}

// MARK: - Static reply markup

/// The stored Markdown remains the copy/share source. Only completed
/// messages build tables. The stream formats its active fragment inline.
enum ReplyMarkdown {
    enum Column { case leading, center, trailing }
    struct Table {
        let source: String
        let columns: [Column]
        let rows: [[String]]
    }
    enum Block { case prose(String), table(Table) }

    // The buffer can split either side of a newline or inside a physical line.
    enum Seam: Equatable {
        case start, withinLine, line, paragraph

        static func after(_ previous: String, next: String) -> Self {
            let ends = previous.last?.isNewline == true
            let starts = next.first?.isNewline == true
            if (ends && (starts || previous.dropLast().last?.isNewline == true))
                || (starts && next.dropFirst().first?.isNewline == true) { return .paragraph }
            return ends || starts ? .line : .withinLine
        }
    }

    struct Paragraph: Equatable {
        enum Style: Equatable {
            case body
            case heading(Int)
            case item(String)
            case literal
        }
        let style: Style
        let text: String
        let separated: Bool
    }

    // A heading ends at the first physical line break, even when a model
    // puts the body or a list immediately below it. Keep ordinary soft
    // breaks together to preserve selection and inline Markdown.
    static func paragraphs(_ text: String, streaming: Bool = false, seam: Seam = .start) -> [Paragraph] {
        let limit = streaming ? 12_000 : 65_536
        func literal(_ value: String) -> Paragraph {
            Paragraph(style: .literal, text: value, separated: true)
        }
        guard text.utf8.count <= limit else { return [literal(text)] }
        let lines = text.split(maxSplits: 2048, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count <= 2048 else { return [literal(text)] }
        var result = [Paragraph]()
        var separated = false
        var beginning: String.Index?
        var end = text.startIndex
        func flush() {
            if let first = beginning {
                result.append(Paragraph(style: .body, text: String(text[first..<end]), separated: separated))
                beginning = nil
                separated = false
            }
        }
        for line in lines {
            if result.count >= 256 {
                flush()
                result.append(literal(String(text[line.startIndex...])))
                return result
            }
            if line.allSatisfy({ $0 == " " || $0 == "\t" }) {
                flush()
                separated = true
            } else if (seam != .withinLine || line.startIndex != text.startIndex),
                      let (style, label) = blockLine(line) {
                flush()
                result.append(Paragraph(style: style, text: String(label), separated: separated))
                separated = false
            } else {
                if beginning == nil { beginning = line.startIndex }
                end = line.endIndex
            }
        }
        flush()
        return result
    }

    private static func blockLine(_ input: Substring) -> (Paragraph.Style, Substring)? {
        func space(_ c: Character) -> Bool { c == " " || c == "\t" }
        let line = input.drop(while: { $0 == " " })
        guard input.utf8.distance(from: input.startIndex, to: line.startIndex) <= 3,
              let start = line.first else { return nil }
        if start == "#" {
            let hashes = line.prefix(7).prefix { $0 == "#" }
            let rest = line[hashes.endIndex...]
            guard hashes.count <= 6, let first = rest.first, space(first) else { return nil }
            var body = rest.drop(while: space)
            while let last = body.last, space(last) { body = body.dropLast() }
            if body.last == "#" {
                var edge = body.endIndex
                while edge != body.startIndex, body[body.index(before: edge)] == "#" {
                    body.formIndex(before: &edge)
                }
                if edge > body.startIndex, space(body[body.index(before: edge)]) {
                    body = body[..<edge]
                    while let last = body.last, space(last) { body = body.dropLast() }
                }
            }
            // Keep incomplete markers such as a bare # visible.
            guard !body.isEmpty else { return nil }
            return (.heading(hashes.count), body)
        }
        let marker: Substring
        let number = start.isASCII && start.isNumber
        if number {
            let prefix = line.prefix(10).prefix { $0.isASCII && $0.isNumber }
            guard prefix.count <= 9, prefix.endIndex < line.endIndex,
                  line[prefix.endIndex] == "." || line[prefix.endIndex] == ")" else { return nil }
            marker = line[...prefix.endIndex]
        } else {
            guard start == "-" || start == "+" || start == "*" else { return nil }
            marker = line.prefix(1)
        }
        let rest = line[marker.endIndex...]
        guard let first = rest.first, space(first) else { return nil }
        let body = rest.drop(while: space)
        guard !body.isEmpty else { return nil }
        if !number {
            // Spaced rules, arithmetic and explicit signed quantities are prose.
            if body.allSatisfy({ $0 == start || space($0) }) { return nil }
            if let operand = body.first {
                if operand.unicodeScalars.first?.properties.generalCategory == .currencySymbol { return nil }
                if (operand == "." || operand == ","), body.dropFirst().first?.isNumber == true { return nil }
                if operand.isNumber {
                    // Preserve a sign, a factor or an offset instead of replacing it with a bullet.
                    let rest = body.drop(while: { $0.isNumber || ".,:，％%".contains($0) }).drop(while: space)
                    if rest.isEmpty || start != "-" || rest.first.map({ "+-*/×÷=^−°".contains($0) }) == true {
                        return nil
                    }
                }
            }
        }
        return (.item(number ? String(marker) : "•"), body)
    }

    /// A value-only override on static Text can hide the actual cell text
    /// in the accessibility tree. Keep the heading and the visible value.
    /// Preserve the link ranges in a cell, but do not make its column
    /// heading a second actionable link.
    static func spokenValue(_ value: AttributedString, under heading: AttributedString?) -> AttributedString {
        let text = String(value.characters)
        guard let heading else { return value }
        let label = String(heading.characters)
        guard !label.isEmpty && label != text else { return value }
        return AttributedString(label + ", ") + value
    }

    static func spoken(_ value: AttributedString, under heading: AttributedString?) -> String {
        String(spokenValue(value, under: heading).characters)
    }

    // The existing code view expects alternating prose and fenced bodies,
    // with a language line before each code payload. Preserve the raw payload.
    static func fenced(_ value: String) -> [String] {
        guard value.utf8.contains(96) || value.utf8.contains(126) else { return [value] }
        var parts = [String](), start = value.startIndex
        var marker: Character?, width = 0, language = ""
        var cursor = start
        while cursor < value.endIndex {
            let end = value[cursor...].firstIndex(where: \.isNewline) ?? value.endIndex
            let next = end == value.endIndex ? end : value.index(after: end)
            let line = value[cursor..<end].drop(while: { $0 == " " })
            defer { cursor = next }
            guard value.utf8.distance(from: cursor, to: line.startIndex) <= 3,
                let sign = line.first, sign == "`" || sign == "~" else { continue }
            let run = line.prefix(while: { $0 == sign })
            guard run.count >= 3 else { continue }
            guard parts.count < 256 else { return [value] }
            let rest = line[run.endIndex...].trimmingCharacters(in: .whitespaces)
            if let open = marker {
                guard open == sign, run.count >= width, rest.isEmpty else { continue }
                parts.append(language + "\n" + value[start..<cursor])
                marker = nil
            } else {
                guard sign != "`" || !rest.contains("`") else { continue }
                parts.append(String(value[start..<cursor]))
                language = rest
                marker = sign
                width = run.count
            }
            start = next
        }
        parts.append((marker == nil ? "" : language + "\n") + value[start...])
        return parts
    }

    // Visit unescaped characters outside matching inline code spans.
    private static func scan(_ text: String, _ visit: (String.Index, String.Index) -> Void) -> Bool {
        var index = text.startIndex, ticks = 0
        while index < text.endIndex {
            let here = index, ch = text[here]
            text.formIndex(after: &index)
            if ch == "\\", ticks == 0, index < text.endIndex {
                text.formIndex(after: &index)
            } else if ch == "`" {
                let run = text[here...].prefix(while: { $0 == "`" })
                if ticks == 0 { ticks = run.count } else if ticks == run.count { ticks = 0 }
                index = run.endIndex
            } else if ticks == 0 { visit(here, index) }
        }
        return ticks == 0
    }

    private static func fields(_ line: Substring) -> [String]? {
        guard line.utf8.count <= 8192, line.utf8.contains(124) else { return nil }
        let text = line.trimmingCharacters(in: .whitespaces)
        var fields = [String](), start = text.startIndex
        let balanced = scan(text) { here, next in
            if text[here] == "|" && fields.count <= 16 {
                if here != text.startIndex { fields.append(text[start..<here].trimmingCharacters(in: .whitespaces)) }
                start = next
            }
        }
        if start < text.endIndex { fields.append(text[start...].trimmingCharacters(in: .whitespaces)) }
        return balanced && (2...16).contains(fields.count) ? fields : nil
    }

    private static func column(_ value: String) -> Column? {
        let left = value.hasPrefix(":"), right = value.hasSuffix(":")
        let rule = value.dropFirst(left ? 1 : 0).dropLast(right ? 1 : 0)
        guard rule.count >= 3, rule.allSatisfy({ $0 == "-" }) else { return nil }
        return right ? (left ? .center : .trailing) : .leading
    }

    static func blocks(_ text: String) -> [Block] {
        guard text.utf8.count <= 262144, text.utf8.contains(124), text.contains("---"),
            !text.contains("```"), !text.contains("~~~") else {
            return [.prose(text)]
        }
        let lines = text.split(maxSplits: 8192, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count <= 8192 else { return [.prose(text)] }
        var result = [Block](), start = text.startIndex, index = 0, remaining = 256
        while index + 2 < lines.count && remaining >= 4 {
            let first = index
            index += 1
            guard lines[index].contains("---"), let rule = fields(lines[index]),
                let header = fields(lines[first]), header.count == rule.count,
                header.contains(where: { !$0.isEmpty }) else { continue }
            let columns = rule.compactMap(column)
            guard columns.count == rule.count else { continue }
            var rows = [header], end = index + 1
            while end < lines.count, let row = fields(lines[end]), row.count == header.count {
                // Leave the entire oversized table as selectable prose.
                if (rows.count + 1) * header.count > remaining {
                    result.append(.prose(String(text[start...])))
                    return result
                }
                rows.append(row)
                end += 1
            }
            guard rows.count > 1 else { continue }
            let lower = lines[first].startIndex, upper = lines[end - 1].endIndex
            if start < lower { result.append(.prose(String(text[start..<lower]))) }
            result.append(.table(Table(source: String(text[lower..<upper]), columns: columns, rows: rows)))
            remaining -= rows.count * header.count
            start = upper
            index = end
        }
        if start < text.endIndex { result.append(.prose(String(text[start...]))) }
        return result
    }

    // Foundation may pair two unrelated ranges across several lines and
    // display "10~20" as "1020". Numeric entities also preserve URL targets.
    // Only protect infix operators. An amount can also be the entire
    // emphasized phrase ("今年**2026**年") or follow a label ("**Total**2").
    // Look at the next potential closer on this line, never the whole reply.
    private static func decimal(_ value: Character) -> Bool {
        value.unicodeScalars.first?.properties.numericType == .decimal
    }

    private static func startsQuantity(_ rest: Substring) -> Bool {
        var value = rest
        if let sign = value.first, "+-−".contains(sign) { value = value.dropFirst() }
        if value.first == "." { value = value.dropFirst() }
        return value.first.map(decimal) == true
    }

    private static func pairedAmount(_ rest: Substring, power: Bool) -> Bool {
        let word = rest.prefix(while: { !$0.isNewline && $0 != "*" && $0 != "`" })
        guard word.utf8.count <= 256, let last = word.last, !last.isWhitespace, !",，。;；:：、!?！？".contains(last) else { return false }
        let tail = rest[word.endIndex...]
        guard tail.hasPrefix(power ? "**" : "*") else { return false }
        return !startsQuantity(tail.dropFirst(power ? 2 : 1))
    }

    private static func numbers(_ text: String) -> String {
        guard text.utf8.contains(126) || text.utf8.contains(42) else { return text }
        var start = text.startIndex, output = ""
        var strong = false, italic = false
        var skip = text.startIndex
        _ = scan(text) { here, next in
            guard here >= skip else { return }
            let ch = text[here]
            if ch.isNewline { strong = false; italic = false; return }
            guard (ch == "~" || ch == "*"), next < text.endIndex else { return }
            let power = ch == "*" && text[next] == "*"
            let after = power ? text.index(after: next) : next
            skip = after
            guard after < text.endIndex else { return }
            let rest = text[after...]
            let lhs: Character = here > text.startIndex ? text[text.index(before: here)] : " "
            let rhs = text[after]
            let open = power ? strong : italic
            let protect: Bool
            if ch == "~" {
                protect = decimal(lhs) && decimal(rhs)
            } else if decimal(lhs) && decimal(rhs) {
                protect = true
            } else if open && !lhs.isWhitespace {
                protect = false
            } else if lhs.isLetter || decimal(lhs) || "_)]".contains(lhs) {
                if startsQuantity(rest) {
                    protect = !pairedAmount(rest, power: power)
                } else if rhs.isLetter {
                    // Keep a*b, 2*x, 2**n and repeated one-character dimensions.
                    let left = text.index(before: here)
                    let right = text.index(after: after)
                    let shortFactor = (left == text.startIndex || !text[text.index(before: left)].isLetter)
                        && (right == text.endIndex || !text[right].isLetter)
                    protect = (decimal(lhs) && rhs.isASCII)
                        || (!power && ((lhs.isASCII && rhs.isASCII) || shortFactor))
                } else { protect = false }
            } else { protect = false }
            if !protect {
                if ch == "*" {
                    let active = !(open && !lhs.isWhitespace) && !rhs.isWhitespace
                    if power { strong = active } else { italic = active }
                }
                return
            }
            output += text[start..<here]
            output += power ? "&#42;&#42;" : ch == "~" ? "&#126;" : "&#42;"
            start = after
        }
        return output.isEmpty ? text : output + text[start...]
    }

    // Foundation can pair the middle two markers in “见**「甲」**，或**「乙」**”.
    // Match whole simple spans before adding neutral edges. Matching only a
    // punctuation suffix can accidentally format the words between labels.
    private static let labels = try? NSRegularExpression(
        pattern: #"(?<![\\*])\*\*((?=\S)[^*\\\r\n`]{1,256}(?<!\s))\*\*(?!\*)"#)
    static func inline(_ text: String) -> AttributedString {
        // Avoid the Markdown parser for unusually long literal-only output.
        if text.utf8.count > 16384, !text.utf8.contains(where: { byte in
            switch byte {
            case 38, 42, 58, 60, 91, 92, 95, 96, 126: true
            default: false
            }
        }) { return AttributedString(text) }
        func parse(_ value: String) -> AttributedString {
            (try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(text)
        }
        // Protect operators first. A closing parenthesis before a power can
        // otherwise look like the punctuation at the end of a bold label.
        let prepared = numbers(text)
        let edge = "\u{E001}"
        guard text.utf8.count <= 16384, text.contains("**"), !text.contains(edge), !text.contains("&#"),
            let labels else { return parse(prepared) }
        let range = NSRange(prepared.startIndex..., in: prepared)
        let pairs = labels.matches(in: prepared, range: range)
        guard (1...32).contains(pairs.count) else { return parse(prepared) }
        var start = prepared.startIndex, source = ""
        var count = 0
        for pair in pairs {
            guard let body = Range(pair.range(at: 1), in: prepared),
                  let first = prepared[body].first, let last = prepared[body].last,
                  first.isPunctuation || first.isSymbol || last.isPunctuation || last.isSymbol
            else { continue }
            source += prepared[start..<body.lowerBound]
            source += edge + prepared[body] + edge
            start = body.upperBound
            count += 1
        }
        guard count > 0 else { return parse(prepared) }
        source += prepared[start...]
        var rendered = parse(source)
        for _ in 0..<(2 * count) {
            // An edit inside a link destination is invisible. Reject the
            // entire repair in that case and preserve Foundation's original.
            guard let token = rendered.range(of: edge) else { return parse(prepared) }
            rendered.removeSubrange(token)
        }
        return rendered
    }
}

// Use the same emphasis weight as the shared client. Links need a visible
// cue even when the user picks a monochrome accent. Keep the link target
// and all source text intact for selection, accessibility and export.
enum ReplyTypography {
    static func display(_ source: String, size: Double, design: Font.Design) -> AttributedString {
        var value = ReplyMarkdown.inline(source)
        for run in value.runs {
            if run.link != nil {
                value[run.range].underlineStyle = Text.LineStyle(pattern: .solid, color: .secondary)
            }
            if let intent = run.inlinePresentationIntent, intent.contains(.stronglyEmphasized),
               !intent.contains(.code) {
                value[run.range].font = .system(size: size, weight: .semibold, design: design)
            }
        }
        return value
    }
}

private struct ReplyProse: View, Equatable {
    let text: String
    let size: Double
    let design: Font.Design
    let gap: Double
    let streaming: Bool
    var seam = ReplyMarkdown.Seam.start

    var body: some View {
        let paragraphs = ReplyMarkdown.paragraphs(text, streaming: streaming, seam: seam)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(paragraphs.indices, id: \.self) { index in
                let part = paragraphs[index]
                ReplyLine(part: part, size: size, design: design)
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
                Text(verbatim: marker).foregroundStyle(.secondary)
                    .accessibilityHidden(marker == "•")
                    .frame(minWidth: size * 0.85, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
                Text(ReplyTypography.display(part.text, size: size, design: design))
            }
        case .body:
            Text(ReplyTypography.display(part.text, size: size, design: design))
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

    var body: some View {
        let sections = ReplyMarkdown.blocks(text)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(sections.indices, id: \.self) { index in
                switch sections[index] {
                case .prose(let source):
                    ReplyProse(text: source, size: size, design: design,
                               gap: gap, streaming: false).equatable()
                case .table(let data): table(data)
                }
            }
        }
    }

    private func table(_ data: ReplyMarkdown.Table) -> some View {
        let rows = data.rows.map { row in
            row.map { ReplyTypography.display($0, size: size, design: design) }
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
                        .background(Color.primary.opacity(i == 0 ? 0.065 : 0))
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
            Button(L("Copy table"), systemImage: "doc.on.doc") { Platform.copy(data.source) }
                .font(.caption).buttonStyle(.borderless).foregroundStyle(.secondary)
                .accessibilityIdentifier("copy-reply-table")
        }
    }
}

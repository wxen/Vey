import SwiftUI
import AVKit

struct MessageCell: View {
    @Environment(Session.self) var app
    let message: Message
    var revealLastReceipt: (() -> Void)?
    @State private var details = false
    @State private var copied = false
    @State private var showInitialNotes = false
    @State private var showResearch = false
    private var outgoing: Bool { message.role == "user" }
    var body: some View {
        VStack(alignment: outgoing ? .trailing : .leading, spacing: 8) {
            if let name = message.filename {
                Label(name, systemImage: "doc.text").font(.caption).lineLimit(1)
                    .padding(9).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
            }
            if !outgoing && app.prefs.theme.showToolActivity && !message.notes.isEmpty {
                DisclosureGroup(L("Activity")) {
                    ForEach(message.notes.indices, id: \.self) { i in
                        Text(message.notes[i]).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.foregroundStyle(.secondary).font(.caption)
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
            ShareLink(item: message.text) { Label(L("Share"), systemImage: "square.and.arrow.up") }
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
                forceLocal: app.current.privateMode || app.localChatOnly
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
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 17
    var body: some View {
        let parts = value.components(separatedBy: "```")
        VStack(alignment: .leading, spacing: 12) {
            ForEach(parts.indices, id: \.self) { i in
                if i % 2 == 0 {
                    content(parts[i].trimmingCharacters(in: .newlines))
                } else {
                    let rows = parts[i].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                    let source = rows.count > 1 ? String(rows[1]) : parts[i]
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(rows.count > 1 ? String(rows[0]) : L("Code")).font(.caption.monospaced())
                            Spacer()
                            Button(L("Copy")) { Platform.copy(source) }.buttonStyle(.borderless).font(.caption)
                        }.foregroundStyle(.secondary)
                        ScrollView(.horizontal) {
                            Text(verbatim: source.trimmingCharacters(in: .newlines)).font(
                                .system(.callout, design: .monospaced)
                            )
                            .textSelection(.enabled).fixedSize(horizontal: true, vertical: false)
                        }
                    }.padding(14).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 15))
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private func content(_ text: String) -> some View {
        if !text.isEmpty {
            let size = app.prefs.theme.textSize * Double(scale) / 17.0
            if streaming && text.utf8.count > 12000 {
                Text(verbatim: text).font(.system(size: size, design: app.prefs.theme.design)).textSelection(
                    .enabled)
            } else {
                let lines = text.components(separatedBy: "\n\n")
                ForEach(lines.indices, id: \.self) { i in
                    let line = lines[i]
                    let heading = line.hasPrefix("# ") || line.hasPrefix("## ") || line.hasPrefix("### ")
                    let stripped = heading ? String(line.drop(while: { $0 == "#" || $0 == " " })) : line
                    let rich =
                        (try? AttributedString(
                            markdown: stripped, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                        ?? AttributedString(stripped)
                    Text(rich).font(
                        .system(
                            size: size + (heading ? 3 : 0), weight: heading ? .semibold : .regular,
                            design: app.prefs.theme.design)
                    )
                    .lineSpacing(app.prefs.theme.lineGap).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

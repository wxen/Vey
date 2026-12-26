// SPDX-License-Identifier: MIT
import SwiftUI
import UniformTypeIdentifiers

extension Session {
    fileprivate var intakeBoundary: DraftBoundary {
        DraftBoundary(
            conversation: current.id, draft: draft, attachment: attachment?.id,
            operation: mode.rawValue, fileTicket: fileTicket, privateMode: current.privateMode,
            recipient: selected.map(prefs.chatRevision), editorRevision: editorRevision)
    }

    fileprivate var acceptsIntake: Bool {
        !running && !preparing && reviewingLibrary == nil && panel == nil && delivery == nil && decision == nil && !navigationPending
            && error == nil
    }

    /// A reminder appends to the reviewed composer. It never overwrites an existing draft.
    func insertReminder(_ text: String) {
        guard !running, !preparing, !navigationPending, delivery == nil, decision == nil,
              reviewingLibrary == nil, DraftInbox.shared.owner == nil else { return }
        do {
            let item = try SharedDraft.plain(text)
            let boundary = intakeBoundary
            let change = try DraftChange.make(item: item, edit: text, asText: true, replace: false,
                                               reviewed: boundary, current: boundary, available: true)
            applyIncoming(change)
            panel = nil
            keyboardFocus += 1
        } catch { fail(error) }
    }

    /// No conversation creation, model request, file write or automatic send.
    fileprivate func applyIncoming(_ change: DraftChange) {
        switch change.addition {
        case .preserve: break
        case .document(let name, let text):
            fileTicket = uuid()
            attachment = Attachment(name: name, text: text)
        case .image(let name, let data, let mime):
            fileTicket = uuid()
            attachment = Attachment(name: name, image: data, mime: mime)
        }
        draft = change.text
    }
}

private struct DraftPresentation: Identifiable {
    let slot: DraftInbox.Slot
    let boundary: DraftBoundary
    let title: String
    var id: UUID { slot.id }
}

/// Single-scene ownership prevents two iPad windows from accepting the same handoff.
@MainActor
struct ShareDraftReceiver: ViewModifier {
    let session: Session
    let showComposer: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var scene = UUID()
    @State private var ready = false
    @State private var dropTarget = false
    @State private var presented: DraftPresentation?
    @State private var claimed: UUID?
    @State private var inserted = false
    private let queue = DraftInbox.shared

    private var canPresent: Bool { ready && phase == .active && session.acceptsIntake }
    private var availableID: UUID? { canPresent && claimed == nil ? queue.nextID : nil }

    func body(content: Content) -> some View {
        content
            .task {
                await session.start()
                guard !Task.isCancelled else { return }
                session.handleShortcut()
                ready = true
            }
            .onChange(of: availableID, initial: true) { _, item in
                if item != nil { presentNext() }
            }
            .onDrop(of: [UTType.url, UTType.plainText], isTargeted: $dropTarget) { providers in
                guard let drop = DraftDrop(providers) else { return false }
                do {
                    try queue.read { try await drop.load() }
                    return true
                } catch { return false }
            }
            .overlay {
                if dropTarget {
                    Label(L("Drop to review in Vey"), systemImage: "arrow.down.doc")
                        .font(.headline).padding(18).background(.regularMaterial, in: Capsule())
                        .allowsHitTesting(false)
                }
            }
            .safeAreaInset(edge: .top) {
                if queue.overflow {
                    HStack {
                        Text(L("Review or discard a waiting item before adding more."))
                        Spacer()
                        Button(L("OK")) { queue.clearOverflow() }
                    }
                    .font(.callout).padding(12).background(.bar)
                } else if ready, phase == .active, queue.owner == nil, let first = queue.items.first,
                    !canPresent || queue.nextID == nil
                {
                    HStack {
                        if queue.nextID == nil { ProgressView().controlSize(.small) }
                        Text(
                            queue.nextID == nil
                                ? L("Reading the shared file…") : L("A shared item is waiting for review."))
                        Spacer()
                        Button(L("Discard")) { queue.discardWaiting(first.id) }
                    }
                    .font(.callout).padding(12).background(.bar)
                }
            }
            .sheet(item: $presented, onDismiss: finishPresentation) { review in
                SharedDraftReview(review: review, session: session) { change in
                    guard canPresent, queue.owner == scene, queue.items.first?.id == review.id,
                        session.intakeBoundary == review.boundary
                    else { return false }
                    session.applyIncoming(change)
                    inserted = true
                    presented = nil
                    return true
                }
            }
            .onDisappear {
                // Return unfinished work to another active scene if this one closes.
                if phase == .background || presented == nil {
                    queue.release(scene)
                    claimed = nil
                }
            }
    }

    private func presentNext() {
        guard canPresent, claimed == nil, presented == nil, let slot = queue.claim(scene) else { return }
        claimed = slot.id
        inserted = false
        let label =
            session.current.privateMode
            ? L("Private chat") : (session.current.title.isEmpty ? L("New chat") : session.current.title)
        presented = DraftPresentation(slot: slot, boundary: session.intakeBoundary, title: label)
    }

    private func finishPresentation() {
        guard let claimed else { return }
        let finished = queue.consume(claimed, by: scene)
        self.claimed = nil
        if finished && inserted {
            showComposer()
            session.keyboardFocus += 1
        }
        inserted = false
        session.handleShortcut()
        presentNext()
    }
}

@MainActor
private struct SharedDraftReview: View {
    let review: DraftPresentation
    let session: Session
    let accept: (DraftChange) -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var edit: String
    @State private var asText: Bool
    @State private var replace = false
    @State private var failure: IntakeIssue?

    init(review: DraftPresentation, session: Session, accept: @escaping (DraftChange) -> Bool) {
        self.review = review
        self.session = session
        self.accept = accept
        if case .ready(let item) = review.slot.value {
            _edit = State(initialValue: item.text)
            _asText = State(initialValue: item.kind == .document && review.boundary.attachment != nil)
        } else {
            _edit = State(initialValue: "")
            _asText = State(initialValue: false)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch review.slot.value {
                case .reading: ProgressView()
                case .error(let issue):
                    ContentUnavailableView(
                        L("Unable to open the shared item"), systemImage: "doc.badge.ellipsis",
                        description: Text(issue.errorDescription ?? ""))
                case .ready(let item): preview(item)
                }
            }
            .navigationTitle(L("Review shared content"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }.accessibilityIdentifier("incoming-cancel")
                }
                if case .ready(let item) = review.slot.value {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Add to draft")) { append(item) }
                            .disabled(phase != .active || change(item) == nil)
                            .accessibilityIdentifier("incoming-accept")
                    }
                }
            }
        }
        .privacySensitive()
        .opacity(phase == .background ? 0 : 1)
        #if os(macOS)
            .frame(minWidth: 470, idealWidth: 570, minHeight: 420, idealHeight: 560)
        #endif
    }

    private func preview(_ item: SharedDraft) -> some View {
        Form {
            Section {
                LabeledContent(L("Conversation"), value: review.title)
                LabeledContent(L("Mode"), value: L(session.mode.name))
                if !review.boundary.draft.isEmpty {
                    Text(L("New text will be appended to your current draft."))
                }
            } footer: {
                Text(L("This preview stays on this device. Adding it does not send a message."))
            }
            Section {
                if !item.name.isEmpty { Text(verbatim: item.name).font(.headline).lineLimit(2) }
                if let bytes = item.image, let image = Platform.image(bytes) {
                    image.resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 280)
                        .accessibilityLabel(L("Preview of the selected image"))
                } else {
                    TextEditor(text: $edit)
                        .autocorrectionDisabled()
                        .font(item.kind == .link ? .body.monospaced() : .body)
                        .frame(minHeight: 146, idealHeight: 218)
                        .accessibilityLabel(L("Shared text"))
                        .accessibilityIdentifier("incoming-text")
                }
                if item.kind == .document {
                    Toggle(L("Append as text instead of attaching"), isOn: $asText)
                }
            } footer: {
                if item.kind == .document {
                    Text(L("Only the extracted text is included. Check for missing pages or formatting."))
                } else if item.kind == .link {
                    Text(L("The link is treated as text. Vey does not open the page."))
                } else if item.kind == .image {
                    Text(L("Vey prepares one still image without the original location metadata."))
                }
            }
            if review.boundary.attachment != nil && item.hasAttachment && !(item.kind == .document && asText) {
                Section {
                    Toggle(L("Replace the current attachment"), isOn: $replace)
                        .accessibilityIdentifier("incoming-replace")
                }
            }
            if let issue = failure ?? problem(item), issue != .replaceRequired {
                Section { Text(issue.errorDescription ?? "").foregroundStyle(.red).font(.callout) }
            }
        }
        .formStyle(.grouped)
    }

    private func proposed(_ item: SharedDraft) throws -> DraftChange {
        try DraftChange.make(
            item: item, edit: edit, asText: asText, replace: replace,
            reviewed: review.boundary, current: session.intakeBoundary,
            available: session.acceptsIntake)
    }

    private func change(_ item: SharedDraft) -> DraftChange? { try? proposed(item) }

    private func problem(_ item: SharedDraft) -> IntakeIssue? {
        do {
            _ = try proposed(item)
            return nil
        } catch let issue as IntakeIssue { return issue } catch { return .invalidFile }
    }

    private func append(_ item: SharedDraft) {
        guard phase == .active, let next = change(item), accept(next) else {
            failure = .changed
            return
        }
    }
}

struct IncomingDraftGuide: View {
    var body: some View {
        Form {
            Section(L("Text and links")) {
                #if os(macOS)
                    Text(L("Select text in an app, open its Services menu and choose Review Selection in Vey."))
                #else
                    Text(L("In Shortcuts, create a shortcut and enable Show in Share Sheet in its details."))
                    Text(
                        L(
                            "For text, pass Shortcut Input to Draft a message. For URLs, use Review a shared link."
                        ))
                #endif
                Text(L("You can also drag one selection or web link into Vey."))
            }
            Section(L("Files and images")) {
                Text(
                    L(
                        "Choose Vey in Open With for a supported file, or pass a file to Review a shared file in Shortcuts."
                    ))
                Text(
                    L(
                        "Use one local file up to 32 MB. Vey can preview text, PDF, Office documents and still images."
                    ))
            }
            Section(L("Review shared content")) {
                Text(
                    L(
                        "Check the destination and the preview, then choose Add to draft. You decide when to send."
                    ))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Receive shared items"))
    }
}

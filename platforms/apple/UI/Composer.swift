import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Composer: View {
    @Environment(Session.self) var app
    @Environment(\.scenePhase) var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showDepth: Bool
    @FocusState.Binding var focus: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var mic = Dictation()
    @State private var insert: DictationInsertion?
    @State private var recordings: DictationReview?
    private struct DictationReview: Identifiable {
        let id = UUID()
        let thread: String
        let epoch: String
        let revision: UInt64
        let original: String
        let clip: VoiceClip?
    }
    @State private var showingFiles = false
    @State private var fileReview: Session.TextReview?
    @State private var pickerSource: Session.NavigationSource?
    @State private var item: PhotosPickerItem?
    @State private var showingPhotos = false
    @State private var researchEditor = false
    @State private var camera = false
    @GestureState private var touching = false
    @State private var hold: DictationHold?
    @State private var finger = DictationFinger()
    @State private var discardPulse: UInt64 = 0
    private var pressing: Bool { hold?.active == true }
    private var usesHold: Bool { app.prefs.voiceGesture == "hold" && !voiceOver }
    private var busy: Bool { mic.recording || mic.transcribing }
    private var canStartHold: Bool {
        usesHold && scene == .active && !busy && !app.running && !app.preparing
            && !app.navigationPending && app.panel == nil
    }
    var theme: ChatTheme { app.prefs.theme }
    var placeholder: String {
        switch app.mode {
        case .chat: L("Message Vey")
        case .research: L("What should we investigate?")
        case .image: L("Describe an image or attach one to edit")
        case .video: L("Describe a video")
        case .speech: L("Enter text to read aloud")
        case .calculate: L("Type an expression, for example 18 × 24")
        case .canvas: L("Describe a page or interactive idea")
        }
    }
    var body: some View {
        let epoch = app.composerEpoch
        let input = Binding(get: { app.composerEpoch == epoch ? app.draft : "" },
                            set: { text in
                                guard epoch == app.composerEpoch, !app.changingChat,
                                    !text.utf8.elementsEqual(app.draft.utf8) else { return }
                                if busy { interruptVoice() }
                                clearShortcut()
                                app.editDraft(text, from: epoch)
                            })
        VStack(spacing: 7) {
            if let clip = mic.recent {
                RecentDictation(clip: clip, issue: mic.recoveryMessage,
                                inspect: { showRecordings(clip) },
                                hide: { if mic.recent?.id == clip.id { clearShortcut() } })
                    .opacity(busy || pressing ? 0 : 1)
                    .accessibilityHidden(busy || pressing || scene != .active)
                    .disabled(busy || pressing || app.running || app.preparing || app.navigationPending)
                    .privacySensitive()
            }
            if app.draftChangedBeforeSend {
                Label(L("Draft changed before sending. Check the text and send again."), systemImage: "pencil")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .accessibilityIdentifier("draft-changed-before-send")
            }
            if app.preparing { ProgressView().controlSize(.small) }
            if let file = app.attachment {
                HStack {
                    if let data = file.image, let image = Platform.image(data) {
                        image.resizable().scaledToFill().frame(width: 46, height: 46).clipShape(
                            RoundedRectangle(cornerRadius: 11))
                        Text(verbatim: file.name).font(.callout).lineLimit(1)
                    } else {
                        Button {
                            guard file.id == app.attachment?.id, !busy, !pressing else { return }
                            focus = false
                            fileReview = app.reviewAttachment()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: file.original == nil ? "doc.text" : "text.quote")
                                Text(verbatim: file.name + (file.original == nil ? "" : " · " + file.characterLabel))
                                    .font(.callout).lineLimit(1)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(file.text?.isEmpty != false || app.running || app.preparing || busy || pressing)
                        .accessibilityLabel(L("Review attachment") + " · " + file.name)
                        .accessibilityIdentifier("review-attachment")
                    }
                    Spacer()
                    IconButton(icon: "xmark.circle.fill", label: "Remove", size: 30) { app.attachment = nil }
                }.padding(.horizontal, 10).padding(.top, 4)
            }
            if app.mode != .chat {
                HStack {
                    Button {
                        app.mode = .chat
                    } label: {
                        HStack {
                            Label(L(app.mode.name), systemImage: app.mode.icon);
                            Image(systemName: "xmark").font(.caption2)
                        }
                    }.buttonStyle(.plain).font(.callout.weight(.medium)).foregroundStyle(theme.actionColor)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(
                            theme.actionColor.opacity(0.1), in: Capsule())
                    Spacer()
                    if app.mode == .research {
                        Button {
                            focus = false
                            researchEditor = true
                        } label: {
                            Label(L("Plan") + " · " + (app.researchPlan.automatic ? L("Auto") : String(app.researchPlan.count)),
                                  systemImage: "list.bullet")
                                .font(.callout.weight(.medium)).lineLimit(1)
                                .padding(.horizontal, 8).frame(minHeight: 36)
                        }
                        .disabled(app.running)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("edit-research-plan")
                    }
                }.padding(.horizontal, 5).padding(.top, 3)
            }
            ZStack(alignment: .leading) {
                TextField(placeholder, text: input, axis: .vertical)
                    .id(epoch)
                    .font(.system(size: Platform.desktop ? 16 : 17))
                    .textFieldStyle(.plain)
                    .focused($focus)
                    .lineLimit(1...8)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 33)
                    .onKeyPress(.return, phases: .down) { press in
                        guard epoch == app.composerEpoch else { return .ignored }
                        guard !busy else { return .handled }
                        if press.modifiers.contains(.command)
                            || (Platform.desktop && app.prefs.enterToSend && !press.modifiers.contains(.shift))
                        {
                            app.submitDraft(); return .handled
                        }
                        return .ignored
                    }
                    .accessibilityIdentifier("composer")
                    .accessibilityAction(named: Text(L("Dismiss keyboard"))) { focus = false }
                    .overlay {
                        // Keep the field focusable even before a tap has opened the keyboard.
                        // While editing text, cursor placement and selection stay native.
                        Color.clear.contentShape(Rectangle())
                            .allowsHitTesting(pressing || (canStartHold && (!focus || app.draft.isEmpty)))
                            .accessibilityHidden(true)
                    }
            }
            .padding(.horizontal, 10).padding(.top, 2).contentShape(Rectangle())
            .simultaneousGesture(trackFinger, including: usesHold ? .all : .subviews)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.38, maximumDistance: DictationHold.slop)
                    .onEnded { recognized in if recognized { startHold() } },
                including: usesHold ? .all : .subviews
            )
            HStack(spacing: 5) {
                options
                if app.hasChatControls {
                    depthButton
                    if app.showToolSummary {
                        Button {
                            focus = false
                            showDepth = false
                            app.panel = .chatTools
                        } label: {
                            ViewThatFits(in: .horizontal) {
                                Label(L("Tools"), systemImage: Panel.chatTools.icon)
                                    .fixedSize().padding(.horizontal, 9)
                                Image(systemName: Panel.chatTools.icon).frame(width: 38)
                            }
                            .font(.system(size: 14, weight: .medium)).frame(height: 38)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(L("Chat tools"))
                        .help(L("Chat tools")).accessibilityIdentifier("compose-tools")
                    }
                }
                Spacer(minLength: 3)
                if mic.recording || mic.transcribing {
                    IconButton(icon: "trash", label: "Discard", size: 38) {
                        hold?.invalidate()
                        mic.cancel()
                    }.foregroundStyle(.red)
                    if mic.recording {
                        sendIcon("checkmark", label: "Finish dictation") { mic.finish() }.disabled(pressing)
                    } else if !mic.preparing {
                        sendIcon("stop.fill", label: "Stop transcription and keep audio") { mic.interrupt() }
                    }
                } else {
                    if !app.running {
                        IconButton(icon: "mic", label: "Dictate", size: 38) {
                            guard hold == nil, !busy else { return }
                            beginVoice()
                        }.accessibilityIdentifier("dictate")
                    }
                    if app.running {
                        sendIcon("stop.fill", label: "Stop") { app.stop() }
                    } else if app.maySend {
                        sendIcon("arrow.up", label: "Send") {
                            guard epoch == app.composerEpoch else { return }
                            focus = false; app.submitDraft()
                        }
                    } else if app.voiceReady && !app.preparing && app.draft.isEmpty && app.attachment == nil {
                        sendIcon("waveform", label: "Voice chat") { app.panel = .live }
                    } else {
                        sendIcon("arrow.up", label: "Send") {}.disabled(true).opacity(0.35)
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .chatSurface(theme, radius: max(18, theme.radius + 5))
        .overlay {
            RoundedRectangle(cornerRadius: max(18, theme.radius + 5), style: .continuous)
                .strokeBorder(theme.actionColor.opacity(focus ? 0.20 : 0), lineWidth: 1)
                .allowsHitTesting(false)
                .animation(reduceMotion || theme.reduceMotion ? nil : .easeOut(duration: 0.16), value: focus)
        }
        .shadow(color: .black.opacity(0.07), radius: 17, y: 5)
        .anchorPreference(key: DictationOverlay.self, value: .bounds) { bounds in
            busy ? DictationOverlay.Presentation(
                bounds: bounds, mic: mic, finger: pressing ? finger : nil, discard: hold?.discard == true
            ) : nil
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: mic.startedPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: mic.stoppedPulse)
        .sensoryFeedback(.selection, trigger: discardPulse)
        .onChange(of: touching) { _, down in
            // System cancellation can reset GestureState without sending onEnded.
            guard !down, let id = hold?.id else { return }
            Task { @MainActor in
                await Task.yield()
                guard !touching, hold?.id == id else { return }
                interruptHold()
                hold = nil
            }
        }
        .onChange(of: busy) { _, active in if !active { hold?.invalidate() } }
        .onChange(of: usesHold) { _, enabled in if !enabled { interruptHold() } }
        .onChange(of: app.keyboardFocus) { _, _ in if !pressing { focus = true } }
        .onChange(of: app.current.id) { _, _ in
            interruptVoice()
            clearShortcut()
            recordings = nil
        }
        .onChange(of: app.current.privateMode) { _, _ in
            interruptVoice()
            clearShortcut()
            recordings = nil
        }
        .onChange(of: app.voiceBoundary.revision) { _, _ in interruptVoice() }
        .onChange(of: mic.recent?.id) { _, _ in
            if mic.recent != nil && mic.recoveryText.isEmpty { insert = nil }
        }
        .sheet(item: $recordings) { review in
            RecordingHistory(clip: review.clip, onUse: { clip, words in
                use(words, from: clip, review: review)
            }, onDelete: { clip in
                if mic.recent?.id == clip.id { clearShortcut() }
            }, preview: review.clip?.id == mic.recent?.id && review.clip != nil ? mic.unconfirmed : "")
        }
        .sheet(item: $fileReview) { review in
            AttachmentReviewSheet(review: review)
        }
        .sheet(isPresented: $researchEditor) {
            ResearchEditor(plan: app.researchPlan, thread: app.current.id)
        }
        .onChange(of: scene) { _, phase in
            if phase == .background {
                interruptVoice()
            } else if phase != .active {
                interruptHold()
            }
        }
        .onChange(of: mic.failure) { _, text in if let text { app.error = text; mic.failure = nil } }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result, let origin = pickerSource {
                Task {
                    guard app.acceptsAttachment(from: origin) else { return }
                    await app.attach(url)
                }
            }
        }
        .photosPicker(isPresented: $showingPhotos, selection: $item, matching: .images)
        .onChange(of: item) { _, photo in
            guard let photo else { return }
            guard let origin = pickerSource, app.acceptsAttachment(from: origin) else {
                item = nil
                return
            }
            app.preparing = true
            Task {
                defer {
                    if app.fileTicket == origin.fileTicket { app.preparing = false }
                    if pickerSource == origin, item == photo { item = nil }
                }
                if let data = try? await photo.loadTransferable(type: Data.self),
                    app.acceptsAttachment(from: origin) {
                    app.attachImage(data)
                }
            }
        }
        #if os(iOS)
            .fullScreenCover(isPresented: $camera) {
                CameraCapture { data in
                    camera = false
                    if let data, let origin = pickerSource, app.acceptsAttachment(from: origin) {
                        app.attachImage(data)
                    }
                }.ignoresSafeArea()
            }
        #endif
        .onDisappear { interruptVoice() }
    }

    private var holdOwner: DictationHold.Owner {
        .init(thread: app.current.id, epoch: app.composerEpoch, revision: app.voiceBoundary.revision)
    }
    private var trackFinger: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { value in
                if hold == nil {
                    guard canStartHold else { return }
                    hold = DictationHold(owner: holdOwner, origin: value.startLocation)
                }
                guard var press = hold else { return }
                if press.move(to: value.location) { discardPulse &+= 1 }
                if press != hold { hold = press }
                if press.active { finger.y = value.location.y }
            }
            .onEnded { value in
                guard let press = hold else { return }
                hold = nil
                let valid = usesHold && scene == .active && press.owner == holdOwner && !app.navigationPending
                switch press.release(at: value.location, valid: valid, preparing: mic.preparing) {
                case .tap:
                    if !focus && !busy { focus = true }
                case .discard: mic.cancel()
                case .finish: if mic.recording { mic.finish() }
                case .interrupt: mic.interrupt()
                case .ignore: break
                }
            }
    }

    private func startHold() {
        guard touching, canStartHold, var press = hold, press.activate(for: holdOwner) else { return }
        hold = press
        finger.y = press.origin.y
        beginVoice()
        if busy && app.prefs.lowerKeyboardOnHold && focus {
            // SwiftUI follows the keyboard's own animation. Never refocus on release.
            focus = false
        }
    }

    private func interruptHold() {
        let active = pressing
        hold?.invalidate()
        if active { mic.interrupt() }
    }

    private func interruptVoice() {
        hold?.invalidate()
        mic.interrupt()
    }
    private func beginVoice() {
        let thread = app.current.id
        let revision = app.voiceBoundary.revision
        let onDevice = app.localChatOnly || app.current.privateMode
        let previousDraft = app.draft
        let epoch = app.composerEpoch
        mic.begin(
            prefs: app.chatPreferences, waitForRelease: pressing, localOnly: onDevice,
            boundary: app.voiceBoundary, library: .shared, temporary: app.current.privateMode,
            streamNova: !onDevice && app.prefs.streamsNovaDictation
        ) { text in
            guard thread == app.current.id, revision == app.voiceBoundary.revision,
                epoch == app.composerEpoch, previousDraft.utf8.elementsEqual(app.draft.utf8),
                onDevice == (app.localChatOnly || app.current.privateMode),
                let edit = DictationInsertion.proposal(text: text, draft: app.draft, previous: nil, replace: false)
            else { return }
            insert = edit
            app.draft = edit.after
        }
    }

    private func clearShortcut() {
        mic.dismissRecovery()
        insert = nil
    }

    private func showRecordings(_ clip: VoiceClip?) {
        guard !busy && !pressing && !app.navigationPending && !app.preparing && !app.running,
            (clip?.temporary ?? false) == app.current.privateMode else { return }
        focus = false
        recordings = DictationReview(thread: app.current.id, epoch: app.composerEpoch,
                                     revision: app.voiceBoundary.revision, original: app.draft, clip: clip)
    }

    private func use(_ words: String, from clip: VoiceClip, review: DictationReview) -> Bool {
        guard review.id == recordings?.id, app.current.id == review.thread, app.composerEpoch == review.epoch,
            app.voiceBoundary.revision == review.revision, !busy && !pressing && !app.navigationPending,
            !app.running && !app.preparing && app.current.privateMode == clip.temporary,
            (review.clip == nil || review.clip == clip), review.original.utf8.elementsEqual(app.draft.utf8)
        else { return false }
        let current = mic.recent?.id == clip.id
        let replacement = current && mic.insertionOwner == clip.id
        guard let edit = DictationInsertion.proposal(
            text: words, draft: app.draft, previous: insert, replace: replacement && insert != nil)
        else { return false }
        if current {
            insert = edit
            mic.acceptRetry(edit.words, for: clip)
        } else { clearShortcut() }
        app.draft = edit.after
        return true
    }
    private func sendIcon(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: icon == "stop.fill" ? 14 : 18, weight: .semibold)).frame(
                width: 38, height: 38)
        }.buttonStyle(PrimaryCircle(reduce: reduceMotion || theme.reduceMotion)).accessibilityLabel(L(label)).help(L(label)).accessibilityIdentifier(
            "send-" + label)
    }
    private var canAttachPhoto: Bool {
        app.mode == .image && app.offersShortcut(.image)
            || app.hasChatControls && app.selected?.isLocalConnector != true && app.selected?.provider != "deepseek"
    }
    private var depthButton: some View {
        let label = L(["Auto", "Low", "Medium", "High", "Max"][min(max(0, app.prefs.depth), 4)])
        let sustained = app.prefs.longTokenLimit > 0 && !app.localChatOnly
        let symbol = sustained ? "timer" : "slider.horizontal.3"
        return Button {
            showDepth.toggle()
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                    Text(label)
                }.fixedSize().padding(.horizontal, 10)
                Image(systemName: symbol).frame(width: 38)
            }.font(.system(size: 14, weight: .medium)).frame(height: 34)
                .foregroundStyle(sustained ? theme.actionColor : Color.primary)
                .background(
                    showDepth || sustained ? theme.actionColor.opacity(0.12) : Color.primary.opacity(0.045),
                    in: Capsule())
                .frame(height: 38).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(L("Thinking depth"))
        .accessibilityValue(sustained ? label + " · " + L("Sustained thinking") + " · " + app.prefs.sustainedLabel : label)
        .help(L("Thinking depth")).accessibilityIdentifier("compose-depth")
    }
    private func openPicker(_ selection: Binding<Bool>) {
        guard !app.preparing, !app.navigationPending else { return }
        let ticket = uuid()
        app.fileTicket = ticket
        pickerSource = app.navigationSource
        selection.wrappedValue = true
    }
    private var options: some View {
        Menu {
            if !app.current.privateMode {
                Button(L("Dictation recordings"), systemImage: "waveform") { showRecordings(nil) }
                    .disabled(busy || pressing || app.running || app.preparing)
                    .accessibilityIdentifier("compose-recordings")
            }
            Button(L("Attach a file"), systemImage: "paperclip") { openPicker($showingFiles) }
            if canAttachPhoto {
                Button(L("Photo library"), systemImage: "photo") { openPicker($showingPhotos) }
            }
            #if os(iOS)
                if canAttachPhoto && UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(L("Take a photo"), systemImage: "camera") { openPicker($camera) }
                }
            #endif
            Divider()
            if app.voiceReady {
                Button(L(app.chatPreferences.actionService(.duplex) != nil ? "Live voice" : "Voice turns"),
                       systemImage: "waveform") {
                    focus = false
                    app.panel = .live
                }
                .disabled(app.running || app.preparing || mic.preparing || mic.recording || mic.transcribing || pressing)
                .accessibilityIdentifier("compose-live")
            }
            ForEach(Composition.allCases.filter { $0 != .chat && app.offersShortcut($0) }) { mode in
                Button(L(mode.name), systemImage: mode.icon) {
                    app.mode = mode; focus = true
                }.accessibilityIdentifier("compose-" + mode.rawValue)
            }
            Divider()
            if app.chatPreferences.ordered(.chat).filter(app.prefs.configured).count > 1 {
                Button(L("Compare models"), systemImage: "square.split.2x1") { app.panel = .compare }
            }
            Button(L("Tools and plugins"), systemImage: "puzzlepiece.extension") { app.panel = .plugins }
        } label: {
            Image(systemName: "plus").font(.system(size: 19, weight: .medium))
                .frame(width: 36, height: 36).background(.primary.opacity(0.055), in: Circle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).tint(theme.actionColor).fixedSize().accessibilityLabel(
            L("Add or choose a tool")
        ).accessibilityIdentifier("compose-options")
    }
}
private struct PrimaryCircle: ButtonStyle {
    let reduce: Bool
    @Environment(\.colorScheme) var scheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(scheme == .dark ? Color.black : .white)
            .background(scheme == .dark ? Color.white : Color.black, in: Circle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(!reduce && configuration.isPressed ? 0.93 : 1.0)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
extension Session {
    func attachImage(_ data: Data) {
        do {
            let value = try MediaBytes.prepareImage(data)
            attachment = Attachment(name: L("Image"), image: value.bytes, mime: value.mime)
        } catch { fail(error) }
    }
    func attach(_ url: URL) async {
        guard !SharedDraft.isDeviceTransfer(url.lastPathComponent) else {
            error = IntakeIssue.deviceTransfer.errorDescription
            return
        }
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        let ticket = uuid()
        fileTicket = ticket; preparing = true
        let origin = navigationSource
        defer { if fileTicket == ticket { preparing = false } }
        do {
            if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 32 * 1024 * 1024 else { throw NetworkFault.tooLarge }
                attachImage(try Data(contentsOf: url, options: .mappedIfSafe))
            } else {
                let text = try await DocumentReader.read(url)
                guard acceptsAttachment(from: origin) else { return }
                attachment = Attachment(name: url.lastPathComponent, text: text)
            }
        } catch { if acceptsAttachment(from: origin) { fail(error) } }
    }
}
#if os(iOS)
    struct CameraCapture: UIViewControllerRepresentable {
        let completion: (Data?) -> Void
        func makeCoordinator() -> Handler { Handler(completion) }
        func makeUIViewController(context: Context) -> UIImagePickerController {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = context.coordinator
            return picker
        }
        func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
        final class Handler: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let completion: (Data?) -> Void
            init(_ completion: @escaping (Data?) -> Void) { self.completion = completion }
            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
            func imagePickerController(
                _ picker: UIImagePickerController,
                didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
            ) {
                completion((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.86))
            }
        }
    }
#endif

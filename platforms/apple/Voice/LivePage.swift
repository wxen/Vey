// SPDX-License-Identifier: MIT
import AVFoundation
import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private extension LiveSetupIssue {
    var message: String {
        switch self {
        case .depletedPrepay:
            return L("The Gemini project has run out of prepaid credits. Check billing or select another account.")
        case .rateLimited:
            return L("The selected voice service is rate limited. Try later or choose a different service.")
        }
    }
}

private struct LivePhotoImport: Transferable {
    let jpeg: Data
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            try await LivePhotoImport(jpeg: LiveImages.shared.photo(file: file.file))
        }
        DataRepresentation(importedContentType: .image) { bytes in
            try await LivePhotoImport(jpeg: LiveImages.shared.photo(bytes))
        }
    }
}

private struct LivePhoto: Identifiable {
    let id = UUID()
    let ticket: LiveImageTicket
    let jpeg: Data
    let preview: CGImage
    let title: String
    let host: String
}

private struct LivePhotoReview: View {
    let photo: LivePhoto
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(decorative: photo.preview, scale: 1)
                    .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16)).privacySensitive()
                    .accessibilityLabel(L("Preview of the selected image"))
                VStack(spacing: 6) {
                    Label(photo.title, systemImage: "waveform").font(.headline)
                    Text(photo.host).font(.caption).foregroundStyle(.secondary)
                    Text(L("Only this image will be shared. Check for private details before sending."))
                        .font(.callout).multilineTextAlignment(.center)
                    Label(L("The microphone is still active."), systemImage: "mic.fill")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button(L("Share once"), systemImage: "paperplane.fill", action: confirm)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .accessibilityIdentifier("live-confirm-frame")
            }
            .padding(20)
            .navigationTitle(L("Review image"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
        }
        #if os(macOS)
            .frame(minWidth: 440, idealWidth: 590, minHeight: 450, idealHeight: 610)
        #endif
    }
}

@MainActor
private final class NativeJobs {
    var opening: Task<Void, Never>?
    var image: Task<Void, Never>?
    func cancel() {
        opening?.cancel()
        opening = nil
        image?.cancel()
        image = nil
    }
}

@MainActor
struct LivePage: View {
    @Environment(Session.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scene
    @Environment(\.dismiss) private var dismiss
    private enum VoiceMode: Hashable { case native, turns }
    @State private var mode = VoiceMode.native
    @State private var choseInitialMode = false
    @State private var turns = VoiceTurns()
    @StateObject private var call = LiveCall()
    @State private var jobs = NativeJobs()
    @State private var ownerRevision: UInt64?
    @State private var selectedID = ""
    @State private var transcriptOwner: String?
    @State private var active: Service?
    @State private var started: Date?
    @State private var error: String?
    @State private var notice: String?
    @State private var choosing = false
    @State private var photo: PhotosPickerItem?
    @State private var photoTicket: LiveImageTicket?
    @State private var preview: LivePhoto?
    @State private var imageBusy = false
    #if os(iOS)
        @State private var camera: LiveImageTicket?
        @State private var captured: CameraImage?
    #else
        @StateObject private var screen = LiveWindowPicker()
    #endif

    private var localOnly: Bool { app.localChatOnly || app.selected?.isLocalChat == true }
    private var currentScope: Bool {
        !localOnly && transcriptOwner == app.current.id && ownerRevision == app.voiceBoundary.revision
    }
    private var nativeTranscript: String { currentScope ? call.transcript : "" }
    private var live: Bool { call.status == "active" }
    private var starting: Bool { call.status == "connecting" }
    private var services: [Service] {
        localOnly ? [] : app.chatPreferences.ordered(.duplex).filter(app.prefs.configured)
    }
    private var destination: Service? {
        if live || starting { return active }
        return services.first(where: { $0.id == selectedID }) ?? services.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if !localOnly && !live && !starting && !turns.active {
                Picker(L("Call mode"), selection: $mode) {
                    Text(L("Live model")).tag(VoiceMode.native)
                    Text(L("Voice turns")).tag(VoiceMode.turns)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .accessibilityIdentifier("voice-mode")
            }
            if !localOnly && mode == .native { liveSurface } else { VoiceTurnsView(call: turns) }
        }
        .onAppear {
            guard !choseInitialMode else { return }
            choseInitialMode = true
            if services.isEmpty, let selected = app.selected, app.prefs.configured(selected) { mode = .turns }
        }
        .onChange(of: mode) { _, _ in end() }
        .onChange(of: app.current.id) { _, _ in revoke() }
        .onChange(of: localOnly) { _, _ in revoke() }
        .onChange(of: app.voiceBoundary.revision) { _, _ in revoke() }
        .onChange(of: scene) { _, phase in if phase == .background { end() } }
    }

    private var liveSurface: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: live && !reduce)
                        .font(.system(size: 54, weight: .medium)).frame(width: 130, height: 130)
                        .foregroundStyle(live ? app.prefs.theme.actionColor : .primary)
                        .chatSurface(app.prefs.theme, radius: 72)
                        .accessibilityHidden(true)
                    if services.isEmpty {
                        Text(L("Connect a live model to talk.")).font(.headline)
                        Destination(.services)
                        Button(L("Use voice turns with a chat model")) { mode = .turns }
                            .buttonStyle(.bordered)
                    } else {
                        identity
                        if let error { Text(error).foregroundStyle(.red).font(.callout) }
                        if !nativeTranscript.isEmpty {
                            ScrollView {
                                Text(nativeTranscript).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .multilineTextAlignment(.leading).privacySensitive()
                            }
                            .defaultScrollAnchor(.bottom)
                            .frame(maxHeight: 176)
                        }
                        if live, let ticket = call.imageTicket { sharing(ticket) }
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 550)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center)
            if !services.isEmpty { controls }
        }
        .padding(.vertical, 18)
        .onChange(of: services.map(\.id), initial: true) { _, ids in
            if let active, live || starting, !ids.contains(active.id) { end() }
            if !ids.contains(selectedID) { selectedID = ids.first ?? "" }
        }
        .onChange(of: call.imageTicket) { old, new in
            if old != nil && old != new { clearImage() }
        }
        .onDisappear {
            #if os(iOS)
                if camera != nil || preview != nil || choosing { return }
            #endif
            end()
        }
        .photosPicker(isPresented: $choosing, selection: $photo, matching: .images)
        .onChange(of: photo) { _, value in
            guard let value, let ticket = photoTicket else { return }
            photo = nil
            photoTicket = nil
            prepare(ticket) {
                guard let image = try await value.loadTransferable(type: LivePhotoImport.self) else {
                    throw VeyFault.invalidFile
                }
                try Task.checkCancellation()
                return image.jpeg
            }
        }
        .sheet(item: $preview) { image in
            LivePhotoReview(photo: image) { send(image) }
        }
        #if os(iOS)
            .fullScreenCover(item: $camera, onDismiss: finishCamera) { ticket in
                LiveCamera(ticket: ticket) { result in
                    captured = result
                    camera = nil
                }.ignoresSafeArea()
            }
        #endif
    }

    private var identity: some View {
        VStack(spacing: 7) {
            if services.count > 1 && !live && !starting {
                Picker(L("Live voice"), selection: $selectedID) {
                    ForEach(services) { service in Text(service.title).tag(service.id) }
                }.labelsHidden().pickerStyle(.menu)
            } else {
                Text(destination?.title ?? "").font(.headline)
            }
            if let value = destination, let host = URL(string: value.baseURL)?.host {
                Text(host).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if starting { ProgressView().controlSize(.small) }
                Text(
                    L(
                        live
                            ? "Listening…"
                            : starting
                                ? "Connecting…"
                                : call.status == "failed" ? "Connection ended" : "Ready when you are."))
                if live, let started { Text(started, style: .timer).monospacedDigit().fixedSize() }
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private var controls: some View {
        VStack(spacing: 13) {
            Text(
                L(
                    "Voice audio goes to the selected live service. The microphone is active only during this call."
                )
            )
            .foregroundStyle(.secondary).font(.caption).multilineTextAlignment(.center).frame(maxWidth: 420)
            if !live, !starting, app.prefs.autoFallback, services.count > 1 {
                let hosts = services.filter { $0.id != destination?.id }
                    .compactMap { URL(string: $0.baseURL)?.host }
                if !hosts.isEmpty {
                    Text(
                        L("Backup voice services can receive microphone audio and may charge for connection.")
                            + " " + hosts.joined(separator: " · ")
                    )
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            if !live, !starting, !nativeTranscript.isEmpty {
                Button(L("Use transcript")) {
                    guard currentScope, !nativeTranscript.isEmpty else { return }
                    app.draft += (app.draft.isEmpty ? "" : "\n\n") + nativeTranscript
                    dismiss()
                }
            }
            Button {
                if starting || live { end() } else { start() }
            } label: {
                Label(
                    L(starting || live ? "End call" : "Start call"),
                    systemImage: starting || live ? "phone.down.fill" : "phone.fill"
                )
                .frame(minWidth: 132)
            }
            .controlSize(.large).buttonStyle(.borderedProminent)
            .tint(starting || live ? .red : app.prefs.theme.actionColor)
            .accessibilityIdentifier("live-call-toggle")
        }
        .padding(.horizontal, 18)
    }

    private func sharing(_ ticket: LiveImageTicket) -> some View {
        VStack(spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack { imageButtons(ticket) }
                VStack { imageButtons(ticket) }
            }
            .buttonStyle(.bordered)
            .font(.callout)
            .disabled(imageBusy || preview != nil)
            if imageBusy { ProgressView().controlSize(.small) }
            Text(notice ?? L("You can review one still image before sharing it."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func imageButtons(_ ticket: LiveImageTicket) -> some View {
        Button(L("Share image"), systemImage: "photo") {
            guard currentScope, ticket == call.imageTicket else { return }
            photoTicket = ticket
            choosing = true
        }
        .accessibilityIdentifier("live-choose-image")
        #if os(iOS)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(L("Take a photo"), systemImage: "camera") { requestCamera(ticket) }
            }
        #else
            Button(L("Choose a window or display"), systemImage: "macwindow") { chooseScreen(ticket) }
                .accessibilityIdentifier("live-choose-window")
        #endif
    }

    private func start() {
        guard !localOnly else { revoke(); return }
        jobs.cancel()
        let boundary = app.voiceBoundary
        let revision = boundary.revision
        boundary.observe(jobs) { $0.cancel() }
        boundary.observe(call) { $0.revoke() }
        error = nil
        notice = nil
        started = nil
        let settings = app.chatPreferences
        let owner = app.current.id
        let needsReview = app.current.privateMode || settings.confirmEveryTime
        let routes = settings.ordered(.duplex, preferred: selectedID).filter(settings.configured)
        jobs.opening = Task {
            guard !Task.isCancelled, !localOnly, revision == boundary.revision, owner == app.current.id else {
                return
            }
            VoiceReader.shared.stop()
            var recovery = LiveSetupRecovery()
            for (index, service) in routes.enumerated() {
                guard !Task.isCancelled, !localOnly, revision == boundary.revision, owner == app.current.id,
                    app.prefs.services == settings.services,
                    app.prefs.proxies == settings.proxies, app.prefs.autoFallback == settings.autoFallback,
                    needsReview == (app.current.privateMode || app.prefs.confirmEveryTime)
                else { return }
                var attempted: ServiceRoute?
                do {
                    let route = try settings.route(service)
                    guard !route.apiKey.isEmpty else { throw NetworkFault.missingKey }
                    switch recovery.decision(
                        route, backup: index > 0, enabled: settings.autoFallback, review: needsReview
                    ) {
                    case .skip: continue
                    case .stop:
                        self.error = recovery.lastIssue?.message
                        return
                    case .review:
                        selectedID = service.id
                        let review = L("Review the selected backup service, then choose Start call to connect.")
                        self.error = [recovery.lastIssue?.message, review].compactMap { $0 }.joined(separator: "\n")
                        return
                    case .connect: break
                    }
                    attempted = route
                    active = service
                    transcriptOwner = owner
                    ownerRevision = revision
                    guard currentScope else { return }
                    try await call.start(route: route)
                    if !Task.isCancelled && currentScope { started = .now }
                    return
                } catch {
                    guard !Task.isCancelled, !localOnly, revision == boundary.revision,
                        !(error is CancellationError)
                    else { return }
                    if error as? VeyFault == .permission {
                        self.error = L("Allow microphone access in system settings to start a call.")
                        return
                    }
                    if let issue = error as? LiveSetupIssue, let attempted {
                        recovery.record(issue, route: attempted)
                        guard settings.autoFallback else {
                            self.error = issue.message
                            return
                        }
                        continue
                    }
                    guard settings.autoFallback && index + 1 < routes.count && LiveSetupRecovery.transient(error)
                    else {
                        self.error = describe(error)
                        return
                    }
                }
            }
            if !Task.isCancelled { self.error = recovery.lastIssue?.message }
        }
    }

    private func revoke() {
        transcriptOwner = nil
        ownerRevision = nil
        active = nil
        error = nil
        end()
        call.revoke()
    }

    private func end() {
        turns.end()
        app.voiceBoundary.remove(jobs)
        app.voiceBoundary.remove(call)
        jobs.cancel()
        clearImage()
        call.stop()
        started = nil
    }

    private func clearImage() {
        jobs.image?.cancel()
        jobs.image = nil
        preview = nil
        notice = nil
        choosing = false
        photo = nil
        photoTicket = nil
        imageBusy = false
        #if os(iOS)
            camera = nil
            captured = nil
        #else
            screen.cancel()
        #endif
    }

    private func prepare(_ ticket: LiveImageTicket, load: @escaping @Sendable () async throws -> Data) {
        guard currentScope, ticket == call.imageTicket, let active, active.id == ticket.serviceID else { return }
        jobs.image?.cancel()
        error = nil
        notice = nil
        imageBusy = true
        jobs.image = Task {
            defer { if !Task.isCancelled && ticket == call.imageTicket { imageBusy = false } }
            do {
                let jpeg = try await load()
                try Task.checkCancellation()
                let image = try await LiveImages.shared.preview(jpeg)
                guard !Task.isCancelled, ticket == call.imageTicket else { return }
                preview = LivePhoto(
                    ticket: ticket, jpeg: jpeg, preview: image,
                    title: active.title, host: URL(string: active.baseURL)?.host ?? "")
            } catch {
                if !Task.isCancelled && ticket == call.imageTicket { self.error = describe(error) }
            }
        }
    }

    private func send(_ image: LivePhoto) {
        guard currentScope, !imageBusy, preview?.id == image.id, image.ticket == call.imageTicket else { return }
        preview = nil
        imageBusy = true
        jobs.image = Task {
            defer { if !Task.isCancelled && image.ticket == call.imageTicket { imageBusy = false } }
            do {
                guard !Task.isCancelled, currentScope else { return }
                try await call.sendJPEG(image.jpeg, ticket: image.ticket)
                if image.ticket == call.imageTicket { notice = L("One image shared with this call.") }
            } catch {
                if !Task.isCancelled && image.ticket == call.imageTicket { self.error = describe(error) }
            }
        }
    }

    #if os(iOS)
        private func requestCamera(_ ticket: LiveImageTicket) {
            guard currentScope, ticket == call.imageTicket else { return }
            imageBusy = true
            jobs.image = Task {
                guard !Task.isCancelled, currentScope else { return }
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard !Task.isCancelled, call.imageTicket == ticket else { return }
                imageBusy = false
                if granted {
                    camera = ticket
                } else {
                    error = L("Allow camera access in system settings to take a photo.")
                }
            }
        }

        private func finishCamera() {
            guard let value = captured else { return }
            captured = nil
            prepare(value.ticket) {
                try await LiveImages.shared.camera(value.image, orientation: value.orientation)
            }
        }
    #else
        private func chooseScreen(_ ticket: LiveImageTicket) {
            guard currentScope, ticket == call.imageTicket else { return }
            imageBusy = true
            notice = nil
            error = nil
            screen.choose { result in
                guard ticket == call.imageTicket else { return }
                imageBusy = false
                switch result {
                case .success(let bytes): prepare(ticket) { bytes }
                case .failure(let failure):
                    if !(failure is CancellationError) {
                        error = L("Could not capture the selected window or display.")
                    }
                }
            }
        }
    #endif
}

#if os(iOS)
    private struct CameraImage: Sendable {
        let ticket: LiveImageTicket
        let image: CGImage
        let orientation: CGImagePropertyOrientation
    }

    private struct LiveCamera: UIViewControllerRepresentable {
        let ticket: LiveImageTicket
        let completion: (CameraImage?) -> Void
        func makeCoordinator() -> Coordinator { Coordinator(ticket, completion) }
        func makeUIViewController(context: Context) -> UIImagePickerController {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.mediaTypes = [UTType.image.identifier]
            picker.cameraCaptureMode = .photo
            picker.delegate = context.coordinator
            return picker
        }
        func updateUIViewController(_ view: UIImagePickerController, context: Context) {}
        final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let ticket: LiveImageTicket
            let relay: (CameraImage?) -> Void
            init(_ ticket: LiveImageTicket, _ relay: @escaping (CameraImage?) -> Void) {
                self.ticket = ticket
                self.relay = relay
            }
            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { relay(nil) }
            func imagePickerController(
                _ picker: UIImagePickerController,
                didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
            ) {
                guard let source = info[.originalImage] as? UIImage, let image = source.cgImage else {
                    relay(nil)
                    return
                }
                let orientation: CGImagePropertyOrientation
                switch source.imageOrientation {
                case .up: orientation = .up
                case .upMirrored: orientation = .upMirrored
                case .down: orientation = .down
                case .downMirrored: orientation = .downMirrored
                case .left: orientation = .left
                case .leftMirrored: orientation = .leftMirrored
                case .right: orientation = .right
                case .rightMirrored: orientation = .rightMirrored
                @unknown default: orientation = .up
                }
                relay(CameraImage(ticket: ticket, image: image, orientation: orientation))
            }
        }
    }
#endif

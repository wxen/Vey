import SwiftUI
import AppIntents

@main struct VeyApp: App {
    #if os(macOS)
        @NSApplicationDelegateAdaptor(VeySelectionService.self) private var selectionService
    #endif
    @State private var session = Session()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        #if os(macOS)
            Window("Vey", id: "vey.main") {
                root.frame(minWidth: 730, minHeight: 510)
            }
            .defaultSize(width: 1130, height: 785)
            .windowStyle(.hiddenTitleBar)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button(L("New chat")) { session.fresh() }.keyboardShortcut("n")
                        .disabled(!session.canNavigate)
                    Button(L("Private chat")) { session.fresh(privateMode: true) }.keyboardShortcut(
                        "n", modifiers: [.command, .shift]).disabled(!session.canNavigate)
                }
                CommandGroup(replacing: .appSettings) {
                    Button(L("Settings")) { if session.canNavigate { session.panel = .settings } }.keyboardShortcut(",")
                }
                CommandMenu(L("Chat")) {
                    Button(L("Search chats")) { if session.canNavigate { session.panel = .library } }.keyboardShortcut("f")
                    Button(L("Services")) { if session.canNavigate { session.panel = .services } }.keyboardShortcut(
                        "m", modifiers: [.command, .shift])
                    Button(L("Stop")) { session.stop() }.keyboardShortcut(".", modifiers: .command).disabled(
                        !session.running)
                    Button(L("Export")) { if session.canNavigate { session.panel = .export } }.keyboardShortcut(
                        "e", modifiers: [.command, .shift]
                    ).disabled(session.messages.isEmpty)
                }
            }
        #else
            WindowGroup { root }
        #endif
    }
    private var root: some View {
        Workspace()
            .modifier(DictationMaintenance(minutes: session.prefs.dictationRetentionMinutes))
            .environment(session)
            .environment(\.locale, Locale(identifier: Language.code == "zh" ? "zh-Hans" : Language.code))
            .preferredColorScheme(session.prefs.theme.colorScheme)
            .tint(session.prefs.theme.actionColor)
            .onChange(of: phase) { _, value in
                if value != .active { session.flush() }
                if value == .background { NearbyHub.shared.stop() }
                if value == .active { session.handleShortcut() }
            }
            .onOpenURL { url in
                if url.isFileURL, url.pathExtension.lowercased() == "veytransfer" {
                    guard session.canNavigate, !session.running, !session.preparing,
                        session.delivery == nil, session.decision == nil,
                        DraftInbox.shared.owner == nil, let selected = try? PortableAccess(url)
                    else {
                        session.error = L(
                            "Open this file in Settings → Encrypted transfer when the current task ends.")
                        return
                    }
                    session.incomingTransfer = selected
                    session.panel = .transfer
                    return
                }
                if url.isFileURL {
                    DraftInbox.shared.openFile(url)
                    return
                }
                guard let action = VeyWidgetAction(url: url), session.canNavigate else { return }
                switch action {
                case .open: break
                case .new: session.fresh()
                case .voice:
                    if session.panel == nil && !session.running { session.panel = .live }
                case .search:
                    session.panel = .library
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .veyAction)) { _ in session.handleShortcut() }
    }
}

extension Notification.Name { static let veyAction = Notification.Name("VeyAction") }
extension Session {
    func handleShortcut() {
        let inbox = DraftInbox.shared
        let defaults = UserDefaults.standard
        guard canNavigate else {
            // A navigation shortcut that arrived during another review cannot be
            // replayed later against a different draft or an unreviewed destination.
            if defaults.string(forKey: "vey.compose") == nil {
                defaults.removeObject(forKey: "vey.action")
            }
            return
        }
        // One-time recovery for the previous app-local handoff. No new shortcut
        // writes shared content to preferences. Keep a legacy value if the queue is full.
        if let old = defaults.string(forKey: "vey.compose"), !old.isEmpty {
            do {
                try inbox.receiveText(old)
                defaults.removeObject(forKey: "vey.compose")
                if defaults.string(forKey: "vey.action") == "draft" {
                    defaults.removeObject(forKey: "vey.action")
                }
            } catch { return }
        }
        guard let action = defaults.string(forKey: "vey.action") else { return }
        defaults.removeObject(forKey: "vey.action")
        if action == "search" { panel = .library; return }
        if action == "voice" { if !running && !preparing { panel = .live }; return }
        if action == "draft" { fresh(privateMode: current.privateMode) }
    }
}
struct DraftIntent: AppIntent {
    static let title: LocalizedStringResource = "Draft a message"
    static let openAppWhenRun = true
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    @available(iOS 26, macOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @Parameter(title: "Message", inputConnectionBehavior: .connectToPreviousIntentResult) var message: String?

    @MainActor func perform() async throws -> some IntentResult {
        try Task.checkCancellation()
        if let message, !message.isEmpty {
            try DraftInbox.shared.receiveText(message)
        } else {
            UserDefaults.standard.set("draft", forKey: "vey.action")
            NotificationCenter.default.post(name: .veyAction, object: nil)
        }
        return .result()
    }
}
struct FindIntent: AppIntent {
    static let title: LocalizedStringResource = "Search chats"
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("search", forKey: "vey.action")
        NotificationCenter.default.post(name: .veyAction, object: nil)
        return .result()
    }
}
struct CallIntent: AppIntent {
    static let title: LocalizedStringResource = "Open voice conversation"
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("voice", forKey: "vey.action")
        NotificationCenter.default.post(name: .veyAction, object: nil)
        return .result()
    }
}
struct VeyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DraftIntent(), phrases: ["New chat in \(.applicationName)", "Write with \(.applicationName)"],
            shortTitle: "New chat", systemImageName: "square.and.pencil")
        AppShortcut(
            intent: FindIntent(), phrases: ["Find chats in \(.applicationName)"], shortTitle: "Search chats",
            systemImageName: "magnifyingglass")
        AppShortcut(
            intent: CallIntent(), phrases: ["Begin talking to \(.applicationName)"], shortTitle: "Voice chat",
            systemImageName: "waveform")
    }
}

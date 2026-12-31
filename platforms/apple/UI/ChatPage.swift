import SwiftUI
import AVKit

struct ChatPage: View {
    @Environment(Session.self) var app
    @Environment(\.colorScheme) var scheme
    @Environment(\.horizontalSizeClass) var widthClass
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var wallpaper: Image?
    @State private var showDepth = false
    @FocusState private var composerFocused: Bool
    let openMenu: () -> Void
    var theme: ChatTheme { app.prefs.theme }
    var body: some View {
        ZStack {
            theme.background(in: scheme).color.ignoresSafeArea()
            if theme.surface == .glass && theme.accent.rgb != 0 && wallpaper == nil && !opaque {
                GeometryReader { proxy in
                    let base = max(proxy.size.height, proxy.size.width)
                    ZStack {
                        RadialGradient(
                            colors: [theme.actionColor.opacity(scheme == .dark ? 0.10 : 0.055), .clear],
                            center: UnitPoint(x: 0.04, y: 0.98), startRadius: 0, endRadius: base * 0.52)
                        RadialGradient(
                            colors: [theme.actionColor.opacity(scheme == .dark ? 0.045 : 0.028), .clear],
                            center: UnitPoint(x: 0.96, y: 0), startRadius: 0, endRadius: base * 0.48)
                    }
                }.ignoresSafeArea().allowsHitTesting(false)
            }
            if let wallpaper {
                GeometryReader { geo in
                    wallpaper.resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height)
                        .clipped().opacity(app.prefs.wallpaperOpacity)
                }.ignoresSafeArea().allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                top
                if Platform.desktop && app.messages.isEmpty && !app.running {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 12)
                            Welcome(desktop: true)
                                .frame(height: !app.chatReady || app.current.privateMode ? 130 : 84)
                                .background(blankSpace)
                            entry
                            if app.prefs.showSuggestions && !app.current.privateMode {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 10) { SuggestionButtons() }.fixedSize()
                                    VStack(spacing: 9) { SuggestionButtons() }
                                }.padding(.top, 2)
                            }
                            Spacer(minLength: 55)
                        }.frame(maxWidth: .infinity).containerRelativeFrame(.vertical, alignment: .center)
                    }
                } else {
                    if app.messages.isEmpty && !app.running {
                        Welcome().frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(blankSpace).transition(.opacity)
                    } else {
                        GeometryReader { viewport in
                            TranscriptView(viewportHeight: viewport.size.height, blankSpace: blankSpace)
                        }
                    }
                    entry
                }
            }
        }
        .overlayPreferenceValue(DictationOverlay.self) { presentation in
            if let presentation {
                DictationHUD(presentation: presentation, reduceMotion: reduceMotion || theme.reduceMotion)
                    .allowsHitTesting(false)
            }
        }
        .task(id: app.prefs.wallpaper) {
            wallpaper = nil
            if let name = app.prefs.wallpaper, let url = try? Home.asset(name),
                let data = try? Data(contentsOf: url)
            {
                wallpaper = Platform.image(data)
            }
        }
        .onChange(of: app.current.id) { _, _ in showDepth = false }
        .onChange(of: app.mode) { _, _ in showDepth = false }
        .foregroundStyle(theme.background(in: scheme).foreground.color)
        .animation(reduceMotion || theme.reduceMotion ? nil : .easeOut(duration: 0.18), value: showDepth)
    }
    // A background only receives a tap where no control or selectable content handled it.
    private var blankSpace: some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture { composerFocused = false }
            .allowsHitTesting(app.prefs.dismissKeyboardOnBlank && composerFocused)
            .accessibilityHidden(true)
    }
    private var entry: some View {
        VStack(spacing: 0) {
            if showDepth && app.hasChatControls {
                VStack(alignment: .leading, spacing: 10) {
                    DepthPicker()
                    if !app.localChatOnly {
                        Divider()
                        Button {
                            showDepth = false
                            app.panel = .sustained
                        } label: {
                            HStack(spacing: 8) {
                                Label(L("Sustained thinking"), systemImage: Panel.sustained.icon)
                                Spacer(minLength: 4)
                                Text(app.prefs.sustainedLabel).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }.font(.callout).frame(minHeight: 35).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("configure-sustained")
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
                .chatSurface(theme, radius: 22)
                .padding(.bottom, 9)
            }
            Composer(showDepth: $showDepth, focus: $composerFocused)
        }
        .frame(maxWidth: theme.contentWidth)
        .padding(.horizontal, Platform.desktop ? 24 : 12)
        .padding(.top, 6)
        .padding(.bottom, Platform.desktop ? 18 : 9)
    }
    var top: some View {
        HStack(spacing: 7) {
            #if os(iOS)
                if widthClass == .compact {
                    IconButton(icon: "sidebar.left", label: "Chats", size: 42) { openMenu() }.chatSurface(
                        theme, radius: 24, interactive: true).accessibilityIdentifier("show-chat-list")
                }
            #endif
            Menu {
                #if os(iOS)
                    if widthClass != .compact {
                        Button(L("Chats"), systemImage: "sidebar.left") { openMenu() }
                            .accessibilityIdentifier("show-chat-list")
                    }
                #endif
                if app.prefs.ordered(.chat).isEmpty { Button(L("Add a model")) { app.panel = .services } }
                ForEach(app.prefs.ordered(.chat)) { s in
                    Button {
                        app.chooseModel(s.id)
                    } label: {
                        if app.selected?.id == s.id {
                            Label(s.title, systemImage: "checkmark")
                        } else if s.isLocalChat {
                            Label(s.title, systemImage: "lock")
                        } else {
                            Text(s.title)
                        }
                    }
                }
                Divider()
                if app.hasChatControls {
                    Button(L("Thinking depth"), systemImage: "slider.horizontal.3") { showDepth.toggle() }
                }
                Button(L("Manage services"), systemImage: "square.stack.3d.up") { app.panel = .services }
            } label: {
                HStack(spacing: 6) {
                    if app.localChatOnly {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(.tint)
                            .accessibilityLabel(L("On this device"))
                    }
                    Text(app.selected?.title ?? "Vey").lineLimit(1).font(
                        .system(size: Platform.desktop ? 16 : 17, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(
                        .secondary)
                }.padding(.horizontal, 9).frame(height: 40)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(
                horizontal: Platform.desktop, vertical: true
            )
            .accessibilityLabel(Text(L("Select model"))).accessibilityIdentifier("choose-model")
            Spacer(minLength: 4)
            if app.current.privateMode {
                Image(systemName: "eye.slash").foregroundStyle(.secondary).accessibilityLabel(L("Private chat"))
            }
            HStack(spacing: 2) {
                if !app.messages.isEmpty || !Platform.desktop {
                    IconButton(icon: "square.and.pencil", label: "New chat", size: Platform.desktop ? 33 : 40) {
                        app.fresh()
                    }.accessibilityIdentifier("new-chat")
                }
                Menu {
                    Button(L("Private chat"), systemImage: "eye.slash") { app.fresh(privateMode: true) }
                        .accessibilityIdentifier("start-private-chat")
                    Button(L("Search chats"), systemImage: "magnifyingglass") { app.panel = .library }
                    if !app.messages.isEmpty {
                        Button(L("Export"), systemImage: "square.and.arrow.up") { app.panel = .export }
                        Button(L("Chat instructions"), systemImage: "pencil.and.list.clipboard") {
                            app.panel = .instructions
                        }
                        Button(L("Create checkpoint"), systemImage: "bookmark") {
                            Task { do { try await app.compress() } catch { app.fail(error) } }
                        }.disabled(app.running || app.selected == nil)
                        Button(L("Details"), systemImage: "info.circle") { app.panel = .inspector }
                    }
                    Divider()
                    Button(L("Appearance"), systemImage: "paintbrush") { app.panel = .theme }
                    Button(L("Settings"), systemImage: "gearshape") { app.panel = .settings }
                        .accessibilityIdentifier("chat-settings")
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(
                        width: Platform.desktop ? 33 : 40, height: Platform.desktop ? 33 : 40
                    )
                    .contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("More"))
                    .accessibilityIdentifier("chat-actions")
            }.padding(.horizontal, 3).padding(.vertical, 1)
                .chatSurface(theme, radius: 24)
        }
        .padding(.horizontal, Platform.desktop ? 20 : 13)
        .padding(.top, Platform.desktop ? 7 : 6)
        .padding(.bottom, 6)
    }
}

struct Welcome: View {
    var desktop = false
    @Environment(Session.self) var app
    @Environment(\.verticalSizeClass) var vertical
    var body: some View {
        GeometryReader { geo in
            let small = geo.size.height < 245 && !desktop
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if geo.size.height > 70 {
                    Text(L(app.current.privateMode ? "Private chat" : "What’s on your mind?"))
                        .font(
                            .system(
                                size: small ? 23 : (geo.size.width > 580 ? 32 : 28), weight: .semibold,
                                design: .default)
                        )
                        .tracking(Language.code == "en" ? -0.85 : -0.3)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.76)
                        .lineLimit(2)
                        .padding(.horizontal, 20)
                }
                if geo.size.height > 200 || desktop {
                    if app.current.privateMode {
                        Text(L("This chat stays out of history and memory."))
                            .font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(
                                .top, 10
                            ).padding(.horizontal, 20)
                    } else if !app.chatReady {
                        Button {
                            app.panel = .services
                        } label: {
                            HStack(spacing: 6) {
                                Text(L(app.selected == nil ? "Connect a model" : "Finish model setup")).fontWeight(.medium)
                                Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
                            }.padding(.vertical, 9).padding(.horizontal, 16)
                        }.buttonStyle(.plain).font(.system(size: 15)).padding(.top, 10)
                            .foregroundStyle(.secondary).accessibilityIdentifier(app.selected == nil ? "connect-model" : "finish-model-setup")
                    }
                }
                #if VEY_INTERNAL
                    if !small && !app.current.privateMode && app.current.id == app.presetHintThread && app.chatReady {
                        Text(L("Tap the model name at the top to switch models."))
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .padding(.horizontal, 20).padding(.top, 10)
                            .accessibilityIdentifier("preset-switch-hint")
                    }
                #endif
                if !small && !desktop && app.prefs.showSuggestions && !app.current.privateMode {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 9) { SuggestionButtons() }.fixedSize()
                        HStack(spacing: 7) { SuggestionButtons(compact: true) }.fixedSize()
                        VStack(spacing: 8) { SuggestionButtons() }
                    }.padding(.horizontal, 16).padding(.top, !app.chatReady ? 17 : 26)
                }
                Spacer(minLength: 0)
                if !small && !desktop { Color.clear.frame(height: min(42, geo.size.height * 0.075)) }
            }.frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
struct SuggestionButtons: View {
    @Environment(Session.self) private var app
    var compact = false
    @ViewBuilder var body: some View {
        if app.chatReady {
            chip("globe", "Research") {
                app.mode = .research; app.keyboardFocus += 1
            }
            chip("square.and.pencil", "Write") {
                app.mode = .canvas; app.keyboardFocus += 1
            }
            chip("waveform", "Talk") { app.panel = .live }
        } else {
            if app.offersShortcut(.calculate) {
                chip("function", "Calculate") {
                    app.mode = .calculate; app.keyboardFocus += 1
                }
            }
            chip("doc.text", "Read a file") { app.panel = .documents }
            chip("paintbrush", "Appearance") { app.panel = .theme }
        }
    }
    func chip(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if !compact {
                    Image(systemName: icon).font(.system(size: 15, weight: .regular))
                        .foregroundStyle(app.prefs.theme.actionColor)
                }
                Text(L(title)).font(.system(size: 14, weight: .regular))
            }
            .lineLimit(1)
            .padding(.horizontal, compact ? 11 : 14)
            .frame(minHeight: Platform.desktop ? 39 : 43)
            .background(.primary.opacity(0.015), in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.095)))
        }.buttonStyle(.plain)
    }
}
struct DepthPicker: View {
    @Environment(Session.self) var app
    @State private var hint = ""
    private struct Choice: Equatable {
        let service: Service?
        let effort: String
        let language: String
        let ordinary: Bool
    }
    var body: some View {
        @Bindable var app = app
        let choice = Choice(
            service: app.mode.kind == .chat ? app.selected : nil,
            effort: app.prefs.effort, language: Language.code,
            ordinary: app.mode == .chat && (app.localChatOnly || app.prefs.longTokenLimit == 0))
        VStack(alignment: .leading, spacing: 9) {
            EffortScale(
                selection: $app.prefs.depth, title: L("Thinking depth"),
                values: ["Auto", "Low", "Medium", "High", "Max"].map(L), accent: app.prefs.theme.actionColor)
            if !hint.isEmpty {
                Text(verbatim: hint)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("effort-hint")
            }
        }
        .task(id: choice) {
            hint = ""
            guard let service = choice.service else { return }
            do {
                try Task.checkCancellation()
                hint = try ModelLab.sliderHint(service, depth: choice.effort, ordinary: choice.ordinary)
            } catch is CancellationError {} catch { hint = describe(error) }
        }
    }
}

/// Keep stream observations in the current row. Existing messages do not
/// depend on each text update and stable paragraphs keep their identity.
private struct ReplyPreview: View {
    let reply: ReplyStream
    var body: some View {
        let settled = reply.blocks
        if !settled.isEmpty || !reply.tail.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(settled) { item in
                    ReplyFragment(index: item.id, value: item.value, continuedCode: item.continuedCode,
                                  seam: seam(item.id, item.value, item.continuedCode, settled)).equatable()
                }
                if !reply.tail.isEmpty {
                    ReplyFragment(index: settled.count, value: reply.tail, continuedCode: reply.continuedCode,
                                  seam: seam(settled.count, reply.tail, reply.continuedCode, settled)).equatable()
                }
            }
        }
    }

    private func seam(_ index: Int, _ value: String, _ code: Bool, _ blocks: [ReplyStream.Block]) -> ReplyMarkdown.Seam {
        guard index > 0, !code else { return .start }
        return ReplyMarkdown.Seam.after(blocks[index - 1].value, next: value)
    }
}

private struct ReplyFragment: View, Equatable {
    let index: Int
    let value: String
    let continuedCode: Bool
    let seam: ReplyMarkdown.Seam
    var body: some View {
        RichText(value: value, streaming: true, continuedCode: continuedCode, streamIndex: index, seam: seam)
    }
}

/// One view-local wake-up, independent of token delivery. A quick answer,
/// tool activity or closing this view cancels it without changing history.
private struct ReplyWaitText: View {
    let phase: String
    let arrival: ContinuousClock.Instant?
    let moreData: Bool
    @Environment(\.scenePhase) private var scene
    @State private var shown: ContinuousClock.Instant?

    var body: some View {
        if let arrival, scene == .active {
            let status = moreData ? L("More data received. Waiting for reply text.")
                                  : L("Data received. Waiting for reply text.")
            Text(shown == arrival || moreData ? status : phase)
                .task(id: arrival) {
                    do { try await Task.sleep(until: arrival.advanced(by: .milliseconds(600)), clock: .continuous) }
                    catch { return }
                    if !Task.isCancelled { shown = arrival }
                }
        } else {
            Text(phase)
        }
    }
}

/// Ignore subpixel changes and keep the previous state close to the edge.
private enum BottomEdge: Equatable, Sendable {
    case near, between, away
    init(distance: CGFloat) {
        self = distance <= 12 ? .near : distance >= 44 ? .away : .between
    }
}

struct TranscriptView<Blank: View>: View {
    let viewportHeight: CGFloat
    let blankSpace: Blank
    @Environment(Session.self) var app
    @State private var following = true
    @State private var showDown = false
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 24) {
                    if app.hasOlder {
                        Button(L("Load earlier messages")) { Task { await app.older() } }.buttonStyle(.borderless)
                    }
                    ForEach(app.messages) { msg in
                        MessageCell(message: msg) {
                            let id = msg.id, thread = app.current.id
                            Task { @MainActor in
                                await Task.yield()
                                guard thread == app.current.id, app.messages.last?.id == id, !app.running else { return }
                                proxy.scrollTo("end", anchor: .bottom)
                            }
                        }.id(msg.id)
                    }
                    if app.running {
                        VStack(alignment: .leading, spacing: 9) {
                            let pendingPrefix = app.streamed.showingOnlyPrefix
                            if !pendingPrefix { ReplyPreview(reply: app.streamed) }
                            if !app.phase.isEmpty || pendingPrefix {
                                HStack(spacing: 9) {
                                    ProgressView().controlSize(.small)
                                    ReplyWaitText(phase: app.phase.isEmpty ? L("Working on your request") : app.phase,
                                                  arrival: app.responseDataAt, moreData: app.moreResponseData)
                                        .font(.callout).foregroundStyle(.secondary).lineLimit(3)
                                }.accessibilityElement(children: .combine)
                            }
                            if app.prefs.theme.showToolActivity, let latest = app.notices.last {
                                Text(verbatim: displayedActivity(latest))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: Int.self, of: { Int($0.size.height.rounded(.up)) }) { _ in
                            if following { proxy.scrollTo("end", anchor: .bottom) }
                        }
                    }
                    // This is only a scroll target. Lifecycle callbacks on a
                    // lazy item can alternate while the keyboard resizes the
                    // viewport, even when the user has not scrolled at all.
                    Color.clear.frame(height: 2).id("end")
                }
                .padding(.horizontal, Platform.desktop ? 26 : 19)
                .padding(.top, 15).padding(.bottom, 3)
                .frame(maxWidth: app.prefs.theme.contentWidth)
                .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: .top)
                .background(blankSpace)
                .onGeometryChange(for: BottomEdge.self, of: { content in
                    guard let viewport = content.bounds(of: .scrollView), viewport.height > 0 else {
                        return .between
                    }
                    return BottomEdge(distance: content.size.height - viewport.maxY)
                }) { edge in
                    switch edge {
                    case .near:
                        if !following { following = true }
                        if showDown { showDown = false }
                    case .away:
                        if !showDown { showDown = true }
                    case .between: break
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).onChanged { value in
                    if value.translation.height > 10 && following { following = false }
                }.onEnded { _ in
                    if !showDown && !following { following = true }
                }
            )
            .overlay(alignment: .bottomTrailing) {
                if showDown && !following {
                    IconButton(icon: "arrow.down", label: "Latest message") {
                        following = true; proxy.scrollTo("end", anchor: .bottom)
                    }
                    .chatSurface(app.prefs.theme, radius: 23).padding(15)
                }
            }
            .onAppear { proxy.scrollTo(app.focusedMessage ?? "end", anchor: .bottom) }
            .onChange(of: app.focusedMessage) { _, id in
                if let id { following = false; proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: app.current.id) { _, _ in
                following = true; proxy.scrollTo("end", anchor: .bottom)
            }
            .onChange(of: app.messages.last?.id) { _, _ in
                if app.messages.last?.role == "user" { following = true }
                if following { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }
}

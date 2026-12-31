import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

enum Platform {
    static var desktop: Bool {
        #if os(macOS)
            true
        #else
            false
        #endif
    }
    static func copy(_ text: String) {
        #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #else
            UIPasteboard.general.string = text
        #endif
    }
    static func image(_ data: Data) -> Image? {
        #if os(macOS)
            NSImage(data: data).map { Image(nsImage: $0) }
        #else
            UIImage(data: data).map { Image(uiImage: $0) }
        #endif
    }
    @MainActor static var icon: String {
        #if os(iOS)
            guard UIApplication.shared.supportsAlternateIcons,
                let name = UIApplication.shared.alternateIconName, ["Fold", "Bloom"].contains(name)
            else { return "Script" }
            return name
        #else
            return "Script"
        #endif
    }
}
struct Glyph: View {
    @Environment(Session.self) private var app
    var size: CGFloat = 28
    var body: some View {
        Image("Preview" + Platform.icon).resizable().id(app.syncVersion).scaledToFit().frame(
            width: size, height: size
        )
        .clipShape(RoundedRectangle(cornerRadius: size * 0.245, style: .continuous)).accessibilityHidden(true)
    }
}
struct IconButton: View {
    let icon: String
    let label: String
    var size: CGFloat = 36
    var weight: Font.Weight = .medium
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size * 0.48, weight: weight)).frame(
                width: size, height: size
            ).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(Text(L(label))).help(L(label))
    }
}
struct Workspace: View {
    @Environment(Session.self) private var app
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var preferred: NavigationSplitViewColumn = .detail
    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $visibility, preferredCompactColumn: $preferred) {
            Sidebar(onChoose: {
                preferred = .detail
            })
            .navigationSplitViewColumnWidth(min: 235, ideal: 268, max: 344)
            #if os(iOS)
                .navigationTitle(L("Chats"))
                .navigationBarTitleDisplayMode(.inline)
            #endif
        } detail: {
            ChatPage(openMenu: {
                #if os(macOS)
                    withAnimation { visibility = visibility == .detailOnly ? .all : .detailOnly }
                #else
                    preferred = .sidebar
                    visibility = .all
                #endif
            })
            #if os(iOS)
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarHidden(true)
            #endif
        }
        .navigationSplitViewStyle(.balanced)
        .disabled(app.changingChat)
        .modifier(ShareDraftReceiver(session: app) { preferred = .detail })
        .onChange(of: app.current.id) { _, _ in preferred = .detail }
        // iOS can signal presentation dismissal before invoking a button.
        // Only the two explicit actions may consume this revision-bound choice.
        .alert(app.departure?.title ?? L("Leave this chat?"),
               isPresented: .constant(app.departure != nil), presenting: app.departure
        ) { choice in
            Button(choice.action, role: .destructive) { app.confirmDeparture(choice.id) }
                .accessibilityIdentifier("confirm-chat-departure")
            Button(L("Cancel"), role: .cancel) { app.cancelDeparture(choice.id) }
        } message: { choice in
            Text(verbatim: choice.details)
        }
        .sheet(item: Binding(get: { app.delivery }, set: { [id = app.delivery?.id] presented in
            if presented == nil, let id { app.dismissDelivery(id) }
        })) { review in ApprovalSheet(review: review).environment(app) }
        .sheet(item: $app.panel, onDismiss: { app.navigationPanelDismissed() }) { panel in
            SheetContent(panel: panel).environment(app)
                .preferredColorScheme(app.prefs.theme.colorScheme)
                .tint(app.prefs.theme.actionColor)
                #if os(macOS)
                    .frame(minWidth: panel == .sustained ? 460 : 560,
                           idealWidth: panel == .sustained ? 500 : 650,
                           minHeight: panel == .sustained ? 310 : (panel == .chatTools ? 420 : 520),
                           idealHeight: panel == .sustained ? 360 : (panel == .chatTools ? 495 : 670))
                #endif
        }
        .alert(
            L("Vey"),
            isPresented: Binding(get: { app.error != nil && app.panel == nil }, set: { if !$0 { app.error = nil } })
        ) {
            Button(L("OK")) { app.error = nil }
        } message: {
            Text(app.error ?? "")
        }
        .sheet(item: Binding(get: { app.decision }, set: { [id = app.decision?.id] presented in
            if presented == nil, let id { app.resolve(id, allowed: false) }
        })) { v in
            VStack(alignment: .leading, spacing: 16) {
                if let interval = v.calendarWindow {
                    CalendarReadReview(interval: interval, decision: v)
                } else {
                    Label(v.capacityChange ? L("Use a longer context for this turn?") : L("Allow this tool call?"), systemImage: v.capacityChange ? "arrow.triangle.branch" : "hand.raised").font(.title2.bold())
                    Text(v.name).font(.headline)
                    Text(v.destination).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if let reason = v.lookupReview {
                                Text(reason.explanation).font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("lookup-review-reason")
                                Divider()
                            }
                            Text(verbatim: v.preview).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 15))
                }
                HStack {
                    Spacer()
                    Button(v.capacityChange ? L("Cancel send") : L("Decline")) { app.resolve(v.id, allowed: false) }.keyboardShortcut(.cancelAction)
                    Button(v.capacityChange ? L("Use once") : L("Allow once")) { app.resolve(v.id, allowed: true) }.buttonStyle(.borderedProminent)
                }.controlSize(.large)
            }.padding(24).frame(minWidth: 300, idealWidth: 500, minHeight: 330, idealHeight: 400)
                .interactiveDismissDisabled()
                .presentationDetents([.medium, .large])
        }
        .onChange(of: app.prefs.language) { _, language in UserDefaults.standard.set(language, forKey: "vey.locale")
        }
    }
}
private struct CalendarReadReview: View {
    let interval: CalendarWindow
    let decision: Decision

    var body: some View {
        Label(L("Read calendar events?"), systemImage: "calendar")
            .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("The selected model can receive the titles and times of up to 100 events in this range."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 12) {
                    boundary(L("Starts"), "start")
                    Divider()
                    boundary(L("Ends"), "end")
                }
                .padding(14)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 15))
                DisclosureGroup(L("Request details")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: decision.name)
                        Text(verbatim: decision.preview).textSelection(.enabled)
                    }
                    .font(.system(.callout, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                .accessibilityIdentifier("calendar-request-parameters")
            }
            .padding(.horizontal, 2).padding(.vertical, 4)
        }
    }

    private func boundary(_ label: String, _ field: String) -> some View {
        // These strings come from the frozen, round-tripped ISO instants.
        // Do not resolve a floating date again after the device changes zone.
        let value = interval.review.string(field)
        let day = String(value.prefix(10))
        let time = String(value.dropFirst(11).prefix(8))
        let clock = time.hasSuffix(":00") ? String(time.dropLast(3)) : time
        let offset = value.hasSuffix("Z") ? "UTC" : "UTC" + value.dropFirst(19)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(verbatim: day)
                Text(verbatim: clock).fontWeight(.semibold)
                Text(verbatim: String(offset)).font(.caption).foregroundStyle(.secondary)
            }
            .monospacedDigit().fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(verbatim: day + "   " + clock).fontWeight(.medium).monospacedDigit()
                Text(verbatim: String(offset)).font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [label, day, clock, String(offset)].joined(separator: " ")))
        .accessibilityIdentifier("calendar-window-" + field)
    }
}

struct Sidebar: View {
    @Environment(Session.self) var app
    let onChoose: () -> Void
    @State private var query = ""
    @State private var rename: Conversation?
    @State private var title = ""
    @State private var archived = false
    private var items: [Conversation] {
        app.conversations.filter {
            $0.archived == archived
                && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                    || $0.tags.joined().localizedCaseInsensitiveContains(query))
        }.sorted { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned }
    }
    private var unlistedDrafts: [Session.ParkedDraft] {
        app.parkedDrafts.filter { draft in
            draft.unsentChat || !app.conversations.contains { $0.id == draft.id }
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            #if os(macOS)
                HStack(spacing: 10) {
                    Text("Vey").font(.system(size: 21, weight: .semibold)).tracking(-0.6)
                    Spacer()
                    IconButton(icon: "square.and.pencil", label: "New chat", size: 30) {
                        app.fresh(); onChoose()
                    }
                }.padding(.horizontal, 17).padding(.top, 8).padding(.bottom, 6)
            #endif
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Search chats"), text: $query).textFieldStyle(.plain).submitLabel(.search)
                    .accessibilityIdentifier("chat-history-filter")
                    .onSubmit { app.openLibrary(matching: query) }
                if !query.isEmpty { IconButton(icon: "xmark.circle.fill", label: "Clear", size: 24) { query = "" } }
            }.padding(.horizontal, 12).frame(height: Platform.desktop ? 35 : 42)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12)).padding(
                    .horizontal, 12)
            List {
                Group {
                    Button {
                        app.fresh(); onChoose()
                    } label: {
                        Label { Text(L("New chat")) } icon: {
                            Image(systemName: "square.and.pencil").foregroundStyle(app.prefs.theme.actionColor)
                        }
                    }
                    Button {
                        app.openLibrary(matching: query)
                    } label: {
                        let empty = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        Label { Text(L(empty ? "Library" : "Search saved messages")) } icon: {
                            Image(systemName: empty ? "books.vertical" : "text.magnifyingglass")
                                .foregroundStyle(app.prefs.theme.actionColor)
                        }
                    }.accessibilityIdentifier("open-saved-search")
                    Button {
                        app.panel = .memory
                    } label: {
                        Label { Text(L("Memory")) } icon: {
                            Image(systemName: "brain.head.profile").foregroundStyle(app.prefs.theme.actionColor)
                        }
                    }
                    Button {
                        app.panel = .services
                    } label: {
                        Label { Text(L("Services")) } icon: {
                            Image(systemName: "square.stack.3d.up").foregroundStyle(app.prefs.theme.actionColor)
                        }
                    }
                }
                .buttonStyle(.plain).font(.system(size: Platform.desktop ? 14 : 16, weight: .medium))
                .listRowInsets(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
                if !unlistedDrafts.isEmpty && query.isEmpty && !archived {
                    Section {
                        ForEach(unlistedDrafts) { draft in
                            Button {
                                app.restoreDraft(draft.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Label(L("Unsent draft"), systemImage: "pencil")
                                    Spacer()
                                    Text(draft.changed.formatted(date: .omitted, time: .standard))
                                        .font(.caption).foregroundStyle(.secondary)
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("restore-draft-" + draft.id)
                        }
                    } header: {
                        Text(L("Drafts on this device"))
                    } footer: {
                        Text(L("Kept in memory until Vey closes."))
                    }
                }
                Section {
                    ForEach(items) { entry in
                        Button {
                            app.choose(entry)
                            onChoose()
                        } label: {
                            HStack(spacing: 7) {
                                if entry.pinned {
                                    Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary)
                                }
                                if entry.parentThread != nil {
                                    Image(systemName: "arrow.triangle.branch").font(.caption)
                                }
                                if app.parkedDrafts.contains(where: { $0.id == entry.id }) {
                                    Image(systemName: "pencil").accessibilityLabel(L("Unsent draft"))
                                }
                                Text(entry.title).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(
                                minHeight: Platform.desktop ? 33 : 44
                            )
                            .background(
                                app.current.id == entry.id ? Color.primary.opacity(0.08) : .clear,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("open-chat-" + entry.id)
                        .contextMenu { options(entry) }
                        .swipeActions {
                            Button(L("Delete"), role: .destructive) { app.delete(entry) }
                            Button(L(entry.pinned ? "Unpin" : "Pin")) { app.modify(entry) { $0.pinned.toggle() } }
                                .tint(app.prefs.theme.actionColor)
                        }
                        .listRowInsets(EdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0))
                    }
                    if items.isEmpty {
                        Text(L(archived ? "No archived chats" : "No chats yet")).foregroundStyle(.secondary).font(
                            .callout)
                    }
                } header: {
                    HStack {
                        Text(L(archived ? "Archive" : "Recent"))
                        Spacer()
                        Button(L(archived ? "Recent" : "Archive")) { archived.toggle() }.buttonStyle(.plain)
                    }.font(.caption).textCase(nil)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            Divider()
            HStack {
                Button {
                    app.panel = .settings
                } label: {
                    Label(L("Settings"), systemImage: "gearshape").font(
                        .system(size: Platform.desktop ? 14 : 16, weight: .medium))
                }.buttonStyle(.plain)
                Spacer()
                IconButton(icon: "ellipsis.circle", label: "More", size: 32) { app.panel = .advanced }
            }.padding(.horizontal, 20).padding(.vertical, 9)
        }
        .alert(
            L("Rename"), isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } }),
            presenting: rename
        ) { value in
            TextField(L("Title"), text: $title)
            Button(L("Save")) { if !title.isEmpty { app.modify(value) { $0.title = String(title.prefix(160)) } } }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
    @ViewBuilder func options(_ entry: Conversation) -> some View {
        Button(L("Rename"), systemImage: "pencil") {
            title = entry.title; rename = entry
        }
        Button(L(entry.pinned ? "Unpin" : "Pin"), systemImage: "pin") { app.modify(entry) { $0.pinned.toggle() } }
        Button(L(entry.archived ? "Restore" : "Archive"), systemImage: "archivebox") {
            app.modify(entry) { $0.archived.toggle() }
        }
        Button(L("Delete"), systemImage: "trash", role: .destructive) { app.delete(entry) }
    }
}

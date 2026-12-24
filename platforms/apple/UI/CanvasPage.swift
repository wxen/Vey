import Foundation
import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct CanvasPage: View {
    @Environment(Session.self) var app
    @State private var code = ""
    @State private var preview = false
    @State private var scripts = false
    @State private var exporting = false
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Picker("", selection: $preview) {
                    Text(L("Source")).tag(false)
                    Text(L("Preview")).tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: 230)
                Spacer()
                Button(L("Copy"), systemImage: "doc.on.doc") { Platform.copy(code) }.labelStyle(.iconOnly)
                Button(L("Save file"), systemImage: "square.and.arrow.down") { exporting = true }.labelStyle(
                    .iconOnly)
            }
            if preview {
                LocalCanvas(code: code, enableScripts: scripts).id(scripts)
            } else {
                TextEditor(text: $code).font(.system(.body, design: .monospaced)).autocorrectionDisabled()
                    .accessibilityIdentifier("canvas-source")
            }
            Toggle(L("Run JavaScript in the isolated preview"), isOn: $scripts)
                .accessibilityIdentifier("canvas-script-toggle")
                .font(.callout)
            Text(
                L(
                    "Preview blocks external resources, navigation, device access and persistent website storage. Only run code you trust."
                )
            )
            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(18).onAppear {
            code = CanvasHTML.initialCode(app.canvasText)
        }
        .onDisappear { app.canvasText = code }
        .fileExporter(
            isPresented: $exporting, document: TransferFile(code), contentType: .html, defaultFilename: "Vey.html"
        ) { result in
            if case .failure(let error) = result { app.fail(error) }
        }
    }
}
@MainActor private final class NoNavigation: NSObject, WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let u = action.request.url, u.scheme == "about",
            ["about:blank", "about:srcdoc"].contains(u.absoluteString)
        else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
}
#if os(macOS)
    private typealias NativeWebHost = NSViewRepresentable
#else
    private typealias NativeWebHost = UIViewRepresentable
#endif
private struct LocalCanvas: NativeWebHost {
    let code: String
    let enableScripts: Bool
    func makeCoordinator() -> NoNavigation { NoNavigation() }
    private func setup(_ nav: NoNavigation) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.allowsContentJavaScript = enableScripts
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = nav
        view.allowsLinkPreview = false
        let safe = code.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        let policy =
            "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; frame-src 'self' about:; base-uri 'none'; form-action 'none'; connect-src 'none'; object-src 'none'; worker-src 'none'; script-src "
            + (enableScripts ? "'unsafe-inline'" : "'none'")
        let html = """
            <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <meta http-equiv="Content-Security-Policy" content="\(policy)"></head>
            <body style="margin:0"><iframe sandbox="\(enableScripts ? "allow-scripts":"")" allow="camera 'none'; microphone 'none'; geolocation 'none'; clipboard-read 'none'; clipboard-write 'none'" style="border:none;width:100vw;height:100vh" srcdoc="\(safe)"></iframe></body></html>
            """
        view.loadHTMLString(html, baseURL: nil)
        return view
    }
    #if os(macOS)
        func makeNSView(context: Context) -> WKWebView { setup(context.coordinator) }
        func updateNSView(_ nsView: WKWebView, context: Context) {}
        static func dismantleNSView(_ view: WKWebView, coordinator: NoNavigation) {
            view.stopLoading(); view.loadHTMLString("", baseURL: nil)
        }
    #else
        func makeUIView(context: Context) -> WKWebView { setup(context.coordinator) }
        func updateUIView(_ uiView: WKWebView, context: Context) {}
        static func dismantleUIView(_ view: WKWebView, coordinator: NoNavigation) {
            view.stopLoading(); view.loadHTMLString("", baseURL: nil)
        }
    #endif
}

// Treat generated markup only as text. Never pass it through an HTML importer or WebKit here.
enum CanvasHTML {
    static let maximumBytes = 1_048_576
    static let maximumSources = 12

    // A line can open a fence or a standalone document. A closing fence must occupy its entire line.
    private static let marker = try! NSRegularExpression(
        pattern: #"(?im)^\uFEFF? {0,3}(?:(`{3,}|~{3,})([^\r\n]*)(?:\r\n?|\n|\z)|((?:<!doctype\s+html|<html)(?=[\s>])))|(<!--|-->)"#
    )

    // A selected fragment can itself contain example fences. Keep it intact when reopening the editor.
    static func initialCode(_ text: String) -> String {
        guard text.utf8.count <= maximumBytes else { return text }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<"), end(of: trimmed, document: false) == trimmed.utf16.count { return text }
        return sources(in: text).first ?? text
    }

    static func sources(in text: String) -> [String] {
        guard text.utf8.count <= maximumBytes, text.utf8.contains(60) else { return [] }
        let input = text as NSString
        var sources = [String]()
        var seen = Set<String>()
        var fence: (marker: String, language: String, start: Int)?
        var offset = 0
        var attempts = 0
        var inComment = false
        func add(_ source: String) {
            if seen.insert(source.trimmingCharacters(in: .whitespacesAndNewlines)).inserted {
                sources.append(source)
            }
        }

        let all = NSRange(location: 0, length: input.length)
        marker.enumerateMatches(in: text, range: all) { match, _, stop in
            guard let match, match.range.location >= offset else { return }
            if match.range(at: 4).location != NSNotFound {
                if fence == nil { inComment = input.substring(with: match.range) == "<!--" }
                return
            }
            guard !inComment else { return }
            let markerRange = match.range(at: 1)
            if markerRange.location != NSNotFound {
                let run = input.substring(with: markerRange)
                let info = input.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                if let open = fence {
                    guard info.isEmpty, run.hasPrefix(open.marker) else { return }
                    fence = nil
                    guard ["html", "htm", ""].contains(open.language) else { return }
                    attempts += 1
                    let range = NSRange(location: open.start, length: match.range.location - open.start)
                    var source = input.substring(with: range)
                    if source.last?.isNewline == true { source.removeLast() }
                    let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
                    if end(of: trimmed, document: open.language.isEmpty) == trimmed.utf16.count {
                        add(source)
                    }
                } else {
                    let language = info.prefix(while: { !$0.isWhitespace }).lowercased()
                    fence = (run, language, NSMaxRange(match.range))
                }
            } else if fence == nil {
                attempts += 1
                let start = match.range(at: 3).location
                if let end = end(of: text, document: true, start: start) {
                    offset = end
                    add(input.substring(with: NSRange(location: start, length: end - start)))
                }
            }
            // Bound retries on repeated malformed starts, too.
            if sources.count == maximumSources || attempts >= 64 { stop.pointee = true }
        }
        return sources
    }

    // Conservative structural check. Quoted attributes, comments and raw-text elements may contain
    // literal closing tags. Match those as units so they cannot silently cut the user's source short.
    private static let token = try! NSRegularExpression(
        pattern: #"(?is)<!--.*?(?:-->|\z)|<!doctype\s++html(?:\s++[^<>]*+)?>|<(/?)([a-z][a-z0-9:-]*)(?=[\s/>])(?:[^<>"']|"[^"]*"|'[^']*')*+>|<"#
    )
    private static let empty: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
    ]
    private static let rawText: Set<String> = ["script", "style", "title", "textarea"]

    private static func end(of text: String, document: Bool, start: Int = 0) -> Int? {
        let input = text as NSString
        let range = NSRange(location: start, length: input.length - start)
        var stack = [String]()
        var result: Int?
        var cursor = start
        var doctype = false
        var needsHTML = document
        var content = false
        token.enumerateMatches(in: text, range: range) { match, _, stop in
            guard let match else { return }
            if match.range.location > cursor && (stack.isEmpty || (!content && stack == ["html"])) {
                let gap = NSRange(location: cursor, length: match.range.location - cursor)
                let value = input.substring(with: gap).trimmingCharacters(in: .whitespacesAndNewlines)
                if stack.isEmpty && !value.isEmpty { stop.pointee = true; return }
                if !value.isEmpty && value != "..." && value != "…" { content = true }
            }
            cursor = NSMaxRange(match.range)
            let name = match.range(at: 2)
            let tag = name.location == NSNotFound ? "" : input.substring(with: name).lowercased()
            let closing = match.range(at: 1).length == 1
            if let parent = stack.last, rawText.contains(parent), !(closing && tag == parent) { return }
            guard !tag.isEmpty else {
                let markup = input.substring(with: match.range)
                if markup == "<" {
                    stop.pointee = true
                } else if markup.hasPrefix("<!--") {
                    guard markup.hasSuffix("-->") else { stop.pointee = true; return }
                    if result != nil, stack.isEmpty { result = cursor }
                } else {
                    guard !doctype && stack.isEmpty else { stop.pointee = true; return }
                    doctype = true
                    needsHTML = true
                }
                return
            }
            if closing {
                guard stack.last == tag else { stop.pointee = true; return }
                stack.removeLast()
                if tag == "html" {
                    if content { result = cursor }
                    stop.pointee = true
                    return
                }
            } else {
                guard !(needsHTML && tag != "html"), tag != "html" || stack.isEmpty else {
                    stop.pointee = true
                    return
                }
                needsHTML = false
                if tag != "html" && !rawText.contains(tag) { content = true }
                let selfClosing = input.character(at: cursor - 2) == 47
                if tag == "html" && selfClosing { stop.pointee = true; return }
                if !empty.contains(tag), !selfClosing {
                    guard stack.count < 128 else { stop.pointee = true; return }
                    stack.append(tag)
                }
            }
            if stack.isEmpty && content { result = cursor }
        }
        return result
    }
}

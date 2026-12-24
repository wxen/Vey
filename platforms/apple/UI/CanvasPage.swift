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
            }
            Toggle(L("Run JavaScript in the isolated preview"), isOn: $scripts)
                .font(.callout)
            Text(
                L(
                    "Preview blocks external resources, navigation, device access and persistent website storage. Only run code you trust."
                )
            )
            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(18).onAppear {
            let input = app.canvasText
            if let start = input.range(of: "```html", options: .caseInsensitive) {
                code = String(input[start.upperBound...]).components(separatedBy: "```").first ?? input
            } else {
                code = input
            }
        }
        .onDisappear { app.canvasText = code }
        .fileExporter(
            isPresented: $exporting, document: TransferFile(code), contentType: .html, defaultFilename: "Vey.html"
        ) { result in
            if case .failure(let error) = result { app.fail(error) }
        }
    }
}
private final class NoNavigation: NSObject, WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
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

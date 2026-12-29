import SwiftUI
import WebKit

struct BloomRuntimeView: View {
    @Environment(\.scenePhase) private var scene
    @State private var session = BRSession()

    @State private var showCapabilities = false

    var body: some View {
        let ticket = session.generation
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                if case .visible(let catalog, _) = session.phase,
                   let version = catalog.runtime, let n = catalog.reading {
                    Label("CPython \(version) · Lectura \(n)", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(Color.green)
                    Button { session.start() } label: {
                        Label("Volver a leer", systemImage: "arrow.clockwise")
                    }.buttonStyle(.bordered).accessibilityIdentifier("bloomruntime.reread")
                } else {
                    Label(BREngine.linked.label, systemImage: "shippingbox")
                        .font(.subheadline.weight(.semibold))
                }
                Text("Experimental · Solo lectura · Sin conexión").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.purple.opacity(0.09))

            switch session.phase {
            case .visible(let catalog, let route):
                BRWebPage(html: BRPage.html(catalog, route: route), follow: {
                    session.follow($0, generation: ticket, from: route)
                }, failed: {
                    session.webFailed(generation: ticket, route: route)
                })
                .id(route.address + "-\(ticket)")
                .accessibilityIdentifier("bloomruntime.catalog")
            case .loading:
                VStack(spacing: 16) {
                    ProgressView("Leyendo catálogo local…")
                    Button("Cancelar", role: .cancel) { session.stop() }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let error):
                message(errorText(error), button: "Reintentar")
            case .paused:
                message("Catálogo en pausa", button: "Volver a abrir")
            case .idle:
                Spacer()
            }
        }
        .navigationTitle("BloomRuntime")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Pruebas") { showCapabilities = true }
                    .accessibilityIdentifier("bloomruntime.tests")
            }
        }
        .sheet(isPresented: $showCapabilities) {
            BRCapabilitiesView(reader: session.phase)
        }
        .onAppear { if scene == .active { session.start() } }
        .onDisappear { session.stop() }
        .onChange(of: scene) { next in
            if next == .active && session.phase == .idle { session.start() }
            if next != .active && session.phase != .idle { session.stop() }
        }
        .task(id: ticket) {
            guard ticket == session.generation, session.phase == .loading, scene == .active else { return }
            do {
                let catalog = try await BRCatalog.load()
                guard !Task.isCancelled else { return }
                session.receive(.success(catalog), generation: ticket)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                session.receive(.failure(error as? BRCatalog.Failure ?? .runtime), generation: ticket)
            }
        }
    }

    private func errorText(_ reason: BRCatalog.Failure) -> String {
        switch reason {
        case .runtime: return "Python no pudo leer el paquete local. Comprueba la configuración de esta compilación."
        case .invalid: return "La ficha no cumple el formato del catálogo."
        case .web: return "WebKit no pudo mostrar esta página."
        }
    }

    private func message(_ text: String, button: String) -> some View {
        VStack(spacing: 16) {
            Text(text).multilineTextAlignment(.center)
            Button(button) { session.start() }
                .buttonStyle(.borderedProminent)
                .disabled(scene != .active)
        }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct BRWebPage: UIViewRepresentable {
    let html: String
    let follow: (String) -> Void
    let failed: () -> Void
    var finished: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(page: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.dataDetectorTypes = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsLinkPreview = false
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    // Each route and generation get a new WebView. No retained browsing history.
    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.navigationDelegate = nil
        view.stopLoading()
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        let page: BRWebPage
        private var navigation = BRNavigation()
        init(page: BRWebPage) { self.page = page }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let decision = navigation.decide(address: action.request.url?.absoluteString,
                main: action.targetFrame?.isMainFrame == true, fromMain: action.sourceFrame.isMainFrame,
                other: action.navigationType == .other, tapped: action.navigationType == .linkActivated)
            decisionHandler(decision == .document ? .allow : .cancel)
            if case .tap(let address) = decision { page.follow(address) }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            page.finished()
#if targetEnvironment(simulator) && BR_EXPERIMENT
            if page.html.contains("27cceacd") && page.html.contains("Madeira") && page.html.contains("Laboratorio") {
                print("BR_SIMULATOR_OK CPython 3.13.18 + WebKit")
                fflush(stdout)
            }
#endif
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { page.failed() }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            page.failed()
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { page.failed() }
        }
    }
}

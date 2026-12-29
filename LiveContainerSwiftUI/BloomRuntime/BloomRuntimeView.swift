import SwiftUI
import WebKit

struct BloomRuntimeView: View {
    @Environment(\.scenePhase) private var scene
    @State private var session = BRSession()

    var body: some View {
        let ticket = session.generation
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Label(BREngine.linked.label, systemImage: "shippingbox")
                    .font(.subheadline.weight(.semibold))
                Text("Datos ficticios · Solo lectura · Sin conexión")
                    .font(.footnote).foregroundStyle(.secondary)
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
        .onAppear { if scene == .active { session.start() } else { session.stop() } }
        .onDisappear { session.stop() }
        .onChange(of: scene) { next in
            if next != .active { session.stop() }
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

private struct BRWebPage: UIViewRepresentable {
    let html: String
    let follow: (String) -> Void
    let failed: () -> Void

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

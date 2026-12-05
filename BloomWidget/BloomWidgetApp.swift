import SwiftUI
import WebKit
import UIKit

@main
struct BloomWidgetApp: App {
    var body: some Scene {
        WindowGroup { EditorView().preferredColorScheme(.dark) }
    }
}

struct EditorView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> EditorController { EditorController() }
    func updateUIViewController(_ controller: EditorController, context: Context) {}
}

final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class EditorController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private var web: WKWebView!
    private let editorURL = Bundle.main.url(forResource: "index", withExtension: "html")
    private var reloadAttempts = 0
    private var shareInProgress = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.add(WeakScriptHandler(self), name: "bloomExport")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.translatesAutoresizingMaskIntoConstraints = false
        web.isOpaque = false
        view.backgroundColor = UIColor(red: 17.0/255, green: 17.0/255, blue: 27.0/255, alpha: 1)
        web.backgroundColor = view.backgroundColor
        web.scrollView.backgroundColor = view.backgroundColor
        web.scrollView.keyboardDismissMode = .interactive
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        if let url = editorURL {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            web.loadHTMLString("<p>Editor no disponible.</p>", baseURL: nil)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        let local = url?.isFileURL == true && url?.standardizedFileURL.path == editorURL?.standardizedFileURL.path
        decisionHandler(local ? .allow : .cancel)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "bloomExport", message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true,
              message.frameInfo.request.url?.standardizedFileURL.path == editorURL?.standardizedFileURL.path,
              let body = message.body as? [String: Any],
              let content = body["content"] as? String,
              let data = content.data(using: .utf8), data.count <= 2 * 1024 * 1024,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["format"] as? String == "bloomwidget", json["version"] as? Int == 1,
              let layers = json["layers"] as? [Any], layers.count <= 48 else {
            showAlert("El widget no es válido o supera el límite de 2 MB.")
            return
        }
        guard !shareInProgress, presentedViewController == nil else { return }
        let name = (body["name"] as? String ?? "Widget").replacingOccurrences(
            of: "\\.bloomwidget$", with: "", options: .regularExpression)
        let safe = name.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0.value == 45 || $0.value == 95
        }.prefix(40).map { String($0) }.joined()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent((safe.isEmpty ? "Widget" : safe) + ".bloomwidget")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: 50, width: 1, height: 1)
            shareInProgress = true
            sheet.completionWithItemsHandler = { [weak self] _, completed, _, error in
                try? FileManager.default.removeItem(at: directory)
                self?.shareInProgress = false
                let result = error != nil ? "error" : (completed ? "done" : "cancelled")
                self?.web.evaluateJavaScript("window.bloomExportResult?.('" + result + "')", completionHandler: nil)
            }
            present(sheet, animated: true)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            shareInProgress = false
            web.evaluateJavaScript("window.bloomExportResult?.('error')", completionHandler: nil)
            showAlert("No se pudo exportar el widget.")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard reloadAttempts < 2, let url = editorURL else {
            showAlert("El editor dejó de responder. Vuelve a abrir BloomWidget.")
            return
        }
        reloadAttempts += 1
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    private func showAlert(_ text: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: "BloomWidget", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Aceptar", style: .default))
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard presentedViewController == nil else { completionHandler(false); return }
        let alert = UIAlertController(title: "BloomWidget", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Aceptar", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }
}

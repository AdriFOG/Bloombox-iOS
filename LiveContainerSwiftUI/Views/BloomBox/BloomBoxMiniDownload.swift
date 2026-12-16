import SwiftUI
import WebKit
import Network

// Keep the reviewed download alive through the existing install chooser.
final class BBMiniDownloadFile: @unchecked Sendable {
    let folder: URL
    let url: URL

    init(copying source: URL, as type: BBMiniDownloadKind) throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("BloomBoxInstall-" + UUID().uuidString, isDirectory: true)
        let target = folder.appendingPathComponent("download." + type.rawValue)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        do { try fm.copyItem(at: source, to: target) }
        catch { try? fm.removeItem(at: folder); throw error }
        self.folder = folder
        self.url = target
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

struct BBMiniImportAction {
    let open: @MainActor (BBMiniDownloadFile, String) -> Void
}

private enum BBMiniImportKey: EnvironmentKey {
    static let defaultValue: BBMiniImportAction? = nil
}

extension EnvironmentValues {
    var bbMiniImport: BBMiniImportAction? {
        get { self[BBMiniImportKey.self] }
        set { self[BBMiniImportKey.self] = newValue }
    }
}

struct BBMiniDownloadCandidate: Identifiable, Sendable {
    let url: URL
    let kind: BBMiniDownloadKind
    let id = UUID()
}

struct BBMiniDownloadSheet: View {
    let page: URL
    var bundle: String? = nil
    var digest: String? = nil
    var directKind: BBMiniDownloadKind? = nil
    var needsExternalConsent = true
    var stillAllowed: @MainActor () async -> Bool = { true }
    let finished: @MainActor (BBMiniDownloadFile, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var candidate: BBMiniDownloadCandidate?
    @State private var task: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var bytes = 0
    @State private var total: Int?
    @State private var transferring = false
    @State private var failure: String?
    @State private var retrying = false
    @State private var pageAllowed = false
    private var en: Bool { BloomBoxL10n.isEnglish }
    private func t(_ es: String, _ en: String) -> String { self.en ? en : es }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("Descarga en BloomBox", "Download in BloomBox")).font(.headline)
                    Text(verbatim: page.host ?? "").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    task?.cancel()
                    dismiss()
                } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                .accessibilityLabel(t("Cerrar", "Close"))
            }
            if transferring {
                if let total, total > 0 {
                    let fraction = min(1, Double(bytes) / Double(total))
                    ProgressView(value: fraction) { Text(fraction, format: .percent.precision(.fractionLength(0))) }
                } else {
                    ProgressView()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                        .font(.footnote.monospacedDigit())
                }
                if retrying {
                    Text(t("Reintentando descarga…", "Retrying download…")).font(.footnote)
                }
                if total.map({ bytes >= $0 }) == true {
                    Text(t("Verificando archivo…", "Checking file…")).font(.footnote)
                }
                Button(t("Cancelar descarga", "Cancel download"), role: .cancel) { task?.cancel() }
            } else if let failure {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
                Button(directKind == nil ? t("Volver a la página", "Back to page") : t("Volver a la descarga", "Back to download")) { self.failure = nil }
                    .disabled(!pageAllowed)
            } else if pageAllowed, let directKind {
                Text(page.lastPathComponent).font(.subheadline.monospaced()).lineLimit(2)
                Button(t("Descargar ", "Download ") + directKind.rawValue.uppercased()) {
                    candidate = .init(url: page, kind: directKind)
                }.buttonStyle(.borderedProminent)
            } else if pageAllowed {
                BBMiniDownloadWeb(page: page, pick: { if candidate == nil && !transferring { candidate = $0 } },
                                  failed: { failure = t("No se pudo abrir esta página en BloomBox.", "This page could not open in BloomBox.") })
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                ProgressView()
            }
            if !transferring && directKind == nil {
                Button(t("Abrir página original en el navegador", "Open original page in browser")) {
                    guard BBPublicFetch.validWebPage(page), pageAllowed else { return }
                    openURL(page)
                }.font(.footnote).disabled(!pageAllowed)
            }
        }
        .padding(16)
        .modifier(BBMiniDownloadDetents())
        .interactiveDismissDisabled(transferring)
        .task(id: page) {
            let url = page
            let valid = await Task.detached(priority: .utility) {
                BBPublicFetch.validWebPage(url) && (try? BBPublicFetch.address(url.host ?? "")) != nil
            }.value
            guard !Task.isCancelled else { return }
            if valid { pageAllowed = true }
            else { failure = t("El origen no está disponible.", "This source is unavailable.") }
        }
        .confirmationDialog(t("¿Descargar este archivo?", "Download this file?"),
                            isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
                            titleVisibility: .visible, presenting: candidate) { choice in
            Button(t("Descargar " + choice.kind.rawValue.uppercased(), "Download " + choice.kind.rawValue.uppercased())) {
                candidate = nil
                begin(choice)
            }
            Button(t("Cancelar", "Cancel"), role: .cancel) { candidate = nil }
        } message: { choice in
            Text((needsExternalConsent ? t("Origen sin revisar: ", "Unreviewed source: ") : t("Origen: ", "Source: ")) + (choice.url.host ?? "") +
                 t(". BloomBox verificará el archivo antes de abrir el instalador.", ". BloomBox will check the file before opening the installer."))
        }
        .onDisappear { task?.cancel() }
    }

    @MainActor private func begin(_ choice: BBMiniDownloadCandidate) {
        guard task == nil, BBPublicFetch.valid(choice.url),
              choice.kind == .ipa || (bundle == nil && digest == nil) else { return }
        let profile = BloomBoxProfileStore.active.id
        let bundle = bundle, digest = digest
        bytes = 0
        total = nil
        retrying = false
        transferring = true
        task = Task { @MainActor in
            defer { transferring = false; retrying = false; task = nil; generation = UUID() }
            do {
                let file = try await BBMiniDownloadRecovery.run(isTransient: transientFailure, beforeRetry: {
                    generation = UUID()
                    retrying = true
                    bytes = 0
                    total = nil
                }) {
                    guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
                    return try await transfer(choice, bundle: bundle, digest: digest, profile: profile)
                }
                guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
                try Task.checkCancellation()
                guard BloomBoxProfileStore.active.id == profile else { throw BBPublicFetch.Failure.origin }
                finished(file, profile)
            } catch is CancellationError {
                return
            } catch {
                failure = failureMessage(error)
            }
        }
    }

    @MainActor private func transfer(_ choice: BBMiniDownloadCandidate, bundle: String?,
                                     digest: String?, profile: String) async throws -> BBMiniDownloadFile {
        guard BloomBoxProfileStore.active.id == profile else { throw BBPublicFetch.Failure.origin }
        let attempt = UUID()
        generation = attempt
        return try await BBPublicFetch.transfer(
            choice.url, kind: choice.kind == .ipa ? .package : .browserAPK,
            progress: { written, expected in
                Task { @MainActor in
                    guard generation == attempt else { return }
                    retrying = false
                    bytes = written
                    total = expected
                }
            }
        ) { local, final, html in
            guard !html else { throw BBPublicFetch.Failure.format }
            switch choice.kind {
            case .ipa:
                _ = try BBPackageInspection.check(local, final: final, bundle: bundle, digest: digest)
            case .apk:
                try BloomBoxArchive.validateAPK(local)
            }
            try Task.checkCancellation()
            return try BBMiniDownloadFile(copying: local, as: choice.kind)
        }
    }

    private func transientFailure(_ error: Error) -> Bool {
        switch error {
        case BBPublicFetch.Failure.connection, BBPublicFetch.Failure.timeout, BBPublicFetch.Failure.truncated:
            return true
        default:
            guard let network = error as? NWError else { return false }
            switch network {
            case .posix(let code):
                return [.ECONNRESET, .ECONNABORTED, .ENETDOWN, .ENETRESET, .ETIMEDOUT, .EPIPE].contains(code)
            default:
                return false
            }
        }
    }

    private func failureMessage(_ error: Error) -> String {
        if transientFailure(error) {
            return t("Se interrumpió la conexión y el segundo intento no terminó.",
                     "The connection was interrupted and the second attempt did not finish.")
        }
        switch error {
        case BBPublicFetch.Failure.space:
            return t("Falta espacio para guardar y revisar este archivo.", "Not enough space to save and check the file.")
        case BBPublicFetch.Failure.redirectDenied, BBPublicFetch.Failure.origin:
            return t("BloomBox no pudo confirmar el origen del archivo.", "BloomBox could not confirm the file source.")
        case BBPublicFetch.Failure.response, BBPublicFetch.Failure.format:
            return t("El servidor no entregó un archivo de descarga compatible.", "The server did not return a supported download.")
        case BBPublicFetch.Failure.busy:
            return t("Ya hay otra descarga o revisión en curso.", "Another download or review is in progress.")
        case BBPackageInspection.Failure.checksum, BBPackageInspection.Failure.bundle:
            return t("El archivo no coincide con el publicado en la ficha.", "The file does not match the one listed.")
        case BBPackageInspection.Failure.archive:
            return t("La descarga terminó, pero el archivo no es una IPA válida.", "The download completed, but the file is not a valid IPA.")
        default:
            return t("No se pudo completar la descarga en BloomBox.", "The download could not finish in BloomBox.")
        }
    }

}

// Web content only proposes URLs. No native script bridge, persistence,
// external schemes, session sharing, or WebKit writes to our filesystem.
private struct BBMiniDownloadWeb: UIViewRepresentable {
    let page: URL
    let pick: @MainActor (BBMiniDownloadCandidate) -> Void
    let failed: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: page))
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) { context.coordinator.owner = self }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.navigationDelegate = nil
        web.stopLoading()
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        var owner: BBMiniDownloadWeb
        private var lastMainPageLink: Date?
        init(owner: BBMiniDownloadWeb) { self.owner = owner }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, BBPublicFetch.validWebPage(url) else { decisionHandler(.cancel); return }
            let fromMainPage = action.sourceFrame.isMainFrame &&
                (action.sourceFrame.request.url?.host?.lowercased() == owner.page.host?.lowercased())
            if fromMainPage, action.navigationType == .linkActivated { lastMainPageLink = Date() }
            let direct = fromMainPage && (action.navigationType == .linkActivated || action.shouldPerformDownload)
            let afterTap = fromMainPage && lastMainPageLink.map { abs($0.timeIntervalSinceNow) <= 8 } == true
            let providerHandoff = fromMainPage && BBMiniDownloadKind.mediaFireHandoff(from: owner.page, to: url)
            // A main-page button may target an invisible frame. Propose only a package
            // for explicit native confirmation; never navigate that embedded frame.
            let isMainTarget = action.targetFrame?.isMainFrame != false
            if (isMainTarget || direct || providerHandoff),
               (direct || afterTap || url == owner.page || providerHandoff),
               (action.request.httpMethod ?? "GET") == "GET",
               BBPublicFetch.valid(url),
               let kind = BBMiniDownloadKind.infer(url: url) {
                decisionHandler(.cancel)
                lastMainPageLink = nil
                owner.pick(.init(url: url, kind: kind))
                return
            }
            guard isMainTarget else { decisionHandler(.cancel); return }
            guard url.host?.lowercased() == owner.page.host?.lowercased() else {
                decisionHandler(.cancel)
                if direct { owner.failed() }
                return
            }
            if action.targetFrame == nil {
                decisionHandler(.cancel)
                if direct, (action.request.httpMethod ?? "GET") == "GET" { webView.load(action.request) }
            } else { decisionHandler(.allow) }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigation: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            guard navigation.isForMainFrame, let response = navigation.response as? HTTPURLResponse,
                  let url = response.url, BBPublicFetch.validWebPage(url) else {
                decisionHandler(.cancel)
                return
            }
            let sameHost = url.host?.lowercased() == owner.page.host?.lowercased()
            let providerHandoff = BBMiniDownloadKind.mediaFireHandoff(from: owner.page, to: url)
            guard sameHost || providerHandoff else { decisionHandler(.cancel); return }
            let attachment = response.value(forHTTPHeaderField: "Content-Disposition")?
                .lowercased().hasPrefix("attachment") == true
            if (attachment || !navigation.canShowMIMEType),
               (200...299).contains(response.statusCode), BBPublicFetch.valid(url),
               let kind = BBMiniDownloadKind.infer(url: url, attachment: response.suggestedFilename, mime: response.mimeType) {
                decisionHandler(.cancel)
                lastMainPageLink = nil
                owner.pick(.init(url: url, kind: kind))
            } else if attachment || !navigation.canShowMIMEType {
                decisionHandler(.cancel)
                owner.failed()
            } else { decisionHandler(sameHost ? .allow : .cancel) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { owner.failed() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { owner.failed() }
        }
    }
}

private struct BBMiniDownloadDetents: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.presentationDetents([.medium, .large])
        } else {
            content
        }
    }
}

struct BBMiniDownloadRequest: Identifiable {
    let page: URL
    var bundle: String? = nil
    var digest: String? = nil
    var needsExternalConsent = true
    var directKind: BBMiniDownloadKind? = nil
    var stillAllowed: @MainActor () async -> Bool = { true }
    let id = UUID()
}

private struct BBMiniDownloadRoute: ViewModifier {
    @Binding var request: BBMiniDownloadRequest?
    let closeDetails: @MainActor () -> Void
    @Environment(\.bbMiniImport) private var importer
    @State private var ready: (BBMiniDownloadFile, String, Bool)?

    func body(content: Content) -> some View {
        content.sheet(item: $request, onDismiss: handoff) { current in
            BBMiniDownloadSheet(page: current.page, bundle: current.bundle, digest: current.digest,
                                directKind: current.directKind, needsExternalConsent: current.needsExternalConsent,
                                stillAllowed: {
                                    if current.needsExternalConsent && !BBExternalStoreConsent.accepted(
                                        UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)) { return false }
                                    return await current.stillAllowed()
                                }) { file, profile in
                ready = (file, profile, current.needsExternalConsent)
                request = nil
            }
        }
    }

    @MainActor private func handoff() {
        guard let (file, profile, external) = ready, let importer else { ready = nil; return }
        ready = nil
        guard BloomBoxProfileStore.active.id == profile,
              !external || BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
        else { return }
        closeDetails()
        NotificationCenter.default.post(name: Notification.Name("BloomBox.StoreImportReady"), object: nil)
        importer.open(file, profile)
    }
}

extension View {
    func bbMiniDownload(_ request: Binding<BBMiniDownloadRequest?>, closeDetails: @escaping @MainActor () -> Void) -> some View {
        modifier(BBMiniDownloadRoute(request: request, closeDetails: closeDetails))
    }
}

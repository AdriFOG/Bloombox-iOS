import SwiftUI
import WebKit
import Network

// Keep the reviewed download alive through the existing install chooser.
final class BBMiniDownloadFile: @unchecked Sendable {
    let folder: URL
    let url: URL

    init(copying source: URL, as type: BBMiniDownloadKind, moving: Bool = false, filename: String? = nil) throws {
        guard !type.isArchive else { throw BBPublicFetch.Failure.format }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("BloomBoxInstall-" + UUID().uuidString, isDirectory: true)
        let target = folder.appendingPathComponent(filename ?? "download." + type.rawValue)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        do {
            if moving { try fm.moveItem(at: source, to: target) }
            else { try fm.copyItem(at: source, to: target) }
        }
        catch { try? fm.removeItem(at: folder); throw error }
        self.folder = folder
        self.url = target
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

struct BBMiniImportAction {
    let open: @MainActor (BBMiniDownloadFile, String) -> Bool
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
    let kind: BBMiniDownloadKind? // nil: a Drive attachment whose extension is not known yet
    let id = UUID()
}

struct BBMiniDownloadSheet: View {
    let request: BBMiniDownloadRequest
    let started: @MainActor () -> Void
    private var page: URL { request.page }
    private var directKind: BBMiniDownloadKind? { request.directKind }
    private var needsExternalConsent: Bool { request.needsExternalConsent }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var candidate: BBMiniDownloadCandidate?
    @State private var failure: String?
    @State private var pageAllowed = false
    @State private var driveOriginal: URL?
    private var en: Bool { BloomBoxL10n.isEnglish }
    private func t(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: self.en) }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("Descarga en BloomBox", "Download in BloomBox")).font(.headline)
                    Text(verbatim: page.host ?? "").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                .accessibilityLabel(t("Cerrar", "Close"))
            }
            if let failure {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
                Button(directKind == nil && driveOriginal == nil ? t("Volver a la página", "Back to page") : t("Volver a la descarga", "Back to download")) { self.failure = nil }
                    .disabled(!pageAllowed)
            } else if pageAllowed, let driveOriginal {
                Button(t("Descargar archivo de Drive", "Download Drive file")) {
                    candidate = .init(url: driveOriginal, kind: nil)
                }.buttonStyle(.borderedProminent)
            } else if pageAllowed, let directKind {
                Text(page.lastPathComponent).font(.subheadline.monospaced()).lineLimit(2)
                Button(t("Descargar ", "Download ") + directKind.rawValue.uppercased()) {
                    candidate = .init(url: page, kind: directKind)
                }.buttonStyle(.borderedProminent)
            } else if pageAllowed {
                BBMiniDownloadWeb(page: page, pick: { propose($0) },
                                  failed: { failure = t("No se pudo abrir esta página en BloomBox.", "This page could not open in BloomBox.") })
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                ProgressView()
            }
            if directKind == nil || driveOriginal != nil {
                Button(t("Abrir página original en el navegador", "Open original page in browser")) {
                    let original = driveOriginal.map(BBDriveROMSource.browserPage(for:)) ?? page
                    guard BBPublicFetch.validWebPage(original), pageAllowed else { return }
                    openURL(original)
                }.font(.footnote).disabled(!pageAllowed)
            }
        }
        .padding(16)
        .modifier(BBMiniDownloadDetents())
        .task(id: page) {
            let url = page
            let valid = await Task.detached(priority: .utility) {
                BBPublicFetch.validWebPage(url) && (try? BBPublicFetch.address(url.host ?? "")) != nil
            }.value
            guard !Task.isCancelled else { return }
            if valid {
                pageAllowed = true
                if BBDriveROMSource(url) != nil { propose(.init(url: url, kind: nil)) }
            }
            else { failure = t("El origen no está disponible.", "This source is unavailable.") }
        }
        .confirmationDialog(t("¿Descargar este archivo?", "Download this file?"),
                            isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
                            titleVisibility: .visible, presenting: candidate) { choice in
            Button(choice.kind.map { t("Descargar ", "Download ") + $0.rawValue.uppercased() } ??
                   t("Descargar archivo de Drive", "Download Drive file")) {
                candidate = nil
                begin(choice)
            }
            Button(t("Cancelar", "Cancel"), role: .cancel) { candidate = nil }
        } message: { choice in
            Text((needsExternalConsent ? t("Origen sin revisar: ", "Unreviewed source: ") : t("Origen: ", "Source: ")) + (choice.url.host ?? "") +
                 (choice.kind?.isArchive == true
                  ? t(". BloomBox extraerá las apps para que puedas revisarlas. Si falla, guardará el original en Archivos.",
                      ". BloomBox will extract apps for review. If extraction fails, it will keep the original in Files.")
                  : t(". BloomBox verificará el archivo antes de abrir el instalador.", ". BloomBox will check the file before opening the installer.")))
        }
    }

    @MainActor private func propose(_ choice: BBMiniDownloadCandidate) {
        guard candidate == nil else { return }
        if choice.kind == nil { driveOriginal = choice.url }
        candidate = choice
    }

    @MainActor private func begin(_ choice: BBMiniDownloadCandidate) {
        let downloadURL = choice.kind == nil ? resolveDriveURL(choice.url) : choice.url
        guard BBPublicFetch.valid(downloadURL),
              choice.kind != .apk || (request.bundle == nil && request.digest == nil) else {
            failure = t("Archivo no compatible.", "Unsupported file.")
            return
        }
        let download = BBAppDownload(choice: choice, request: request, profile: BloomBoxProfileStore.active.id)
        BloomDownloadCenter.shared.enqueue(name: request.name, profile: download.profile,
            external: needsExternalConsent, artwork: request.artwork, describe: download.failureMessage, work: download.run)
        started()
    }
}

// Captures the confirmed source and its checks, not the WebView or sheet state.
private struct BBAppDownload: Sendable {
    let choice: BBMiniDownloadCandidate
    let request: BBMiniDownloadRequest
    let profile: String
    private var bundle: String? { request.bundle }
    private var digest: String? { request.digest }
    private var en: Bool { BloomBoxL10n.isEnglish }
    private func t(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: self.en) }

    private struct Selection: Sendable {
        let apps: BBDownloadArchive.Apps
        let final: URL
    }
    private enum Download: Sendable {
        case checked(BBMiniDownloadFile)
        case select(Selection)
    }

    @MainActor private func stillAllowed() async -> Bool {
        func permitted() -> Bool {
            !Task.isCancelled && profile == BloomBoxProfileStore.active.id && (!request.needsExternalConsent ||
                BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)))
        }
        guard permitted(), await request.stillAllowed() else { return false }
        return permitted()
    }

    @MainActor func run(_ job: BloomDownload) async throws -> BloomDownload.Phase {
        let file = try await BBMiniDownloadRecovery.run(isTransient: transientFailure, beforeRetry: {
            job.retry()
        }) {
            guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
            return try await transfer(job)
        }
        guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
        try Task.checkCancellation()
        switch file {
        case .checked(let verified): return .app(verified, stillAllowed)
        case .select(let pending):
            return .choose(pending.apps.candidates.map(\.id)) { index in
                { job in
                    job.checking()
                    guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
                    let package = pending.apps.candidates[index]
                    let file = try await Self.verify(package, in: pending, bundle: bundle, digest: digest, allowed: { await stillAllowed() })
                    guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
                    try Task.checkCancellation()
                    return .app(file, stillAllowed)
                }
            }
        }
    }

    @MainActor private func transfer(_ job: BloomDownload) async throws -> Download {
        let allowsAPK = bundle == nil && digest == nil
        let progress = job.progress()
        if let kind = choice.kind {
            return try await BBPublicFetch.transfer(
                choice.url, kind: kind.isArchive ? .appArchive : (kind == .apk ? .browserAPK : .package),
                progress: progress
            ) { local, final, html in
                await job.checking()
                guard !html else { throw BBPublicFetch.Failure.format }
                guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
                try Task.checkCancellation()
                return try await Self.prepare(local, final: final, kind: kind, allowsAPK: allowsAPK,
                                              bundle: bundle, digest: digest, allowed: { await stillAllowed() })
            }
        }
        return try await BBPublicFetch.downloadDriveApp(choice.url, progress: progress) { local, final, filename in
            await job.checking()
            guard let kind = BBMiniDownloadKind.infer(url: final, attachment: filename) else {
                throw BBPublicFetch.Failure.format
            }
            guard await stillAllowed() else { throw BBPublicFetch.Failure.origin }
            try Task.checkCancellation()
            return try await Self.prepare(local, final: final, kind: kind, allowsAPK: allowsAPK,
                                          bundle: bundle, digest: digest, filename: filename, allowed: { await stillAllowed() })
        }
    }

    nonisolated private static func prepare(_ local: URL, final: URL, kind: BBMiniDownloadKind,
                                            allowsAPK: Bool, bundle: String?, digest: String?,
                                            filename: String? = nil, allowed: @Sendable () async -> Bool) async throws -> Download {
        if kind.isArchive {
            guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            else { throw BBPublicFetch.Failure.format }
            let apps = try await BBDownloadArchive.stageApps(local, kind: kind, allowsAPK: allowsAPK, documents: documents, filename: filename, allowed: allowed)
            let pending = Selection(apps: apps, final: final)
            if apps.candidates.count == 1, let only = apps.candidates.first {
                return .checked(try await verify(only, in: pending, bundle: bundle, digest: digest, allowed: allowed))
            }
            return .select(pending)
        }
        return .checked(try checkedFile(local, kind: kind, final: final, bundle: bundle, digest: digest, moving: false, filename: filename))
    }

    nonisolated private static func checkedFile(_ local: URL, kind: BBMiniDownloadKind, final: URL,
                                                bundle: String?, digest: String?, moving: Bool, filename: String? = nil) throws -> BBMiniDownloadFile {
        if moving {
            guard let size = try local.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw BBPublicFetch.Failure.format }
            do { try BBPublicFetch.checkDisk(local, stored: size, target: size) }
            catch { throw BBDownloadArchive.Problem.space }
        }
        switch kind {
        case .ipa, .tipa:
            _ = try BBPackageInspection.check(local, final: final, bundle: bundle, digest: digest)
        case .apk where bundle == nil && digest == nil:
            try BloomBoxArchive.validateAPK(local)
        default: throw BBPublicFetch.Failure.format
        }
        try Task.checkCancellation()
        return try BBMiniDownloadFile(copying: local, as: kind, moving: moving, filename: filename)
    }

    nonisolated private static func verify(_ package: BBDownloadArchive.Package, in pending: Selection,
                                           bundle: String?, digest: String?, allowed: @Sendable () async -> Bool) async throws -> BBMiniDownloadFile {
        try await pending.apps.review(package, allowed: allowed) { url, kind in
            try checkedFile(url, kind: kind, final: pending.final, bundle: bundle, digest: digest, moving: true)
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

    func failureMessage(_ error: Error) -> String {
        if transientFailure(error) {
            return t("Se interrumpió la conexión y el segundo intento no terminó.",
                     "The connection was interrupted and the second attempt did not finish.")
        }
        switch error {
        case let issue as BBDownloadArchive.Failure:
            return issue.message(english: en)
        case BBPublicFetch.Failure.space:
            return t("Falta espacio para guardar y revisar este archivo.", "Not enough space to save and check the file.")
        case BBPublicFetch.Failure.drivePage where choice.kind == nil,
             BBPublicFetch.Failure.redirectDenied where choice.kind == nil:
            return t("Drive no entregó un archivo. Puede faltar acceso, haberse agotado la cuota o ya no existir. Abre la página original para comprobarlo.",
                     "Drive did not return a file. Access may be restricted, the quota reached, or the file removed. Open the original page to check.")
        case BBPublicFetch.Failure.redirectDenied, BBPublicFetch.Failure.origin:
            return t("BloomBox no pudo confirmar el origen del archivo.", "BloomBox could not confirm the file source.")
        case BBPublicFetch.Failure.response, BBPublicFetch.Failure.format:
            return t("El servidor no entregó un archivo de descarga compatible.", "The server did not return a supported download.")
        case BBPublicFetch.Failure.busy:
            return t("Ya hay otra descarga o revisión en curso.", "Another download or review is in progress.")
        case BBPackageInspection.Failure.checksum:
            return t("La huella SHA-256 de la IPA no coincide con la ficha.",
                     "The IPA’s SHA-256 checksum does not match the listing.")
        case BBPackageInspection.Failure.bundle:
            return t("El identificador de la app en la IPA no coincide con la ficha.",
                     "The IPA’s app identifier does not match the listing.")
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
            // Only an explicit navigation from the trusted top page may propose
            // an off-host Drive file. The WebView never writes package bytes.
            if fromMainPage, action.navigationType == .linkActivated,
               action.targetFrame?.isMainFrame != false,
               (action.request.httpMethod ?? "GET") == "GET",
               BBDriveROMSource(url) != nil {
                decisionHandler(.cancel)
                lastMainPageLink = nil
                owner.pick(.init(url: url, kind: nil))
                return
            }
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

struct BBMiniDownloadRequest: Identifiable, Sendable {
    let page: URL
    let name: String
    var bundle: String? = nil
    var digest: String? = nil
    var needsExternalConsent = true
    var directKind: BBMiniDownloadKind? = nil
    var artwork: BloomDownloadArtwork? = nil
    var stillAllowed: @MainActor @Sendable () async -> Bool = { true }
    let id = UUID()
}

private struct BBMiniDownloadRoute: ViewModifier {
    @Binding var request: BBMiniDownloadRequest?
    let closeDetails: @MainActor () -> Void
    @State private var queued = false

    func body(content: Content) -> some View {
        content.sheet(item: $request, onDismiss: {
            if queued {
                queued = false
                closeDetails()
            }
        }) { current in
            BBMiniDownloadSheet(request: current) {
                queued = true
                request = nil
            }
        }
    }
}

extension View {
    func bbMiniDownload(_ request: Binding<BBMiniDownloadRequest?>, closeDetails: @escaping @MainActor () -> Void) -> some View {
        modifier(BBMiniDownloadRoute(request: request, closeDetails: closeDetails))
    }
}

import SwiftUI
import Combine
import UIKit
import WebKit
import LocalAuthentication
import AVFoundation

@objc(BloomBariController)
final class BloomBariController: UIViewController {
    private let panel = SigningModel()
    override func viewDidLoad() {
        super.viewDidLoad()
        panel.context = extensionContext
        let host = UIHostingController(rootView: SigningPanel(model: panel))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        panel.context = extensionContext
        BariActive(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        BariActive(false)
    }
}

struct Response: Decodable {
    var active: String?
    var running: String?
    var previous: String?
    var registered: [RegisteredApp]?
    var signedIn: Bool?
    var groups: [String]?
    var identity: Data?
    var passphrase: String?
    var versions: [String]?
    var package: Package?
    var output: String?
    var fallback: Bool?
    var page: URL?
    var external: URL?
    var reload: Bool?
    var closed: Bool?
    var working: Bool?
    var waiting: Bool?
    var question: Prompt?
    var percent: Int?
    var note: String?
    var error: String?
    var message: String?
}

enum Engine {
    private static let queue = DispatchQueue(label: "org.bloom.firmas.engine")
    static func request(_ body: [String: Any]) async throws -> Response {
        let json = try JSONSerialization.data(withJSONObject: body)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let bundle = Bundle.main
                    guard let exe = bundle.executablePath, bundle.bundleURL.pathExtension == "appex",
                          let pointer = BariCall(exe, bundle.bundlePath, String(decoding: json, as: UTF8.self)) else {
                        throw CocoaError(.executableLoad)
                    }
                    defer { free(pointer) }
                    let reply = try JSONDecoder().decode(Response.self, from: Data(String(cString: pointer).utf8))
                    continuation.resume(returning: reply)
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}

@MainActor
final class SigningModel: ObservableObject {
    weak var context: NSExtensionContext?
    @Published var unlocked = false
    @Published var busy = false
    @Published var working = false
    @Published var percent: Int?
    @Published var question: Prompt?
    @Published var waiting = false
    @Published var note = ""
    @Published var registered: [RegisteredApp] = []
    @Published var signedIn = false
    @Published var versions: [String] = []
    @Published var active: String?
    @Published var previous: String?
    @Published var restart = false
    @Published var page: URL?
    var bookmark: String?
    var initialRequestHandled = false
    @Published var requestHostIPA = false
    @Published var requestLocalIPA = false
    @Published var inventoryLoaded = false

    var destination: String {
        let item = context?.inputItems.first as? NSExtensionItem
        return item?.userInfo?["BloomDestination"] as? String ?? "panel"
    }

    var preparing: Bool {
        let item = context?.inputItems.first as? NSExtensionItem
        return item?.userInfo?["BloomDestination"] as? String == "setup"
    }

    func prepareLatest() async {
        guard unlocked, preparing, !restart, !working, !busy,
              let latest = versions.max(by: { $0.compare($1, options: .numeric) == .orderedAscending }),
              (active?.compare(latest, options: .numeric) ?? .orderedAscending) == .orderedAscending
        else { return }
        await run("approve", ["version": latest])
    }

    func routeAfterUnlock() async {
        guard !initialRequestHandled, unlocked, !restart else { return }
        if preparing {
            initialRequestHandled = true
            await prepareLatest()
            return
        }
        guard active != nil else { return }
        initialRequestHandled = true
        let item = context?.inputItems.first as? NSExtensionItem
        let route = item?.userInfo?["BloomDestination"] as? String ?? "panel"
        if route == "picker" {
            installing = true
            requestLocalIPA = true
            return
        }
        if route == "expiry" || route == "renewal" {
            await run("inventory")
            return
        }
        if route == "renewHost" {
            installing = true
            requestHostIPA = true
            return
        }
        if route == "refreshRegistered" {
            await run("inventory")
            guard page == nil, error == nil else { return }
            guard !registered.isEmpty else {
                message = "No hay apps registradas en BariStore. Para renovar BloomBox, elige su IPA desde Aplicaciones."
                return
            }
            message = "Renovando las apps de BariStore…"
            await run("refresh")
            return
        }
        if route == "ram" {
            ramOnly = true
            memory = true
        }
        if ["installIPA", "signIPA"].contains(route) {
            installing = route == "installIPA"
            let type = "com.bloombox.ipa-archive"
            guard let provider = item?.attachments?.first(where: { $0.hasItemConformingToTypeIdentifier(type) }) else {
                error = "Vuelve a elegir la IPA en el panel de Firmas."
                return
            }
            await inspect(nil, provider: provider, type: type)
            return
        }
        guard ["account", "certs", "pairing", "install", "apps", "loopback", "sources",
               "storage", "enterprises", "anisette", "help", "appids"].contains(route) else {
            await run("inventory")
            return
        }
        await openPage(route)
    }

    func openPage(_ route: String) async {
        bookmark = route
        await run("page")
    }
    @Published var installing = false
    @Published var memory = false
    @Published var ramOnly = false
    @Published var package: Package?
    @Published var output: URL?
    @Published var generation = UUID()
    @Published var message = ""
    @Published var error: String?
    private var polling = false
    private var hostGroups: [String] = []
    private var suggestAfterLogin = false

    func unlock() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let auth = LAContext()
            guard try await auth.evaluatePolicy(.deviceOwnerAuthentication,
                localizedReason: "Acceder a tus firmas y al emparejamiento de BloomBox") else { return }
            var directory = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Firmas", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete])
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try directory.setResourceValues(attributes)
            let result = try await Engine.request(["op":"initialize", "root":directory.path,
                "host":Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().path,
                "languages":Locale.preferredLanguages, "ios":UIDevice.current.systemVersion])
            receive(result)
            hostGroups = result.groups ?? []
            unlocked = result.error == nil
        } catch is LAError {
            self.error = "Desbloquea con Face ID o con el código del iPhone para continuar."
        } catch {
            self.error = "No se pudo iniciar Python 3.13. Revisa la firma de la extensión y sus componentes."
        }
    }

    func discardOutput() {
        if let output { try? FileManager.default.removeItem(at: output) }
        output = nil
    }

    func inspect(_ source: URL?, provider: NSItemProvider? = nil, type: String = "", requireHost: Bool = false) async {
        guard !busy, !working else { return }
        busy = true
        message = ""
        let token = UUID().uuidString
        var phase = provider == nil ? "Abrir el archivo de Archivos o iCloud" : "Recibir la copia de BloomBox"
        do {
            if let provider {
                do {
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, failure in
                            do {
                                if let failure { throw failure }
                                guard let url else { throw CocoaError(.fileReadUnknown) }
                                try LocalFiles.stage(url, token: token, representation: true)
                                continuation.resume()
                            } catch { continuation.resume(throwing: error) }
                        }
                    }
                } catch {
                    let bytes = "com.bloombox.ipa-bytes"
                    guard provider.hasItemConformingToTypeIdentifier(bytes) else { throw error }
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        _ = provider.loadDataRepresentation(forTypeIdentifier: bytes) { data, failure in
                            do {
                                if let failure { throw failure }
                                guard let data, !data.isEmpty, data.count <= 24 * 1024 * 1024 else {
                                    throw CocoaError(.fileReadCorruptFile)
                                }
                                try LocalFiles.write(token: token) { try $0.write(contentsOf: data) }
                                continuation.resume()
                            } catch { continuation.resume(throwing: error) }
                        }
                    }
                }
            } else if let source {
                try await Task.detached(priority: .userInitiated) {
                    try LocalFiles.stage(source, token: token)
                }.value
            } else { throw CocoaError(.fileNoSuchFile) }
            phase = "Revisar el contenido de la IPA"
            let reply = try await Engine.request(["op":"inspect", "token":token])
            if requireHost, let package = reply.package, !package.host {
                if let staged = try? LocalFiles.location("Inbox", token: token) {
                    try? FileManager.default.removeItem(at: staged)
                }
                self.error = "Elige la IPA completa de BloomBox para renovar esta instalación."
                busy = false
                return
            }
            if reply.package == nil, let url = try? LocalFiles.location("Inbox", token: token) {
                try? FileManager.default.removeItem(at: url)
            }
            receive(reply)
            if reply.fallback == true { receive(try await Engine.request(["op":"page"])) }
        } catch {
            if let staged = try? LocalFiles.location("Inbox", token: token) {
                try? FileManager.default.removeItem(at: staged)
            }
            let failure = error as NSError
            self.error = "\(phase) falló (\(failure.domain) \(failure.code)). Comprueba la descarga en Archivos y el espacio libre. Puedes volver a elegir la IPA en Firmas."
        }
        busy = false
    }

    func receive(_ response: Response) {
        if let registered = response.registered {
            self.registered = registered
            inventoryLoaded = true
        }
        if let signedIn = response.signedIn { self.signedIn = signedIn }
        if let package = response.package { self.package = package }
        if let token = response.output {
            output = try? LocalFiles.location("Output", token: token)
        }
        if let list = response.versions {
            versions = list
            active = response.active
            previous = response.previous
            restart = response.running != nil && response.running != active
        }
        if let url = response.page, url.scheme == "http", url.host == "127.0.0.1", url.port != nil {
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            page = url
        }
        if response.closed == true { page = nil; bookmark = nil }
        if response.reload == true { generation = UUID() }
        if let url = response.external, ["clashmi", "shortcuts", "https"].contains(url.scheme ?? "") {
            context?.open(url) { [weak self] ok in
                if !ok { Task { @MainActor in self?.error = "iOS no permitió abrir el enlace desde la extensión." } }
            }
        }
        if let working = response.working {
            self.working = working
            percent = response.percent
            question = response.question
            note = response.note ?? ""
            waiting = response.waiting ?? false
        }
        if let message = response.message { self.message = message }
        if let error = response.error { message = ""; self.error = error }
    }

    func run(_ op: String, _ args: [String: Any] = [:]) async {
        guard unlocked, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if op == "login" || op == "adopt" { suggestAfterLogin = true }
            let reply = try await Engine.request(args.merging(["op": op]) { _, new in new })
            receive(reply)
            if reply.working != true { suggestAfterLogin = false }
            if reply.fallback == true, op != "page" {
                receive(try await Engine.request(["op":"page"]))
            } else if reply.closed == true {
                try await updateInventory()
            }
        } catch { self.error = "Se perdió la respuesta de BariStore." }
    }

    private func updateInventory() async throws {
        let state = try await Engine.request(["op":"inventory"])
        receive(state)
        if state.fallback == true { receive(try await Engine.request(["op":"page"])) }
    }

    func poll() async {
        guard page != nil || working, !polling, !busy else { return }
        polling = true
        defer { polling = false }
        do {
            let reply = try await Engine.request(["op":"poll"])
            receive(reply)
            if let data = reply.identity, let password = reply.passphrase {
                receiveIdentity(data, password: password)
                return
            }
            if reply.working == false && suggestAfterLogin {
                suggestAfterLogin = false
                if reply.error == nil && canLink { offerJITLess = true }
            }
            if reply.fallback == true || reply.closed == true || reply.working == false {
                busy = true
                defer { busy = false }
                if reply.fallback == true {
                    receive(try await Engine.request(["op":"page"]))
                } else {
                    try await updateInventory()
                }
            }
        } catch { self.error = "No se pudo consultar el estado." }
    }

    @Published var offerJITLess = false
    @Published var manualPassword: String?
    private var pendingIdentity: Data?
    var canLink: Bool {
        guard let item = context?.inputItems.first as? NSExtensionItem,
              let id = item.userInfo?["BBRequest"] as? String else { return false }
        return UUID(uuidString: id) != nil
    }

    // An App Group proves membership without putting any secrets in it.
    private func receiveIdentity(_ data: Data, password: String) {
        guard canLink, let item = context?.inputItems.first as? NSExtensionItem,
              let id = item.userInfo?["BBRequest"] as? String else { return }
        pendingIdentity = data
        if let group = item.userInfo?["BBGroup"] as? String, group.hasPrefix("group."), hostGroups.contains(group),
           let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
           let proof = try? Data(contentsOf: base.appendingPathComponent(".bb-" + id)),
           proof == Data(id.utf8) {
            deliver(password: password)
        } else {
            // A share extension cannot assume its caller is the containing app.
            // Without shared membership the password never leaves this view.
            manualPassword = password
        }
    }

    func deliver(password: String? = nil) {
        guard let data = pendingIdentity, let input = context?.inputItems.first as? NSExtensionItem,
              let request = input.userInfo?["BBRequest"] as? String else { return }
        let reply = NSExtensionItem()
        var values: [String: Any] = ["BBRequest":request, "BBIdentity":data]
        if let password { values["BBPassword"] = password }
        reply.userInfo = values
        pendingIdentity = nil
        manualPassword = nil
        context?.completeRequest(returningItems: [reply], completionHandler: nil)
    }

    func finish() {
        pendingIdentity = nil
        manualPassword = nil
        discardOutput()
        context?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}

struct SigningPanel: View {
    @ObservedObject var model: SigningModel
    @Environment(\.scenePhase) private var phase
    @State private var pending: String?
    private let tick = Timer.publish(every: 0.55, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            Group {
                if let password = model.manualPassword {
                    VStack(spacing: 18) {
                        Text("Vincular JITLess").font(.title2.bold())
                        Text("Esta instalación no comparte grupo con BloomBox. Anota esta contraseña temporal. Escríbela solo al volver a BloomBox.")
                        Text(password).font(.system(.body, design: .monospaced)).privacySensitive()
                        Button("Continuar en BloomBox") { model.deliver() }.buttonStyle(.borderedProminent)
                    }.padding()
                } else if let url = model.page {
                    LocalPage(url: url, model: model).id(model.generation)
                } else if model.working {
                    SigningProgress(model: model)
                } else if model.unlocked && model.preparing {
                    VStack(spacing: 18) {
                        if model.busy {
                            ProgressView("Descargando y verificando BariStore…")
                        } else if let version = model.active, model.versions.isEmpty || model.restart {
                            Label("BariStore \(version) listo", systemImage: "checkmark.shield")
                                .font(.title2.bold())
                            Text("Continúa para revisar la conexión e iniciar sesión.")
                            Button("Continuar") { model.finish() }.buttonStyle(.borderedProminent)
                        } else {
                            Text("Comprueba la conexión para descargar BariStore desde GitHub · barismd.")
                            Button("Reintentar") { Task { await model.prepareLatest() } }
                        }
                    }.padding(24)
                } else if model.unlocked, model.active != nil, !model.restart,
                          ["expiry", "renewal", "refreshRegistered"].contains(model.destination) {
                    BloomRegistrationPage(model: model, readOnly: model.destination == "expiry")
                } else if model.unlocked, model.active != nil, !model.restart,
                          ["picker", "ram"].contains(model.destination) {
                    BloomPackagePage(model: model, host: model.destination == "ram")
                } else if model.unlocked {
                    Form {
                        Section {
                            HStack(spacing: 14) {
                                Image(systemName: "signature")
                                    .font(.title).foregroundStyle(.white)
                                    .frame(width: 54, height: 54)
                                    .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 16))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("BloomBox").font(.title2.bold())
                                    Label("Panel protegido", systemImage: "lock.fill")
                                        .foregroundStyle(.secondary).font(.footnote)
                                }
                            }
                        }
                        Section {
                            if let version = model.active {
                                Label("BariStore \(version)", systemImage: "checkmark.shield.fill")
                                if model.restart {
                                    Text("Cierra y vuelve a abrir Firmas para usar la versión seleccionada.")
                                } else {
                                    IPAControls(model: model)
                                    Button {
                                        model.message = "Renovando las apps de BariStore…"
                                        Task { await model.run("refresh") }
                                    } label: { Label("Renovar", systemImage: "arrow.clockwise") }
                                    if !model.message.isEmpty { Text(model.message).font(.callout) }
                                    Button("Configurar BariStore") { Task { await model.run("page") } }
                                }
                            } else {
                                Text("Elige una versión oficial para empezar.")
                            }
                        } header: { Text("En este iPhone") }
                        footer: { Text("Para renovar necesitas la VPN local. Puedes usar Wi-Fi o datos móviles. Si se solicita, activa el modo avión, pulsa Check y desactívalo al terminar. Mantén el panel abierto.") }
                        if model.active != nil && !model.restart {
                            BariIdentities(model: model).disabled(model.output != nil)

                        }
                        Section("Versiones autorizadas") {
                            ForEach(model.versions.filter { $0 != model.active }, id: \.self) { version in
                                Button("Descargar \(version) de barismd") { pending = version }
                            }
                            if let previous = model.previous {
                                Button("Volver a \(previous)") { pending = "rollback" }
                            }
                            if model.versions.isEmpty && model.previous == nil {
                                Text("Tienes la versión más reciente verificada por BloomBox.")
                            }
                            Text("Cada cambio requiere tu aprobación. Se conservan los datos de la cuenta.").font(.footnote)
                        }.disabled(model.output != nil)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Firmas de BloomBox", systemImage: "lock.shield")
                    } description: {
                        if model.destination == "refreshRegistered" {
                            Text("Al desbloquear se iniciará la renovación de las apps registradas por BariStore. Puedes cerrar sin renovar.")
                        } else {
                            Text("Accede con Face ID o con tu código. Los datos de BariStore se guardan en esta extensión.")
                        }
                    } actions: {
                        Button(model.destination == "refreshRegistered" ? "Desbloquear y renovar" : "Desbloquear") { Task { await model.unlock() } }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .tint(.indigo)
            .navigationTitle(model.page == nil ? "Firmas" : "BariStore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.page == nil ? "Cerrar" : "Volver") {
                        if model.page == nil { model.finish() }
                        else { Task { await model.run("close") } }
                    }
                    .disabled(model.busy || model.working || model.output != nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.busy { ProgressView() }
                }
            }
            .disabled(model.busy)
        }
        .interactiveDismissDisabled()
        .task(id: model.unlocked ? (model.active ?? "setup") : nil) {
            await model.routeAfterUnlock()
        }
        .onReceive(tick) { _ in Task { await model.poll() } }
        .onChange(of: phase) { _, value in BariActive(value == .active) }
        .confirmationDialog("¿Usar el certificado de BariStore para JITLess?", isPresented: $model.offerJITLess, titleVisibility: .visible) {
            Button("Configurar JITLess") { Task { await model.run("jitless") } }
            Button("Ahora no", role: .cancel) {}
        } message: {
            Text("BloomBox guardará una copia en el llavero de este iPhone para firmar invitadas. Si falta un certificado se pedirá permiso antes de solicitarlo.")
        }
        .confirmationDialog("¿Aplicar el cambio de BariStore?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { value in
                Button(value == "rollback" ? "Restaurar versión anterior" : "Aprobar \(value)") {
                    Task { await model.run(value == "rollback" ? value : "approve", ["version":value]) }
                }
                Button("Cancelar", role: .cancel) {}
        }
        .alert("BloomBox", isPresented: Binding(get: { model.error != nil },
            set: { if !$0 { model.error = nil } })) {
            Button("Aceptar") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
}

struct LocalPage: UIViewRepresentable {
    let url: URL
    let model: SigningModel

    final class Delegate: NSObject, WKNavigationDelegate {
        let parent: LocalPage
        init(_ parent: LocalPage) { self.parent = parent }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let candidate = action.request.url, candidate.scheme == "http",
                  candidate.host == "127.0.0.1", candidate.port == parent.url.port,
                  candidate.path == parent.url.path, action.targetFrame?.isMainFrame == true else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.load(URLRequest(url: parent.url))
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.model.error = "No se pudo abrir la página local. Vuelve e intenta de nuevo."
        }
    }

    func makeCoordinator() -> Delegate { Delegate(self) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        // Use only the public page's ephemeral navigation state. No script
        // reads cookies, inputs, secrets or changes the downloaded package.
        if let bookmark = model.bookmark {
            let tab = bookmark == "apps" ? "apps" : "options"
            var pages = [["kind":"home"]]
            if bookmark != "apps" { pages.append(["kind":bookmark]) }
            let state: [String: Any] = ["tab":tab, "stacks":[tab:pages]]
            if let data = try? JSONSerialization.data(withJSONObject: state),
               let json = String(data: data, encoding: .utf8) {
                let source = "if (!sessionStorage.getItem('nav')) sessionStorage.setItem('nav',JSON.stringify(\(json)));"
                config.userContentController.addUserScript(WKUserScript(source: source,
                    injectionTime: .atDocumentStart, forMainFrameOnly: true))
            }
        }
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Delegate) {
        view.stopLoading()
        view.navigationDelegate = nil
    }
}

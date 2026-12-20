import SwiftUI
import UniformTypeIdentifiers

private struct BloomBoxPairingExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.propertyList] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BloomBoxJITSetup: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("LCJITEnablerType", store: LCUtils.appGroupUserDefault) private var provider = JITEnablerType.SideJITServer.rawValue
    @ObservedObject private var session = LiveBoardJITSession.shared
    @ObservedObject private var pairing = ManzanaOnDevicePairing.shared
    @AppStorage("BloomBoxJITRemotePort", store: LCUtils.appGroupUserDefault) private var remotePortOverride = ""
    // Same explicit opt-in exposed under LiveContainer Developer Settings.
    // Never turn this on automatically: it affects all private guest containers.
    @AppStorage("LCSharePrivateDataWithLiveProcess") private var sharePrivateDataWithLiveProcess = false
    @State private var importing = false
    @State private var exportingPairing = false
    @State private var confirmingPairingExport = false
    @State private var pendingPairingExport: PairingExportSource?

    private enum PairingExportSource {
        case installer, jit, sideStore

        var filename: String {
            switch self {
            case .installer: return "BloomBox-Siboot-SECRET-DoNotShare"
            case .jit: return "BloomBox-JIT-SECRET-DoNotShare"
            case .sideStore: return "BloomBox-SideStore-SECRET-DoNotShare"
            }
        }

        func read(from storage: BloomBoxJITPairingStorage) throws -> Data {
            switch self {
            case .installer: return try storage.readInstallerSeed()
            case .jit: return try storage.readCurrentPairing()
            case .sideStore: return try storage.readSideStoreRemote()
            }
        }
    }
    @State private var exportDocument: BloomBoxPairingExportDocument?
    @State private var exportName = "BloomBox-Pairing"
    @State private var exportStatus: String?
    @State private var pairingSourceSummary: [String] = []
    @State private var hasPairing = (try? BloomBoxJITPairingStorage().load()) != nil
    @AppStorage("BloomBoxJITSyncWithSideStore", store: LCUtils.appGroupUserDefault)
    private var automaticPairing = true
    // Preserve current users' working JIT on upgrade. Turning this OFF
    // disables automatic and explicit Built-in JIT requests on future launches.
    @AppStorage("BloomBoxJITMainEnabled", store: LCUtils.appGroupUserDefault)
    private var mainJITEnabled = true
    // Experimental UI-only rehearsal for GIF/video recording. Never writes to
    // pairing files, VPN, JIT provider, private data access or JIT preferences.
    @AppStorage("BloomBoxJITDemoUnconfigured", store: LCUtils.appGroupUserDefault)
    private var demoUnconfigured = false
    @State private var demoSwitchOn = false
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"
    @Environment(\.scenePhase) private var scenePhase
    @State private var syncMessage: String?
    @State private var pendingReview: BloomBoxPairingReview?
    @State private var currentFingerprint: String?
    @State private var confirmingReview: BloomBoxPairingReview?
    @State private var lastPairingVerified: Date?

    private var englishUI: Bool {
        preferredLanguage == "en" ||
        (preferredLanguage == "system" &&
         (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en"))
    }

    private func words(_ spanish: String, _ english: String) -> String {
        BloomBoxL10n.pick(spanish, english, useEnglish: englishUI)
    }
    // Only the preview switch is fictional; the real state is never changed
    // during the recording simulation.
    private var pairingSwitch: Binding<Bool> {
        Binding(
            get: { demoUnconfigured ? false : automaticPairing },
            set: { if !demoUnconfigured { automaticPairing = $0 } }
        )
    }

    private var activationSwitch: Binding<Bool> {
        Binding(
            get: {
                demoUnconfigured ? demoSwitchOn :
                    (mainJITEnabled && provider == JITEnablerType.BuiltIn.rawValue)
            },
            set: { enabled in
                if demoUnconfigured {
                    demoSwitchOn = enabled
                } else {
                    mainJITEnabled = enabled
                    if enabled { provider = JITEnablerType.BuiltIn.rawValue }
                }
            }
        )
    }

    let embedded: Bool

    init(embedded: Bool = false) {
        self.embedded = embedded
    }

    var body: some View {
        Group {
            if demoUnconfigured {
                // A fully interactive rehearsal of the normal onboarding flow.
                // The real controls below are not reached while rehearsing.
                BloomBoxJITRecordingFlow(englishUI: englishUI) {
                    demoUnconfigured = false
                    dismiss()
                }
            } else if embedded {
                if #available(iOS 16.0, *) {
                    jitForm.scrollContentBackground(.hidden).navigationTitle("JIT")
                } else {
                    jitForm.navigationTitle("JIT")
                }
            } else {
                NavigationView {
                    jitForm
                        .navigationTitle("JIT setup")
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { dismiss() }
                            }
                        }
                }.navigationViewStyle(.stack)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], onCompletion: importPairing)
        .fileExporter(isPresented: $exportingPairing, document: exportDocument,
                      contentType: .propertyList, defaultFilename: exportName) { result in
            exportDocument = nil
            switch result {
            case .success: exportStatus = words("Copia guardada en Archivos.", "Copy saved to Files.")
            case .failure: exportStatus = words("No se pudo exportar la copia.", "Could not export the copy.")
            }
        }
        .alert(words("Exportar clave privada", "Export private key"), isPresented: $confirmingPairingExport) {
            Button(words("Exportar sin cifrar", "Export unencrypted"), role: .destructive) {
                guard let source = pendingPairingExport else { return }
                pendingPairingExport = nil
                exportPairing(source.filename) { try source.read(from: $0) }
            }
            Button(words("Cancelar", "Cancel"), role: .cancel) {
                pendingPairingExport = nil
            }
        } message: {
            Text(words(
                "Esta copia contiene una clave privada de confianza del dispositivo y NO está cifrada. Cualquier persona con acceso al archivo podrá copiarla. Guárdala solo en una ubicación local de confianza; no la envíes ni la subas a la nube.",
                "This copy contains a device trust private key and is NOT encrypted. Anyone with access to the file can copy it. Save it only to a trusted local location; do not send it or upload it to cloud storage."
            ))
        }
        .onAppear { refreshPairing() }
        .onChange(of: demoUnconfigured) { enabled in
            if enabled { demoSwitchOn = false }
            refreshPairing()
        }
        .onChange(of: automaticPairing) { _ in refreshPairing() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { refreshPairing() }
        }
        .onChange(of: pairing.phase) { phase in
            guard !demoUnconfigured else { return }
            guard case .paired = phase else { return }
            hasPairing = true
            refreshPairing()
            provider = JITEnablerType.BuiltIn.rawValue
            session.message = words("Pairing guardado. Conecta LocalDevVPN o Clash Mi con Loopback y prepara el dispositivo.",
                                    "Pairing saved. Connect LocalDevVPN or Clash Mi with Loopback, then prepare the device.")
        }
    }

    // The everyday screen only needs one pairing switch, its real status and a
    // route to every existing expert control. None of those settings are removed.
    private var jitForm: some View {
        Form {
            if demoUnconfigured {
                Section {
                    Label(words("Modo demostración · sin configurar", "Demo mode · not configured"),
                          systemImage: "video.badge.waveform")
                        .foregroundStyle(.orange)
                    Text(words(
                        "Solo se está simulando el primer uso para grabar las instrucciones. El pairing, la VPN y el JIT reales no cambiaron.",
                        "First-time setup is simulated for recording only. Your actual pairing, VPN and JIT are unchanged."
                    ))
                    .font(.footnote)
                    Button {
                        demoUnconfigured = false
                        demoSwitchOn = false
                        refreshPairing()
                    } label: {
                        Label(words("Salir de simulación", "Exit demo mode"),
                              systemImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier("bloombox.jit.demo.exit")
                }
            }

            Section {
                Toggle(isOn: activationSwitch) {
                    Label(words("Activar JIT", "Enable JIT"), systemImage: "bolt.fill")
                }
                .accessibilityIdentifier("bloombox.jit.mainEnabled")

                if demoUnconfigured {
                    Label(
                        demoSwitchOn
                            ? words("Configuración pendiente · asistente próximamente", "Setup pending · wizard coming soon")
                            : words("JIT sin configurar (simulación)", "JIT not configured (demo)"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                    Text(words(
                        "Aquí mostraremos el asistente con tu GIF. Aún no hay activación real en este modo.",
                        "The setup wizard will appear here with your GIF. This demo never activates JIT."
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    Label(
                        mainJITEnabled && provider == JITEnablerType.BuiltIn.rawValue
                            ? words("JIT permitido para próximos lanzamientos", "JIT enabled for upcoming launches")
                            : words("JIT integrado desactivado", "Built-in JIT is off"),
                        systemImage: mainJITEnabled && provider == JITEnablerType.BuiltIn.rawValue
                            ? "checkmark.circle.fill" : "circle"
                    )
                    .foregroundStyle(mainJITEnabled && provider == JITEnablerType.BuiltIn.rawValue ? .green : .secondary)
                    Text(words(
                        "Al encenderlo se selecciona Built-in JIT. Se activa para cada app al iniciarla con JIT; este switch no confirma memoria JIT en un juego abierto.",
                        "Turning it on selects Built-in JIT. JIT activates when a guest launches with JIT; this switch does not confirm JIT memory in an already-open game."
                    ))
                    .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text(words("Activación", "Activation"))
            }

            Section {
                Toggle(isOn: pairingSwitch) {
                    Label(words("Emparejamiento automático", "Automatic pairing"),
                          systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityIdentifier("bloombox.jit.automaticPairing")
                .disabled(demoUnconfigured)

                Label(
                    demoUnconfigured
                        ? words("Pairing pendiente (simulación)", "Pairing pending (demo)")
                        : hasPairing
                            ? words("Archivo de emparejamiento disponible", "Pairing file available")
                            : words("Falta el archivo de emparejamiento", "Pairing file missing"),
                    systemImage: !demoUnconfigured && hasPairing ? "checkmark.shield.fill" : "exclamationmark.triangle.fill"
                )
                .foregroundStyle(!demoUnconfigured && hasPairing ? .green : .orange)

                if !demoUnconfigured, let currentFingerprint {
                    Text(words("Huella actual", "Current fingerprint") + " · SHA-256\n" + currentFingerprint)
                        .font(.caption.monospaced()).fixedSize(horizontal: false, vertical: true)
                }
                if !demoUnconfigured, let review = pendingReview {
                    Button(words("Revisar emparejamiento", "Review pairing")) { confirmingReview = review }
                        .alert(words("¿Confiar en este emparejamiento?", "Trust this pairing?"),
                               isPresented: Binding(get: { confirmingReview != nil }, set: { if !$0 { confirmingReview = nil } }),
                               presenting: confirmingReview) { snapshot in
                            Button(words("Confiar y sincronizar", "Trust and sync")) { refreshPairing(approval: snapshot) }
                            Button(words("Cancelar", "Cancel"), role: .cancel) {}
                        } message: { snapshot in
                            Text("SideStore · \(snapshot.filename)\nSHA-256\n\(snapshot.proposed)\n" +
                                 words("Solo acepta si reconoces el origen. Se sustituirá la copia local si existe.",
                                       "Only accept a recognized source. This replaces any local copy."))
                        }
                }
                if !demoUnconfigured, let syncMessage {
                    Text(syncMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if demoUnconfigured {
                    Text(words("El pairing original está protegido; la simulación no ejecuta comprobaciones ni preparaciones reales.",
                               "Your pairing is protected; the demo performs no real pairing or preparation."))
                        .font(.footnote).foregroundStyle(.secondary)
                } else if provider == JITEnablerType.BuiltIn.rawValue && mainJITEnabled {
                    if hasPairing {
                        Button {
                            perform("prepare")
                        } label: {
                            Label(words("Preparar dispositivo", "Prepare device"),
                                  systemImage: "bolt.shield.fill")
                        }
                        .disabled(session.busy)
                    } else {
                        Text(words(
                            "Si SideStore no comparte su archivo, impórtalo desde Opciones avanzadas.",
                            "If SideStore cannot share its file, import it from Advanced options."
                        ))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                } else if !demoUnconfigured && !mainJITEnabled {
                    Text(words("Activa JIT arriba para preparar el dispositivo y usar el JIT integrado en tus apps.",
                               "Enable JIT above to prepare the device and use built-in JIT in your apps."))
                        .font(.footnote).foregroundStyle(.secondary)
                } else if !demoUnconfigured {
                    Text(words("Hay otro proveedor de JIT seleccionado.",
                               "Another JIT provider is currently selected."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(words("Usar JIT integrado", "Use built-in JIT")) {
                        provider = JITEnablerType.BuiltIn.rawValue
                        mainJITEnabled = true
                    }
                }
                if !demoUnconfigured && session.busy {
                    HStack {
                        ProgressView()
                        Text(words("Preparando…", "Preparing…"))
                        Spacer()
                        Button(words("Cancelar", "Cancel")) { session.cancel() }
                    }
                }
            } header: {
                Text(words("JIT integrado", "Built-in JIT"))
            } footer: {
                Text(words(
                    "Activado: BloomBox busca un pairing actualizado de SideStore antes de iniciar JIT. Si no puede acceder al archivo, conserva el actual. Apagado: usa el pairing instalado manualmente.",
                    "On: BloomBox checks for an updated SideStore pairing before JIT starts. If the file is inaccessible, it preserves the existing record. Off: use your manually imported pairing."
                ))
            }

            if !demoUnconfigured && provider == JITEnablerType.BuiltIn.rawValue {
                Section {
                    Label(words("LocalDevVPN o Clash Mi + Loopback", "LocalDevVPN or Clash Mi + Loopback"),
                          systemImage: "network")
                    Text(words(
                        "Auto Fix prueba el puerto guardado; si dejó de responder, usa un puerto local accesible para este intento. No borra ni reemplaza tu pairing, no cambia tu VPN y conserva el puerto que guardaste.",
                        "Auto Fix tests the saved port and uses a reachable local endpoint for this attempt if necessary. It does not erase or replace pairing, change your VPN, or overwrite your saved port."
                    ))
                    .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        perform("prepare")
                    } label: {
                        Label(words("Auto Fix · Comprobar conexión", "Auto Fix · Check connection"),
                              systemImage: "wrench.and.screwdriver")
                    }
                    .disabled(session.busy || !hasPairing)
                    .accessibilityIdentifier("bloombox.jit.vpnAutoFix")
                    Link(destination: URL(string: "https://iamgasgass.github.io/iLoaderX/loopback.html")!) {
                        Label(words("Configurar Loopback en Clash Mi", "Set up Loopback in Clash Mi"),
                              systemImage: "arrow.up.right.square")
                    }
                    Text(words(
                        "Si SideStore no renueva las apps: en SideStore > Ajustes > Connection Config, activa Use Local VPN. Para Clash Mi prueba Device IP 10.7.0.1 y RemotePair Port 49152 (o el puerto descubierto). Es un ajuste independiente de Bloombox.",
                        "If SideStore cannot refresh apps: in SideStore > Settings > Connection Config, enable Use Local VPN. For Clash Mi, try Device IP 10.7.0.1 and RemotePair Port 49152 (or the discovered port). This is a separate SideStore setting."
                    ))
                    .font(.footnote).foregroundStyle(.secondary)
                    connectionFeedback
                } header: {
                    Text(words("VPN local y Auto Fix", "Local VPN & Auto Fix"))
                }
            }

            Section {
                NavigationLink {
                    advancedJITForm
                        .navigationTitle(words("Opciones avanzadas", "Advanced options"))
                } label: {
                    Label(words("Opciones avanzadas", "Advanced options"),
                          systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("bloombox.jit.advancedOptions")
            }
        }
    }

    private func refreshPairing(approval: BloomBoxPairingReview? = nil) {
        pendingReview = nil
        currentFingerprint = nil
        // Demo never runs actual synchronization, even when the screen appears
        // or returns to foreground. It is a visual rehearsal only.
        if demoUnconfigured {
            syncMessage = nil
            return
        }
        let result = BloomBoxJITPairingSync.synchronize(approval: approval)
        if let saved = try? BloomBoxJITPairingStorage().readCurrentPairing() {
            currentFingerprint = try? BloomBoxPairingReview.fingerprint(saved)
        }
        hasPairing = (try? BloomBoxJITPairingStorage().load()) != nil
        lastPairingVerified = LCUtils.appGroupUserDefault.object(forKey: BloomBoxJITPairingSync.lastVerifiedKey) as? Date
        updatePairingSources()
        switch result {
        case .review(let review):
            pendingReview = review
            syncMessage = words("Revisa la identidad antes de sincronizar con SideStore.", "Review the identity before syncing with SideStore.")
        case .disabled:
            syncMessage = words("Sincronización desactivada.", "Synchronization is off.")
        case .synchronized:
            syncMessage = words("Pairing de SideStore sincronizado.", "SideStore pairing synchronized.")
        case .alreadyCurrent:
            syncMessage = words("Pairing verificado: coincide con SideStore.", "Verified: pairing matches SideStore.")
        case .olderSource:
            syncMessage = words("SideStore tiene una copia anterior; se conserva tu pairing actual.", "SideStore has an older copy; your current pairing is preserved.")
        case .invalidSource:
            syncMessage = words("El archivo encontrado no es un pairing remoto válido. No se reemplazó nada.", "The found file is not a valid remote pairing record. Nothing was replaced.")
        case .unreadableSource:
            syncMessage = words("BloomBox encontró un archivo, pero no pudo leerlo. Revisa los permisos.", "BloomBox found a file but could not read it. Check permissions.")
        case .unavailable:
            syncMessage = automaticPairing
                ? words("No se encontró un pairing compartido de SideStore. Se conserva el archivo actual.",
                        "No shared SideStore pairing was found. Your existing file is preserved.")
                : nil
        }
    }

    private func updatePairingSources() {
        guard !demoUnconfigured else { return }
        let storage = BloomBoxJITPairingStorage(documentsDirectory: LCPath.docPath)
        func inspect(_ read: () throws -> Data) -> (Data?, String) {
            do { return (try read(), words("formato válido", "valid format")) }
            catch BloomBoxRemotePairingRecord.PairingError.missing { return (nil, words("ausente", "missing")) }
            catch BloomBoxRemotePairingRecord.PairingError.invalid { return (nil, words("inválido", "invalid")) }
            catch { return (nil, words("no se pudo leer", "unreadable")) }
        }
        let seed = inspect { try storage.readInstallerSeed() }
        let jit = inspect { try storage.readCurrentPairing() }
        let sideStore = inspect { try storage.readSideStoreRemote() }
        pairingSourceSummary = [
            "Siboot: " + seed.1,
            "BloomBox JIT: " + jit.1,
            "SideStore: " + sideStore.1
        ]
        if let a = seed.0, let b = jit.0 {
            pairingSourceSummary.append(BloomBoxJITPairingStorage.matches(a, b)
                ? words("Siboot y JIT coinciden.", "Siboot and JIT match.")
                : words("Siboot y JIT son diferentes.", "Siboot and JIT differ."))
        }
        if let a = seed.0, let b = sideStore.0 {
            pairingSourceSummary.append(BloomBoxJITPairingStorage.matches(a, b)
                ? words("Siboot y SideStore coinciden.", "Siboot and SideStore match.")
                : words("Siboot y SideStore son diferentes.", "Siboot and SideStore differ."))
        }
        if let raw = UserDefaults.standard.string(forKey: "BloomBoxInstallerPairingHandoffStatus"),
           let status = BloomBoxJITPairingStorage.HandoffResult(rawValue: raw) {
            switch status {
            case .missing: break
            case .invalid: pairingSourceSummary.append(words("Entrega: archivo inválido.", "Handoff: invalid file."))
            case .conflict: pairingSourceSummary.append(words("Entrega: se conservaron archivos o ajustes existentes.", "Handoff: existing files or settings preserved."))
            case .delivered: pairingSourceSummary.append(words("Entrega: archivos y preferencias verificados en disco.", "Handoff: files and preferences verified on disk."))
            case .alreadyDelivered: pairingSourceSummary.append(words("Entrega: realizada anteriormente; no se repite.", "Handoff: previously completed; not repeated."))
            case .failed: pairingSourceSummary.append(words("Entrega: no se pudo completar.", "Handoff: could not complete."))
            }
        }
    }

    private func requestPairingExport(_ source: PairingExportSource) {
        guard !demoUnconfigured else { return }
        pendingPairingExport = source
        confirmingPairingExport = true
    }

    private func exportPairing(_ name: String, read: (BloomBoxJITPairingStorage) throws -> Data) {
        guard !demoUnconfigured else { return }
        do {
            let storage = BloomBoxJITPairingStorage(documentsDirectory: LCPath.docPath)
            let bytes = try read(storage)
            exportName = name
            exportDocument = BloomBoxPairingExportDocument(data: bytes)
            exportingPairing = true
            exportStatus = nil
        } catch {
            exportStatus = words("No hay un archivo válido para exportar.", "No valid file is available to export.")
        }
    }

    private var advancedJITForm: some View {
        Form {
                Section("JIT method") {
                    providerChooser
                    Button("Use built-in JIT") {
                        provider = JITEnablerType.BuiltIn.rawValue
                    }
                }
                if provider == JITEnablerType.BuiltIn.rawValue {
                    Section {
                        Button {
                            refreshPairing()
                        } label: {
                            Label(words("Comprobar sincronización", "Check pairing synchronization"),
                                  systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(!automaticPairing)
                        .accessibilityIdentifier("bloombox.jit.checkPairingSync")

                        if let lastPairingVerified {
                            HStack {
                                Text(words("Última coincidencia verificada", "Last verified match"))
                                Spacer(minLength: 8)
                                Text(lastPairingVerified.formatted(date: .abbreviated, time: .shortened))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                            }
                        } else {
                            Text(words("Aún no se ha podido confirmar la coincidencia con SideStore.",
                                       "No matching SideStore pairing has been confirmed yet."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let syncMessage {
                            Text(syncMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text(words("Comprobar no borra el pairing guardado ni reinicia el JIT. Una identidad nueva requiere confirmación en la pantalla principal de JIT.",
                                   "Checking does not erase saved pairing or restart JIT. A new identity requires confirmation on the main JIT screen."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text(words("Diagnóstico de pairing", "Pairing diagnostics"))
                    }
                    if ManzanaOnDevicePairing.isSupported {
                        Section("Pair on this iPhone (iOS 27)") {
                            Text("One-time setup. BloomBox acts like a local computer so your iPhone can pair with it without a PC. Wi-Fi and Local Network permission are required.")
                                .font(.footnote)
                            Text("1. Tap Start pairing.\n2. Open iPhone Settings → Privacy & Security → Developer Mode.\n3. Tap Pair with BloomBox and enter the code shown here (also in a notification).\n4. Return to BloomBox.")
                                .font(.footnote)
                            switch pairing.phase {
                            case .idle:
                                Button("Start pairing with BloomBox") { pairing.start() }
                            case .waiting:
                                Label("Waiting for iOS to connect…", systemImage: "antenna.radiowaves.left.and.right")
                                Button("Cancel pairing", role: .cancel) { pairing.cancel() }
                            case .pin(let code):
                                Text(code).font(.system(size: 34, weight: .bold, design: .monospaced))
                                    .textSelection(.enabled).accessibilityLabel("Pairing code \(code)")
                                Button("Cancel pairing", role: .cancel) { pairing.cancel() }
                            case .paired:
                                Label("Paired with this iPhone", systemImage: "checkmark.shield.fill")
                                    .foregroundStyle(.green)
                                Button("Pair again") { pairing.reset(); pairing.start() }
                            case .failed(let reason):
                                Label(reason, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange).font(.footnote)
                                Button("Retry pairing") { pairing.reset(); pairing.start() }
                            }
                            if pairing.backgroundLimited && pairing.active {
                                Text("iOS limited background time for this installation. Open Settings right away before BloomBox is suspended.")
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                            Button("Open iPhone Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                    }
                    Section("One-time setup") {
                        Label(hasPairing ? "Pairing file imported" : "Pairing file needed", systemImage: hasPairing ? "checkmark.circle" : "doc.badge.plus")
                        Button(hasPairing ? "Replace pairing file" : "Import remote pairing file") { importing = true }
                        if hasPairing {
                            Button("Remove pairing file", role: .destructive) {
                                do { try BloomBoxJITPairingStorage().remove(); hasPairing = false; session.message = "Pairing file removed." }
                                catch { session.message = error.localizedDescription }
                            }
                        }
                        Text(words("Activa Modo desarrollador. Usa LocalDevVPN o Clash Mi con Loopback antes de preparar o iniciar JIT; SideStore puede usar la misma VPN. La primera vez puede descargarse una imagen de desarrollo.",
                                   "Enable Developer Mode. Connect LocalDevVPN or Clash Mi with Loopback before Prepare device or Launch with JIT; SideStore can use the same VPN. The first launch may download a developer disk image."))
                        Label(LCUtils.bloomBoxCanDebug() ? "Debugging permission available" : "Re-signing required: debugging permission missing", systemImage: LCUtils.bloomBoxCanDebug() ? "checkmark.shield" : "exclamationmark.shield")
                        Text("JIT applies only to guests installed inside BloomBox, not other iPhone apps. It runs through LiveProcess, and some guest engines need a matching iOS 27 JIT script. Keep extensions when updating.").foregroundStyle(.secondary)
                    }
                    Section(words("Archivos de emparejamiento", "Pairing files")) {
                        ForEach(pairingSourceSummary.indices, id: \.self) { index in
                            Text(pairingSourceSummary[index]).font(.footnote)
                        }
                        Button(words("Exportar original de siboot", "Export original siboot pairing")) {
                            requestPairingExport(.installer)
                        }
                        Button(words("Exportar pairing de JIT", "Export JIT pairing")) {
                            requestPairingExport(.jit)
                        }
                        Button(words("Exportar pairing de SideStore", "Export SideStore pairing")) {
                            requestPairingExport(.sideStore)
                        }
                        Button(words("Actualizar diagnóstico", "Refresh diagnostics")) { updatePairingSources() }
                        if let exportStatus { Text(exportStatus).font(.footnote) }
                        if let raw = UserDefaults.standard.string(forKey: "BloomBoxInstallerAnisetteStatus"),
                           let state = BloomBoxJITPairingStorage.AnisetteRepairResult(rawValue: raw) {
                            switch state {
                            case .configured, .alreadyConfigured:
                                Text(words("Anisette: configuración remota aplicada. Si persiste el error ADI, usa Reset adi.pb en SideStore y conserva los encabezados personalizados. El certificado no se cambia.", "Anisette: remote configuration applied. If the ADI error persists, use Reset adi.pb in SideStore and keep custom headers. The certificate is not changed."))
                                    .font(.footnote)
                            case .failed:
                                Text(words("Anisette: no se pudo guardar la configuración.", "Anisette: could not save the configuration."))
                                    .font(.footnote).foregroundStyle(.orange)
                            case .notApplicable:
                                EmptyView()
                            }
                        }
                        Text(words("Los archivos contienen claves privadas. Guárdalos en En mi iPhone y no los compartas. Formato válido no significa conexión comprobada.",
                                   "Files contain private keys. Save them in On My iPhone and do not share them. Valid format does not prove a live connection."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Datos privados de las apps") {
                        Toggle("Permitir datos privados en LiveProcess", isOn: $sharePrivateDataWithLiveProcess)
                            .accessibilityIdentifier("bloombox.jit.sharePrivateData")
                        Text("Husk y otras apps privadas necesitan este permiso para usar Built-in JIT. Es un permiso GLOBAL para las apps privadas de BloomBox, no solo Husk. No lo activaremos automáticamente.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if !sharePrivateDataWithLiveProcess {
                            Label("Las apps privadas no podrán iniciar con Built-in JIT. Puedes mantener el permiso apagado y elegir StikDebug u otro proveedor externo.", systemImage: "lock.shield")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                    }
                    Section("Connection check") {
                        HStack {
                            Text("Remote Pairing port")
                            Spacer()
                            TextField("Auto", text: $remotePortOverride)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110)
                        }
                        Text(words("Deja el campo vacío para detectar el puerto. Auto Fix prueba el puerto manual, luego 49152 y, si hace falta, busca uno disponible en la VPN local. No modifica el pairing. También puedes consultar SideStore > Ajustes > Experimental Features > Network Discovery > local > Remote Pairing.",
                                   "Leave blank to detect the port. Auto Fix tests the manual port, then 49152, and discovers a reachable local VPN port if necessary. Pairing is never changed. You can also check SideStore > Settings > Experimental Features > Network Discovery > local > Remote Pairing."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        connectionActions
                        connectionFeedback
                    }
                    Section("Launch") {
                        Text("Touch and hold an app, or open its console options, and choose Launch with JIT. BloomBox prepares the device and connects its helper automatically. Errors appear in the launch window.")
                    }
                } else {
                    externalProviderHelp
                }
                if provider != JITEnablerType.BuiltIn.rawValue && !session.message.isEmpty { Section { Text(session.message) } }
                Section { NavigationLink("JIT-less setup and diagnostics") { LCJITLessDiagnoseView() } }
        }
    }

    private var externalProviderHelp: some View {
        Section("External provider") {
            Text("Configure pairing and the required connection in your selected provider, then choose Launch with JIT on an app.")
            NavigationLink("Provider settings") { LCSettingsView() }
        }
    }

    private var providerChooser: some View {
        Picker("Enable JIT using", selection: $provider) {
            ForEach(JITEnablerType.allCases) { available in
                Text(available.displayName).tag(available.rawValue)
            }
        }
    }

    private func importPairing(_ result: Result<URL, Error>) {
        do {
            let selected = try result.get()
            try LiveBoardBuiltInJIT.importPairing(selected)
            hasPairing = true
            session.message = words("Pairing importado. Conecta LocalDevVPN o Clash Mi con Loopback antes de iniciar JIT.",
                                    "Pairing imported. Connect LocalDevVPN or Clash Mi with Loopback before launching with JIT.")
        } catch {
            session.message = error.localizedDescription
        }
    }

    /// Pairing controls and feedback are kept separate from the provider form.
    @ViewBuilder private var connectionActions: some View {
        HStack(spacing: 12) {
            Button("Prepare device") { perform("prepare") }
            Button("Reset developer disk image cache") { perform("reset") }
        }
        .disabled(session.busy || !hasPairing)
        if session.busy {
            HStack {
                ProgressView("Working…")
                Button("Cancel") { session.cancel() }
            }
        }
    }

    @ViewBuilder private var connectionFeedback: some View {
        if let completed = session.success {
            Label(completed ? "Completed" : "Could not complete",
                  systemImage: completed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(completed ? Color.green : Color.orange)
        }
        if !session.message.isEmpty {
            Text(session.message).font(.footnote).textSelection(.enabled)
                .accessibilityIdentifier("jit.status")
        }
    }

    private func perform(_ operation: String) { session.start(operation) }
}

// Source alias for host modules; pairing/JIT credentials keep their old saved IDs.
typealias LiveBoardJITSetup = BloomBoxJITSetup


/// Rehearsal of the complete JIT onboarding, intended to record an animated
/// tutorial before the real GIF is available. All inputs here are local SwiftUI
/// @State: no user defaults, credentials, VPN, pairing service, debugger,
/// application settings or real caches are changed.
private struct BloomBoxJITRecordingFlow: View {
    let englishUI: Bool
    let exit: () -> Void
    @State private var activated = false
    @State private var automaticPairing = true
    @State private var paired = false
    @State private var vpnReady = false
    @State private var prepared = false
    @State private var preparing = false
    @State private var pairingStarted = false
    @State private var pairingCodeVisible = false
    @State private var privateDataAllowed = false
    @State private var remotePort = ""
    @State private var selectedProvider = JITEnablerType.BuiltIn.rawValue
    @State private var showWizard = false
    @State private var showImporter = false
    @State private var step = 0
    @State private var feedback = ""
    @State private var preparationStep = ""

    private func tr(_ es: String, _ en: String) -> String {
        BloomBoxL10n.pick(es, en, useEnglish: englishUI)
    }

    private var pairingLabel: String {
        paired ? tr("Emparejamiento listo", "Pairing ready")
               : tr("Emparejamiento pendiente", "Pairing required")
    }
    private var readyForLaunch: Bool { paired && vpnReady && prepared && activated }
    private var controlColor: Color { readyForLaunch ? .green : .orange }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Image(systemName: "bolt.shield.fill")
                            .foregroundStyle(.orange)
                        Text(tr("Configuración de JIT", "JIT setup"))
                            .font(.headline)
                        Spacer(minLength: 8)
                        Text(tr("PRUEBA", "DEMO"))
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    }
                    Text(tr("Recorrido para grabar las instrucciones. Todos los botones funcionan en esta vista sin tocar tu JIT real.",
                            "Interactive tutorial rehearsal. All controls work here without changing your real JIT."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(tr("Reiniciar recorrido", "Restart walkthrough")) {
                        reset()
                    }
                    .accessibilityIdentifier("bloombox.jit.demo.restart")
                }
                Section {
                    Toggle(isOn: Binding(
                        get: { activated },
                        set: { enabled in
                            activated = enabled
                            if enabled && !readyForLaunch {
                                step = paired ? (vpnReady ? 3 : 2) : 0
                                showWizard = true
                            }
                        }
                    )) {
                        Label(tr("Activar JIT", "Enable JIT"), systemImage: "bolt.fill")
                    }
                    .tint(.orange)
                    .accessibilityIdentifier("bloombox.jit.demo.activate")

                    Label(readyForLaunch
                          ? tr("Listo para iniciar aplicaciones con JIT", "Ready to launch apps with JIT")
                          : activated
                            ? tr("Completa los pasos de configuración", "Complete setup steps")
                            : tr("JIT sin configurar", "JIT not configured"),
                          systemImage: readyForLaunch ? "checkmark.circle.fill" : "circle.dotted")
                        .foregroundStyle(controlColor)

                    Button {
                        step = readyForLaunch ? 4 : (paired ? (vpnReady ? 3 : 2) : 0)
                        showWizard = true
                    } label: {
                        Label(readyForLaunch
                              ? tr("Ver pasos de configuración", "Review setup steps")
                              : tr("Configurar JIT paso a paso", "Set up JIT step by step"),
                              systemImage: "list.number")
                    }
                    .accessibilityIdentifier("bloombox.jit.demo.setupGuide")
                } header: {
                    Text(tr("Activación", "Activation"))
                }

                Section {
                    Toggle(isOn: $automaticPairing) {
                        Label(tr("Emparejamiento automático", "Automatic pairing"),
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                    .tint(.orange)
                    .accessibilityIdentifier("bloombox.jit.demo.automaticPairing")

                    Label(pairingLabel, systemImage: paired
                          ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(paired ? .green : .orange)

                    if !paired {
                        Button {
                            step = 1
                            showWizard = true
                        } label: {
                            Label(tr("Emparejar en este iPhone", "Pair on this iPhone"),
                                  systemImage: "iphone.gen3.radiowaves.left.and.right")
                        }
                        Button {
                            showImporter = true
                        } label: {
                            Label(tr("Importar pairing", "Import pairing"),
                                  systemImage: "doc.badge.plus")
                        }
                    }
                } header: {
                    Text(tr("Emparejamiento", "Pairing"))
                }

                Section {
                    Label(vpnReady ? tr("LocalDevVPN conectada", "LocalDevVPN connected")
                          : tr("Conectar LocalDevVPN", "Connect LocalDevVPN"),
                          systemImage: vpnReady ? "checkmark.circle.fill" : "network")
                        .foregroundStyle(vpnReady ? .green : .orange)
                    Button(vpnReady ? tr("Comprobar VPN otra vez", "Check VPN again")
                                    : tr("Comprobar conexión VPN", "Check VPN connection")) {
                        // An intentional simulated confirmation, never a network probe.
                        vpnReady = true
                        feedback = tr("VPN verificada para esta demostración.", "VPN checked in this rehearsal.")
                    }
                    .accessibilityIdentifier("bloombox.jit.demo.vpn")

                    Button {
                        startPreparation()
                    } label: {
                        Label(tr("Preparar dispositivo", "Prepare device"),
                              systemImage: "bolt.shield.fill")
                    }
                    .disabled(!paired || !vpnReady || preparing)
                    .accessibilityIdentifier("bloombox.jit.demo.prepare")

                    if preparing { ProgressView(preparationStep) }
                    if prepared {
                        Label(tr("Dispositivo preparado", "Device prepared"),
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    if !feedback.isEmpty {
                        Text(feedback).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(tr("Preparación", "Preparation"))
                }

                Section {
                    NavigationLink {
                        advancedScreen
                    } label: {
                        Label(tr("Opciones avanzadas", "Advanced options"),
                              systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("bloombox.jit.demo.advanced")
                }
                Section {
                    Button(role: .cancel) {
                        exit()
                    } label: {
                        Label(tr("Salir y restaurar JIT real", "Exit and restore real JIT"),
                              systemImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier("bloombox.jit.demo.exit")
                } footer: {
                    Text(tr("Al salir, todos los valores de esta grabación se descartan. No se modifica SideStore, pairing, VPN, RAM+ ni JIT.",
                            "Recording values are discarded on exit. SideStore, pairing, VPN, RAM+ and JIT remain unchanged."))
                }
            }
            .navigationTitle(tr("JIT integrado", "Built-in JIT"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showWizard) {
                NavigationView {
                    wizardScreen
                        .navigationTitle(tr("Configurar JIT", "Set up JIT"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(tr("Cerrar", "Close")) { showWizard = false }
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data]) { result in
                // The iOS file picker is real; we neither read nor store the
                // selected file. It is only a visual import step in the demo.
                if case .success = result {
                    paired = true
                    feedback = tr("Pairing importado (solo demostración).",
                                  "Pairing imported (demo only).")
                    if showWizard { step = 2 }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder
    private var wizardScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(tr("PASO \(min(step + 1, 5)) DE 5",
                            "STEP \(min(step + 1, 5)) OF 5"))
                        .font(.caption.bold()).foregroundStyle(.secondary)
                    Spacer()
                    Label(tr("Grabación", "Recording"), systemImage: "video")
                        .font(.caption).foregroundStyle(.orange)
                }
                HStack(spacing: 5) {
                    ForEach(0..<5, id: \.self) { index in
                        Capsule()
                            .fill(index <= step ? Color.orange : Color.gray.opacity(0.2))
                            .frame(height: 4)
                    }
                }

                switch step {
                case 0: welcomeStep
                case 1: pairingStep
                case 2: vpnStep
                case 3: prepareStep
                default: finishedStep
                }

                HStack(spacing: 12) {
                    if step > 0 {
                        Button(tr("Atrás", "Back")) {
                            step -= 1
                        }.buttonStyle(.bordered)
                    }
                    Spacer()
                    if step == 0 {
                        Button(tr("Continuar", "Continue")) { step = 1 }
                            .buttonStyle(.borderedProminent)
                    } else if step == 1 && paired {
                        Button(tr("Siguiente", "Next")) { step = 2 }
                            .buttonStyle(.borderedProminent)
                    } else if step == 2 && vpnReady {
                        Button(tr("Siguiente", "Next")) { step = 3 }
                            .buttonStyle(.borderedProminent)
                    } else if step == 3 && prepared {
                        Button(tr("Siguiente", "Next")) { step = 4 }
                            .buttonStyle(.borderedProminent)
                    } else if step == 4 {
                        Button(tr("Finalizar", "Finish")) {
                            activated = true
                            showWizard = false
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(22)
        }
        .accessibilityIdentifier("bloombox.jit.demo.wizard")
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 15) {
            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 52)).foregroundStyle(.orange)
            Text(tr("Bienvenido al JIT integrado", "Welcome to built-in JIT"))
                .font(.title2.bold())
            Text(tr("Vamos a configurar lo necesario para iniciar juegos con JIT: emparejamiento, LocalDevVPN y preparación del dispositivo.",
                    "Set up everything needed to launch games with JIT: pairing, LocalDevVPN and device preparation."))
            Label(tr("Modo tutorial: no cambia tu configuración real.", "Tutorial mode: real settings are untouched."),
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var pairingStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("Emparejar el iPhone", "Pair your iPhone"), systemImage: "iphone")
                .font(.title2.bold())
            Text(tr("1. Inicia el emparejamiento en BloomBox.\n2. Abre Ajustes → Privacidad y seguridad → Modo desarrollador.\n3. Selecciona emparejar con BloomBox e introduce el código mostrado.\n4. Vuelve a BloomBox para continuar.",
                    "1. Start pairing in BloomBox.\n2. Open Settings → Privacy & Security → Developer Mode.\n3. Select pair with BloomBox and enter the displayed code.\n4. Return to BloomBox."))
                .font(.body)
            if paired {
                Label(tr("Emparejamiento completado", "Pairing completed"),
                      systemImage: "checkmark.shield.fill")
                    .foregroundStyle(.green)
                Button(tr("Repetir emparejamiento", "Pair again")) {
                    paired = false
                    pairingStarted = false
                    pairingCodeVisible = false
                    prepared = false
                }
            } else {
                Button {
                    pairingStarted = true
                    pairingCodeVisible = true
                } label: {
                    Label(tr("Iniciar emparejamiento", "Start pairing"),
                          systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("bloombox.jit.demo.startPairing")
                if pairingStarted {
                    Label(tr("Esperando al iPhone…", "Waiting for your iPhone…"),
                          systemImage: "antenna.radiowaves.left.and.right")
                    if pairingCodeVisible {
                        Text("123456")
                            .font(.system(size: 36, weight: .bold, design: .monospaced))
                            .frame(maxWidth: .infinity)
                        Text(tr("Código de ejemplo para la grabación; no se puede usar para emparejar realmente.",
                                "Example code for recording only; it cannot actually pair the device."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button(tr("Abrir Ajustes del iPhone", "Open iPhone Settings")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.bordered)
                        Button {
                            paired = true
                            pairingStarted = false
                            pairingCodeVisible = false
                        } label: {
                            Label(tr("Confirmar emparejamiento", "Confirm pairing"),
                                  systemImage: "checkmark.shield.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("bloombox.jit.demo.confirmPairing")
                    }
                }
                Button(tr("Importar archivo de pairing", "Import pairing file")) {
                    showImporter = true
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var vpnStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("LocalDevVPN", systemImage: "network")
                .font(.title2.bold())
            Text(tr("Activa LocalDevVPN en tu iPhone. Mantén Modo desarrollador activo y regresa a BloomBox cuando la VPN esté conectada.",
                    "Connect LocalDevVPN on your iPhone. Keep Developer Mode on and return to BloomBox when the VPN is connected."))
            Label(vpnReady ? tr("VPN conectada", "VPN connected")
                           : tr("Esperando conexión VPN", "Waiting for VPN"),
                  systemImage: vpnReady ? "checkmark.circle.fill" : "wifi")
                .foregroundStyle(vpnReady ? .green : .orange)
            Button {
                vpnReady = true
            } label: {
                Label(tr("Ya conecté la VPN", "I connected the VPN"),
                      systemImage: "checkmark.circle")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("bloombox.jit.demo.confirmVPN")
            Text(tr("En la demostración este botón confirma el paso visualmente; no verifica la red real.",
                    "In this rehearsal the button advances the visuals; it does not test the actual network."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var prepareStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("Preparar el dispositivo", "Prepare device"),
                  systemImage: "bolt.shield.fill")
                .font(.title2.bold())
            Text(tr("Con el pairing y LocalDevVPN listos, BloomBox prepara los servicios de depuración antes de iniciar una app.",
                    "With pairing and LocalDevVPN ready, BloomBox prepares debug services before a guest launches."))
            if preparing {
                ProgressView(preparationStep)
                    .padding(.vertical, 6)
            } else if prepared {
                Label(tr("Preparación completada", "Preparation completed"),
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            Button {
                startPreparation()
            } label: {
                Label(prepared ? tr("Preparar de nuevo", "Prepare again")
                               : tr("Preparar dispositivo", "Prepare device"),
                      systemImage: "bolt.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(preparing || !paired || !vpnReady)
            .accessibilityIdentifier("bloombox.jit.demo.wizard.prepare")
            Text(tr("La animación de conexión es solo para grabar el tutorial. No se ejecuta el depurador real.",
                    "Connection progress is for recording the tutorial; no real debugger is run."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var finishedStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text(tr("¡JIT configurado!", "JIT is configured!"))
                .font(.title2.bold())
            Text(tr("Ya puedes abrir un juego compatible desde BloomBox o GameBox y usar «Iniciar con JIT».",
                    "Now launch a compatible game from BloomBox or GameBox using Launch with JIT."))
            Label(tr("Pairing", "Pairing"), systemImage: "checkmark.shield.fill")
                .foregroundStyle(.green)
            Label("LocalDevVPN", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Label(tr("Dispositivo preparado", "Device prepared"),
                  systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(tr("Finalizar solo termina el recorrido de grabación; la activación real de JIT se comprueba al iniciar cada app.",
                    "Finish ends the recording walkthrough only; actual JIT is verified when launching each guest."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var advancedScreen: some View {
        Form {
            Section(tr("Método JIT", "JIT method")) {
                Picker(tr("Activar JIT con", "Enable JIT using"), selection: $selectedProvider) {
                    ForEach(JITEnablerType.allCases) { item in
                        Text(item.displayName).tag(item.rawValue)
                    }
                }
                Button(tr("Usar JIT integrado", "Use built-in JIT")) {
                    selectedProvider = JITEnablerType.BuiltIn.rawValue
                }
            }
            Section(tr("Emparejamiento", "Pairing")) {
                Label(pairingLabel, systemImage: paired ? "checkmark.circle" : "doc.badge.plus")
                    .foregroundStyle(paired ? .green : .orange)
                Button(tr("Emparejar en este iPhone", "Pair on this iPhone")) {
                    step = 1
                    showWizard = true
                }
                Button(paired ? tr("Reemplazar pairing", "Replace pairing")
                              : tr("Importar pairing remoto", "Import remote pairing")) {
                    showImporter = true
                }
                if paired {
                    Button(tr("Quitar pairing", "Remove pairing"), role: .destructive) {
                        paired = false
                        prepared = false
                        feedback = tr("Pairing de prueba eliminado.", "Demo pairing removed.")
                    }
                }
                Button(tr("Comprobar sincronización", "Check pairing synchronization")) {
                    feedback = paired
                        ? tr("Pairing de demostración disponible.", "Demo pairing available.")
                        : tr("No hay pairing configurado todavía.", "No pairing configured yet.")
                }
            }
            Section(tr("Conexión", "Connection")) {
                HStack {
                    Text(tr("Puerto de emparejamiento", "Pairing port"))
                    Spacer()
                    TextField(tr("Automático", "Auto"), text: $remotePort)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 120)
                }
                Label(vpnReady ? tr("VPN conectada", "VPN connected")
                               : tr("VPN sin comprobar", "VPN not checked"),
                      systemImage: vpnReady ? "checkmark.circle.fill" : "network")
                Button(tr("Comprobar VPN", "Check VPN")) { vpnReady = true }
                Button(tr("Preparar dispositivo", "Prepare device")) {
                    startPreparation()
                }
                .disabled(!paired || !vpnReady || preparing)
                Button(tr("Restablecer caché DDI", "Reset DDI cache")) {
                    prepared = false
                    feedback = tr("Caché DDI de prueba restablecida.", "Demo DDI cache reset.")
                }
                if preparing { ProgressView(preparationStep) }
                if prepared { Label(tr("Listo", "Ready"), systemImage: "checkmark.circle.fill") }
            }
            Section(tr("Permisos", "Permissions")) {
                Toggle(tr("Permitir datos privados en LiveProcess", "Allow private data in LiveProcess"),
                       isOn: $privateDataAllowed)
                Text(tr("Esta opción es solo de demostración; el permiso global real sigue intacto.",
                        "Demo only; the real global permission remains unchanged."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(tr("Diagnóstico e historial", "Diagnostics & history")) {
                NavigationLink {
                    demoDiagnostics
                } label: {
                    Label(tr("Ver registros JIT", "View JIT logs"),
                          systemImage: "doc.text.magnifyingglass")
                }
                if !feedback.isEmpty {
                    Text(feedback).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(tr("Opciones avanzadas", "Advanced options"))
    }

    private var demoDiagnostics: some View {
        Form {
            Section(tr("Diagnóstico", "Diagnostics")) {
                Label(paired ? tr("Pairing disponible", "Pairing available")
                             : tr("Pairing pendiente", "Pairing missing"),
                      systemImage: paired ? "checkmark.circle.fill" : "circle")
                Label(vpnReady ? tr("VPN conectada", "VPN connected")
                               : tr("VPN pendiente", "VPN missing"),
                      systemImage: vpnReady ? "checkmark.circle.fill" : "circle")
                Label(prepared ? tr("DDI preparado", "DDI ready")
                               : tr("DDI pendiente", "DDI not prepared"),
                      systemImage: prepared ? "checkmark.circle.fill" : "circle")
            }
            Section(tr("Registro del recorrido", "Walkthrough log")) {
                Text(prepared
                    ? tr("checkingReachability\ncheckingDDI\nready\nPreparación completada.",
                         "checkingReachability\ncheckingDDI\nready\nPreparation completed.")
                    : tr("Esperando preparación del dispositivo.", "Waiting for device preparation."))
                    .font(.system(.footnote, design: .monospaced))
            }
            Text(tr("Registro ilustrativo, no es un log real del depurador.",
                    "Illustrative log only, not a real debugger log."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .navigationTitle(tr("Diagnósticos JIT", "JIT diagnostics"))
    }

    private func reset() {
        activated = false
        automaticPairing = true
        paired = false
        vpnReady = false
        prepared = false
        preparing = false
        pairingStarted = false
        pairingCodeVisible = false
        privateDataAllowed = false
        remotePort = ""
        selectedProvider = JITEnablerType.BuiltIn.rawValue
        step = 0
        feedback = ""
        preparationStep = ""
        showWizard = false
    }

    private func startPreparation() {
        guard paired, vpnReady, !preparing else { return }
        preparing = true
        prepared = false
        Task { @MainActor in
            preparationStep = tr("Conectando depurador…", "Connecting debugger…")
            try? await Task.sleep(nanoseconds: 950_000_000)
            preparationStep = tr("Comprobando DDI…", "Checking DDI…")
            try? await Task.sleep(nanoseconds: 950_000_000)
            preparationStep = tr("Preparando JIT…", "Preparing JIT…")
            try? await Task.sleep(nanoseconds: 950_000_000)
            prepared = true
            preparing = false
            feedback = tr("Preparación de prueba completada.", "Demo preparation complete.")
        }
    }
}

//
//  ContentView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/8/21.
//

import Combine
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import UIKit

class SearchContext: ObservableObject {
    @Published var query: String = ""
    @Published var debouncedQuery: String = ""
    @Published var isTyping: Bool = false

    private var cancellables = Set<AnyCancellable>()

    init() {
        $query
            .debounce(for: .seconds(0.2), scheduler: DispatchQueue.main)
            .sink { [weak self] value in
                self?.isTyping = true
                self?.debouncedQuery = value
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self?.isTyping = false
                }
            }
            .store(in: &cancellables)
    }
}

struct AppReplaceOption : Hashable {
    var isReplace: Bool
    var nameOfFolderToInstall: String
    var appToReplace: LCAppModel?
}


private struct BloomBoxReceivedIPA: Identifiable {
    let id = UUID()
    let url: URL
    var prepared: URL? = nil
    var nativeOnly = false
    var miniDownload: BBMiniDownloadFile? = nil
}

// Files opens BloomBox first. SideStore receives a local IPA via the existing
// built-in guest deep-link launcher, never through the iOS Share sheet.
enum BloomBoxSideStoreHandoff {
    static func prepareFile(_ original: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard original.isFileURL && ["ipa", "tipa"].contains(original.pathExtension.lowercased()) else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            let fm = FileManager.default
            let scoped = original.startAccessingSecurityScopedResource()
            defer { if scoped { original.stopAccessingSecurityScopedResource() } }
            let dir = fm.temporaryDirectory.appendingPathComponent("BloomBoxSideStoreHandoff", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let destination = dir.appendingPathComponent(UUID().uuidString + ".ipa")
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: original, options: [], error: &coordinationError) { source in
                do { try fm.copyItem(at: source, to: destination) } catch { copyError = error }
            }
            if let error = coordinationError { throw error }
            if let error = copyError { throw error }
            let size = (try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0 else { throw CocoaError(.fileReadCorruptFile) }
            // Do not remove this file when the sheet closes: SideStore's document
            // import can complete only after BloomBox has gone to background.
            return destination
        }.value
    }
}

private struct BloomBoxIPAOpenSheet: View {
    let fileURL: URL
    let hasSideStore: Bool
    let installInBloomBox: (URL) -> Void
    let openSideStore: () -> Void
    let installWithSideStore: (URL) -> Void
    let dismiss: () -> Void
    var preparedIPA: URL? = nil
    var isAPK = false
    var hasHusk = false
    var nativeOnly = false
    @State private var sideStoreIPA: URL?
    @State private var sideStoreHandoffError: String?
    @State private var confirmNative = false
    @State private var submitted = false
    @State private var signerSnapshot: BloomSignSnapshot?
    @State private var nativeBusy = false
    @State private var nativeProgress = 0.0
    @State private var nativePrompt: BloomSignInstallPrompt?
    @State private var promptWindow: BloomBoxPromptWindow?
    @State private var nativeFinished = false
    @State private var replacingHost = false
    @State private var nativeFailed = false
    @State private var nativeAnswerFailed = false
    @State private var customBundleID = ""
    @State private var appendTeamID = true
    @State private var customDisplayName = ""
    @State private var choosingNativeIcon = false
    @State private var iconPrompt: BloomSignInstallPrompt?
    private var nativeAvailable: Bool { BloomSignSourceAdapter.available }
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        Image(systemName: "doc.zipper")
                            .font(.system(size: 32))
                            .foregroundStyle(.tint)
                            .frame(width: 54, height: 54)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(fileURL.lastPathComponent)
                                .font(.headline)
                                .lineLimit(2)
                            Text(BloomBoxL10n.isEnglish ? "Selected application archive" : "Archivo de aplicación seleccionado")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    if isAPK {
                        Label("Husk · Leviidev", systemImage: "gamecontroller.fill")
                        if hasHusk {
                            Button { installInBloomBox(fileURL) } label: {
                                Label(BloomBoxL10n.isEnglish ? "Install APK" : "Instalar APK", systemImage: "square.stack.3d.up.fill")
                                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                            }.buttonStyle(.borderedProminent)
                        } else {
                            Link(BloomBoxL10n.isEnglish ? "Get Husk for BloomBox" : "Descargar Husk para BloomBox",
                                 destination: URL(string: "https://github.com/Leviidev/Husk/releases")!)
                        }
                    } else {
                    if nativeOnly {
                        Text(tr("MediaBloom se instalará como app independiente en iOS.", "MediaBloom will be installed as a standalone iOS app."))
                            .font(.headline)
                    } else {
                    Text("¿Dónde quieres instalar esta aplicación?")
                        .font(.headline)
                    Button {
                        if let stagedIPA = sideStoreIPA {
                            submitted = true
                            installInBloomBox(stagedIPA)
                        }
                    } label: {
                        Label("Instalar dentro de BloomBox", systemImage: "square.stack.3d.up.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    // Files access may expire when the chooser closes. Use the staged local copy.
                    .disabled(sideStoreIPA == nil)
                    .disabled(nativeBusy || nativeFinished)
                    }

                    if sideStoreIPA != nil {
                        Button {
                            confirmNative = true
                        } label: {
                            Label(BloomBoxL10n.isEnglish ? "Install on iOS" : "Instalar en iOS", systemImage: "iphone.and.arrow.forward")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!hasSideStore || submitted || (nativeOnly && !nativeAvailable))
                    } else if sideStoreHandoffError == nil {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(BloomBoxL10n.isEnglish ? "Preparing IPA…" : "Preparando IPA…")
                        }.font(.subheadline)
                    }
                    if let handoffError = sideStoreHandoffError {
                        Label((BloomBoxL10n.isEnglish ? "Could not prepare the IPA: " : "No se pudo preparar la IPA: ") + handoffError, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                        Button(BloomBoxL10n.isEnglish ? "Retry" : "Reintentar") {
                            sideStoreHandoffError = nil
                            Task { await prepareSideStoreShare() }
                        }
                    }
                    if nativeBusy {
                        VStack(alignment: .leading, spacing: 10) {
                            ProgressView(value: nativeProgress)
                            Text(tr("Instalando con BloomSign…", "Installing with BloomSign…")).font(.subheadline)
                            if replacingHost && nativePrompt == nil {
                                Text(tr("Actualización de BloomBox en curso. Si iOS espera a que salgas de la app, vuelve a la pantalla de inicio. No desinstales BloomBox ni fuerces su cierre. Comprueba la versión al abrirlo de nuevo.", "BloomBox update in progress. If iOS waits for you to leave the app, return to the Home Screen. Do not uninstall or force quit BloomBox. Check the version after reopening."))
                                    .font(.caption).foregroundStyle(.orange)
                            }
                            if let prompt = nativePrompt {
                                Text(BloomBoxL10n.isEnglish ? prompt.titleEN : prompt.titleES).font(.headline)
                                if prompt.kind == "host-replace" {
                                    Label(tr("Esta IPA puede reemplazar BloomBox. La app podría cerrarse durante la instalación. Usa únicamente una IPA de confianza; se conservarán los datos solo si iOS permite actualizar la misma identidad.", "This IPA may replace BloomBox. The app may close during installation. Use only a trusted IPA; data is retained only if iOS allows an update of the same identity."), systemImage: "exclamationmark.triangle.fill")
                                        .font(.subheadline).foregroundStyle(.orange)
                                }
                                ForEach(Array(prompt.details.enumerated()), id: \.offset) { row in
                                    Text(row.element).font(.caption.monospaced()).textSelection(.enabled)
                                }
                                if prompt.kind == "bundle-id" {
                                    Text(tr("Cambiar el identificador puede crear una instalación separada y consumir App IDs. Apple seguirá validando la firma.", "Changing the identifier can create a separate installation and consume App IDs. Apple still validates signing.")).font(.caption)
                                    TextField(tr("Identificador personalizado", "Custom identifier"), text: $customBundleID)
                                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                                    Toggle(tr("Añadir sufijo del equipo", "Append team suffix"), isOn: $appendTeamID)
                                    let choice = (appendTeamID ? "custom-team:" : "custom-exact:") + customBundleID
                                    Button(tr("Usar identificador personalizado", "Use custom identifier")) { answer(prompt, choice) }
                                        .disabled(!prompt.accepts(choice))
                                }
                                if prompt.kind == "display-name" {
                                    TextField(tr("Nombre personalizado", "Custom name"), text: $customDisplayName)
                                    let choice = "display-name:" + customDisplayName
                                    Button(tr("Usar nombre personalizado", "Use custom name")) { answer(prompt, choice) }
                                        .disabled(!prompt.accepts(choice))
                                }
                                ForEach(prompt.choices, id: \.self) { choice in
                                    Button(BloomSignInstallPrompt.choiceLabel(choice, english: BloomBoxL10n.isEnglish), role: choice == "cancel" || choice == "replace-host" ? .destructive : nil) {
                                        if choice == "custom-icon" { iconPrompt = prompt; choosingNativeIcon = true }
                                        else { answer(prompt, choice) }
                                    }
                                }
                                if nativeAnswerFailed { Text(tr("No se pudo enviar la respuesta.", "Could not send answer.")).font(.caption).foregroundStyle(.orange) }
                            }
                        }.padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                    if nativeFinished {
                        Label(tr("El motor confirmó la instalación.", "The engine confirmed installation."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button(tr("Cerrar", "Close"), action: dismiss).buttonStyle(.borderedProminent)
                    }
                    if nativeFailed {
                        Text(replacingHost ? tr("No se confirmó el reemplazo. Comprueba la versión instalada antes de reintentar; puedes usar el instalador original como recuperación.", "Replacement was not confirmed. Check the installed version before retrying; the original installer is available for recovery.") : tr("El motor no confirmó la instalación. Comprueba las apps instaladas antes de reintentar. Si requiere opciones avanzadas, usa recuperación.", "Installation was not confirmed. Check installed apps before retrying. Use recovery for advanced options.")).font(.caption).foregroundStyle(.orange)
                    }
                    if !hasSideStore {
                        Text(BloomBoxL10n.isEnglish ? "SideStore is not available in this BloomBox installation." : "SideStore no está disponible en esta instalación de BloomBox.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(nativeAvailable
                             ? tr("BloomSign firma e instala desde esta pantalla. Los permisos y extensiones requieren tu aprobación.", "BloomSign signs and installs here. Permissions and extensions require your approval.")
                             : tr("Esta compilación necesita el instalador original.", "This build requires the original installer."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Divider()
                    Label("SideStore: espacios libres sin verificar", systemImage: "info.circle")
                        .font(.subheadline.weight(.semibold))
                    Text("Con una cuenta gratuita normalmente hay un máximo de 3 aplicaciones nativas, incluyendo SideStore. BloomBox no puede leer con seguridad cuántos espacios te quedan: revisa Mis apps en SideStore. El límite de App IDs es diferente.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let snapshot = signerSnapshot?.publishedApps {
                        HStack {
                            Text(BloomBoxL10n.isEnglish ? "Recorded active apps" : "Apps activas registradas")
                            Spacer()
                            Text(String(snapshot.count)).monospacedDigit()
                        }.font(.subheadline)
                        Text(BloomBoxL10n.isEnglish ? "Historical count, not verified free slots." : "Registro histórico, no indica espacios libres verificados.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !nativeOnly && hasSideStore && !nativeBusy && !nativeFinished {
                        Button(tr("Instalador original (recuperación)", "Original installer (recovery)")) {
                            if let staged = sideStoreIPA {
                                submitted = true
                                installWithSideStore(staged)
                            } else { openSideStore() }
                        }.font(.subheadline)
                    }
                    }
                }
                .padding(20)
            }
            .background {
                ZStack {
                    Color(red: 0.055, green: 0.058, blue: 0.078)
                    RadialGradient(
                        colors: [
                            BloomBoxWizardPalette.color(BloomBoxProfileStore.active.accentHex).opacity(0.18),
                            .clear
                        ],
                        center: .topTrailing, startRadius: 0, endRadius: 430
                    )
                    // Same moving profile-colored shapes as the first-run wizard.
                    BloomBoxWizardAmbientSymbols(
                        isDark: true, accentHex: BloomBoxProfileStore.active.accentHex
                    )
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .navigationTitle(isAPK ? (BloomBoxL10n.isEnglish ? "Install APK" : "Instalar APK") : BloomBoxL10n.t("Instalar IPA"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", action: dismiss).disabled(nativeBusy)
                }
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(nativeBusy)
        .modifier(BloomBoxIPACompactSheet())
        .fileImporter(isPresented: $choosingNativeIcon, allowedContentTypes: [.png, .jpeg]) { result in
            guard let prompt = iconPrompt else { return }
            iconPrompt = nil
            guard nativeBusy, nativePrompt == prompt, promptWindow?.allows(prompt.requestID, prompt.id) == true else { return }
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                guard let bytes = try handle.read(upToCount: 16_777_217), bytes.count <= 16_777_216,
                      let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 512,
                        kCGImageSourceCreateThumbnailWithTransform: true
                      ] as CFDictionary),
                      let png = UIImage(cgImage: image).pngData() else { throw CocoaError(.fileReadCorruptFile) }
                try BloomSignSourceAdapter.stageInstallIcon(png, prompt: prompt)
                answer(prompt, "custom-icon")
            } catch { nativeAnswerFailed = true }
        }
        .task(id: fileURL) {
            if !isAPK {
                if let preparedIPA { sideStoreIPA = preparedIPA }
                else { await prepareSideStoreShare() }
                if hasSideStore { signerSnapshot = BloomSignEmbeddedStatusAdapter().snapshot() }
            }
        }
        .alert(BloomBoxL10n.isEnglish ? "Install on iOS?" : "¿Instalar en iOS?", isPresented: $confirmNative) {
            Button(BloomBoxL10n.isEnglish ? "Continue" : "Continuar") {
                guard !submitted, (!nativeOnly || nativeAvailable), let staged = sideStoreIPA else { return }
                submitted = true
                if nativeAvailable { beginNative(staged) }
                else { installWithSideStore(staged) }
            }
            Button(BloomBoxL10n.isEnglish ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(tr("Se instalará una app independiente en iOS y puede ocupar un espacio de firma. Se conservan las verificaciones de permisos y extensiones.", "This installs a separate iOS app and may use a signing slot. Permission and extension checks are preserved."))
        }
    }

    @MainActor private func answer(_ prompt: BloomSignInstallPrompt, _ choice: String) {
        guard nativeBusy, nativePrompt == prompt, promptWindow?.allows(prompt.requestID, prompt.id) == true else { return }
        do {
            try BloomSignSourceAdapter.answer(prompt, choice: choice)
            if prompt.kind == "host-replace" && choice == "replace-host" { replacingHost = true }
            promptWindow?.finish()
            nativePrompt = nil
            nativeAnswerFailed = false
        } catch { nativeAnswerFailed = true }
    }

    @MainActor private func beginNative(_ staged: URL) {
        guard !nativeBusy else { return }
        nativeBusy = true
        nativeFailed = false
        nativeProgress = 0
        replacingHost = false
        let id = UUID()
        promptWindow = BloomBoxPromptWindow(request: id)
        Task { @MainActor in
            let polling = Task { @MainActor in
                while !Task.isCancelled {
                    if let prompt = BloomSignSourceAdapter.installPrompt(id: id), promptWindow?.observe(prompt.requestID, prompt.id) == true {
                        if nativePrompt?.id != prompt.id {
                            customBundleID = prompt.kind == "bundle-id" ? (prompt.details.first ?? "") : ""
                            appendTeamID = true
                            customDisplayName = prompt.kind == "display-name" ? (prompt.details.first ?? "") : ""
                        }
                        nativePrompt = prompt
                    } else { nativePrompt = nil }
                    do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
                }
            }
            defer {
                polling.cancel()
                promptWindow = nil
                iconPrompt = nil
                nativePrompt = nil
                nativeBusy = false
                submitted = nativeFinished
                signerSnapshot = BloomSignEmbeddedStatusAdapter().snapshot()
            }
            do {
                try await BloomSignSourceAdapter.install(staged, id: id) { progress in
                    Task { @MainActor in nativeProgress = progress }
                }
                nativeFinished = true
                try? FileManager.default.removeItem(at: staged)
            } catch { nativeFailed = true }
        }
    }

    @MainActor private func prepareSideStoreShare() async {
        guard !isAPK, sideStoreIPA == nil else { return }
        do {
            sideStoreIPA = try await BloomBoxSideStoreHandoff.prepareFile(fileURL)
        } catch {
            sideStoreHandoffError = error.localizedDescription
        }
    }
}

private struct BloomBoxIPACompactSheet: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.presentationDetents([.medium, .large])
        } else {
            content
        }
    }
}

struct LCAppListView : View, LCAppBannerDelegate, LCAppModelDelegate {
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var liveBoardMode = "ios"
    @AppStorage(BloomBoxProfileStore.activeKey, store: LCUtils.appGroupUserDefault)
    private var activeLauncherProfileID = BloomBoxUserProfile.primaryID
    @AppStorage("BloomBoxGameBoxHybridFocusKey", store: LCUtils.appGroupUserDefault)
    private var hybridFocusKey = ""
    @State private var hybridRunningGuestKey: String?
    private var preferredExperience: String {
        BloomBoxLaunchPreferences.preferredMode(
            defaults: LCUtils.appGroupUserDefault, profileID: activeLauncherProfileID)
    }
    @AppStorage(BloomBoxLaunchPreferences.primaryKey, store: LCUtils.appGroupUserDefault)
    private var currentLauncherPreference = "ios"
    @State private var manageLibrary = false
    @State private var gameBoxModules = false
    @State private var gameBoxStore = false
    @State private var gameBoxJIT = false
    @AppStorage("BloomBoxMeloNXCatalogV1", store: LCUtils.appGroupUserDefault)
    private var meloCatalogData = Data()
    @AppStorage("BloomBoxMeloCafeCatalogV1", store: LCUtils.appGroupUserDefault)
    private var cafeCatalogData = Data()
    @State private var meloLibraryProvider: BloomBoxMeloNXLibrary.Provider = .nx
    @AppStorage(BloomBoxMeloNXLibrary.requestKey, store: LCUtils.appGroupUserDefault)
    private var meloRequestData = Data()
    @State private var showMeloLibrary = false
    @State private var pendingMeloReview: BloomBoxMeloNXLibrary.Snapshot?
    @AppStorage(BloomBoxRetroArchLibrary.requestKey, store: LCUtils.appGroupUserDefault)
    private var retroArchRequestData = Data()
    @State private var showRPGLegacyLibrary = false
    @State private var showRetroArchLibrary = false
    @State private var retroArchOpening = false
    @State private var guestRefresh = GuestRefresh()
    @State private var localROMGames: [BloomBoxRPGGameLibrary.Game] = []
    @State private var localROMIcons: [String: UIImage] = [:]
    @State private var pendingROMRemoval: BloomBoxRPGGameLibrary.Game?
    @State private var romIndexRevision = 0
    @AppStorage(BloomBoxProfileStore.activeKey, store: LCUtils.appGroupUserDefault)
    private var romArtworkProfile = BloomBoxUserProfile.primaryID
    @AppStorage(BBExternalStoreConsent.key) private var romArtworkConsent = 0
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var romStoreOverrides = Data()
    @AppStorage(BBStoreVisibility.pausedKey) private var romPausedStores = Data()

    private struct ROMIndexTrigger: Equatable {
        let phase: ScenePhase
        let revision: Int
        let profile: String
        let consent: Int
        let overrides: Data
        let paused: Data
    }


    private func openLocalROM(_ game: BloomBoxRPGGameLibrary.Game) {
        Task { @MainActor in
            do { try await testRPGLegacyLaunch(game) }
            catch { errorInfo = error.localizedDescription; errorShow = true }
        }
    }

    @MainActor
    private func refreshLocalROMs() async {
        guard scenePhase == .active else { return }
        let documents = LCPath.docPath
        let profile = romArtworkProfile
        let worker = Task.detached(priority: .utility) { () -> ([BloomBoxRPGGameLibrary.Game], [String: UIImage]) in
            let games = (try? BloomBoxRPGGameLibrary.scan(documents: documents))?.games ?? []
            let local = BloomBoxROMIconReader.thumbnails(documents: documents, games: games)
            let installed = BloomBoxROMStoreArtwork.downloadedIcons(games: games, documents: documents)
            guard !Task.isCancelled else { return ([], [:]) }
            let candidates = games.isEmpty ? [] : await BloomBoxROMStoreArtwork.candidates()
            guard !Task.isCancelled else { return ([], [:]) }
            let localIcons = local.merging(installed) { _, storeIcon in storeIcon }
            let icons = BloomBoxROMStoreArtwork.resolved(games: games, local: localIcons,
                                                         profile: profile, candidates: candidates)
            var shared: [Data: UIImage] = [:]
            var images: [String: UIImage] = [:]
            for (key, bytes) in icons {
                if Task.isCancelled { return ([], [:]) }
                guard let image = shared[bytes] ?? UIImage(data: bytes) else { continue }
                shared[bytes] = image
                images[key] = image
            }
            return (games, images)
        }
        let (games, images) = await withTaskCancellationHandler(operation: { await worker.value },
                                                               onCancel: { worker.cancel() })
        guard !Task.isCancelled, profile == romArtworkProfile else { return }
        localROMGames = games
        localROMIcons = images
    }
    @MainActor private func moveROMToTrash(_ game: BloomBoxRPGGameLibrary.Game) {
        guard localROMGames.contains(where: { $0.id == game.id }),
              !retroArchOpening,
              !(sharedModel.apps + sharedModel.hiddenApps).contains(where: {
                  $0.bundleIdentifier.lowercased() == BloomBoxRetroArchLibrary.guestBundleID && $0.isAppRunning
              }) else {
            errorInfo = retroArchText("Cierra RetroArch antes de mover el juego.", "Close RetroArch before moving the game.")
            errorShow = true
            return
        }
        do {
            try BloomBoxLocalROMFiles.moveToTrash(game, documents: LCPath.docPath)
            NotificationCenter.default.post(name: .bloomBoxROMFilesChanged, object: nil)
        } catch {
            errorInfo = retroArchText("No se pudo mover este juego. Revisa su ubicación en Archivos → ROMs.",
                                      "Couldn’t move this game. Check its location in Files → ROMs.")
            errorShow = true
        }
    }

    @State private var retroArchStatus: String?
    @State private var retroArchReview: RetroArchReview?
    private struct RetroArchReview {
        let scope: BloomBoxRetroArchLibrary.Scope
        let report: BloomBoxRetroArchLibrary.Report
        var confirmed = false
    }
    @State private var pendingGameBoxModule: BloomBoxModulesPanel.Destination?
    private var builtInSideStore: LCAppModel? { LiveBoardBundledApps.sideStore }
    @State var didAppear = false
    // ipa choosing stuff
    @State var choosingIPA = false
    @State private var receivedIPA: BloomBoxReceivedIPA?
    @State private var mediaBloomStagedFolder: URL?
    @State var errorShow = false
    @State var errorInfo = ""
    
    // ipa installing stuff
    @State var installprogressVisible = false
    @State var installProgressPercentage : Float = 0.0
    @State private var installationCelebrationVisible = false
    @State private var installationCelebrationFinished = false
    @State private var pendingShortcut: BBGuestShortcut?
    @State private var shortcutOffer: BBGuestShortcut?
    @State private var shortcutGuide: BBGuestShortcut?
    @State private var installationActuallySucceeded = false
    @State private var installationCelebrationStarted = Date.distantPast
    @State private var installationCelebrationID = UUID()
    
    @State var installOptions: [AppReplaceOption]
    @StateObject var installReplaceAlert = AlertHelper<AppReplaceOption>()
    
    @State var webViewOpened = false
    @State var webViewURL : URL = URL(string: "about:blank")!
    @StateObject private var webViewUrlInput = InputHelper()
    
    @EnvironmentObject var downloadHelper: DownloadHelper
    @StateObject private var installUrlInput = InputHelper()
    
    @State private var jitLog = ""
    @State private var jitContinueInGuest = false
    @StateObject private var jitAlert = YesNoHelper()
    @AppStorage("BloomBoxJITUseLegacyLaunchUI", store: LCUtils.appGroupUserDefault)
    private var legacyJITUI = false
    @StateObject private var emulatorPrompt = AlertHelper<BloomBoxEmulatorPreflight.Decision>()
    @State private var emulatorPromptName = ""
    @State private var emulatorMissing = BloomBoxEmulatorPreflight.Missing.ramPlus
    @State private var emulatorRAMSetup = false
    @State private var emulatorJITSetup = false
    @ObservedObject private var remoteGameProfiles = BloomBoxRemoteGameProfiles.shared
    @State private var compatibilityPrompt = false
    @State private var compatibilityApp: LCAppModel?
    @State private var compatibilityProfile: BloomBoxGameProfile?
    @State private var compatibilityForceJIT = false
    
    @StateObject private var runWhenMultitaskAlert = YesNoHelper()
    @StateObject private var jitlessRepairAlert = YesNoHelper()
    @State private var jitlessRepairPromptActive = false
    
    @StateObject private var generatedIconStyleSelector = AlertHelper<GeneratedIconStyle>()
    
    @State var safariViewOpened = false
    @State var safariViewURL = URL(string: "https://google.com")!
    
    @State private var navigateTo : AnyView?
    @State private var isNavigationActive = false
    
    @State private var helpPresent = false
    
    @State private var customSortViewPresent = false
    
    @EnvironmentObject private var sharedModel : SharedModel
    @EnvironmentObject private var sharedAppSortManager : LCAppSortManager
    @Environment(\.scenePhase) private var scenePhase
    
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkModeIcon = false
    
    @State private var isViewAppeared = false
    
    @StateObject private var searchContext = SearchContext()
    var sortedApps: [LCAppModel] {
        return sharedAppSortManager.sortedApps
    }
    
    var sortedHiddenApps: [LCAppModel] {
        return sharedAppSortManager.sortedHiddenApps
    }
    
    var launcherApps: [LCAppModel] {
        // Home keeps its own icon order. Use the live source of truth rather
        // than the native list's sorted snapshot, which can lag after installs.
        sharedModel.apps + (builtInSideStore.map { [$0] } ?? [])
    }

    var filteredLauncherApps: [LCAppModel] {
        launcherApps.filter { searchContext.debouncedQuery.isEmpty ||
            $0.displayName.localizedCaseInsensitiveContains(searchContext.debouncedQuery) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(searchContext.debouncedQuery) }
    }

    func manageLauncherApp(_ app: LCAppModel) {
        if app.appInfo is BuiltInSideStoreAppInfo {
            sharedModel.selectedTab = .settings
        } else {
            openNavigationView(view: AnyView(LCAppSettingsView(model: app)))
        }
    }

    /// Remove only a private guest bundle and preserve its data containers.
    func uninstallLauncherApp(_ app: LCAppModel) {
        guard !(app.appInfo is BuiltInSideStoreAppInfo),
              !app.uiIsShared, !app.isAppRunning, !app.isSigningInProgress else {
            errorInfo = "No se puede desinstalar una app compartida, en ejecución o en proceso de firma. Las apps compartidas se administran desde sus ajustes de LiveContainer."
            errorShow = true
            return
        }
        do {
            guard let bundlePath = app.appInfo.bundlePath() else {
                throw CocoaError(.fileNoSuchFile)
            }
            let root = LCPath.bundlePath.standardizedFileURL.resolvingSymlinksInPath()
            let candidate = URL(fileURLWithPath: bundlePath).standardizedFileURL.resolvingSymlinksInPath()
            guard candidate.deletingLastPathComponent() == root,
                  candidate.pathExtension.lowercased() == "app" else {
                throw CocoaError(.fileWriteNoPermission)
            }
            try FileManager.default.removeItem(at: candidate)
            removeApp(app: app)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    var filteredApps: [LCAppModel] {
        let apps = sortedApps
        if searchContext.debouncedQuery.isEmpty {
            return apps
        } else {
            return apps.filter { app in
                app.appInfo.displayName().localizedCaseInsensitiveContains(searchContext.debouncedQuery) ||
                app.appInfo.bundleIdentifier()!.localizedCaseInsensitiveContains(searchContext.debouncedQuery)
            }
        }
    }
    
    var filteredHiddenApps: [LCAppModel] {
        let apps = sortedHiddenApps
        if searchContext.debouncedQuery.isEmpty || !sharedModel.isHiddenAppUnlocked {
            return apps
        } else {
            return apps.filter { app in
                app.appInfo.displayName().localizedCaseInsensitiveContains(searchContext.debouncedQuery) ||
                app.appInfo.bundleIdentifier()!.localizedCaseInsensitiveContains(searchContext.debouncedQuery)
            }
        }
    }
    
    let openInterface: () -> Void
    let directShortcut: URL?
    let onDirectShortcutFinished: () -> Void
    @State private var directShortcutStarted = false
    @State private var directLaunchReturned = false
    @State private var directGuestKey: String?

    init(openInterface: @escaping () -> Void = {}, directShortcut: URL? = nil,
         onDirectShortcutFinished: @escaping () -> Void = {}) {
        self.openInterface = openInterface
        self.directShortcut = directShortcut
        self.onDirectShortcutFinished = onDirectShortcutFinished
        _installOptions = State(initialValue: [])
    }
    

    // BloomBox Home is the only installed launcher; reserved is reusable.
    private var iosLauncher: some View {
        LiveBoardHomeScreen(apps: launcherApps,
                                        launch: { app in Task { await launchFromLiveBoard(app) } },
                                        manage: manageLauncherApp,
                                        uninstall: uninstallLauncherApp,
                                        openInterface: openInterface,
                                        openManagement: { manageLibrary = true },
                                        openSideStore: {
                                            if UserDefaults.sideStoreExist() { LCUtils.openSideStore(delegate: self) }
                                            else {
                                                errorInfo = "SideStore no está disponible en esta instalación."
                                                errorShow = true
                                            }
                                        },
                                        openInstall: {
                                            if sharedModel.multiLCStatus == 2 { manageLibrary = true }
                                            else { choosingIPA = true }
                                        },
                                        openTab: { sharedModel.selectedTab = $0 },
                                        installInProgress: installationCelebrationVisible,
                                        installProgress: Double(installProgressPercentage),
                                        installCompleted: installationCelebrationFinished,
                                        secondaryInstance: sharedModel.multiLCStatus == 2,
                                        launchWithJIT: { app in Task { await launchFromLiveBoard(app, forceJIT: true) } },
                                        openGameBox: { liveBoardMode = "gamebox" },
                                        shortcut: { app in
                                            if BBGuestShortcut.eligible(app) { shortcutGuide = BBGuestShortcut.make(app) }
                                        },
                                        minimalModule: { destination in
                                            pendingGameBoxModule = destination
                                            finishGameBoxModules()
                                        },
                                        minimalTools: currentLauncherPreference == "minimal" ? openGameBoxTool : nil)
    }

    // Use the same existing Husk TranslationLayer/profile container as Home.
    // APKs are never imported twice and their saved data is left untouched.
    private var gameBoxInstalledAPKs: [LiveContainerHomeAdapter.InstalledAndroidApp] {
        guard let host = sharedModel.apps.first(where: {
            $0.bundleIdentifier == "com.husk.app" &&
            (!$0.appInfo.isLocked || sharedModel.isHiddenAppUnlocked)
        }) else { return [] }
        return LiveContainerHomeAdapter.installedAndroidApps(host: host, profileID: activeLauncherProfileID)
    }

    // MARK: RetroArch guest library diagnostics

    private var visibleRetroArchGuests: [LCAppModel] {
        sharedModel.apps.filter { app in
            app.bundleIdentifier.lowercased() == BloomBoxRetroArchLibrary.guestBundleID &&
                !app.appInfo.isLocked && !app.appInfo.isHidden &&
                ((app.appInfo.urlSchemes() as? [String]) ?? []).contains(BloomBoxRetroArchLibrary.guestScheme)
        }
    }

    private func retroArchGuest() -> LCAppModel? {
        let eligible = visibleRetroArchGuests
        return eligible.count == 1 ? eligible.first : nil
    }

    // Find the current primary container, even if a saved default points to
    // the previous install. Never adopt a folder from a different guest.
    private func primaryROMRetroArchContainer(_ host: LCAppModel, bundleID: String) -> String? {
        let owned = host.uiContainers.filter { $0.appIdentifier == bundleID }
        for name in [host.uiDefaultDataFolder, host.appInfo.dataUUID].compactMap({ $0 }) {
            if owned.contains(where: { $0.folderName == name }) { return name }
        }
        return owned.count == 1 ? owned.first?.folderName : nil
    }

    private func currentROMRetroArchContainer(_ host: LCAppModel, bundleID: String) -> String? {
        if activeLauncherProfileID == BloomBoxUserProfile.primaryID {
            return primaryROMRetroArchContainer(host, bundleID: bundleID)
        }
        return retroArchScope(host)?.container
    }

    private func retroArchScope(_ host: LCAppModel) -> BloomBoxRetroArchLibrary.Scope? {
        guard let scope = meloScope(for: host) else { return nil }
        return .init(profileID: scope.profileID, guestKey: scope.guestKey, container: scope.container,
                     installedAt: host.appInfo.installationDate, version: host.appInfo.version() ?? "")
    }

    private func retroArchText(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }

    // Probe the same local game and bundled core as launch, without granting
    // access, opening RetroArch or modifying its container.
    @MainActor private func canPlayDownload(_ game: BloomBoxRPGGameLibrary.Game) -> Bool {
        let hosts = visibleRetroArchGuests
        guard hosts.count == 1, let host = hosts.first,
              let path = host.appInfo.bundlePath(), !path.isEmpty,
              let bundleID = host.appInfo.bundleIdentifier(),
              let folder = currentROMRetroArchContainer(host, bundleID: bundleID),
              let container = host.uiContainers.first(where: { $0.folderName == folder && $0.appIdentifier == bundleID }),
              container.containerGuardEnabled else { return false }
        let grants = CGSharedFoldersView.retroArchInitialGrant(container: container, bundleID: bundleID)
            ?? UserDefaults.standard.dictionary(forKey: BloomBoxRPGLegacyLaunch.grantKey(
                bundleID: bundleID, container: folder)) as? [String: String] ?? [:]
        return (try? BloomBoxRPGLegacyLaunch.request(game: game, documents: LCPath.docPath,
                    guestApp: URL(fileURLWithPath: path, isDirectory: true), grants: grants)) != nil
    }

    @MainActor
    private func testRPGLegacyLaunch(_ game: BloomBoxRPGGameLibrary.Game) async throws {
        guard !retroArchOpening else {
            throw retroArchText("RetroArch ya está iniciando.", "RetroArch is already starting.")
        }
        if !retroArchRequestData.isEmpty {
            if let pending = try? JSONDecoder().decode(BloomBoxRetroArchLibrary.Pending.self, from: retroArchRequestData),
               visibleRetroArchGuests.contains(where: { retroArchScope($0) == pending.scope }) {
                throw retroArchText("Cierra la consulta del catálogo de RetroArch antes de jugar.",
                                    "Close the RetroArch library query before playing.")
            }
            // A pending query from an uninstalled guest belongs to that old
            // install only; clearing it does not touch the new guest or saves.
            retroArchRequestData = Data()
        }
        let hosts = visibleRetroArchGuests
        guard hosts.count <= 1 else {
            throw retroArchText("Hay dos o más copias compatibles de RetroArch. Deja visible solo la que quieres usar.",
                                "More than one compatible RetroArch is installed. Leave only the copy you want to use visible.")
        }
        guard let host = hosts.first else {
            throw retroArchText("Instala RetroArch para iOS como app invitada y déjala visible y desbloqueada.",
                                "Install RetroArch for iOS as a visible, unlocked guest app.")
        }
        guard let bundlePath = host.appInfo.bundlePath(), !bundlePath.isEmpty,
              let bundleID = host.appInfo.bundleIdentifier() else {
            throw retroArchText("No se pudo leer esta instalación de RetroArch.",
                                "This RetroArch installation could not be read.")
        }
        guard !host.isAppRunning else {
            throw retroArchText("Cierra RetroArch antes de probar. Los permisos se aplican al iniciar.",
                                "Close RetroArch before testing. Folder grants take effect at startup.")
        }
        host.ensurePrimaryContainer()
        let resolvedFolder: String?
        if activeLauncherProfileID == BloomBoxUserProfile.primaryID {
            resolvedFolder = primaryROMRetroArchContainer(host, bundleID: bundleID)
        } else {
            resolvedFolder = try BloomBoxProfileContainerAdapter.containerForLaunch(app: host, explicitlyRequested: nil)
        }
        guard let folder = resolvedFolder,
              let container = host.uiContainers.first(where: { $0.folderName == folder && $0.appIdentifier == bundleID }),
              container.containerGuardEnabled else {
            throw retroArchText("Configura el contenedor de RetroArch para este perfil y deja ContainerGuard activado.",
                                "Set up this profile’s RetroArch container and keep ContainerGuard active.")
        }
        let initial = CGSharedFoldersView.retroArchInitialGrant(container: container, bundleID: bundleID)
        let grants = initial ?? UserDefaults.standard.dictionary(forKey: BloomBoxRPGLegacyLaunch.grantKey(
            bundleID: bundleID, container: folder)) as? [String: String] ?? [:]
        let request: URL
        do {
            request = try BloomBoxRPGLegacyLaunch.request(game: game, documents: LCPath.docPath,
                       guestApp: URL(fileURLWithPath: bundlePath, isDirectory: true), grants: grants)
        } catch BloomBoxRPGLegacyLaunch.Failure.noWriteGrant {
            throw retroArchText("Comparte ROMs una sola vez con lectura y escritura en los ajustes del contenedor de RetroArch. También puedes compartir solo la carpeta de este juego. Si cambiaste o revocaste el permiso, BloomBox respeta tu decisión.",
                                "Share ROMs once with read and write access in the RetroArch container settings. You can also share just this game’s folder. BloomBox keeps any permission you changed or revoked.")
        } catch BloomBoxRPGLegacyLaunch.Failure.coreMissing {
            let platform = game.platform?.rawValue ?? "ROM"
            throw retroArchText("Esta copia de RetroArch no trae el core para \(platform).",
                                "This copy of RetroArch does not include the core for \(platform).")
        } catch {
            throw retroArchText("El juego ya no está en esa ruta o no se puede abrir desde GameBox. Actualiza la lista.",
                                "The game is no longer at that path or can’t be opened from GameBox. Refresh the library.")
        }

        if let initial {
            CGSharedFoldersView.saveRetroArchInitialGrant(initial, container: container, bundleID: bundleID)
        }
        retroArchOpening = true
        defer { retroArchOpening = false }
        try await host.launchRetroArchInBloomBox(container: folder, gameURL: request)
    }

    @MainActor
    private func openRetroArchGuest(requestLibrary: Bool) async {
        guard liveBoardMode == "gamebox", !retroArchOpening, retroArchRequestData.isEmpty,
              let host = retroArchGuest() else { return }
        retroArchOpening = true
        defer { retroArchOpening = false }
        retroArchReview = nil
        retroArchStatus = nil
        let requestedProfile = activeLauncherProfileID
        do {
            host.ensurePrimaryContainer()
            _ = try BloomBoxProfileContainerAdapter.containerForLaunch(app: host, explicitlyRequested: nil)
            guard let scope = retroArchScope(host), scope.profileID == requestedProfile else {
                throw retroArchText("No se encontró el contenedor de RetroArch de este perfil.",
                                    "RetroArch’s container for this profile could not be resolved.")
            }

            var request: URL?
            if requestLibrary {
                guard let scheme = LCUtils.appUrlScheme(),
                      let target = BloomBoxRetroArchLibrary.libraryRequest(callbackScheme: scheme) else {
                    throw retroArchText("Esta instalación no admite la respuesta de RetroArch.",
                                        "This installation cannot receive a RetroArch reply.")
                }
                let pending = BloomBoxRetroArchLibrary.Pending(scope: scope,
                                                              callbackScheme: scheme, startedAt: Date())
                retroArchRequestData = try JSONEncoder().encode(pending)
                request = target
            }

            showRetroArchLibrary = false
            // Keep the normal launch machinery. This experiment does not
            // opt into JIT or deliver file paths or game launch commands.
            try await host.runApp(containerFolderName: scope.container,
                                  urlStr: request?.absoluteString, forceJIT: false)
        } catch {
            retroArchRequestData = Data()
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    private func receiveRetroArchLibrary(_ delivery: BloomBoxRetroArchLibrary.Delivery) {
        guard liveBoardMode == "gamebox",
              let pending = try? JSONDecoder().decode(BloomBoxRetroArchLibrary.Pending.self, from: retroArchRequestData),
              let host = retroArchGuest(), let scope = retroArchScope(host),
              let scheme = LCUtils.appUrlScheme(),
              pending.accepts(scope: scope, scheme: scheme, now: Date()) else {
            BloomBoxRetroArchLibrary.trace("inactive-request-or-guest-changed", transport: delivery.transport)
            return
        }
        retroArchRequestData = Data()
        guard let report = BloomBoxRetroArchLibrary.decode(delivery.url, appScheme: scheme) else {
            BloomBoxRetroArchLibrary.trace("invalid-reply", transport: delivery.transport)
            retroArchStatus = retroArchText(
                "La respuesta no es válida o supera el límite. No se importaron juegos.",
                "The reply is invalid or exceeds the size limit. No games were imported.")
            showRetroArchLibrary = true
            return
        }
        // This URL is not authenticated. Never launch or persist its data.
        // Show names only after an additional confirmation in GameBox.
        retroArchReview = .init(scope: scope, report: report)
        BloomBoxRetroArchLibrary.trace("reply-accepted", transport: delivery.transport)
        retroArchStatus = retroArchText("Respuesta recibida de RetroArch.", "Reply received from RetroArch.")
        showRetroArchLibrary = true
    }

    private func expireRetroArchRequest() {
        guard !retroArchRequestData.isEmpty else { return }
        guard let pending = try? JSONDecoder().decode(BloomBoxRetroArchLibrary.Pending.self, from: retroArchRequestData),
              let host = retroArchGuest(), let scope = retroArchScope(host),
              let scheme = LCUtils.appUrlScheme(), liveBoardMode == "gamebox",
              pending.accepts(scope: scope, scheme: scheme, now: Date()) else {
            retroArchRequestData = Data()
            retroArchStatus = retroArchText(
                "La consulta acabó sin una respuesta aceptada. Puedes abrir RetroArch y elegir un juego manualmente.",
                "The request ended without an accepted reply. You can open RetroArch and choose a game manually.")
            return
        }
    }

    private func clearRetroArchDiagnostic() {
        retroArchRequestData = Data()
        retroArchReview = nil
        retroArchStatus = nil
        showRetroArchLibrary = false
    }

    private var retroArchLibrarySheet: some View {
        let hasGuest = retroArchGuest() != nil
        let waitingForReply = !retroArchRequestData.isEmpty
        return NavigationStack {
            List {
                Section {
                    Text(retroArchText(
                        "Diagnóstico experimental. No importa juegos ni cambia partidas. El arranque directo está desactivado: RetroArch busca por nombre de archivo y no garantiza que sea único.",
                        "Experimental diagnostics. No games are imported and saves are unchanged. Direct launch is disabled: RetroArch searches by filename and cannot guarantee a unique match."))
                    if let retroArchStatus { Text(retroArchStatus).foregroundStyle(.secondary) }
                    if !hasGuest {
                        Text(retroArchText(
                            "Necesitas una sola copia visible y desbloqueada de RetroArch para iOS instalada como invitada en BloomBox.",
                            "Install one visible, unlocked copy of RetroArch for iOS as a BloomBox guest."))
                            .foregroundStyle(.secondary)
                    }
                }
                if let review = retroArchReview {
                    retroArchReviewSection(review)
                }
                Section {
                    Button(retroArchText("Consultar biblioteca de este perfil", "Check this profile’s library")) {
                        Task { await openRetroArchGuest(requestLibrary: true) }
                    }
                    .disabled(!hasGuest || waitingForReply || retroArchOpening)
                    .accessibilityIdentifier("bloombox.retroarch.request")
                    if waitingForReply {
                        Text(retroArchText("Esperando respuesta de RetroArch…", "Waiting for RetroArch’s reply…"))
                        Button(retroArchText("Cancelar consulta", "Cancel request"), role: .cancel) {
                            retroArchRequestData = Data()
                        }
                    }
                    Button(retroArchText("Abrir RetroArch", "Open RetroArch")) {
                        Task { await openRetroArchGuest(requestLibrary: false) }
                    }
                    .disabled(!hasGuest || waitingForReply || retroArchOpening)
                    .accessibilityIdentifier("bloombox.retroarch.open-guest")
                }
            }
            .navigationTitle(retroArchText("RetroArch · Diagnóstico", "RetroArch · Diagnostics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(retroArchText("Listo", "Done")) { showRetroArchLibrary = false }
                }
            }
        }
    }

    @ViewBuilder
    private func retroArchReviewSection(_ review: RetroArchReview) -> some View {
        if !review.confirmed {
            Section {
                Text(retroArchText(
                    "Llegó una respuesta con \(review.report.rows.count) entradas. BloomBox no puede verificar quién la envió. Puedes revisar la lista sin guardarla.",
                    "A reply contains \(review.report.rows.count) entries. BloomBox cannot verify who sent it. You can review the list without saving it."))
                Button(retroArchText("Ver diagnóstico", "Review diagnostics")) {
                    guard let host = retroArchGuest(), retroArchScope(host) == review.scope else {
                        retroArchReview = nil
                        return
                    }
                    retroArchReview?.confirmed = true
                }
                .accessibilityIdentifier("bloombox.retroarch.confirm-review")
                Button(retroArchText("Descartar", "Discard"), role: .cancel) { retroArchReview = nil }
            }
        } else {
            Section(retroArchText("Posibles juegos EasyRPG", "Possible EasyRPG games")) {
                Text(retroArchText(
                    "\(review.report.rows.count) entradas recibidas; \(review.report.repeatedRowCount) comparten nombre de archivo. No es una comprobación de toda la biblioteca.",
                    "\(review.report.rows.count) entries received; \(review.report.repeatedRowCount) share filenames. This does not establish that the library is complete."))
                    .foregroundStyle(.secondary)
                let candidates = review.report.rows.filter { $0.entry.possibleEasyRPG }
                if candidates.isEmpty {
                    Text(retroArchText("No se detectaron entradas de EasyRPG en la respuesta.",
                                        "No EasyRPG entries were identified in the reply."))
                }
                ForEach(candidates) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: row.entry.titleName)
                        Text(verbatim: [row.entry.filename, row.entry.system].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        if row.observedMatches > 1 {
                            Label(retroArchText("Nombre repetido", "Duplicate filename"), systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }

    private func meloHost(_ provider: BloomBoxMeloNXLibrary.Provider) -> LCAppModel? {
        sharedModel.apps.first { app in
            app.bundleIdentifier.lowercased() == provider.bundleID && !app.appInfo.isLocked &&
            ((app.appInfo.urlSchemes() as? [String]) ?? []).contains(provider.rawValue)
        }
    }

    private func meloScope(for app: LCAppModel) -> BloomBoxMeloNXLibrary.Scope? {
        guard let path = app.appInfo.relativeBundlePath, !path.isEmpty else { return nil }
        let key = (app.uiIsShared ? "shared/" : "private/") + path + "/" + app.bundleIdentifier
        let profile = activeLauncherProfileID
        let container: String?
        if profile == BloomBoxUserProfile.primaryID {
            container = app.uiDefaultDataFolder ?? app.appInfo.dataUUID ?? app.uiContainers.first?.folderName
        } else {
            container = BloomBoxProfileStore.mapping(for: profile, appKey: key)
        }
        guard let container, app.uiContainers.contains(where: { $0.folderName == container }) else { return nil }
        return .init(profileID: profile, guestKey: key, container: container)
    }

    private func meloData(_ provider: BloomBoxMeloNXLibrary.Provider) -> Data {
        provider == .nx ? meloCatalogData : cafeCatalogData
    }

    private func meloGames(_ provider: BloomBoxMeloNXLibrary.Provider) -> [BloomBoxMeloNXLibrary.Game] {
        guard let host = meloHost(provider), let scope = meloScope(for: host),
              let cached = BloomBoxMeloNXLibrary.snapshots(meloData(provider))[activeLauncherProfileID],
              cached.scope == scope else { return [] }
        return cached.games.filter { $0.source == provider }
    }

    @MainActor
    private func requestMeloLibrary(_ provider: BloomBoxMeloNXLibrary.Provider) async {
        do {
            guard let host = meloHost(provider), let scheme = LCUtils.appUrlScheme(),
                  let request = BloomBoxMeloNXLibrary.catalogRequest(callbackScheme: scheme, provider: provider) else {
                throw "Necesitas una copia compatible de \(provider.name) instalada en BloomBox."
            }
            host.ensurePrimaryContainer()
            _ = try BloomBoxProfileContainerAdapter.containerForLaunch(app: host, explicitlyRequested: nil)
            guard let scope = meloScope(for: host) else {
                throw "No se encontró el contenedor de \(provider.name) de este perfil."
            }
            meloRequestData = try JSONEncoder().encode(BloomBoxMeloNXLibrary.Pending(scope: scope, startedAt: Date(), provider: provider))
            try await host.runApp(containerFolderName: scope.container, urlStr: request.absoluteString)
        } catch {
            meloRequestData = Data()
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    private func receiveMeloLibrary(_ url: URL) {
        guard let pending = try? JSONDecoder().decode(BloomBoxMeloNXLibrary.Pending.self, from: meloRequestData),
              pending.source == BloomBoxMeloNXLibrary.callbackProvider(url),
              pending.isCurrent(profileID: activeLauncherProfileID, now: Date()),
              let host = meloHost(pending.source), meloScope(for: host) == pending.scope,
              let scheme = LCUtils.appUrlScheme() else { return }
        meloRequestData = Data()
        guard let games = BloomBoxMeloNXLibrary.decodeCatalog(url, appScheme: scheme, provider: pending.source), !games.isEmpty else {
            errorInfo = BloomBoxL10n.isEnglish
                ? "No compatible games were returned. Your saved list was kept."
                : "\(pending.source.name) no devolvió juegos compatibles. Se conservó tu lista guardada."
            errorShow = true
            return
        }
        // A custom URL isn't proof of sender identity. Show the data for review
        // and never launch games or overwrite a list just from a callback.
        meloLibraryProvider = pending.source
        pendingMeloReview = .init(scope: pending.scope, games: games)
        showMeloLibrary = true
    }

    @MainActor
    private func launchMeloGame(_ game: BloomBoxMeloNXLibrary.Game, forceJIT: Bool) async {
        guard let app = meloHost(game.source), let scope = meloScope(for: app), meloGames(game.source).contains(game),
              let target = BloomBoxMeloNXLibrary.gameLink(game) else { return }
        do {
            try await app.runApp(containerFolderName: scope.container, urlStr: target.absoluteString,
                                 forceJIT: forceJIT ? true : nil)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    private var meloLibrarySheet: some View {
        let en = BloomBoxL10n.isEnglish
        let provider = meloLibraryProvider
        let cached = meloGames(provider)
        return NavigationStack {
            List {
                if let reviewed = pendingMeloReview {
                    Section {
                        Button(en ? "Add to GameBox" : "Añadir a GameBox") {
                            guard let host = meloHost(provider), meloScope(for: host) == reviewed.scope,
                                  reviewed.games.allSatisfy({ $0.source == provider }),
                                  let updated = BloomBoxMeloNXLibrary.saving(reviewed, into: meloData(provider)) else { return }
                            if provider == .nx { meloCatalogData = updated }
                            else { cafeCatalogData = updated }
                            pendingMeloReview = nil
                            showMeloLibrary = false
                        }
                        .accessibilityIdentifier("bloombox.melonx.confirm-library")
                        ForEach(reviewed.games) { game in Text(game.titleName) }
                    } header: {
                        Text(en ? "Review games returned by \(provider.name)" : "Revisa los juegos recibidos de \(provider.name)")
                    }
                } else {
                    Section {
                        Button(en ? "Connect \(provider.name) library" : "Conectar biblioteca de \(provider.name)") {
                            showMeloLibrary = false
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 400_000_000)
                                await requestMeloLibrary(provider)
                            }
                        }
                        .disabled(meloHost(provider) == nil)
                        .accessibilityIdentifier("bloombox.melonx.connect")
                    } footer: {
                        Text(meloHost(provider) == nil
                             ? (en ? "Install a compatible \(provider.name) inside BloomBox first."
                                   : "Instala primero una versión compatible de \(provider.name) dentro de BloomBox.")
                             : (en ? "\(provider.name) sends the games for this profile. No ROMs or saves are copied."
                                   : "\(provider.name) devuelve los juegos de este perfil. No se copian ROMs ni partidas."))
                    }
                    if !cached.isEmpty {
                        Section(en ? "In GameBox" : "En GameBox") {
                            ForEach(cached) { game in Text(game.titleName) }
                        }
                    }
                }
            }
            .navigationTitle(en ? "\(provider.name) library" : "Biblioteca de \(provider.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(en ? "Done" : "Listo") { showMeloLibrary = false }
                }
            }
        }
    }

    // GameBox only owns presentation. Every action reuses the live host launch,
    // preflight, compatibility, guest orientation and app-management paths.
    @available(iOS 16.0, *)
    private var gameBoxV2: some View {
        let guests = launcherApps
        let androidGames = gameBoxInstalledAPKs
        // Adapt host guest models to a portable, display-only BloomBox contract.
        // No LiveContainer/SideStore runtime types leak into GameBox source.
        let guestEntries = guests.map { app in
                BloomBoxGameBoxEntry(
                    id: liveBoardAppKey(app),
                    bundleID: app.bundleIdentifier,
                    name: LiveBoardAppCustomization.shared.name(app),
                    loadIcon: { [dark = darkModeIcon] in LiveBoardIconStore.image(app, dark: dark) },
                    requiresJIT: app.appInfo.isJITNeeded,
                    sharedMediaFolder: app.appInfo.isShared && !app.appInfo.isLocked ? app.appInfo.relativeBundlePath : nil)
        }
        let apkEntries = androidGames.map { game in
                BloomBoxGameBoxEntry(id: game.key, bundleID: "com.husk.app",
                                     name: game.title, loadIcon: { game.icon }, requiresJIT: true)
        }
        let emulatorGames = BloomBoxMeloNXLibrary.Provider.allCases.flatMap { meloGames($0) }
        let meloEntries = emulatorGames.map { game in
                BloomBoxGameBoxEntry(id: game.id, bundleID: game.source.bundleID,
                                     name: game.titleName, loadIcon: { nil }, requiresJIT: true)
        }
        let romEntries = localROMGames.map { game in
            BloomBoxGameBoxEntry(id: BloomBoxROMTiles.key(game),
                                 bundleID: game.platform == .easyRPG ? "bloombox.rpglegacy" : "bloombox.rom",
                                 name: game.title, loadIcon: { localROMIcons[game.id] ?? UIImage(systemName: "gamecontroller.fill") },
                                 requiresJIT: false)
        }
        return BloomBoxGameBoxV2Screen(
            entries: guestEntries + apkEntries + meloEntries + romEntries,
            launch: { key in
                if let game = localROMGames.first(where: { BloomBoxROMTiles.key($0) == key }) {
                    openLocalROM(game)
                    return
                }
                if let game = emulatorGames.first(where: { $0.id == key }) {
                    Task { await launchMeloGame(game, forceJIT: false) }
                    return
                }
                if androidGames.contains(where: { $0.key == key }) {
                    LCUtils.appGroupUserDefault.set(key, forKey: "BloomBoxPendingHuskLaunchKey")
                    liveBoardMode = "ios"
                    return
                }
                guard let app = guests.first(where: { liveBoardAppKey($0) == key }) else { return }
                Task { await launchFromLiveBoard(app) }
            },
            launchWithJIT: { key in
                if let game = localROMGames.first(where: { BloomBoxROMTiles.key($0) == key }) {
                    openLocalROM(game)
                    return
                }
                if let game = emulatorGames.first(where: { $0.id == key }) {
                    Task { await launchMeloGame(game, forceJIT: true) }
                    return
                }
                if androidGames.contains(where: { $0.key == key }) {
                    LCUtils.appGroupUserDefault.set(key, forKey: "BloomBoxPendingHuskLaunchKey")
                    liveBoardMode = "ios"
                    return
                }
                guard let app = guests.first(where: { liveBoardAppKey($0) == key }) else { return }
                Task { await launchFromLiveBoard(app, forceJIT: true) }
            },
            manage: { key in
                if localROMGames.contains(where: { BloomBoxROMTiles.key($0) == key }) {
                    openGameBoxTool("rpg-legacy")
                    return
                }
                if let game = emulatorGames.first(where: { $0.id == key }) {
                    meloLibraryProvider = game.source
                    showMeloLibrary = true
                    return
                }
                if androidGames.contains(where: { $0.key == key }) {
                    liveBoardMode = "ios"
                    return
                }
                guard let app = guests.first(where: { liveBoardAppKey($0) == key }) else { return }
                manageLauncherApp(app)
            },
            backToHome: { liveBoardMode = "ios" },
            openInterface: openInterface,
            openManagement: { manageLibrary = true },
            openInstall: { openGameBoxTool("install") },
            openTools: openGameBoxTool)
        .environment(\.bloomBoxGameBoxPrivacyGuest, { key in
            sharedModel.apps.first { !$0.appInfo.isHidden && liveBoardAppKey($0) == key }
        })
    }

    private func openGameBoxTool(_ destination: String) {
        switch destination {
        case "library": manageLibrary = true
        case "install":
            if sharedModel.multiLCStatus == 2 { manageLibrary = true }
            else { choosingIPA = true }
        case "store": gameBoxStore = true
        case "sources": sharedModel.selectedTab = .sources
        case "modules": gameBoxModules = true
        case "jit": gameBoxJIT = true
        case "rpg-legacy":
            guard liveBoardMode == "gamebox" else { return }
            showRPGLegacyLibrary = true
        case "retroarch":
            guard liveBoardMode == "gamebox" else { return }
            expireRetroArchRequest()
            showRetroArchLibrary = true
        case "melonx", "melocafe":
            guard let provider = BloomBoxMeloNXLibrary.Provider(rawValue: destination) else { return }
            meloLibraryProvider = provider
            showMeloLibrary = true
        case "settings": sharedModel.selectedTab = .settings
        default: break
        }
    }

    private func finishGameBoxModules() {
        let pending = pendingGameBoxModule
        pendingGameBoxModule = nil
        NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "modules")
        // During the mandatory tour, do not compete with the next spotlight.
        guard UserDefaults.standard.integer(forKey: "BloomBoxBasicGuideStateV2") != 1,
              let pending else { return }
        switch pending {
        case .jit: gameBoxJIT = true
        case .settings: sharedModel.selectedTab = .settings
        case .apps: manageLibrary = true
        case .interface, .desktop, .wallpaper: openInterface()
        case .tweaks: sharedModel.selectedTab = .tweaks
        case .sidestore:
            if UserDefaults.sideStoreExist() { LCUtils.openSideStore(delegate: self) }
        }
    }

    private func gameBoxToolPresentation<Content: View>(_ content: Content) -> some View {
        content
            .sheet(isPresented: $showMeloLibrary, onDismiss: { pendingMeloReview = nil }) {
                meloLibrarySheet
            }
            .sheet(isPresented: $showRPGLegacyLibrary, onDismiss: { romIndexRevision &+= 1 }) {
                BloomBoxRPGGameLibrarySheet(onTestLaunch: testRPGLegacyLaunch)
            }
            .sheet(isPresented: $showRetroArchLibrary, onDismiss: {
                if !showRetroArchLibrary { retroArchReview = nil }
            }) {
                retroArchLibrarySheet
            }
            .sheet(isPresented: $gameBoxStore) {
                BloomBoxAppStore(apps: launcherApps, openSources: {
                    gameBoxStore = false
                    sharedModel.selectedTab = .sources
                })
            }
            .sheet(isPresented: $gameBoxModules, onDismiss: finishGameBoxModules) {
                BloomBoxModulesPanel(apps: LiveContainerHomeAdapter.moduleGuests(launcherApps, sharedModel: sharedModel)) { destination in
                    pendingGameBoxModule = destination
                    gameBoxModules = false
                }
                .modifier(BloomBoxModulesSheetBackground())
            }
            .sheet(isPresented: $gameBoxJIT, onDismiss: {
                NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "jit")
            }) { LiveBoardJITSetup() }
            .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.explore)) { note in
                guard liveBoardMode == "gamebox", let destination = note.object as? String else { return }
                openGameBoxTool(destination)
            }
    }

    private var reservedSection: some View {
        BloomBoxReservedSection(backToHome: { liveBoardMode = "ios" })
    }

    private var launcherNavigation: some View {
        NavigationView {
            ZStack {
                NavigationLink(destination: navigateTo, isActive: $isNavigationActive) { EmptyView() }.hidden()
                if !manageLibrary && liveBoardMode == "gamebox" {
                    if #available(iOS 16.0, *) {
                        gameBoxV2
                    } else {
                        reservedSection
                    }
                } else if !manageLibrary && liveBoardMode == "reserved" {
                    reservedSection
                } else if !manageLibrary {
                    iosLauncher
                } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Button(manageLibrary ? "Back to launcher" : "Manage apps") {
                        manageLibrary.toggle()
                    }
                    LazyVStack {
                        ForEach(filteredApps, id: \.self) { app in
                            LCAppBanner(appModel: app, delegate: self)
                                        .frame(height: LCAppBannerRootView.bannerHeight)
                        }
                    }

                }.padding()

                VStack {
                    if LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding") {
                        if sharedModel.isHiddenAppUnlocked {
                            LazyVStack {
                                HStack {
                                    Text("lc.appList.hiddenApps".loc)
                                        .font(.system(.title2).bold())
                                    Spacer()
                                }
                                
                                ForEach(filteredHiddenApps, id: \.self) { app in
                                    LCAppBanner(appModel: app, delegate: self)
                                        .frame(height: LCAppBannerRootView.bannerHeight)
                                }
                                .transition(.scale)
                                
                            }
                            .padding()
                            .transition(.opacity)
                            .animation(searchContext.isTyping ? nil : .easeInOut, value: filteredHiddenApps)
                            
                            if sharedModel.hiddenApps.count == 0 {
                                Text("lc.appList.hideAppTip".loc)
                                    .foregroundStyle(.gray)
                            }
                        }
                    } else if sharedModel.hiddenApps.count > 0 {
                        LazyVStack {
                            HStack {
                                Text("lc.appList.hiddenApps".loc)
                                    .font(.system(.title2).bold())
                                Spacer()
                            }
                            ForEach(filteredHiddenApps, id: \.self) { app in
                                if sharedModel.isHiddenAppUnlocked {
                                    LCAppBanner(appModel: app, delegate: self)
                                        .frame(height: LCAppBannerRootView.bannerHeight)
                                } else {
                                    LCAppSkeletonBanner()
                                        .onTapGesture {
                                            Task { await authenticateUser() }
                                        }
                                }
                            }
                            .animation(.easeInOut, value: sharedModel.isHiddenAppUnlocked)
                        }
                        .padding()
                        .animation(searchContext.isTyping ? nil : .easeInOut, value: filteredHiddenApps)
                    }

                    let appCount = sharedModel.isHiddenAppUnlocked ? filteredApps.count + filteredHiddenApps.count : filteredApps.count
                    Text(appCount > 0 || searchContext.debouncedQuery != "" ? "lc.appList.appCounter %lld".localizeWithFormat(appCount) : (sharedModel.multiLCStatus == 2 ? "lc.appList.convertToSharedToShowInLC2".loc : "lc.appList.installTip".loc))
                        .padding(.horizontal)
                        .foregroundStyle(.gray)
                        .animation(searchContext.isTyping ? nil : .easeInOut, value: appCount)
                        .onTapGesture(count: 3) {
                            Task { await authenticateUser() }
                        }
                }.animation(searchContext.isTyping ? nil : .easeInOut, value: LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding"))

                if sharedModel.multiLCStatus == 2 {
                    Text("lc.appList.manageInPrimaryTip".loc).foregroundStyle(.gray).padding()
                }

            }
                }
            }
            .navigationBarHidden(!manageLibrary && !isNavigationActive)
            .navigationBarProgressBar(show:$installprogressVisible, progress: $installProgressPercentage)
            .coordinateSpace(name: "scroll")
            .onAppear {
                if !didAppear {
                    onAppear()
                }
            }
            
            .navigationTitle("LiveBoard")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if sharedModel.multiLCStatus != 2 {
                        if !installprogressVisible {
                            Menu {
                                
                                Button("lc.appList.installFromIpa".loc, systemImage: "doc.badge.plus", action: {
                                    choosingIPA = true
                                })
                                Button("lc.appList.installFromUrl".loc, systemImage: "link.badge.plus", action: {
                                    Task{ await startInstallFromUrl() }
                                })
                            } label: {
                                Label("add", systemImage: "plus")
                            }
                            
                        } else {
                            ProgressView().progressViewStyle(.circular).padding(.horizontal, 8)
                        }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    if(UserDefaults.sideStoreExist()) {
                        Button {
                            LCUtils.openSideStore(delegate: self)
                        } label: {
                            IconImageView(icon: BuiltInSideStoreAppInfo.shared.iconIsDarkIcon(darkModeIcon))
                                .frame(width: UIFont.preferredFont(forTextStyle: .body).lineHeight, height: UIFont.preferredFont(forTextStyle: .body).lineHeight)

                        }
                    } else {
                        Button("Help", systemImage: "questionmark") {
                            helpPresent = true
                        }
                    }
                    

                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button("lc.appList.openLink".loc, systemImage: "link", action: {
                        Task { await onOpenWebViewTapped() }
                    })
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $sharedAppSortManager.appSortType) {
                            ForEach(AppSortType.allCases, id: \.self) { sortType in
                                Label(sortType.displayName, systemImage: sortType.systemImage)
                                    .tag(sortType)
                            }
                        }
                        .onChange(of: sharedAppSortManager.appSortType) { newValue in
                            if sharedAppSortManager.appSortType == .custom {
                                customSortViewPresent = true
                            }
                        }
                        if sharedAppSortManager.appSortType == .custom {
                            Divider()
                            
                            Button {
                                customSortViewPresent = true
                            } label: {
                                Label("lc.appList.sort.customManage".loc, systemImage: "slider.horizontal.3")
                            }
                        }
                    } label: {
                        Label("Sort by", systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var launcherInstallPresentation: some View {
        Group {
            if directShortcut != nil {
                Color.black.ignoresSafeArea()
            } else {
                launcherNavigation
            }
        }
        .alert("lc.common.error".loc, isPresented: $errorShow){
            if LCUtils.bloomBoxIsJITLessCertificateError(errorInfo) {
                Button(LCUtils.bloomBoxJITLessRepairLabel) {
                    Task { @MainActor in
                        // User pressed Fix; reuse the existing same-team import.
                        let success = LCUtils.bloomBoxImportBundledJITLessCertificate(replaceExisting: true)
                        // Wait for the system error alert to dismiss before reporting.
                        do { try await Task.sleep(nanoseconds: 450_000_000) }
                        catch { return }
                        guard !errorShow else { return }
                        errorInfo = LCUtils.bloomBoxJITLessRepairResult(success)
                        errorShow = true
                    }
                }
                Button(BloomBoxL10n.isEnglish ? "Open settings" : "Abrir ajustes") {
                    sharedModel.selectedTab = .settings
                }
            }
            Button("lc.common.ok".loc, action: {
            })
            Button("lc.common.copy".loc, action: {
                copyError()
            })
        } message: {
            Text(BloomBoxL10n.t(errorInfo))
        }
        .betterFileImporter(isPresented: $choosingIPA, types: [.ipa, .tipa, UTType(importedAs: "com.android.package-archive")], multiple: false, callback: { fileUrls in
            guard let file = fileUrls.first else { return }
            if file.pathExtension.lowercased() == "apk" { handleURL(url: file) }
            else {
                // Retain access while copying the document before presenting the chooser.
                let scoped = file.startAccessingSecurityScopedResource()
                Task { @MainActor in
                    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                    do {
                        let prepared = try await BloomBoxSideStoreHandoff.prepareFile(file)
                        receivedIPA = BloomBoxReceivedIPA(url: file, prepared: prepared)
                    } catch {
                        errorInfo = error.localizedDescription
                        errorShow = true
                    }
                }
            }
        }, onDismiss: {
            choosingIPA = false
            NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "install")
        })
        .sheet(item: $receivedIPA, onDismiss: {
            if let folder = mediaBloomStagedFolder {
                try? FileManager.default.removeItem(at: folder)
                mediaBloomStagedFolder = nil
            }
        }) { request in
            let isAPK = request.url.pathExtension.lowercased() == "apk"
            let husk = sharedModel.apps.first { $0.bundleIdentifier == "com.husk.app" }
            BloomBoxIPAOpenSheet(
                fileURL: request.url,
                hasSideStore: UserDefaults.sideStoreExist(),
                installInBloomBox: { preparedURL in
                    receivedIPA = nil
                    if isAPK, let husk {
                        Task {
                            await importAPK(request.url, host: husk)
                            withExtendedLifetime(request.miniDownload) {}
                        }
                    }
                    else if !isAPK {
                        Task {
                            await installFromUrl(urlStr: preparedURL.absoluteString)
                            try? FileManager.default.removeItem(at: preparedURL)
                        }
                    }
                },
                openSideStore: {
                    receivedIPA = nil
                    if UserDefaults.sideStoreExist() {
                        LCUtils.openSideStore(delegate: self)
                    } else {
                        errorInfo = "SideStore no está disponible en esta instalación."
                        errorShow = true
                    }
                },
                installWithSideStore: { staged in
                    receivedIPA = nil
                    Task { @MainActor in
                        do {
                            // Give the presented chooser time to dismiss before launching.
                            try await Task.sleep(nanoseconds: 400_000_000)
                            try await BloomSignNativeInstallAdapter.submit(staged, delegate: self)
                        } catch {
                            didFailToLaunchSideStore(error.localizedDescription)
                        }
                    }
                },
                dismiss: { receivedIPA = nil },
                preparedIPA: request.prepared,
                isAPK: isAPK, hasHusk: husk != nil, nativeOnly: request.nativeOnly
            )
        }
    }

    private var launcherAlerts: some View {
        launcherInstallPresentation
        .alert("lc.appList.installation".loc, isPresented: $installReplaceAlert.show) {
            ForEach(installOptions, id: \.self) { installOption in
                Button(role: installOption.isReplace ? .destructive : nil, action: {
                    installReplaceAlert.close(result: installOption)
                }, label: {
                    Text(installOption.isReplace ? installOption.nameOfFolderToInstall : "lc.appList.installAsNew".loc)
                })
            
            }
            Button(role: .cancel, action: {
                installReplaceAlert.close(result: nil)
            }, label: {
                Text("lc.appList.abortInstallation".loc)
            })
        } message: {
            Text("lc.appList.installReplaceTip".loc)
        }
        .alert("lc.common.error".loc, isPresented: $jitlessRepairAlert.show) {
            Button(LCUtils.bloomBoxJITLessRepairLabel) {
                jitlessRepairAlert.close(result: true)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                jitlessRepairAlert.close(result: false)
            }
        } message: {
            Text(LCUtils.bloomBoxJITLessRepairPrompt)
        }
        .alert("lc.webView.runApp".loc, isPresented: $runWhenMultitaskAlert.show) {
            Button(role: .destructive) {
                runWhenMultitaskAlert.close(result: true)
            } label: {
                Text("lc.common.continue".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                runWhenMultitaskAlert.close(result: false)
            }
        } message: {
            Text("lc.appBanner.confirmRunWhenMultitasking".loc)
        }
        .alert("lc.appList.generatedIconStyleSelector.title".loc, isPresented:$generatedIconStyleSelector.show) {
            Button {
                generatedIconStyleSelector.close(result: .Light)
            } label: {
                Text("lc.appList.generatedIconStyleSelector.light".loc)
            }
            Button {
                generatedIconStyleSelector.close(result: .Dark)
            } label: {
                Text("lc.appList.generatedIconStyleSelector.dark".loc)
            }
            Button {
                generatedIconStyleSelector.close(result: .Original)
            } label: {
                Text("lc.appList.generatedIconStyleSelector.original".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                generatedIconStyleSelector.close(result: nil)
            }
        }
        .textFieldAlert(
            isPresented: $webViewUrlInput.show,
            title:  "lc.appList.enterUrlTip".loc,
            text: $webViewUrlInput.initVal,
            placeholder: "scheme://",
            action: { newText in
                webViewUrlInput.close(result: newText)
            },
            actionCancel: {_ in
                webViewUrlInput.close(result: nil)
            }
        )
        .textFieldAlert(
            isPresented: $installUrlInput.show,
            title:  "lc.appList.installUrlInputTip".loc,
            text: $installUrlInput.initVal,
            placeholder: "https://",
            action: { newText in
                installUrlInput.close(result: newText)
            },
            actionCancel: {_ in
                installUrlInput.close(result: nil)
            }
        )
        .alert(BloomBoxGameBoxL10n.t("Permisos para ") + emulatorPromptName, isPresented: $emulatorPrompt.show) {
            Button("Sí, configurar") { emulatorPrompt.close(result: .setup) }
            Button("No") { emulatorPrompt.close(result: .skip) }
            Button("No volver a preguntar") { emulatorPrompt.close(result: .suppress) }
        } message: {
            if emulatorMissing == .ramPlus {
                Text("Esta app recomienda RAM+ y JIT. RAM+ no está confirmada para BloomBox y LiveProcess. ¿Abrir activador RAM+ primero?")
            } else {
                Text("RAM+ está confirmada, pero JIT necesita configuración. ¿Abrir activador JIT?")
            }
        }
        .alert("Ajustes recomendados de LiveContainer", isPresented: $compatibilityPrompt) {
            Button("Aplicar y continuar") {
                if let app = compatibilityApp, let profile = compatibilityProfile {
                    remoteGameProfiles.applyApprovedProfile(profile, to: app)
                    let jit = compatibilityForceJIT
                    compatibilityApp = nil
                    compatibilityProfile = nil
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        await launchFromLiveBoard(app, forceJIT: jit, compatibilityReviewed: true)
                    }
                }
            }
            Button("Abrir sin cambios") {
                if let app = compatibilityApp {
                    if let profile = compatibilityProfile { remoteGameProfiles.decline(profile) }
                    let jit = compatibilityForceJIT
                    compatibilityApp = nil
                    compatibilityProfile = nil
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        await launchFromLiveBoard(app, forceJIT: jit, compatibilityReviewed: true)
                    }
                }
            }
            Button("Cancelar", role: .cancel) {
                compatibilityApp = nil
                compatibilityProfile = nil
                if directShortcut != nil { onDirectShortcutFinished() }
            }
        } message: {
            Text(compatibilityMessage)
        }
        .sheet(isPresented: $emulatorRAMSetup) {
            NavigationView {
                BloomBoxRAMPlusView(openSideStore: { LCUtils.openSideStore(delegate: self) })
                    .navigationTitle("Activar RAM+")
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Listo") { emulatorRAMSetup = false }
                    }}
            }.navigationViewStyle(.stack)
        }
        .sheet(isPresented: $emulatorJITSetup) { LiveBoardJITSetup() }
        .sheet(isPresented: $jitAlert.show, onDismiss: {
            jitAlert.close(result: false)
        }) {
            JITEnablingModal
        }
        .onChange(of: jitAlert.show) { newValue in
            sharedModel.isJITModalOpen = newValue
        }
        .overlay(alignment: .bottomTrailing) {
            if !legacyJITUI {
                BloomBoxJITFloatingView()
                    .padding(.trailing, 18)
                    .padding(.bottom, 84)
            }
        }
        .fullScreenCover(isPresented: $webViewOpened) {
            LCWebView(url: $webViewURL, isPresent: $webViewOpened, itmsServicesHandler: { urlStr in
                await installFromPlist(urlStr: urlStr)
            })
        }
        .fullScreenCover(isPresented: $safariViewOpened) {
            SafariView(url: $safariViewURL)
        }
    }

    private var launcherWithROMRemoval: some View {
        gameBoxToolPresentation(launcherAlerts)
        .alert(retroArchText("¿Mover este juego a papelera?", "Move this game to Trash?"),
               isPresented: Binding(get: { pendingROMRemoval != nil }, set: { if !$0 { pendingROMRemoval = nil } }),
               presenting: pendingROMRemoval) { game in
            Button(retroArchText("Mover a papelera", "Move to Trash"), role: .destructive) { moveROMToTrash(game) }
            Button(retroArchText("Cancelar", "Cancel"), role: .cancel) {}
        } message: { game in
            Text(game.title + "\n" + retroArchText(
                "Puedes recuperarlo en Archivos → ROMs → Papelera. Si es un proyecto RPG Maker, se mueve toda su carpeta.",
                "You can recover it in Files → ROMs → Trash. For RPG Maker, the whole project folder moves."))
        }
    }

    var body: some View {
        if let directShortcut {
            // No desktop, ROM index, cover cache, news, store or download overlay.
            // Preserve the common launch alerts and JIT presentations.
            launcherAlerts
                .task { @MainActor in await openDirectShortcut(directShortcut) }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxDirectShortcutReturnHome"))) { _ in
                    onDirectShortcutFinished()
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxGuestSceneDidExit"))) { note in
                    guard let key = note.object as? String, key == directGuestKey else { return }
                    LiveBoardOrientation.endGuest(appKey: key, window: UIApplication.shared.connectedScenes
                        .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow })
                    onDirectShortcutFinished()
                }
                .onChange(of: errorShow) { showing in
                    if !showing { scheduleDirectShortcutReturn() }
                }
                .onChange(of: emulatorRAMSetup) { showing in
                    if !showing { scheduleDirectShortcutReturn() }
                }
                .onChange(of: emulatorJITSetup) { showing in
                    if !showing { scheduleDirectShortcutReturn() }
                }
                .onChange(of: webViewOpened) { showing in
                    if !showing { scheduleDirectShortcutReturn() }
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active && directLaunchReturned { scheduleDirectShortcutReturn() }
                }
                .onChange(of: sharedModel.selectedTab) { tab in
                    if tab != .apps { onDirectShortcutFinished() }
                }
        } else {
            normalLauncherBody
        }
    }

    @MainActor private func openDirectShortcut(_ url: URL) async {
        guard !directShortcutStarted else { return }
        directShortcutStarted = true
        // Repeat lookup at the actual launch point; never launch a stale or
        // hidden target, even if the scene connection accepted the URL.
        guard let target = BBGuestShortcut.target(url),
              let app = target.resolve(sharedModel.apps) else {
            directLaunchReturned = true
            errorInfo = BBGuestShortcut.shortcutText("Acceso no disponible en este perfil.",
                "Shortcut unavailable for this profile.", "Atalho indisponível neste perfil.")
            errorShow = true
            return
        }
        directGuestKey = app.appInfo.relativeBundlePath
        // The normal root performs these setup steps before it can launch a
        // guest. Preserve them here without creating any launcher view.
        liveBoardMode = BloomBoxLaunchPreferences.resetForNewProcess(
            defaults: LCUtils.appGroupUserDefault, profileID: activeLauncherProfileID)
        let pairingStorage = BloomBoxJITPairingStorage(documentsDirectory: LCPath.docPath)
        let handoff = pairingStorage.handOffInstallerPairing()
        UserDefaults.standard.set(handoff.rawValue, forKey: "BloomBoxInstallerPairingHandoffStatus")
        if handoff == .delivered || handoff == .alreadyDelivered {
            let anisette = pairingStorage.configureInstallerAnisette()
            UserDefaults.standard.set(anisette.rawValue, forKey: "BloomBoxInstallerAnisetteStatus")
        }
        app.delegate = self
        let interval = BloomPerformance.begin("DirectShortcutLaunch")
        defer { BloomPerformance.end("DirectShortcutLaunch", interval) }
        await launchFromLiveBoard(app)
    }

    @MainActor private func scheduleDirectShortcutReturn() {
        guard directShortcut != nil, directLaunchReturned else { return }
        Task { @MainActor in
            // A direct restart leaves this process; a virtual window may take
            // a short time to register after its launch returns. Do not flash Home.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, directLaunchReturned, scenePhase == .active,
                  !errorShow, !compatibilityPrompt, !emulatorRAMSetup, !emulatorJITSetup,
                  !jitAlert.show, !webViewOpened, !safariViewOpened else { return }
            if let directShortcut, let target = BBGuestShortcut.target(directShortcut),
               let app = target.resolve(sharedModel.apps),
               let container = app.uiSelectedContainer?.folderName,
               MultitaskManager.isUsing(container: container) {
                return // Keep the black host until the guest's Home/close action.
            }
            if let key = directGuestKey {
                LiveBoardOrientation.endGuest(appKey: key, window: UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow })
            }
            onDirectShortcutFinished()
        }
    }

    private var normalLauncherBody: some View {
        launcherWithROMRemoval
        .environment(\.bloomBoxROMTiles, .init(games: localROMGames, icons: localROMIcons, open: openLocalROM,
                                               requestRemoval: { pendingROMRemoval = $0 }))
        .task(id: ROMIndexTrigger(phase: scenePhase, revision: romIndexRevision,
                                  profile: romArtworkProfile, consent: romArtworkConsent,
                                  overrides: romStoreOverrides, paused: romPausedStores)) {
            await refreshLocalROMs()
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
            romIndexRevision &+= 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxROMFilesChanged)) { _ in
            romIndexRevision &+= 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxROMArtworkChanged)) { _ in
            romIndexRevision &+= 1
        }
        .overlay {
            BloomDownloadOverlay(profile: activeLauncherProfileID, playable: canPlayDownload,
                                 openROM: openLocalROM,
                                 shouldOfferRetroArch: { visibleRetroArchGuests.isEmpty })
        }
        .environment(\.bbStoreImporter, BBStoreImporter(run: importReviewedGuest))
        .environment(\.bbMiniImport, BBMiniImportAction(open: showMiniDownloadInstaller))
        .fullScreenCover(item: $shortcutGuide) { target in BBShortcutGuide(target: target) }
        .alert(BBGuestShortcut.shortcutText("¿Añadir un acceso directo a la pantalla de inicio del iPhone?",
                "Add a shortcut to your iPhone Home Screen?", "Adicionar um atalho à Tela de Início do iPhone?"),
               isPresented: Binding(get: { shortcutOffer != nil }, set: { if !$0 { shortcutOffer = nil } }),
               presenting: shortcutOffer) { target in
            Button(BBGuestShortcut.shortcutText("Añadir acceso", "Add shortcut", "Adicionar atalho")) { shortcutGuide = target }
            Button(BBGuestShortcut.shortcutText("Ahora no", "Not now", "Agora não"), role: .cancel) {}
        } message: { target in Text(target.title) }
        .sheet(isPresented: $helpPresent) {
            LCHelpView(isPresent: $helpPresent)
        }
        .sheet(isPresented: $customSortViewPresent) {
            LCCustomSortView()
        }
        .onAppear() {
            if !isViewAppeared {
                if let webpageUrlStr = UserDefaults.standard.string(forKey: "webPageToOpen") {
                    Task { await openWebView(urlString: webpageUrlStr) }
                    UserDefaults.standard.set(nil, forKey: "webPageToOpen")
                }
                
                if sharedModel.selectedTab == .apps, let link = sharedModel.deepLink {
                    sharedModel.deepLink = nil
                    handleURL(url: link)
                }
                isViewAppeared = true
            }
            refreshInstalledGuestsFromDisk()
        }
        .onDisappear { guestRefresh.cancel() }
        // An embedded guest may finish installing after Home's original
        // startup scan, so refresh as soon as the host becomes active.
        .onChange(of: scenePhase) { phase in
            if phase == .active { refreshInstalledGuestsFromDisk() }
        }
        // Also cover installs that never trigger a scene transition (for
        // example an installer presented from BloomBox News).
        // Directory listings are cheap; LCAppInfo is read only for new folders.
        .onChange(of: manageLibrary) { showing in
            if !showing {
                NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "install")
                NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "library")
            }
        }
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            if scenePhase == .active, !installationCelebrationVisible, !installprogressVisible,
               !errorShow, shortcutGuide == nil, shortcutOffer == nil, sharedModel.selectedTab == .apps,
               let pendingShortcut, let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows }).first(where: { $0.isKeyWindow }), window.rootViewController?.presentedViewController == nil {
                self.pendingShortcut = nil
                if pendingShortcut.resolve(sharedModel.apps) != nil { shortcutOffer = pendingShortcut }
            }
            if scenePhase == .active { expireRetroArchRequest() }
            guard scenePhase == .active, !manageLibrary, liveBoardMode == "ios" else { return }
            refreshInstalledGuestsFromDisk()
        }
        .task {
            // Always nonblocking; launches use the previously validated cache.
            await remoteGameProfiles.refreshIfNeeded()
        }
        .task(id: retroArchRequestData) {
            let data = retroArchRequestData
            guard !data.isEmpty,
                  let pending = try? JSONDecoder().decode(BloomBoxRetroArchLibrary.Pending.self, from: data)
            else { return }
            let remaining = max(0, BloomBoxRetroArchLibrary.requestLifetime - Date().timeIntervalSince(pending.startedAt))
            guard remaining <= BloomBoxRetroArchLibrary.requestLifetime else {
                expireRetroArchRequest()
                return
            }
            do {
                try await Task.sleep(nanoseconds: UInt64((remaining + 0.05) * 1_000_000_000))
                guard !Task.isCancelled, retroArchRequestData == data else { return }
                expireRetroArchRequest()
            } catch {}
        }
        .onChange(of: liveBoardMode) { mode in
            if mode != "gamebox" { clearRetroArchDiagnostic() }
        }
        .onChange(of: activeLauncherProfileID) { _ in
            clearRetroArchDiagnostic()
            meloRequestData = Data()
            if pendingMeloReview != nil { showMeloLibrary = false }
            pendingMeloReview = nil
        }
        .onChange(of: sharedModel.deepLink) { link in
            guard sharedModel.selectedTab == .apps, let link else { return }
            sharedModel.deepLink = nil
            handleURL(url: link)
        }
        .onDrop(of: [.url], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, error in
                guard let url else { return }
                Task {
                    guard let urlToOpen = await webViewUrlInput.open(initVal: url.absoluteString), urlToOpen != "" else {
                        return
                    }
                    await openWebView(urlString: urlToOpen)
                }
            }
            return true
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxGuestSceneDidExit"))) { note in
            guard let appKey = note.object as? String else { return }
            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }.first { $0.isKeyWindow }
            LiveBoardOrientation.endGuest(appKey: appKey, window: window)
            refreshInstalledGuestsFromDisk()
            // Hybrid's temporary GameBox screen goes away once its game closes.
            if hybridRunningGuestKey == appKey {
                hybridRunningGuestKey = nil
                if preferredExperience != "gamebox" { liveBoardMode = "ios" }
            }
        }
        // Port Store downloads go through the existing APK confirmation screen.
        // Never install from a network catalog without an explicit user action.
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxPortStoreInstallAPK"))) { note in
            guard let url = note.object as? URL, url.isFileURL,
                  url.pathExtension.lowercased() == "apk" else { return }
            receivedIPA = BloomBoxReceivedIPA(url: url)
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxUpdater.installNotification)) { note in
            guard UserDefaults.sideStoreExist(),
                  let link = note.object as? URL,
                  link.scheme == "sidestore", link.host == "install",
                  let local = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
                  let file = URL(string: local), file.isFileURL,
                  file.pathExtension.lowercased() == "ipa",
                  let updateRoot = try? BloomBoxUpdateStorage.directory(),
                  BloomBoxUpdateStorage.isOwnedHandoff(file, in: updateRoot) else { return }
            let updater = BloomBoxUpdater.shared
            guard updater.claimHandoff(link) else { return }
            updater.showPanel = false
            sharedModel.selectedTab = .apps
            Task { @MainActor in
                do {
                    // Give any presented update/settings sheet time to dismiss before launching.
                    try await Task.sleep(nanoseconds: 400_000_000)
                    let sideStore = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared, delegate: self)
                    try await sideStore.runApp(bundleIdOverride: "builtinSideStore", urlStr: link.absoluteString)
                    updater.finishHandoff(link)
                } catch {
                    updater.finishHandoff(link, error: error)
                    didFailToLaunchSideStore(error.localizedDescription)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxRAMInstallGetMoreRam"))) { _ in
            Task { await installGetMoreRamForRAMPlus() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.InstallAppNotification)) { obj in
            if let obj2 = obj.object as? [String: Any], let installUrl = obj2["url"] as? URL {
                let expectedSHA = obj2["sha256"] as? String
                Task { await installFromUrl(urlStr: installUrl.absoluteString, expectedSHA256: expectedSHA) }
            }
        }
        .modifier { content in
            if !manageLibrary { content }
            else { content.searchable(text: $searchContext.query) }
        }

    }
    
    var JITEnablingModal : some View {
        NavigationView {
            ScrollViewReader { proxy in
                ScrollView {
                    Text("lc.appBanner.waitForJitMsg".loc)
                        .padding(.vertical)
                        .id(0)
                    
                    HStack {
                        Text(jitLog)
                            .font(.system(size: 12).monospaced())
                            .fixedSize(horizontal: false, vertical: false)
                            .textSelection(.enabled)
                        Spacer()
                    }
                    
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
                .onAppear {
                    proxy.scrollTo(0)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue &&
                    (jitLog.contains("Handling breakpoint") || jitLog.contains("Handling signal")) {
                    VStack(spacing: 6) {
                        Button("Abrir la app mientras JIT espera") {
                            // A guest like Husk may only request executable memory
                            // after its Start button is tapped. Dismissing this sheet
                            // must not cancel the debugger or kill the LiveProcess.
                            jitContinueInGuest = true
                            jitAlert.close(result: true)
                        }
                        .buttonStyle(.borderedProminent)
                        Text("Experimental: sigue esperando al primer breakpoint. No significa que JIT esté activo. Si la app no responde, ciérrala manualmente.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("lc.appBanner.waitForJitTitle".loc)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("lc.common.cancel".loc, role: .cancel) {
                        jitAlert.close(result: false)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        jitAlert.close(result: true)
                    } label: {
                        Text("lc.appBanner.jitLaunchNow".loc)
                    }
                    .disabled(LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue)
                }
            }
        }
    }
    
    func onOpenWebViewTapped() async {
        guard let urlToOpen = await webViewUrlInput.open(), urlToOpen != "" else {
            return
        }
        await openWebView(urlString: urlToOpen)
        
    }
    @MainActor
    func didFailToLaunchSideStore(_ message: String) {
        errorInfo = BloomBoxL10n.t("No se pudo abrir SideStore") + ": " + message
        errorShow = true
    }

    private var compatibilityMessage: String {
        let prefix = BloomBoxGameBoxL10n.t("BloomBox-Catalog recomienda estos ajustes para ")
        let name: String = compatibilityApp?.displayName ?? BloomBoxGameBoxL10n.t("la app")
        let details = compatibilitySummary
        let footer = BloomBoxGameBoxL10n.t("Se aplican solo a esta app. Se hará una vez; tus cambios manuales posteriores se respetarán. Ningún permiso global ni firma se modifica.")
        return [prefix, name, ": ", details, ".\n\n", footer].joined()
    }

    private var compatibilitySummary: String {
        guard let c = compatibilityProfile?.compatibility else { return "ninguno" }
        var changes: [String] = []
        if let v = c.orientation { changes.append("orientación \(v)") }
        if let v = c.jitNeeded { changes.append("Launch with JIT: \(v ? "sí" : "no")") }
        if let v = c.classicMode { changes.append("Classic Mode: \(v ? "sí" : "no")") }
        if let v = c.spoofSDKVersion { changes.append("Spoof SDK: \(v ? "sí" : "no")") }
        if let v = c.hideLiveContainer { changes.append("Ocultar LiveContainer: \(v ? "sí" : "no")") }
        if let v = c.dontInjectTweakLoader { changes.append("No inyectar TweakLoader: \(v ? "sí" : "no")") }
        if let v = c.fixFilePicker { changes.append("Fix File Picker: \(v ? "sí" : "no")") }
        if let v = c.fixLocalNotification { changes.append("Fix Local Notification: \(v ? "sí" : "no")") }
        return changes.joined(separator: ", ")
    }

    @MainActor
    private func remoteRequiresGame(_ app: LCAppModel) -> Bool {
        BloomBoxRemoteGameProfiles.shared.profile(for: app.appInfo.bundleIdentifier())?.gameMode == true
    }

    @MainActor
    func approveEmulatorLaunch(app: LCAppModel, forceJIT: Bool?) async -> Bool {
        if let profile = remoteGameProfiles.profile(for: app.appInfo.bundleIdentifier()),
           remoteGameProfiles.needsApproval(profile) {
            compatibilityApp = app
            compatibilityProfile = profile
            compatibilityForceJIT = forceJIT == true
            compatibilityPrompt = true
            return false
        }
        let bundle = Bundle(path: app.appInfo.bundlePath())
        let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let id = app.appInfo.bundleIdentifier()
        let isMeloNX = BloomBoxMeloNXProfile.matches(bundleID: id, version: version)
        let isMeloCafe = id?.lowercased().hasSuffix(".melocafe") == true
        guard isMeloNX || isMeloCafe else { return true }
        let defaults = LCUtils.appGroupUserDefault
        let ram = BloomBoxRAMPlus.shared
        ram.refresh()
        let ramReady = ram.validation.confirmed && ram.extensionSigned == true
        let policy = BloomBoxJITGuestPolicy.mode(for: app.appInfo.relativeBundlePath, defaults: defaults)
        let jitRequested = BloomBoxJITGuestPolicy.wantsJIT(
            automatic: app.appInfo.isJITNeeded || isMeloNX, forced: forceJIT, mode: policy)
        let intentionallyOff = policy == .disabled || forceJIT == false
        let jitReady = intentionallyOff || (jitRequested &&
            defaults.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue &&
            LCUtils.bloomBoxCanDebug() &&
            FileManager.default.fileExists(atPath: LiveBoardBuiltInJIT.pairingURL.path))
        guard let missing = BloomBoxEmulatorPreflight.firstMissing(
            ramReady: ramReady, jitReady: jitReady,
            appKey: app.appInfo.relativeBundlePath, defaults: defaults) else { return true }
        guard !emulatorPrompt.show else { return false }
        emulatorPromptName = app.displayName
        emulatorMissing = missing
        let decision = await emulatorPrompt.open()
        switch decision {
        case .setup?:
            if missing == .ramPlus {
                emulatorRAMSetup = true
            } else {
                BloomBoxJITGuestPolicy.setMode(.enabled, for: app.appInfo.relativeBundlePath, defaults: defaults)
                emulatorJITSetup = true
            }
            return false
        case .suppress?:
            // "Don't ask again" applies only to the warning currently shown.
            // Otherwise dismissing RAM+ also silently disables the later JIT warning.
            BloomBoxEmulatorPreflight.suppress(missing,
                appKey: app.appInfo.relativeBundlePath, defaults: defaults)
            return true
        default: return true
        }
    }

    @MainActor
    func launchFromLiveBoard(_ app: LCAppModel, forceJIT: Bool = false,
                             compatibilityReviewed: Bool = false) async {
        if directShortcut != nil { directLaunchReturned = false }
        defer {
            if directShortcut != nil {
                directLaunchReturned = true
                scheduleDirectShortcutReturn()
            }
        }
        // Suggest per-app LiveContainer settings exactly once per catalog
        // revision, then never overwrite later manual changes. No network wait.
        if !compatibilityReviewed,
           let profile = remoteGameProfiles.profile(for: app.appInfo.bundleIdentifier()),
           remoteGameProfiles.needsApproval(profile) {
            compatibilityApp = app
            compatibilityProfile = profile
            compatibilityForceJIT = forceJIT
            compatibilityPrompt = true
            return
        }
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }
        if app.appInfo is BuiltInSideStoreAppInfo {
            LCUtils.openSideStore(delegate: self)
            return
        }
        // Landscape game guests retain orientation without an extra launcher.
        let landscapeGuest = remoteRequiresGame(app) ||
            app.uiOrientationLock == .Landscape ||
            (app.appInfo.bundleIdentifier()?.lowercased().contains("husk") == true)
        let jitOverride: Bool? = forceJIT ? true : nil
        let appKey = app.appInfo.relativeBundlePath ?? ""
        let policy = BloomBoxJITGuestPolicy.mode(for: appKey, defaults: LCUtils.appGroupUserDefault)
        let guestBundle = Bundle(path: app.appInfo.bundlePath())
        let melonProfile = BloomBoxMeloNXProfile.matches(
            bundleID: app.bundleIdentifier,
            version: guestBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        let wantsJIT = BloomBoxJITGuestPolicy.wantsJIT(
            automatic: app.appInfo.isJITNeeded || app.appInfo.is32bit || melonProfile,
            forced: jitOverride, mode: policy)
        let builtInJIT = wantsJIT &&
            LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue
        // Honor the existing per-app orientation picker when running through
        // LiveProcess. Legacy launches already manage their own orientation.
        // The host Home is portrait-locked and otherwise overrides the guest.
        if builtInJIT || landscapeGuest {
            // Landscape guest orientation does not depend on enabling JIT.
            // Do not inherit Home's portrait-only lock in Auto mode.
            let guestMask: UIInterfaceOrientationMask
            switch app.uiOrientationLock {
            case .Landscape: guestMask = .landscape
            case .Disabled where landscapeGuest: guestMask = .landscape
            case .Portrait: guestMask = .portrait
            default: guestMask = .allButUpsideDown
            }
            LiveBoardOrientation.beginGuest(appKey: appKey, mask: guestMask, window: window)
            // Give UIKit one layout pass before creating the LiveProcess scene.
            try? await Task.sleep(nanoseconds: 250_000_000)
        } else {
            LiveBoardOrientation.setLandscape(false, window: window)
        }
        // Hybrid uses the *verified remote gameMode flag* only. Never infer
        // games from random app names, and do not bypass RAM+/JIT preflight.
        // Switching presentation keeps the existing LiveContainer launch path.
        let isKnownGame = remoteRequiresGame(app)
        let hybridLaunch = isKnownGame && liveBoardMode == "ios" && BloomBoxLaunchPreferences.shouldAutoGameBox(
            defaults: LCUtils.appGroupUserDefault, profileID: activeLauncherProfileID)
        if hybridLaunch {
            hybridRunningGuestKey = appKey
            hybridFocusKey = liveBoardAppKey(app)
            liveBoardMode = "gamebox"
        }
        if isKnownGame || liveBoardMode == "gamebox" {
            BloomBoxLaunchPreferences.rememberGame(
                app.displayName, profileID: activeLauncherProfileID,
                defaults: LCUtils.appGroupUserDefault)
        }
        // Keep the approval associated with the guest until this launch
        // returns or throws, preserving all previous per-app safety checks.
        do {
            if app.appInfo.is32bit { try await ensureBundled32BitRuntime(for: app) }
            if liveBoardMode == "ios" || liveBoardMode == "gamebox" {
                // Run a private guest in its original host process, before
                // any virtual-window-only iOS/Classic Mode restrictions.
                if !app.uiIsShared &&
                    !UserDefaults.standard.bool(forKey: "LCSharePrivateDataWithLiveProcess") {
                    try await app.launchFromLibrary(multitask: false, forceJIT: jitOverride)
                    return
                }
                guard #available(iOS 16.0, *) else {
                    throw "La navegación de sesión requiere iOS 16 o posterior."
                }
                guard app.appInfo.defaultClassicMode == 0 else {
                    throw "Desactiva Classic Mode en los ajustes de esta app para mantener abierto el launcher."
                }
                // Shared apps, and private apps with LiveProcess access explicitly
                // permitted in Developer Settings, can use the virtual-window path.
                LCAppModel.configureBloomBoxGuestSession()
                try await app.launchFromLibrary(multitask: true, forceJIT: jitOverride)
            } else {
                try await app.launchFromLibrary(forceJIT: jitOverride)
            }
        } catch {
            LiveBoardOrientation.endGuest(appKey: appKey, window: window)
            if hybridLaunch && hybridRunningGuestKey == appKey {
                hybridRunningGuestKey = nil
                liveBoardMode = "ios"
            }
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    @MainActor
    func ensureBundled32BitRuntime(for app: LCAppModel) async throws {
        // Keep explicit user/runtime selections. Use the normal registry/install/signing path.
        if !(app.appInfo.selected32BitEmulator ?? "").isEmpty || !(LCUtils.appGroupUserDefault.string(forKey: "LCSelected32BitEmulator") ?? "").isEmpty { return }
        if let installed = sharedModel.apps.first(where: { $0.appInfo.is32bitEmulator }) {
            LCUtils.appGroupUserDefault.set(installed.appInfo.relativeBundlePath, forKey: "LCSelected32BitEmulator")
            return
        }
        guard let bundled = Bundle.main.url(forResource: "LiveExec32", withExtension: "ipa", subdirectory: "BundledRuntime") else {
            throw "The included LiveExec32 runtime is missing from this build."
        }
        installprogressVisible = true
        defer { installprogressVisible = false }
        try await installIpaFile(bundled)
        // The upstream installer publishes its registry update on the main queue.
        for _ in 0..<20 {
            if let installed = sharedModel.apps.first(where: { $0.appInfo.is32bitEmulator }) {
                LCUtils.appGroupUserDefault.set(installed.appInfo.relativeBundlePath, forKey: "LCSelected32BitEmulator")
                // This bundled Dynarmic build implements the universal protocol.
                if installed.bundleIdentifier == "com.kdt.LiveExec32", (app.jitLaunchScriptJs ?? "").isEmpty {
                    app.jitLaunchScriptJs = LCUtils.base64EncodedUniversalJITScript()
                }
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw "LiveExec32 installation did not finish. Open Apps to check the runtime before retrying. JIT is still required for 32-bit apps."
    }

    // The startup scan runs only when BloomBox launches. Installations made by
    // SideStore or other guest processes can modify Applications/ while Home is
    // already mounted, leaving the in-memory registry stale until a restart.
    // Reconcile only missing folders: never rebuild an existing LCAppModel or
    // overwrite its running state, profile settings, data, or icon placement.
    private final class GuestRefresh {
        var job: Task<Void, Never>?
        var pending = false
        func cancel() {
            job?.cancel()
            job = nil
            pending = false
        }
    }

    private nonisolated static func scanGuestFolders(_ roots: [(URL, Bool)]) async -> [(URL, Bool)] {
        let fm = FileManager.default
        let interval = BloomPerformance.begin("MinimalGuestScan")
        defer { BloomPerformance.end("MinimalGuestScan", interval) }
        var result: [(URL, Bool)] = []
        for (root, shared) in roots {
            guard !Task.isCancelled else { return [] }
            guard let entries = try? fm.contentsOfDirectory(at: root,
                includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for entry in entries where entry.pathExtension.lowercased() == "app" {
                result.append((entry, shared))
            }
        }
        return result
    }

    // Keep the 1.5 s fallback and lifecycle events, but never overlap scans.
    @MainActor private func refreshInstalledGuestsFromDisk() {
        guard !installprogressVisible else { return }
        let refresh = guestRefresh
        guard refresh.job == nil else { refresh.pending = true; return }
        var roots: [(URL, Bool)] = [(LCPath.bundlePath, false)]
        if LCPath.lcGroupDocPath != LCPath.docPath { roots.append((LCPath.lcGroupBundlePath, true)) }
        refresh.job = Task(priority: .utility) { @MainActor in
            repeat {
                refresh.pending = false
                let candidates = await Self.scanGuestFolders(roots)
                guard !Task.isCancelled else { return }
                if !installprogressVisible { reconcileGuestFolders(candidates) }
            } while refresh.pending
            refresh.job = nil
        }
    }

    @MainActor private func reconcileGuestFolders(_ candidates: [(URL, Bool)]) {
        var knownFolders = Set((sharedModel.apps + sharedModel.hiddenApps).compactMap { model -> String? in
            guard let folder = model.appInfo.relativeBundlePath, folder.hasSuffix(".app") else { return nil }
            return (model.uiIsShared ? "shared/" : "private/") + folder
        })
        var newGuests: [LCAppModel] = []
        for (entry, shared) in candidates {
            let folder = entry.lastPathComponent
            let key = (shared ? "shared/" : "private/") + folder
            guard !knownFolders.contains(key),
                  let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true,
                  let info = LCAppInfo(bundlePath: entry.path) else { continue }
            info.relativeBundlePath = folder
            info.isShared = shared
            let model = LCAppModel(appInfo: info, delegate: self)
            knownFolders.insert(key)
            if info.isHidden {
                sharedModel.hiddenApps.append(model)
            } else {
                sharedModel.apps.append(model)
                newGuests.append(model)
                if let schemes = info.urlSchemes() as? [String], !schemes.isEmpty {
                    UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                        .addObjects(from: schemes)
                }
            }
        }
        guard !newGuests.isEmpty else { return }
        let defaults = LCUtils.appGroupUserDefault
        let stored = defaults.string(forKey: "BloomBoxPendingGiftKeysV1") ?? "[]"
        var giftKeys = (try? JSONDecoder().decode([String].self, from: Data(stored.utf8))) ?? []
        for model in newGuests {
            let key = LiveContainerHomeAdapter.key(model)
            if !giftKeys.contains(key) { giftKeys.append(key) }
        }
        if let data = try? JSONEncoder().encode(Array(giftKeys.suffix(60))),
           let json = String(data: data, encoding: .utf8) {
            defaults.set(json, forKey: "BloomBoxPendingGiftKeysV1")
        }
        // Home reads live registry and explicitly reconciles its persisted
        // icon layout on this signal. The new icons appear without relaunching.
        for model in newGuests {
            NotificationCenter.default.post(
                name: Notification.Name("BloomBoxNewInstallGiftCreated"),
                object: LiveContainerHomeAdapter.key(model)
            )
        }
    }

    func onAppear() {
        refreshInstalledGuestsFromDisk()
        for app in sharedModel.apps {
            app.delegate = self
        }
        for app in sharedModel.hiddenApps {
            app.delegate = self
        }
        didAppear = true
    }
    
    
    func openWebView(urlString: String) async {
        guard var urlToOpen = URLComponents(string: urlString), urlToOpen.url != nil else {
            errorInfo = "lc.appList.urlInvalidError".loc
            errorShow = true
            return
        }
        if urlToOpen.scheme == nil || urlToOpen.scheme! == "" {
            urlToOpen.scheme = "https"
        }
        
        if urlToOpen.scheme?.lowercased() == "itms-services" {
            await installFromPlist(urlStr: urlString)
            return
        }
        
        if urlToOpen.scheme != "https" && urlToOpen.scheme != "http" {
            var appToLaunch : LCAppModel? = nil
            var appListsToConsider = [sharedModel.apps]
            if sharedModel.isHiddenAppUnlocked || !LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding") {
                appListsToConsider.append(sharedModel.hiddenApps)
            }
            appLoop:
            for appList in appListsToConsider {
                for app in appList {
                    if let schemes = app.appInfo.urlSchemes() {
                        for scheme in schemes {
                            if let scheme = scheme as? String, scheme == urlToOpen.scheme {
                                appToLaunch = app
                                break appLoop
                            }
                        }
                    }
                }
            }


            guard let appToLaunch = appToLaunch else {
                errorInfo = "lc.appList.schemeCannotOpenError %@".localizeWithFormat(urlToOpen.scheme!)
                errorShow = true
                return
            }
            
            if appToLaunch.appInfo.isLocked && !sharedModel.isHiddenAppUnlocked {
                do {
                    if !(try await LCUtils.authenticateUser()) {
                        return
                    }
                } catch {
                    errorInfo = error.localizedDescription
                    errorShow = true
                    return
                }
            }
            
            do {
                try await appToLaunch.runApp(urlStr: urlToOpen.url!.absoluteString)
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
            }
            
            return
        }
        webViewURL = urlToOpen.url!
        if webViewOpened {
            webViewOpened = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: {
                webViewOpened = true
            })
        } else {
            webViewOpened = true
        }
    }


    
    // Hold the celebration for at least five seconds on successful installs,
    // but never let the animation replace or fake the real extraction/signing.
    private func beginInstallationCelebration() {
        installationCelebrationID = UUID()
        if currentLauncherPreference == "minimal" { installProgressPercentage = 0 }
        installationCelebrationStarted = .now
        installationActuallySucceeded = false
        installationCelebrationFinished = false
        installationCelebrationVisible = true
        // Home owns the gift animation. Never switch away from GameBox
        // during its required guide simply to display the installation effect.
        manageLibrary = false
        if liveBoardMode != "gamebox" || UserDefaults.standard.integer(forKey: "BloomBoxBasicGuideStateV2") != 1 {
            liveBoardMode = "ios"
        }
    }

    private func finishInstallationCelebration() async {
        let token = installationCelebrationID
        guard installationActuallySucceeded else {
            installationCelebrationVisible = false
            return
        }
        installationCelebrationFinished = true
        let remaining = max(0, 5 - Date().timeIntervalSince(installationCelebrationStarted))
        if remaining > 0 {
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
        }
        guard token == installationCelebrationID else { return }
        withAnimation(.easeOut(duration: 0.35)) {
            installationCelebrationVisible = false
        }
    }

    /// Install the original GetMoreRam IPA through BloomBox's existing guest-app installer.
    /// Never treat the app's install as proof that BloomBox itself has RAM+.
    private func ramExternalLog(_ message: String) {
        NotificationCenter.default.post(
            name: Notification.Name("BloomBoxRAMExternalInstallLog"),
            object: nil,
            userInfo: ["message": message]
        )
    }

    func installGetMoreRamForRAMPlus() async {
        guard !installprogressVisible else {
            ramExternalLog("[WARN] El instalador está ocupado. Reintenta al terminar.")
            return
        }
        guard sharedModel.multiLCStatus != 2 else {
            ramExternalLog("[ERROR] Instala apps desde BloomBox principal.")
            return
        }

        let targetBundleID = "com.aigch.getMoreRam"
        let apiURL = URL(string: "https://api.github.com/repos/hugeBlack/GetMoreRam/releases/tags/nightly")!
        let fm = FileManager.default
        let archive = fm.temporaryDirectory.appendingPathComponent("BloomBox-GetMoreRam-\(UUID().uuidString).ipa")
        defer { try? fm.removeItem(at: archive) }

        beginInstallationCelebration()
        installprogressVisible = true
        defer {
            installprogressVisible = false
            Task { await finishInstallationCelebration() }
        }
        do {
            ramExternalLog("[INFO] Buscando la IPA oficial de hugeBlack/GetMoreRam…")
            var request = URLRequest(url: apiURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 25
            let (payload, apiResponse) = try await URLSession.shared.data(for: request)
            guard (apiResponse as? HTTPURLResponse)?.statusCode == 200,
                  let release = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
                  let assets = release["assets"] as? [[String: Any]],
                  let asset = assets.first(where: { ($0["name"] as? String) == "GetMoreRam.ipa" }),
                  let remoteString = asset["browser_download_url"] as? String,
                  let remoteURL = URL(string: remoteString),
                  remoteURL.scheme == "https",
                  remoteURL.host == "github.com",
                  remoteURL.path.hasPrefix("/hugeBlack/GetMoreRam/releases/download/"),
                  let expectedSize = asset["size"] as? Int, expectedSize > 0,
                  let digest = asset["digest"] as? String,
                  digest.hasPrefix("sha256:") else {
                throw NSError(domain: "BloomBoxRAM", code: 10, userInfo: [
                    NSLocalizedDescriptionKey: "No hay una IPA oficial verificable disponible. No se instalará otro archivo."
                ])
            }

            let expectedHash = String(digest.dropFirst("sha256:".count)).lowercased()
            guard expectedHash.count == 64,
                  expectedHash.unicodeScalars.allSatisfy({
                      CharacterSet(charactersIn: "0123456789abcdef").contains($0)
                  }) else {
                throw NSError(domain: "BloomBoxRAM", code: 11, userInfo: [
                    NSLocalizedDescriptionKey: "GitHub no proporcionó un SHA-256 válido."
                ])
            }

            ramExternalLog("[INFO] Descargando GetMoreRam.ipa…")
            try await downloadHelper.download(url: remoteURL, to: archive)
            if downloadHelper.cancelled {
                ramExternalLog("[WARN] Descarga cancelada.")
                return
            }
            let actualSize = (try fm.attributesOfItem(atPath: archive.path)[.size] as? NSNumber)?.intValue ?? -1
            guard actualSize == expectedSize else {
                throw NSError(domain: "BloomBoxRAM", code: 12, userInfo: [
                    NSLocalizedDescriptionKey: "El tamaño de la IPA no coincide con el publicado."
                ])
            }
            let checksum = try await installationChecksum(archive)
            guard checksum == expectedHash else {
                throw NSError(domain: "BloomBoxRAM", code: 13, userInfo: [
                    NSLocalizedDescriptionKey: "Falló la verificación SHA-256. Instalación cancelada."
                ])
            }
            ramExternalLog("[OK] Descarga y SHA-256 verificados.")

            // GetMoreRam is a normal guest IPA, NOT a BloomBox self-update.
            // Never use inspectIPA here: that strict validator requires
            // BloomBox's own SideStore framework and LiveProcess extensions.
            let metadata = try BloomBoxArchive.inspectGuestIPA(archive)
            guard metadata["bundle"] as? String == targetBundleID else {
                throw NSError(domain: "BloomBoxRAM", code: 14, userInfo: [
                    NSLocalizedDescriptionKey: "La IPA no corresponde al GetMoreRam original. Instalación cancelada."
                ])
            }
            ramExternalLog("[INFO] Instalando GetMoreRam con el instalador de BloomBox…")
            try await installIpaFile(archive)
            ramExternalLog("[OK] Instalación de GetMoreRam completada.")

            // installIpaFile publishes the new model on the main queue.
            // Give that update a chance to finish before attempting launch.
            for _ in 0..<12 {
                if let app = sharedModel.apps.first(where: {
                    $0.appInfo.bundleIdentifier() == targetBundleID
                }) {
                    ramExternalLog("[INFO] Abriendo GetMoreRam…")
                    try await app.runApp(multitask: nil, containerFolderName: nil,
                                         urlStr: nil, forceJIT: nil)
                    ramExternalLog("[OK] GetMoreRam abierto. Configura tu App ID y luego reinstala BloomBox.")
                    return
                }
                try await Task.sleep(nanoseconds: 150_000_000)
            }
            ramExternalLog("[WARN] GetMoreRam se instaló, pero no se encontró para abrirlo. Búscalo en tus apps.")
        } catch {
            ramExternalLog("[ERROR] " + error.localizedDescription)
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    func startInstallApp(_ fileUrl:URL) async {
        if self.installprogressVisible { return }
        beginInstallationCelebration()
        defer { Task { await finishInstallationCelebration() } }
        do {
            self.installprogressVisible = true
            // Never install directly from an expiring iCloud/File Provider URL.
            // Copy while access is valid and do not delete the user's original.
            let stagedIPA = try await BloomBoxSideStoreHandoff.prepareFile(fileUrl)
            defer { try? FileManager.default.removeItem(at: stagedIPA) }
            try await installIpaFile(stagedIPA)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
            self.installprogressVisible = false
        }
    }
    
    // Keep blocking archive I/O off both the main actor and Swift's cooperative pool.
    nonisolated private func decompress(_ path: String, _ destination: String, _ progress: Progress) async -> Int32 {
        await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: extract(path, destination, progress))
                }
            }
        }, onCancel: { progress.cancel() })
    }

    nonisolated private func installationChecksum(_ url: URL) async throws -> String {
        let worker = Task.detached(priority: .utility) {
            try await Self.readInstallationChecksum(url)
        }
        return try await withTaskCancellationHandler(operation: {
            try await worker.value
        }, onCancel: { worker.cancel() })
    }

    nonisolated private static func readInstallationChecksum(_ url: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while true {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else { break }
            hash.update(data: chunk)
            await Task.yield()
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @MainActor private func showMiniDownloadInstaller(_ file: BBMiniDownloadFile, _ profile: String) -> Bool {
        guard profile == BloomBoxProfileStore.active.id, !installprogressVisible,
              receivedIPA == nil, sharedModel.multiLCStatus != 2 else { return false }
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.first { $0.isKeyWindow }
        guard let root = window?.rootViewController, root.presentedViewController == nil else { return false }
        NotificationCenter.default.post(name: Notification.Name("BloomBox.StoreImportReady"), object: nil)
        receivedIPA = BloomBoxReceivedIPA(url: file.url, miniDownload: file)
        return true
    }

    @MainActor private func importReviewedGuest(_ file: URL, _ digest: String, _ profile: String) async throws {
        // The local fingerprint binds inspection to import. It never grants
        // curated status. Preserve the normal replacement and signing UI.
        guard !installprogressVisible, sharedModel.multiLCStatus != 2,
              profile == BloomBoxProfileStore.active.id, file.isFileURL, file.pathExtension == "ipa" else {
            errorInfo = BloomBoxL10n.isEnglish ? "Import unavailable in this session." : "Importación no disponible en esta sesión."
            errorShow = true
            return
        }
        installprogressVisible = true
        beginInstallationCelebration()
        defer {
            installprogressVisible = false
            Task { await finishInstallationCelebration() }
        }
        do {
            try await Task.sleep(nanoseconds: 450_000_000)
            guard try await installationChecksum(file) == digest, profile == BloomBoxProfileStore.active.id else {
                throw BBPublicFetch.Failure.format
            }
            try Task.checkCancellation()
            try await installIpaFile(file)
        } catch is CancellationError {
            return
        } catch {
            let stage = BloomBoxL10n.isEnglish ? "Could not install the downloaded IPA." : "No se pudo instalar la IPA descargada."
            errorInfo = stage + "\n" + error.localizedDescription
            errorShow = true
        }
    }

    func installIpaFile(_ url:URL) async throws {
        let fm = FileManager()
        
        let installProgress = Progress.discreteProgress(totalUnitCount: 100)
        self.installProgressPercentage = 0.0
        let progressValue = $installProgressPercentage
        let observation = installProgress.observe(\.fractionCompleted) { progress, _ in
            let fraction = Float(progress.fractionCompleted)
            DispatchQueue.main.async { progressValue.wrappedValue = fraction }
        }
        defer { observation.invalidate() }
        let decompressProgress = Progress.discreteProgress(totalUnitCount: 100)
        installProgress.addChild(decompressProgress, withPendingUnitCount: 80)
        // Extract into a private, uniquely named staging folder. IPA archives may
        // contain root-level metadata outside Payload; extraction directly into the
        // global temp directory used to leave those files behind indefinitely.
        let extractionRoot = fm.temporaryDirectory
            .appendingPathComponent("BloomBoxInstall-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: extractionRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: extractionRoot) }
        let payloadPath = extractionRoot.appendingPathComponent("Payload", isDirectory: true)

        // Every success, failure and cancellation removes all staged files.
        let status = await decompress(url.path, extractionRoot.path, decompressProgress)
        try Task.checkCancellation()
        guard status == 0 else {
            throw "lc.appList.urlFileIsNotIpaError".loc
        }

        let payloadContents = try fm.contentsOfDirectory(atPath: payloadPath.path)
        var appBundleName : String? = nil
        for fileName in payloadContents {
            if fileName.hasSuffix(".app") {
                appBundleName = fileName
                break
            }
        }
        guard let appBundleName = appBundleName else {
            throw "lc.appList.bundleNotFondError".loc
        }

        let appFolderPath = payloadPath.appendingPathComponent(appBundleName)
        
        guard let newAppInfo = LCAppInfo(bundlePath: appFolderPath.path) else {
            throw "lc.appList.infoPlistCannotReadError".loc
        }

        var appRelativePath = "\(newAppInfo.bundleIdentifier()!.sanitizeNonACSII()).app"
        var outputFolder = LCPath.bundlePath.appendingPathComponent(appRelativePath)
        var appToReplace : LCAppModel? = nil
        // Folder exist! show alert for user to choose which bundle to replace
        var sameBundleIdApp = sharedModel.apps.filter { app in
            return app.appInfo.bundleIdentifier()! == newAppInfo.bundleIdentifier()
        }
        if sameBundleIdApp.count == 0 {
            sameBundleIdApp = sharedModel.hiddenApps.filter { app in
                return app.appInfo.bundleIdentifier()! == newAppInfo.bundleIdentifier()
            }
            
            // we found a hidden app, we need to authenticate before proceeding
            if sameBundleIdApp.count > 0 && !sharedModel.isHiddenAppUnlocked {
                do {
                    if !(try await LCUtils.authenticateUser()) {
                        self.installprogressVisible = false
                        return
                    }
                } catch {
                    errorInfo = error.localizedDescription
                    errorShow = true
                    self.installprogressVisible = false
                    return
                }
            }
            
        }
        
        if fm.fileExists(atPath: outputFolder.path) || sameBundleIdApp.count > 0 {
            appRelativePath = "\(newAppInfo.bundleIdentifier()!)_\(Int(CFAbsoluteTimeGetCurrent())).app"
            
            self.installOptions = [AppReplaceOption(isReplace: false, nameOfFolderToInstall: appRelativePath)]
            
            for app in sameBundleIdApp {
                self.installOptions.append(AppReplaceOption(isReplace: true, nameOfFolderToInstall: app.appInfo.relativeBundlePath, appToReplace: app))
            }

            guard let installOptionChosen = await installReplaceAlert.open() else {
                // user cancelled
                self.installprogressVisible = false
                try fm.removeItem(at: payloadPath)
                return
            }
            
            if let appToReplace = installOptionChosen.appToReplace, appToReplace.uiIsShared {
                outputFolder = LCPath.lcGroupBundlePath.appendingPathComponent(installOptionChosen.nameOfFolderToInstall)
            } else {
                outputFolder = LCPath.bundlePath.appendingPathComponent(installOptionChosen.nameOfFolderToInstall)
            }
            appRelativePath = installOptionChosen.nameOfFolderToInstall
            appToReplace = installOptionChosen.appToReplace
            if installOptionChosen.isReplace {
                try fm.removeItem(at: outputFolder)
            }
        }
        // Move it!
        try fm.moveItem(at: appFolderPath, to: outputFolder)
        let finalNewApp = LCAppInfo(bundlePath: outputFolder.path)
        finalNewApp?.relativeBundlePath = appRelativePath
        
        guard let finalNewApp else {
            errorInfo = "lc.appList.appInfoInitError".loc
            errorShow = true
            return
        }
        
        // patch and sign it
        var signError : String? = nil
        var signSuccess = false
        await withUnsafeContinuation({ c in
            if appToReplace?.uiDontSign ?? false || LCUtils.appGroupUserDefault.bool(forKey: "LCDontSignApp") {
                finalNewApp.dontSign = true
            }
            finalNewApp.patchExecAndSignIfNeed(completionHandler: { success, error in
                signError = error
                signSuccess = success
                c.resume()
            }, progressHandler: { signProgress in
                installProgress.addChild(signProgress!, withPendingUnitCount: 20)
            }, forceSign: false)
        })
        
        // we leave it unsigned even if signing failed
        if let signError {
            if signSuccess {
                errorInfo = "\("lc.appList.signSuccessWithError".loc)\n\n\(signError)"
            } else {
                errorInfo = signError.loc
            }
            errorShow = true
        }
        
        if let appToReplace {
            // copy previous configration to new app
            finalNewApp.autoSaveDisabled = true
            finalNewApp.isLocked = appToReplace.appInfo.isLocked
            finalNewApp.isHidden = appToReplace.appInfo.isHidden
            finalNewApp.isJITNeeded = appToReplace.appInfo.isJITNeeded
            finalNewApp.isShared = appToReplace.appInfo.isShared
            finalNewApp.spoofSDKVersion = appToReplace.appInfo.spoofSDKVersion
            finalNewApp.doSymlinkInbox = appToReplace.appInfo.doSymlinkInbox
            finalNewApp.containerInfo = appToReplace.appInfo.containerInfo
            finalNewApp.tweakFolder = appToReplace.appInfo.tweakFolder
            finalNewApp.selectedLanguage = appToReplace.appInfo.selectedLanguage
            finalNewApp.dataUUID = appToReplace.appInfo.dataUUID
            finalNewApp.orientationLock = appToReplace.appInfo.orientationLock
            finalNewApp.dontInjectTweakLoader = appToReplace.appInfo.dontInjectTweakLoader
            finalNewApp.hideLiveContainer = appToReplace.appInfo.hideLiveContainer
            finalNewApp.dontLoadTweakLoader = appToReplace.appInfo.dontLoadTweakLoader
            finalNewApp.doUseLCBundleId = appToReplace.appInfo.doUseLCBundleId
            finalNewApp.fixFilePickerNew = appToReplace.appInfo.fixFilePickerNew
            finalNewApp.fixLocalNotification = appToReplace.appInfo.fixLocalNotification
            finalNewApp.fixBackgroundTaskIdentifiers = appToReplace.appInfo.fixBackgroundTaskIdentifiers
            finalNewApp.helperProcessesSupport = appToReplace.appInfo.helperProcessesSupport
            finalNewApp.lastLaunched = appToReplace.appInfo.lastLaunched
            finalNewApp.jitLaunchScriptJs = appToReplace.appInfo.jitLaunchScriptJs
            finalNewApp.multitaskSpecified = appToReplace.appInfo.multitaskSpecified
            finalNewApp.classicMode = appToReplace.appInfo.classicMode
            finalNewApp.autoSaveDisabled = false
            finalNewApp.save()
        } else {
            // enable SDK version spoof by defalut
            finalNewApp.spoofSDKVersion = true
        }
        finalNewApp.installationDate = Date.now
        installationActuallySucceeded = true

        let offerShortcut = signSuccess && signError == nil && installationCelebrationVisible
        // Complete in-memory registration before installation returns.
        // Delayed dispatch could leave Home showing an old snapshot until restart.
        await MainActor.run {
            if let appToReplace {
                let newAppModel = LCAppModel(appInfo: finalNewApp, delegate: self)
                
                if appToReplace.uiIsHidden {
                    sharedModel.hiddenApps.removeAll { $0 == appToReplace }
                    sharedModel.hiddenApps.append(newAppModel)
                } else {
                    sharedModel.apps.removeAll { $0 == appToReplace }
                    sharedModel.apps.append(newAppModel)
                }

            } else {
                let newAppModel = LCAppModel(appInfo: finalNewApp, delegate: self)
                sharedModel.apps.append(newAppModel)

                if offerShortcut && BBGuestShortcut.eligible(newAppModel) {
                    pendingShortcut = BBGuestShortcut.make(newAppModel)
                }

                // Only freshly installed guest apps become gifts. Record the
                // stable launcher key, not the filename or mutable display name.
                let defaults = LCUtils.appGroupUserDefault
                let stored = defaults.string(forKey: "BloomBoxPendingGiftKeysV1") ?? "[]"
                var keys = (try? JSONDecoder().decode([String].self,
                    from: Data(stored.utf8))) ?? []
                let key = LiveContainerHomeAdapter.key(newAppModel)
                if !keys.contains(key) { keys.append(key) }
                if let encoded = try? JSONEncoder().encode(Array(keys.suffix(60))),
                   let json = String(data: encoded, encoding: .utf8) {
                    defaults.set(json, forKey: "BloomBoxPendingGiftKeysV1")
                    // Refresh the already mounted Home now, instead of waiting
                    // for SwiftUI to observe UserDefaults or for an app restart.
                    NotificationCenter.default.post(
                        name: Notification.Name("BloomBoxNewInstallGiftCreated"),
                        object: key
                    )
                }

                // add url schemes
                if let urlSchemes = finalNewApp.urlSchemes(), urlSchemes.count > 0 {
                    UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                        .addObjects(from: urlSchemes as! [Any])
                }
            }

            self.installprogressVisible = false
        }
    }
    
    func startInstallFromUrl() async {
        guard let installUrlStr = await installUrlInput.open(), installUrlStr.count > 0 else {
            return
        }
        if let url = URL(string:installUrlStr), url.scheme?.lowercased() == "itms-services" {
            await installFromPlist(urlStr: installUrlStr)
            return
        }
        await installFromUrl(urlStr: installUrlStr)
    }
    
    func installFromPlist(urlStr: String) async {
        if self.installprogressVisible {
            return
        }
        
        if sharedModel.multiLCStatus == 2 {
            errorInfo = "lc.appList.manageInPrimaryTip".loc
            errorShow = true
            return
        }
        
        var plistUrlStr = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if plistUrlStr.lowercased().hasPrefix("itms-services://") {
            if let urlComponents = URLComponents(string: plistUrlStr),
               let queryItems = urlComponents.queryItems,
               let urlParam = queryItems.first(where: { $0.name == "url" })?.value {
                plistUrlStr = urlParam
            } else {
                errorInfo = "lc.appList.plistInvalidError".loc
                errorShow = true
                return
            }
        }
        
        guard let plistUrl = URL(string: plistUrlStr) else {
            errorInfo = "lc.appList.urlInvalidError".loc
            errorShow = true
            return
        }
        
        do {
            let (data, manifestURL) = try await BloomBoxInstallTransport.manifest(plistUrl)
            
            guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                  let items = plist["items"] as? [[String: Any]],
                  let firstItem = items.first,
                  let assets = firstItem["assets"] as? [[String: Any]] else {
                errorInfo = "lc.appList.plistParseError".loc
                errorShow = true
                return
            }
            
            var ipaUrlStr: String?
            for asset in assets {
                if let kind = asset["kind"] as? String, kind == "software-package",
                   let url = asset["url"] as? String {
                    ipaUrlStr = url
                    break
                }
            }
            
            guard let ipaUrlStr else {
                errorInfo = "lc.appList.plistNoIpaError".loc
                errorShow = true
                return
            }
            
            guard let package = URL(string: ipaUrlStr), BloomBoxInstallTransport.accepts(package, from: manifestURL)
            else { throw URLError(.appTransportSecurityRequiresSecureConnection) }
            await installFromUrl(urlStr: ipaUrlStr)
            
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }
    
    func installFromUrl(urlStr: String, expectedSHA256: String? = nil) async {
        // ignore any install request if we are installing another app
        if self.installprogressVisible {
            return
        }
        
        if sharedModel.multiLCStatus == 2 {
            errorInfo = "lc.appList.manageInPrimaryTip".loc
            errorShow = true
            return
        }
        
        guard var installUrl = URL(string: urlStr) else {
            errorInfo = "lc.appList.urlInvalidError".loc
            errorShow = true
            return
        }
        if let expectedSHA256,
           (expectedSHA256.count != 64 || !expectedSHA256.unicodeScalars.allSatisfy({
               CharacterSet(charactersIn: "0123456789abcdef").contains($0)
           })) {
            errorInfo = "SHA-256 de la tienda inválido."
            errorShow = true
            return
        }
        
        beginInstallationCelebration()
        self.installprogressVisible = true
        defer {
            self.installprogressVisible = false
            Task { await finishInstallationCelebration() }
        }
        
        if installUrl.isFileURL {
            // install from local, we directly call local install method
            let fileExtension = installUrl.pathExtension.lowercased()
            if fileExtension != "ipa" && fileExtension != "tipa" {
                errorInfo = "lc.appList.urlFileIsNotIpaError".loc
                errorShow = true
                return
            }
            
            let fm = FileManager.default
            var didStartAccessing = false
            if !fm.isReadableFile(atPath: installUrl.path),
               let bookmarkData = LCUtils.appGroupUserDefault.data(forKey: "LCLaunchExtensionFileBookmark") {
                do {
                    var isStale = false
                    let resolvedURL = try URL(
                        resolvingBookmarkData: bookmarkData,
                        options: URL.BookmarkResolutionOptions(rawValue: 1 << 10),
                        relativeTo: nil,
                        bookmarkDataIsStale: &isStale
                    )
                    installUrl = resolvedURL
                    didStartAccessing = resolvedURL.startAccessingSecurityScopedResource()
                } catch {
                    errorInfo =  "Failed to resolve shared IPA bookmark: \(error.localizedDescription)"
                    errorShow = true
                    return
                }
            }

            if !fm.isReadableFile(atPath: installUrl.path) && !didStartAccessing {
                didStartAccessing = installUrl.startAccessingSecurityScopedResource()
            }

            if !fm.isReadableFile(atPath: installUrl.path) && !didStartAccessing {
                errorInfo = "lc.appList.ipaAccessError".loc
                errorShow = true
                return
            }
            
            defer {
                if didStartAccessing {
                    installUrl.stopAccessingSecurityScopedResource()
                }
            }
            
            do {
                try await installIpaFile(installUrl)
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
            }
            
            do {
                // delete ipa if it's in inbox
                var shouldDelete = false
                if let documentsDirectory = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
                    let inboxURL = documentsDirectory.appendingPathComponent("Inbox")
                    shouldDelete = installUrl.deletingLastPathComponent().standardizedFileURL == inboxURL.standardizedFileURL
                }
                if shouldDelete {
                    try fm.removeItem(at: installUrl)
                }
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
            }
            return
        }
        
        do {
            let fileManager = FileManager.default
            // Unique destination prevents simultaneous downloads with the same filename
            // from overwriting one another. Always clean it up, including install errors,
            // hash mismatches and user cancellation (which used to leave large IPAs).
            let temporaryName = UUID().uuidString + "-" + installUrl.lastPathComponent
            let destinationURL = fileManager.temporaryDirectory.appendingPathComponent(temporaryName)
            defer { try? fileManager.removeItem(at: destinationURL) }

            try await downloadHelper.download(url: installUrl, to: destinationURL)
            if downloadHelper.cancelled {
                return
            }
            if let expectedSHA256 {
                // Verify the original binary before extraction or modification;
                // read by chunks to avoid large memory allocations.
                let actual = try await installationChecksum(destinationURL)
                guard actual == expectedSHA256 else {
                    try? fileManager.removeItem(at: destinationURL)
                    throw "La IPA descargada no coincide con el SHA-256 del catálogo. Instalación cancelada."
                }
            }
            try await installIpaFile(destinationURL)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
        
    }
    
    func removeApp(app: LCAppModel) {
        DispatchQueue.main.async {
            sharedModel.apps.removeAll { now in
                return app == now
            }
            sharedModel.hiddenApps.removeAll { now in
                return app == now
            }
            
        }
    }
    
    func changeAppVisibility(app: LCAppModel) {
        DispatchQueue.main.async {
            if app.appInfo.isHidden {
                sharedModel.apps.removeAll { now in
                    return app == now
                }
                if !sharedModel.hiddenApps.contains(app) {
                    sharedModel.hiddenApps.append(app)
                }
                UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                    .removeObjects(in: app.appInfo.urlSchemes() as! [Any])
            } else {
                sharedModel.hiddenApps.removeAll { now in
                    return app == now
                }
                if !sharedModel.apps.contains(app) {
                    sharedModel.apps.append(app)
                }
                UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                    .addObjects(from: app.appInfo.urlSchemes() as! [Any])
            }
            
        }
    }
    
    func launchAppWithBundleId(bundleId : String, container : String?, urlStr: String? = nil, forceJIT: Bool? = nil) async {
        if bundleId == "" {
            return
        }
        var appFound : LCAppModel? = nil
        var isFoundAppLocked = false
        for app in sharedModel.apps {
            if app.appInfo.relativeBundlePath == bundleId {
                appFound = app
                if app.appInfo.isLocked {
                    isFoundAppLocked = true
                }
                break
            }
        }
        if appFound == nil && !LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding") {
            for app in sharedModel.hiddenApps {
                if app.appInfo.relativeBundlePath == bundleId {
                    appFound = app
                    isFoundAppLocked = true
                    break
                }
            }
        }
        
        if appFound == nil && bundleId == "builtinSideStore" {
            appFound = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared)
        }
        
        if isFoundAppLocked && !sharedModel.isHiddenAppUnlocked {
            do {
                let result = try await LCUtils.authenticateUser()
                if !result {
                    return
                }
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
                return
            }
        }
        
        guard let appFound else {
            // A Home Screen profile or shortcut may still target an old guest
            // folder after a backup, reinstall, or cleanup. Leave all guest
            // files and containers untouched; the user can inspect them here.
            errorInfo = BloomBoxL10n.isEnglish ? "Guest app “\(bundleId)” was not found. The shortcut may point to an earlier installation, or the IPA may be incomplete. Check your apps in BloomBox and recreate the shortcut if needed. Your data was not deleted." : "No se encontró la app invitada «\(bundleId)». Es posible que el acceso directo apunte a una instalación anterior o que la IPA esté incompleta. Revisa tus apps en BloomBox y, si es necesario, vuelve a crear el acceso directo. No se borraron tus datos."
            errorShow = true
            return
        }

        do {
            try await appFound.runApp(multitask: nil, containerFolderName: container, urlStr: urlStr, forceJIT: forceJIT)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
        
    }
    
    func authenticateUser() async {
        do {
            if !(try await LCUtils.authenticateUser()) {
                return
            }
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
            return
        }
    }
    
    func jitLaunch(appName: String, classicMode: UInt) async {
        await jitLaunch(withScript: "", appName: appName, classicMode: classicMode)
    }

    func jitLaunch(withScript script: String, appName: String, classicMode: UInt) async {
        await MainActor.run { jitLog = "" }
        let record = await MainActor.run {
            BloomBoxJITLogStore.shared.begin(
                appName: appName,
                provider: "JIT launch",
                showNotification: false)
        }
        let enableJITTask = Task {
            let success = await LCUtils.askForJIT(withScript: script, appName: appName, classicMode: classicMode) { newMsg in
                Task { @MainActor in
                    self.jitLog += "\(newMsg)\n"
                    BloomBoxJITLogStore.shared.append(newMsg, to: record)
                }
            }
            await MainActor.run {
                BloomBoxJITLogStore.shared.finish(record, success: success)
            }
            if LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue, success {
                jitAlert.close(result: true)
            }
            guard let _ = JITEnablerType(rawValue: LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType")) else {
                return
            }
        }
        guard let result = await jitAlert.open(), result else {
            UserDefaults.standard.removeObject(forKey: "selected")
            enableJITTask.cancel()
            return
        }
        LCSharedUtils.launchToGuestApp(withClassicMode: classicMode)
    }

    func jitLaunch(withPID pid: Int, withScript script: String? = nil, appName: String) async {
        if LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue {
            jitLog = ""
            jitContinueInGuest = false
            let useOldUI = legacyJITUI
            let record = BloomBoxJITLogStore.shared.begin(
                appName: appName, provider: "Built-in JIT",
                showNotification: !useOldUI)
            let work = Task {
                let success = await LiveBoardBuiltInJIT.enable(pid: Int32(pid), script: script, onReady: {
                    BloomBoxJITLogStore.shared.confirmReady(record)
                }) { message in
                    jitLog += message + "\n"
                    BloomBoxJITLogStore.shared.append(message, to: record)
                }
                BloomBoxJITLogStore.shared.finish(record, success: success)
                if useOldUI {
                    if !jitContinueInGuest { jitAlert.close(result: success) }
                    if !success && !Task.isCancelled { errorInfo = jitLog; errorShow = true }
                }
            }
            if useOldUI {
                let completed = await jitAlert.open()
                if jitContinueInGuest {
                    // Preserve the latest main behavior: dismissing the old JIT sheet
                    // does not cancel the helper or kill the guest process.
                    return
                }
                work.cancel()
                if completed != true { kill(Int32(pid), SIGKILL) }
            }
            // The guest process was already launched. The compact UI lets it keep
            // running while the existing JIT helper finishes; no backend changes.
            return
        }
        await MainActor.run {
            let encodedData = script?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
                
            
            if let jitEnabler = JITEnablerType(rawValue: LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType")) {
                if jitEnabler == .StosDebug || jitEnabler == .StosDebugLC {
                    let encoded = encodedData.map { "&script=\($0)" } ?? ""
                    if jitEnabler == .StosDebugLC {
                        if let app = sharedModel.apps.first(where: { app in
                            return app.appInfo.urlSchemes().contains("stosdebug") &&
                            (sharedModel.multiLCStatus != 2 || app.appInfo.isShared)
                        }) {
                            if var url = URL(string: "stosdebug://enableJIT?bundleId=\(Bundle.main.bundleIdentifier!)&appName=\(appName)&pid=\(pid)&relaunchApp=false& forcePID=true\(encoded)") {
                                Task { await openWebView(urlString: url.absoluteString) }
                            }
                        } else {
                            errorInfo = "StosDebug was not found. Install it and set it as a shared app."
                            errorShow = true
                            return
                        }
                    } else {
                        if var url = URL(string: "stosdebug://enableJIT?bundleId=\(Bundle.main.bundleIdentifier!)&appName=\(appName)&pid=\(pid)&forcePID=true\(encoded)") {
                            UIApplication.shared.open(url)
                        }
                    }
                    return
                }
                
                let encoded = encodedData.map { "&script-data=\($0)" } ?? ""
                if let url = URL(string: "stikjit://enable-jit?bundle-id=\(Bundle.main.bundleIdentifier!)&pid=\(pid)\(encoded)") {
                    if jitEnabler == .StikJITLC {
                        if let app = sharedModel.apps.first(where: { app in
                            return app.appInfo.urlSchemes().contains("stikjit") &&
                            (sharedModel.multiLCStatus != 2 || app.appInfo.isShared)
                        }) {
                            Task { await openWebView(urlString: url.absoluteString) }
                        } else {
                            errorInfo = "StikDebug was not found. Install it and set it as a shared app."
                            errorShow = true
                            return
                        }
                    } else {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    @MainActor func showJITLessRepairAlert() async -> Bool? {
        guard !jitlessRepairPromptActive else { return false }
        jitlessRepairPromptActive = true
        defer { jitlessRepairPromptActive = false }
        return await jitlessRepairAlert.open()
    }

    func showRunWhenMultitaskAlert() async -> Bool? {
        return await runWhenMultitaskAlert.open()
    }
    
    func installMdm(data: Data) {
        safariViewURL = URL(string:"data:application/x-apple-aspen-config;base64,\(data.base64EncodedString())")!
        safariViewOpened = true
    }
    
    func openNavigationView(view: AnyView) {
        navigateTo = view
        isNavigationActive = true
    }
    
    func promptForGeneratedIconStyle() async -> GeneratedIconStyle? {
        if #available(iOS 18.0, *) {
            return await generatedIconStyleSelector.open()
        } else {
            return .Light
        }
        
    }
    
    func closeNavigationView() {
        isNavigationActive = false
        navigateTo = nil
    }
    
    func copyError() {
        UIPasteboard.general.string = errorInfo
    }
    
    @MainActor private func importAPK(_ url: URL, host: LCAppModel) async {
        guard !installprogressVisible else { return }
        installprogressVisible = true
        installProgressPercentage = 0
        beginInstallationCelebration()
        defer { installprogressVisible = false }
        do {
            if host.appInfo.isLocked && !sharedModel.isHiddenAppUnlocked {
                guard try await LCUtils.authenticateUser() else { await finishInstallationCelebration(); return }
            }
            host.ensurePrimaryContainer()
            let folder = try BloomBoxProfileContainerAdapter.containerForLaunch(app: host, explicitlyRequested: nil)
            guard let container = host.uiContainers.first(where: { $0.folderName == folder }) else {
                throw "No se encontró el contenedor de Husk."
            }
            let home = container.containerURL
            let (installedID, freshAPK) = try await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let root = home.appendingPathComponent("Documents/TranslationLayer")
                guard root.resolvingSymlinksInPath().standardizedFileURL.path ==
                        home.resolvingSymlinksInPath().appendingPathComponent("Documents/TranslationLayer").standardizedFileURL.path else {
                    throw "La carpeta de Husk no es válida."
                }
                try fm.createDirectory(at: root, withIntermediateDirectories: true)
                let staging = root.appendingPathComponent("." + UUID().uuidString)
                try fm.createDirectory(at: staging, withIntermediateDirectories: false)
                defer { try? fm.removeItem(at: staging) }
                let target = staging.appendingPathComponent("base.apk")
                var coordinatorError: NSError?
                var copyError: Error?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { source in
                    do { try fm.copyItem(at: source, to: target) } catch { copyError = error }
                }
                if let error = coordinatorError { throw error }
                if let error = copyError { throw error }
                try BloomBoxArchive.validateAPK(target)
                let handle = try FileHandle(forReadingFrom: target)
                defer { try? handle.close() }
                var hash = SHA256()
                let size = (try target.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                var read = 0
                var lastPercent = 0
                while let bytes = try handle.read(upToCount: 1048576), !bytes.isEmpty {
                    hash.update(data: bytes)
                    read += bytes.count
                    let percent = min(99, read * 100 / max(1, size))
                    if percent > lastPercent {
                        lastPercent = percent
                        await MainActor.run { installProgressPercentage = Float(percent) / 100 }
                    }
                }
                let id = hash.finalize().map { String(format: "%02x", $0) }.joined()
                let installed = root.appendingPathComponent(id)
                let previouslyInstalled = fm.fileExists(atPath: installed.appendingPathComponent("base.apk").path)
                try url.deletingPathExtension().lastPathComponent.write(to: staging.appendingPathComponent("label.txt"), atomically: true, encoding: .utf8)
                do { try fm.moveItem(at: staging, to: installed) }
                catch { if !fm.fileExists(atPath: installed.appendingPathComponent("base.apk").path) { throw error } }
                return (id, !previouslyInstalled)
            }.value
            // Refresh visible Android apps immediately, just like iOS guests.
            NotificationCenter.default.post(name: Notification.Name("BloomBoxHuskLibraryChanged"), object: nil)
            if freshAPK {
                let key = "husk/" + container.folderName + "/" + installedID
                let defaults = LCUtils.appGroupUserDefault
                let stored = defaults.string(forKey: "BloomBoxPendingGiftKeysV1") ?? "[]"
                var keys = (try? JSONDecoder().decode([String].self,
                    from: Data(stored.utf8))) ?? []
                if !keys.contains(key) { keys.append(key) }
                if let encoded = try? JSONEncoder().encode(Array(keys.suffix(60))),
                   let json = String(data: encoded, encoding: .utf8) {
                    defaults.set(json, forKey: "BloomBoxPendingGiftKeysV1")
                    NotificationCenter.default.post(
                        name: Notification.Name("BloomBoxNewInstallGiftCreated"), object: key)
                }
            }
            installProgressPercentage = 1
            installationActuallySucceeded = true
            await finishInstallationCelebration()
        } catch {
            await finishInstallationCelebration()
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    @MainActor private func prepareOfficialMediaBloomInstall() async {
        guard !installprogressVisible, receivedIPA == nil, mediaBloomStagedFolder == nil else { return }
        guard sharedModel.multiLCStatus != 2, UserDefaults.sideStoreExist(), BloomSignSourceAdapter.available else {
            errorInfo = BloomBoxL10n.isEnglish
                ? "Install MediaBloom from the primary BloomBox with BloomSign and SideStore available."
                : "Instala MediaBloom desde el BloomBox principal, con BloomSign y SideStore disponibles."
            errorShow = true
            return
        }

        // The website chooses an action, not the package to download.
        let name = "MediaBloom-SideStore-unsigned.ipa"
        let officialIPA = URL(string: "https://github.com/AdriFOG/MediaBloom-iOS/releases/download/v2.4.1/" + name)!
        let expectedSHA256 = "ae1c8d84d4d09d92fbce532cb6dfe8b9d27c58f10932b7c54d5e0f8e1ad9a239"
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("MediaBloom-" + UUID().uuidString, isDirectory: true)
        let ipa = staging.appendingPathComponent(name)
        var handedOff = false
        installprogressVisible = true
        defer {
            installprogressVisible = false
            if !handedOff { try? fm.removeItem(at: staging) }
        }

        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try await downloadHelper.download(url: officialIPA, to: ipa)
            guard !downloadHelper.cancelled else { return }
            guard try await installationChecksum(ipa) == expectedSHA256 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard receivedIPA == nil else { return }
            mediaBloomStagedFolder = staging
            handedOff = true
            receivedIPA = BloomBoxReceivedIPA(url: ipa, prepared: ipa, nativeOnly: true)
        } catch {
            guard !downloadHelper.cancelled else { return }
            errorInfo = BloomBoxL10n.isEnglish
                ? "Could not download or verify the official MediaBloom IPA. No app was installed."
                : "No se pudo descargar o verificar la IPA oficial de MediaBloom. No se instaló ninguna app."
            errorShow = true
        }
    }

    func handleURL(url : URL) {
        if let delivery = BloomBoxRetroArchLibrary.delivery(url, appScheme: LCUtils.appUrlScheme()) {
            receiveRetroArchLibrary(delivery)
            return
        }
        if BloomBoxMeloNXLibrary.acceptsCallback(url, appScheme: LCUtils.appUrlScheme()) {
            receiveMeloLibrary(url)
            return
        }
        if url.host == "bb-guest" {
            guard let target = BBGuestShortcut.target(url), target.resolve(sharedModel.apps) != nil else {
                errorInfo = BBGuestShortcut.shortcutText("Acceso no disponible en este perfil.", "Shortcut unavailable for this profile.", "Atalho indisponível neste perfil.")
                errorShow = true
                return
            }
            Task { @MainActor in
                guard let app = target.resolve(sharedModel.apps) else { return }
                await launchFromLiveBoard(app)
            }
            return
        }
        if url.absoluteString == "bloombox://install-mediabloom" ||
            url.absoluteString == "livecontainer://install-mediabloom" {
            Task { await prepareOfficialMediaBloomInstall() }
            return
        }
        if url.scheme?.lowercased() == "bloombox" { return }
        if url.isFileURL {
            if ["ipa", "tipa", "apk"].contains(url.pathExtension.lowercased()) {
                // Never install a file received from Files without asking first.
                receivedIPA = BloomBoxReceivedIPA(url: url)
            } else {
                Task { await installFromUrl(urlStr: url.absoluteString) }
            }
            return
        }
        
        if url.scheme == "sidestore" && UserDefaults.sideStoreExist() {
            UserDefaults.standard.setValue(url.absoluteString, forKey: "launchAppUrlScheme")
            LCUtils.openSideStore(delegate: self)
            return
        }
        
        if url.host == "open-web-page" || url.host == "open-url" {
            if let urlComponent = URLComponents(url: url, resolvingAgainstBaseURL: false), let queryItem = urlComponent.queryItems?.first {
                if queryItem.value?.isEmpty ?? true {
                    return
                }
                
                if let decodedData = Data(base64Encoded: queryItem.value ?? ""),
                   let decodedUrl = String(data: decodedData, encoding: .utf8) {
                    Task { await openWebView(urlString: decodedUrl) }
                }
            }
        } else if url.host == "livecontainer-launch" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var bundleId : String? = nil
                var containerName : String? = nil
                var forceJIT: Bool? = nil
                var urlStr: String? = nil
                for queryItem in components.queryItems ?? [] {
                    if queryItem.name == "bundle-name", let bundleId1 = queryItem.value {
                        bundleId = bundleId1
                    } else if queryItem.name == "container-folder-name", let containerName1 = queryItem.value {
                        containerName = containerName1
                    } else if queryItem.name == "jit", let forceJIT1 = queryItem.value {
                        if forceJIT1 == "true" {
                            forceJIT = true
                        } else if forceJIT1 == "false" {
                            forceJIT = false
                        }
                    } else if queryItem.name == "open-url" {
                        if let decodedData = Data(base64Encoded: queryItem.value ?? ""),
                           let decodedUrl = String(data: decodedData, encoding: .utf8) {
                            urlStr = decodedUrl
                        }
                    }
                }
                if let bundleId, bundleId != "ui"{
                    Task { await launchAppWithBundleId(bundleId: bundleId, container: containerName, urlStr: urlStr, forceJIT: forceJIT) }
                }
            }
        } else if url.host == "install" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var installUrl : String? = nil
                for queryItem in components.queryItems ?? [] {
                    if queryItem.name == "url", let installUrl1 = queryItem.value {
                        installUrl = installUrl1
                    }
                }
                if let installUrl {
                    Task { await installFromUrl(urlStr: installUrl) }
                }
            }
        }
    }
    
}

extension View {
    func apply<V: View>(@ViewBuilder _ block: (Self) -> V) -> V { block(self) }
}

// Resolve once, before Home reconciles persisted dock/page placements.
@MainActor private enum LiveBoardBundledApps {
    static let sideStore: LCAppModel? = UserDefaults.sideStoreExist() ? LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared) : nil
}

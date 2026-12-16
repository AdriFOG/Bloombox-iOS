import SwiftUI
import GameController
import UIKit

/// Reset only when the iOS process is relaunched, not when it resumes from
/// Files, the app switcher or SpringBoard.
private enum BloomBoxWelcomeLaunchSession {
    static var hasShownInitialGreeting = false
}

/// BloomBox's own mode host. LiveContainer stays mounted for guest/JIT/signing.
struct BloomBoxLauncherRootView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var updater = BloomBoxUpdater.shared
    @ObservedObject private var autoRenewal = BloomBoxAutoRenewal.shared
    @State private var automationRunning = false
    @State private var introProfile: BloomBoxUserProfile?
    @State private var introSequence = 0
    @State private var lastIntroAt = Date.distantPast
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage(BloomBoxProfileStore.activeKey, store: LCUtils.appGroupUserDefault)
    private var activeProfileID = BloomBoxUserProfile.primaryID
    @State private var minimalUpdatePreview: BloomBoxMinimalUpdatePreview?
    @State private var showMinimalUpdateChoice = false
    private var preferredExperience: String {
        if minimalUpdatePreview?.profileID == activeProfileID { return "minimal" }
        return BloomBoxLaunchPreferences.preferredMode(
            defaults: LCUtils.appGroupUserDefault, profileID: activeProfileID)
    }
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault) private var language = "system"
    @State private var ready = false
    @State private var showModeSheet = false
    @State private var interfaceSelection = "ios"
    @State private var interfaceAutoGameBox = false
    @Environment(\.accessibilityReduceMotion) private var reduceInterfaceMotion
    @State private var showDestination = false
    @State private var openAccounts = false
    @State private var settingsNextDestination: String?
    @State private var showDiagnostics = false
    @State private var showRecoveryNotice = false
    @State private var showFirstRunWizard = false
    @AppStorage("BloomBoxTourStepV1", store: UserDefaults.standard) private var tourStep = 0
    @AppStorage("BloomBoxTourCompletedV1", store: UserDefaults.standard) private var tourCompleted = false
    // 0 = unclassified legacy install, 1 = required introduction, 2 = completed/exempt.
    @AppStorage("BloomBoxBasicGuideStateV2", store: UserDefaults.standard) private var basicGuideState = 0
    @AppStorage("BloomBoxBasicGuideStepV2", store: UserDefaults.standard) private var basicGuideStep = 0
    @AppStorage("BloomBoxBasicGuideExperienceV3", store: UserDefaults.standard) private var basicGuideExperience = ""
    @State private var tourVisible = false
    @State private var tourCenter = false
    @State private var tourResume = false
    @State private var tourAfterWizard = false
    @State private var tourProfiles = false
    @State private var basicVisit: String?
    @AppStorage("BloomBoxTourSeenTopicsV1", store: UserDefaults.standard) private var tourSeenTopics = ""
    @AppStorage("BloomBoxWizardInitialCompletedV1", store: UserDefaults.standard)
    private var wizardCompleted = false
    @AppStorage("BloomBoxAutoGameBoxOnController", store: LCUtils.appGroupUserDefault)
    private var autoGameBoxOnController = true
    // Ask iOS to prioritize BloomBox's bottom-edge gestures. iOS controls
    // whether a second swipe is needed; never trap the user in the launcher.
    @AppStorage("BloomBoxDeferBottomSystemGestures", store: LCUtils.appGroupUserDefault)
    private var protectBottomGestures = true
    @AppStorage(BloomBoxLaunchPreferences.shortcutKey, store: LCUtils.appGroupUserDefault)
    private var showGameBoxShortcut = true

    private var locale: Locale {
        Locale(identifier: language == "system" ? (Locale.preferredLanguages.first ?? "en") : language)
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            launcherContent
                .defersSystemGestures(on: protectBottomGestures ? .bottom : [])
        } else {
            launcherContent
        }
    }

    private var launcherContent: some View {
        Group {
            if ready {
                LCAppListView(openInterface: { showModeSheet = true })
                    .environment(\.bloomBoxTourCollect, tourBlocksInput && !tourCenter)
                    .allowsHitTesting(!tourBlocksInput)
                    .accessibilityHidden(tourBlocksInput)
                    .preferredColorScheme(preferredExperience == "minimal" ? nil : .dark)
                    .alert(BloomBoxL10n.isEnglish ? "Keep this appearance?" : "¿Quieres conservar esta apariencia?",
                           isPresented: $showMinimalUpdateChoice) {
                        Button(BloomBoxL10n.isEnglish ? "Keep Minimal" : "Mantener Minimal") {
                            finishMinimalUpdatePreview(keep: true)
                        }
                        Button(BloomBoxL10n.isEnglish ? "Return to previous" : "Volver a la anterior", role: .cancel) {
                            finishMinimalUpdatePreview(keep: false)
                        }
                    } message: {
                        Text(BloomBoxL10n.isEnglish
                             ? "You can keep Minimal or go back to the launcher you used before the update."
                             : "Puedes quedarte en Minimal o volver al launcher que usabas antes de actualizar.")
                    }
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .environment(\.locale, locale)
        .overlay(alignment: .top) {
            if let introProfile, wizardCompleted, !showFirstRunWizard {
                BloomBoxActiveProfileIntro(profile: introProfile) {
                    self.introProfile = nil
                }
                .id(introSequence)
                .padding(.top, 24)
                .zIndex(200)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .overlayPreferenceValue(BloomBoxTourAnchors.self) { anchors in
            tourLayer(anchors)
                .allowsHitTesting(tourBlocksInput)
        }
        .overlay(alignment: .top) {
            if tourLayerAvailable && tourResume && !tourVisible {
                tourResumeButton
            }
        }
        .fullScreenCover(isPresented: $showFirstRunWizard, onDismiss: {
            tourAfterWizard = false
            startBasicGuideIfNeeded()
        }) {
            BloomBoxWizardFlowView(isPreview: false) {
                basicGuideStep = 0
                basicGuideState = 1
                wizardCompleted = true
                tourAfterWizard = true
                // Read the saved Wizard choice directly, before AppStorage
                // has had a chance to publish the changed profile.
                let selected = BloomBoxLaunchPreferences.preferredMode(
                    defaults: LCUtils.appGroupUserDefault, profileID: BloomBoxUserProfile.primaryID)
                mode = BloomBoxLaunchPreferences.runtimeMode(for: selected)
                basicGuideExperience = selected
                introProfile = nil
                tourVisible = true
                tourCenter = false
                tourResume = false
                showFirstRunWizard = false
            }
            .preferredColorScheme(BloomBoxWizardSystemAppearance.current)
        }
        .sheet(isPresented: $showModeSheet) {
            NavigationView {
                ZStack {
                    interfaceBackdrop
                    ScrollView {
                    VStack(spacing: 14) {
                        launcherOption(title: "iOS Home", detail: BloomBoxL10n.isEnglish ? "Home, apps and widgets." : "Escritorio, apps y widgets.",
                                       icon: "square.grid.3x3.fill", value: "ios")
                        launcherOption(title: "Minimal",
                                       detail: BloomBoxL10n.isEnglish ? "Compact launcher with apps, news and recommendations." : "Escritorio compacto con tus apps, noticias y recomendaciones.",
                                       icon: "rectangle.grid.1x2", value: "minimal")
                        if #available(iOS 16.0, *) {
                            launcherOption(title: "GameBox", detail: BloomBoxL10n.isEnglish ? "Console experience with games and glass." : "Interfaz de consola con carátulas y cristal.",
                                           icon: "gamecontroller.fill", value: "gamebox")
                        }
                        NavigationLink {
                            BloomBoxContextMenuSettings(defaults: LCUtils.appGroupUserDefault, english: BloomBoxL10n.isEnglish)
                        } label: {
                            Label(BloomBoxL10n.isEnglish ? "Context menu" : "Menú contextual", systemImage: "list.bullet.rectangle")
                                .font(.headline).padding(20).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(.plain)
                        Button {
                            showModeSheet = false
                            openLearningCenter()
                        } label: {
                            Label(BloomBoxL10n.isEnglish ? "Learning center" : "Centro de aprendizaje", systemImage: "graduationcap.fill")
                                .font(.headline).padding(20).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(.plain)
                        NavigationLink(destination: BloomBoxDiagnosticsView()) {
                            Label(BloomBoxL10n.isEnglish ? "Diagnostics and recovery" : "Diagnósticos y recuperación", systemImage: "waveform.path.ecg")
                                .font(.headline)
                                .padding(20)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
                        }
                        .buttonStyle(.plain)
                        Toggle(isOn: $showGameBoxShortcut) {
                            Label(BloomBoxL10n.isEnglish ? "Show GameBox button on Home" : "Mostrar botón GameBox en el escritorio",
                                  systemImage: "gamecontroller.fill")
                        }
                        .tint(.cyan)
                        .padding(16)
                        .background(Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 16))
                        Toggle(isOn: $protectBottomGestures) {
                            Label(BloomBoxL10n.isEnglish ? "Protect bottom-edge gestures" : "Proteger gestos del borde inferior",
                                  systemImage: "hand.draw.fill")
                        }
                        .tint(.cyan)
                        .padding(16)
                        .background(Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 16))
                        Text(BloomBoxL10n.isEnglish
                             ? "Reduces accidental exits while using BloomBox. iOS may require a second swipe to go Home. You can turn this off anytime."
                             : "Evita salidas accidentales del launcher. iOS puede pedir un segundo deslizamiento para ir al inicio. Puedes desactivarlo cuando quieras.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Toggle(isOn: $autoGameBoxOnController) {
                            Label(BloomBoxL10n.t("Abrir GameBox al conectar un control"), systemImage: "gamecontroller.fill")
                        }
                        .tint(.cyan)
                        .padding(16)
                        .background(Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 16))
                        Text(BloomBoxL10n.t("La detección funciona al usar BloomBox. iOS no permite abrirla desde cero cuando está cerrada o suspendida."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(BloomBoxL10n.isEnglish ? "Your choice is saved per profile." : "Tu selección se guarda por perfil.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    }
                }
                .onAppear {
                    interfaceSelection = preferredExperience
                    interfaceAutoGameBox = BloomBoxLaunchPreferences.autoGameBox(defaults: LCUtils.appGroupUserDefault, profileID: activeProfileID)
                }
                .navigationTitle(BloomBoxL10n.isEnglish ? "Interface" : "Interfaz")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(BloomBoxL10n.isEnglish ? "Done" : "Listo") { showModeSheet = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
            .preferredColorScheme(.dark)
            .environment(\.locale, locale)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBox.OpenAccounts"))) { _ in
            openAccounts = true
            sharedModel.selectedTab = .settings
        }
        .sheet(isPresented: $showDestination, onDismiss: {
            openAccounts = false
            sharedModel.selectedTab = .apps
            finishBasicVisit("settings")
            if let destination = settingsNextDestination {
                settingsNextDestination = nil
                if destination == "interface" {
                    showModeSheet = true
                } else if destination == "themes", mode == "ios" {
                    NotificationCenter.default.post(name: BloomBoxTourEvents.explore, object: "themes")
                }
            }
        }) {
            VStack(spacing: 0) {
                if sharedModel.selectedTab != .settings {
                    HStack {
                        Spacer()
                        Button(BloomBoxL10n.isEnglish ? "Done" : "Listo") { showDestination = false }
                            .padding(.horizontal, 20).padding(.vertical, 12)
                    }
                }
                destinationContent
            }
        }
        .overlay(alignment: .top) {
            if wizardCompleted && !showFirstRunWizard, let message = autoRenewal.message {
                HStack(spacing: 8) {
                    if autoRenewal.running { ProgressView() }
                    else { Image(systemName: "info.circle") }
                    Text(message).font(.caption.weight(.semibold))
                }.padding(12).background(.regularMaterial, in: Capsule()).padding(.top, 8)
                    .allowsHitTesting(false)
            } else if wizardCompleted && updater.bannerVisible && !tourVisible && !showFirstRunWizard && !showDestination {
                BloomBoxUpdateBanner().padding(12)
            }
        }
        .sheet(isPresented: $updater.showPanel, onDismiss: { updater.panelReleaseTag = nil }) {
            NavigationView {
                BloomBoxUpdateView(focusedTag: updater.panelReleaseTag)
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button(BloomBoxL10n.isEnglish ? "Done" : "Listo") { updater.showPanel = false }
                    } }
            }.navigationViewStyle(.stack)
        }
        .task(id: wizardCompleted) {
            if wizardCompleted && scenePhase == .active { await foregroundAutomation() }
        }
        .onReceive(Timer.publish(every: 1800, on: .main, in: .common).autoconnect()) { _ in
            if wizardCompleted && scenePhase == .active { Task { await updater.check() } }
        }
        .sheet(isPresented: $tourProfiles) {
            NavigationView {
                BloomBoxProfileManagementView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(BloomBoxL10n.isEnglish ? "Done" : "Listo") { tourProfiles = false }
                        }
                    }
            }.navigationViewStyle(.stack)
        }
        .sheet(isPresented: $showDiagnostics) {
            NavigationView {
                BloomBoxDiagnosticsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(BloomBoxL10n.t("Listo")) { showDiagnostics = false }
                        }
                    }
            }
            .navigationViewStyle(.stack)
        }
        .alert(BloomBoxL10n.t("GameBox recuperado"), isPresented: $showRecoveryNotice) {
            Button(BloomBoxL10n.t("Ver registro")) { showDiagnostics = true }
            Button(BloomBoxL10n.t("Seguir en inicio"), role: .cancel) { }
        } message: {
            Text(BloomBoxL10n.t("La sesión anterior terminó mientras GameBox estaba abierto. BloomBox inició en el escritorio para evitar un ciclo de cierres. Guardamos los últimos pasos para investigar."))
        }
        .onChange(of: sharedModel.selectedTab) { tab in
            if tab == .apps {
                showDestination = false
            } else {
                showDestination = true
            }
        }
        .onAppear {
            if !BloomBoxLauncherSession.restored {
                mode = BloomBoxLaunchPreferences.resetForNewProcess(
                    defaults: LCUtils.appGroupUserDefault, profileID: activeProfileID)
                let launchers = LCUtils.appGroupUserDefault
                minimalUpdatePreview = BloomBoxMinimalUpdatePreview.prepare(
                    onboarding: .standard, launchers: launchers, profileID: activeProfileID,
                    existingInstall: wizardCompleted, recovering: BloomBoxCrashJournal.shared.previousInterrupted)
                if minimalUpdatePreview != nil {
                    // Only change what is shown. Keep the profile's saved choice
                    // intact unless the user explicitly chooses Minimal.
                    launchers.set("minimal", forKey: BloomBoxLaunchPreferences.primaryKey)
                    mode = "ios"
                }
                // Deliver the installer seed before the bundled SideStore starts.
                // No seed means a normal installation: no preferences are touched.
                let pairingStorage = BloomBoxJITPairingStorage(documentsDirectory: LCPath.docPath)
                let handoff = pairingStorage.handOffInstallerPairing()
                UserDefaults.standard.set(handoff.rawValue, forKey: "BloomBoxInstallerPairingHandoffStatus")
                if handoff == .delivered || handoff == .alreadyDelivered {
                    let anisette = pairingStorage.configureInstallerAnisette()
                    UserDefaults.standard.set(anisette.rawValue, forKey: "BloomBoxInstallerAnisetteStatus")
                }
                BloomBoxLauncherSession.restored = true
            }
            if basicGuideExperience == "hybrid" { basicGuideExperience = "ios" }
            ready = true
            if !wizardCompleted {
                showFirstRunWizard = true
            } else {
                showRecoveryNotice = BloomBoxCrashJournal.shared.previousInterrupted
                // Do not force onboarding on people who were already using BloomBox
                // before the guided-tour feature. Resume early tour builds, however.
                if basicGuideState == 0 {
                    let defaults = UserDefaults.standard
                    let triedPreviousTour = defaults.object(forKey: "BloomBoxTourCompletedV1") != nil ||
                        defaults.object(forKey: "BloomBoxTourStepV1") != nil
                    basicGuideState = triedPreviousTour ? 1 : 2
                }
                startBasicGuideIfNeeded()
                routeConnectedControllerIfAllowed()
                showProfileIntro()
            }
        }
        .task(id: canOfferMinimalUpdateChoice) {
            guard canOfferMinimalUpdateChoice, let preview = minimalUpdatePreview else { return }
            do {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                // Do not interrupt a guest or another sheet opened during the preview.
                while canOfferMinimalUpdateChoice && isMinimalUpdatePresentationBusy {
                    try await Task.sleep(nanoseconds: 400_000_000)
                }
            } catch { return }
            guard !Task.isCancelled, canOfferMinimalUpdateChoice,
                  preview.profileID == BloomBoxProfileStore.active.id else { return }
            showMinimalUpdateChoice = true
        }
        .onChange(of: showRecoveryNotice) { showing in
            if !showing { startBasicGuideIfNeeded() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                // Covers cold launches where onAppear ran before activation.
                // The process guard prevents repeats after minimizing.
                showProfileIntro()
                if wizardCompleted { Task { await foregroundAutomation() } }
            } else if phase == .background {
                BloomBoxUpdater.scheduleBackgroundRefresh()
                introProfile = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxProfileStore.didActivate)) { note in
            // Resolve the ID from the notification itself. AppStorage can
            // re-render one frame later, especially when switching in GameBox.
            let id = (note.object as? String) ?? BloomBoxProfileStore.active.id
            if minimalUpdatePreview?.profileID != id {
                minimalUpdatePreview = nil
                showMinimalUpdateChoice = false
            }
            let selection = minimalUpdatePreview == nil
                ? BloomBoxLaunchPreferences.preferredMode(defaults: LCUtils.appGroupUserDefault, profileID: id)
                : "minimal"
            LCUtils.appGroupUserDefault.set(selection, forKey: BloomBoxLaunchPreferences.primaryKey)
            mode = BloomBoxLaunchPreferences.runtimeMode(for: selection)
            showProfileIntro(force: true)
        }
        .task(id: shouldActivateBasicGuide) {
            guard shouldActivateBasicGuide else { return }
            await Task.yield()
            guard !Task.isCancelled, shouldActivateBasicGuide else { return }
            startBasicGuideIfNeeded()
        }
        .onChange(of: guideExperience) { experience in
            guard requiresBasicGuide, basicGuideExperience != experience else { return }
            basicGuideExperience = experience
            basicGuideStep = 0
            basicVisit = nil
            tourResume = false
            startBasicGuideIfNeeded()
        }
        .task(id: basicFocusIntent) {
            guard let intent = basicFocusIntent else { return }
            do { try await Task.sleep(nanoseconds: 220_000_000) } catch { return }
            guard !Task.isCancelled, basicFocusIntent == intent else { return }
            NotificationCenter.default.post(name: BloomBoxTourEvents.focus, object: intent)
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.returned)) { note in
            if let destination = note.object as? String { finishBasicVisit(destination) }
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.center)) { _ in
            guard wizardCompleted, !showRecoveryNotice else { return }
            showDestination = false; sharedModel.selectedTab = .apps
            openLearningCenter()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            routeConnectedControllerIfAllowed()
        }
    }

    private var canOfferMinimalUpdateChoice: Bool {
        ready && wizardCompleted && minimalUpdatePreview?.profileID == activeProfileID &&
            scenePhase == .active && mode == "ios" && sharedModel.selectedTab == .apps &&
            !showFirstRunWizard && !showRecoveryNotice && !showModeSheet && !showDestination &&
            !showDiagnostics && !showMinimalUpdateChoice && !tourVisible && !tourProfiles && !updater.showPanel
    }

    private var isMinimalUpdatePresentationBusy: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap { $0.windows }
            .contains { $0.isKeyWindow && $0.rootViewController?.presentedViewController != nil }
    }

    private func finishMinimalUpdatePreview(keep: Bool) {
        guard let preview = minimalUpdatePreview else { return }
        minimalUpdatePreview = nil
        showMinimalUpdateChoice = false
        guard preview.profileID == BloomBoxProfileStore.active.id else { return }
        let defaults = LCUtils.appGroupUserDefault
        let saved = BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: preview.profileID)
        let shouldKeep = keep && saved == preview.previousAppearance
        let selection = shouldKeep ? "minimal" : saved
        if shouldKeep {
            BloomBoxLaunchPreferences.setPreferredMode(selection, profileID: preview.profileID, defaults: defaults)
        } else {
            defaults.set(selection, forKey: BloomBoxLaunchPreferences.primaryKey)
        }
        mode = BloomBoxLaunchPreferences.runtimeMode(for: selection)
    }

    @MainActor private func foregroundAutomation() async {
        guard !automationRunning, !showFirstRunWizard, wizardCompleted else { return }
        automationRunning = true
        defer { automationRunning = false }
        await autoRenewal.check()
        guard scenePhase == .active else { return }
        await updater.foregroundAutomation()
    }

    private var requiresBasicGuide: Bool { basicGuideState == 1 }

    private var tourLayerAvailable: Bool {
        ready && wizardCompleted && !showFirstRunWizard && !showRecoveryNotice &&
            !showDestination && !showModeSheet && !showDiagnostics && !tourProfiles
    }

    private var shouldActivateBasicGuide: Bool {
        requiresBasicGuide && tourLayerAvailable && scenePhase == .active &&
            basicVisit == nil && !tourVisible
    }

    private var tourBlocksInput: Bool { tourLayerAvailable && tourVisible }

    private var guideExperience: String {
        if mode == "gamebox" {
            if #available(iOS 16.0, *) { return "gamebox" }
        }
        return "ios"
    }

    private var basicTopics: [BloomBoxTourTopic] {
        BloomBoxTourTopic.basic(for: guideExperience)
    }

    private var currentTourTopic: BloomBoxTourTopic {
        let topics = requiresBasicGuide ? basicTopics : BloomBoxTourTopic.all
        let step = requiresBasicGuide ? basicGuideStep : tourStep
        return topics[min(max(0, step), topics.count - 1)]
    }

    private var canExploreTour: Bool {
        if requiresBasicGuide { return currentTourTopic.id != "basicfinish" }
        guard let destination = currentTourTopic.destination else { return false }
        return mode == "ios" || ["library", "install", "modules", "jit", "interface",
            "settings", "diagnostics", "profiles", "home"].contains(destination)
    }

    private var basicFocusIntent: String? {
        guard requiresBasicGuide, tourLayerAvailable, tourVisible, scenePhase == .active else { return nil }
        return currentTourTopic.id
    }

    private func startBasicGuideIfNeeded() {
        guard requiresBasicGuide, tourLayerAvailable, basicVisit == nil else { return }
        introProfile = nil
        // Resume only the walkthrough matching the visible launcher.
        // Earlier iOS-only progress cannot be reused as console progress.
        if basicGuideExperience != guideExperience {
            basicGuideExperience = guideExperience
            basicGuideStep = 0
        }
        basicVisit = nil
        tourCenter = false
        tourResume = false
        tourVisible = true
    }

    private func openLearningCenter() {
        if requiresBasicGuide {
            startBasicGuideIfNeeded()
        } else {
            tourCenter = true
            tourResume = false
            tourVisible = true
        }
    }

    private func closeTour(skipped: Bool = false) {
        guard !requiresBasicGuide else { return }
        // Clear both presentation and interaction in the same transaction.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            tourVisible = false
            tourResume = false
            tourCenter = false
            if skipped { tourCompleted = true }
        }
    }

    private func nextTourStep() {
        rememberTourTopic(currentTourTopic.id)
        UISelectionFeedbackGenerator().selectionChanged()
        if requiresBasicGuide {
            if basicGuideStep >= basicTopics.count - 1 {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    tourVisible = false
                    tourResume = false
                    tourCenter = false
                    basicGuideState = 2
                }
                NotificationCenter.default.post(name: BloomBoxTourEvents.focus, object: "done")
            } else {
                basicGuideStep += 1
            }
        } else if tourStep >= BloomBoxTourTopic.all.count - 1 {
            tourCompleted = true
            closeTour()
        } else {
            tourStep = max(0, tourStep + 1)
        }
    }

    @ViewBuilder private func tourLayer(_ anchors: [String: [Anchor<CGRect>]]) -> some View {
        if tourBlocksInput {
            BloomBoxTourOverlay(anchors: anchors,
                topics: requiresBasicGuide ? basicTopics : BloomBoxTourTopic.all,
                experience: guideExperience,
                index: requiresBasicGuide ? basicGuideStep : tourStep,
                center: !requiresBasicGuide && tourCenter,
                required: requiresBasicGuide,
                canExplore: canExploreTour,
                seenTopics: Set(tourSeenTopics.split(separator: ",").map(String.init)),
                onSelect: { index in
                    guard !requiresBasicGuide else { return }
                    tourStep = index; tourCenter = false; tourCompleted = false
                },
                onBack: {
                    if requiresBasicGuide { basicGuideStep = max(0, basicGuideStep - 1) }
                    else { tourStep = max(0, tourStep - 1) }
                },
                onNext: nextTourStep,
                onPause: { closeTour() },
                onSkip: { closeTour(skipped: true) },
                onCenter: { if !requiresBasicGuide { tourCenter = true } },
                onExplore: exploreTour)
                .transition(.identity)
        }
    }

    private var tourResumeButton: some View {
        HStack(spacing: 8) {
            Button {
                if let destination = basicVisit { finishBasicVisit(destination) }
                else { tourVisible = true; tourCenter = false; tourResume = false }
            } label: {
                Label(BloomBoxL10n.isEnglish ? "Continue guide" : "Continuar guía", systemImage: "graduationcap")
                    .font(.caption.weight(.semibold))
            }
            if !requiresBasicGuide {
                Button { tourResume = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.subheadline)
                }.accessibilityLabel(BloomBoxL10n.isEnglish ? "Hide guide" : "Ocultar guía")
            }
        }.buttonStyle(.plain).padding(11)
            .background(.regularMaterial, in: Capsule())
            .padding(.top, 8)
    }

    private func rememberTourTopic(_ id: String) {
        var seen = Set(tourSeenTopics.split(separator: ",").map(String.init))
        seen.insert(id)
        tourSeenTopics = seen.sorted().joined(separator: ",")
    }

    private func finishBasicVisit(_ destination: String) {
        guard requiresBasicGuide, basicVisit == destination else { return }
        basicVisit = nil
        tourResume = false
        nextTourStep()
        tourVisible = requiresBasicGuide
    }

    private func exploreTour() {
        if requiresBasicGuide {
            let id = currentTourTopic.id
            if id == "context" { nextTourStep(); return }
            guard let destination = currentTourTopic.destination else { return }
            if id == "library" && guideExperience != "gamebox" {
                NotificationCenter.default.post(name: BloomBoxTourEvents.explore, object: destination)
                nextTourStep()
                return
            }
            // Real feature screens run without the launcher touch gate.
            // Dismissal resumes the required walkthrough; the capsule is
            // a recovery path if a system picker cannot be presented.
            basicVisit = destination
            tourVisible = false
            tourResume = true
            if destination == "settings" { sharedModel.selectedTab = .settings }
            else { NotificationCenter.default.post(name: BloomBoxTourEvents.explore, object: destination) }
            return
        }
        guard canExploreTour, let destination = currentTourTopic.destination else { return }
        tourVisible = false; tourResume = true
        switch destination {
        case "interface": showModeSheet = true
        case "settings": sharedModel.selectedTab = .settings
        case "diagnostics": showDiagnostics = true
        case "gamebox": mode = "gamebox"
        case "home": mode = "ios"
        case "profiles": tourProfiles = true
        default:
            NotificationCenter.default.post(name: BloomBoxTourEvents.explore, object: destination)
        }
    }

    private func showProfileIntro(force: Bool = false) {
        guard ready, wizardCompleted, !showFirstRunWizard, !showRecoveryNotice,
              !requiresBasicGuide, !tourVisible, !showDestination, !showModeSheet,
              UIApplication.shared.applicationState == .active else { return }
        // Once per real process launch. Profile switches explicitly force their
        // own greeting; reopening the existing process never does.
        if !force {
            guard !BloomBoxWelcomeLaunchSession.hasShownInitialGreeting else { return }
            BloomBoxWelcomeLaunchSession.hasShownInitialGreeting = true
        }
        lastIntroAt = Date()
        introSequence += 1
        introProfile = BloomBoxProfileStore.active
    }

    private func routeConnectedControllerIfAllowed() {
        // Do not relaunch an interrupted GameBox session or steal focus from a guest.
        guard minimalUpdatePreview == nil, autoGameBoxOnController, ready, wizardCompleted,
              !showFirstRunWizard, !showRecoveryNotice,
              !showDestination, !showModeSheet, !tourVisible, !requiresBasicGuide, mode != "gamebox",
              UIApplication.shared.applicationState == .active,
              !GCController.controllers().isEmpty else { return }
        mode = "gamebox"
        BloomBoxCrashJournal.shared.record("gamebox.controller.auto_enter")
    }

    @ViewBuilder private var destinationContent: some View {
        switch sharedModel.selectedTab {
        case .apps: EmptyView()
        case .settings:
            LCSettingsView(openPersonalization: { destination in
                settingsNextDestination = destination
                sharedModel.selectedTab = .apps
            }, canOpenThemes: mode == "ios", onClose: { showDestination = false }, startInAccounts: openAccounts)
        case .sources: LCSourcesView()
        case .tweaks: LCTweaksView()
        }
    }

    private var interfaceAccent: Color { Color(red: 0.80, green: 0.45, blue: 0.96) }

    private var interfaceBackdrop: some View {
        ZStack {
            Color(red: 0.045, green: 0.035, blue: 0.075)
            RadialGradient(colors: [interfaceAccent.opacity(0.23), .clear],
                           center: .topTrailing, startRadius: 10, endRadius: 390)
            BloomBoxWizardAmbientSymbols(isDark: true, accentHex: "#CC73F5")
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func launcherOption(title: String, detail: String, icon: String, value: String) -> some View {
        let selected = interfaceSelection == value
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                minimalUpdatePreview = nil
                showMinimalUpdateChoice = false
                BloomBoxLaunchPreferences.setPreferredMode(
                    value, profileID: activeProfileID, defaults: LCUtils.appGroupUserDefault)
                mode = BloomBoxLaunchPreferences.runtimeMode(for: value)
                withAnimation(reduceInterfaceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.63)) {
                    interfaceSelection = value
                }
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                HStack(spacing: 13) {
                    if let image = BloomBoxInterfacePreviews.images[value] {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: value == "gamebox" ? 112 : 98, height: value == "gamebox" ? 70 : 157)
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Image(systemName: icon)
                            .font(.system(size: 19, weight: .semibold))
                            .padding(8)
                            .background(interfaceAccent.opacity(0.19), in: RoundedRectangle(cornerRadius: 11))
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? interfaceAccent : Color.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if value == "ios" {
                if #available(iOS 16.0, *) {
                    Toggle(isOn: Binding(get: { interfaceAutoGameBox }, set: { enabled in
                        interfaceAutoGameBox = enabled
                        BloomBoxLaunchPreferences.setAutoGameBox(enabled, profileID: activeProfileID, defaults: LCUtils.appGroupUserDefault)
                    })) {
                        Label(BloomBoxL10n.isEnglish ? "Open compatible games in GameBox" : "Abrir juegos compatibles en GameBox",
                              systemImage: "gamecontroller.fill")
                            .font(.subheadline.weight(.medium))
                    }
                    .tint(interfaceAccent)
                    .padding(11)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
                }
            }
        }
        .padding(13)
        .background(interfaceAccent.opacity(selected ? 0.15 : 0.045), in: RoundedRectangle(cornerRadius: 23))
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .strokeBorder(selected ? interfaceAccent : Color.white.opacity(0.13), lineWidth: selected ? 1.5 : 1)
        }
        .shadow(color: selected ? interfaceAccent.opacity(0.32) : .clear, radius: 11)
        .scaleEffect(selected && !reduceInterfaceMotion ? 1.005 : 1)
    }
}

@MainActor private enum BloomBoxLauncherSession {
    static var restored = false
}

// Source compatibility for the existing LiveContainer host.
typealias LiveBoardRootView = BloomBoxLauncherRootView

// Tiny static screenshots, decoded once. Never instantiate another launcher for a preview.
private enum BloomBoxInterfacePreviews {
    static let images: [String: UIImage] = [
        "ios": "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",
        "gamebox": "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"
    ].compactMapValues { encoded in
        guard let data = Data(base64Encoded: encoded) else { return nil }
        return UIImage(data: data)
    }
}

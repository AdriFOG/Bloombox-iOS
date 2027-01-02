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
    @ObservedObject private var hostRenewalReminder = BloomBoxHostRenewalReminder.shared
    @State private var showHostRenewal = false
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
    @AppStorage(BloomBoxLaunchPreferences.homeAppearanceKey, store: LCUtils.appGroupUserDefault)
    private var homeAppearanceData = Data()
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
                    .preferredColorScheme(preferredExperience == "minimal" ? nil : .dark)
                    .alert(BloomBoxL10n.pick("¿Quieres conservar esta apariencia?", "Keep this appearance?", useEnglish: BloomBoxL10n.isEnglish),
                           isPresented: $showMinimalUpdateChoice) {
                        Button(BloomBoxL10n.pick("Mantener Minimal", "Keep Minimal", useEnglish: BloomBoxL10n.isEnglish)) {
                            finishMinimalUpdatePreview(keep: true)
                        }
                        Button(BloomBoxL10n.pick("Volver a la anterior", "Return to previous", useEnglish: BloomBoxL10n.isEnglish), role: .cancel) {
                            finishMinimalUpdatePreview(keep: false)
                        }
                    } message: {
                        Text(BloomBoxL10n.pick("Puedes quedarte en Minimal o volver al launcher que usabas antes de actualizar.", "You can keep Minimal or go back to the launcher you used before the update.", useEnglish: BloomBoxL10n.isEnglish))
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
                BloomBoxInterfaceView(
                    selection: interfaceSelection,
                    autoGameBox: Binding(get: { interfaceAutoGameBox }, set: { enabled in
                        interfaceAutoGameBox = enabled
                        BloomBoxLaunchPreferences.setAutoGameBox(
                            enabled, profileID: activeProfileID, defaults: LCUtils.appGroupUserDefault)
                    }),
                    english: BloomBoxL10n.isEnglish,
                    onSelect: selectInterface,
                    onDone: { showModeSheet = false }
                ) {
                    BloomBoxContextMenuSettings(defaults: LCUtils.appGroupUserDefault, english: BloomBoxL10n.isEnglish)
                } more: {
                    interfaceAdditionalSettings
                }
                .onAppear {
                    interfaceSelection = preferredExperience
                    interfaceAutoGameBox = BloomBoxLaunchPreferences.autoGameBox(
                        defaults: LCUtils.appGroupUserDefault, profileID: activeProfileID)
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
                } else if destination == "gamebox-appearance", mode == "gamebox" {
                    NotificationCenter.default.post(name: BloomBoxTourEvents.explore, object: destination)
                }
            }
        }) {
            VStack(spacing: 0) {
                if sharedModel.selectedTab != .settings {
                    HStack {
                        Spacer()
                        Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: BloomBoxL10n.isEnglish)) { showDestination = false }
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
                        Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: BloomBoxL10n.isEnglish)) { updater.showPanel = false }
                    } }
            }.navigationViewStyle(.stack)
        }
        .sheet(isPresented: $showHostRenewal) {
            NavigationView {
                BloomSignNativeAppsView(dashboard: true, hostRenewalOnly: true)
            }.navigationViewStyle(.stack)
        }
        .task(id: hostRenewalReminder.openRequested && canPresentHostRenewal) {
            guard hostRenewalReminder.openRequested && canPresentHostRenewal else { return }
            hostRenewalReminder.openRequested = false
            showHostRenewal = true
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
                            Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: BloomBoxL10n.isEnglish)) { tourProfiles = false }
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
            let previousFamily = guideFamily(basicGuideExperience)
            basicGuideExperience = experience
            // iOS Home, Nova and Minimal share the same seven step IDs.
            if previousFamily != guideFamily(experience) {
                basicGuideStep = 0
            }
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
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.activated)) { note in
            handleTourActivation(note)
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

    private var canPresentHostRenewal: Bool {
        ready && wizardCompleted && scenePhase == .active && !showFirstRunWizard &&
        !showRecoveryNotice && !showModeSheet && !showDestination && !showDiagnostics &&
        !showMinimalUpdateChoice && !tourVisible && !tourProfiles && !updater.showPanel && !showHostRenewal
    }

    private var canOfferMinimalUpdateChoice: Bool {
        ready && wizardCompleted && minimalUpdatePreview?.profileID == activeProfileID &&
            scenePhase == .active && mode == "ios" && sharedModel.selectedTab == .apps &&
            !showFirstRunWizard && !showRecoveryNotice && !showModeSheet && !showDestination &&
            !showDiagnostics && !showMinimalUpdateChoice && !tourVisible && !tourProfiles && !updater.showPanel && !showHostRenewal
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
        await hostRenewalReminder.synchronize()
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
        if preferredExperience == "minimal" { return "minimal" }
        if preferredExperience == "ios" {
            let styles = BloomBoxLaunchPreferences.HomeAppearance.read(
                homeAppearanceData,
                legacy: LCUtils.appGroupUserDefault.data(forKey: BloomBoxLaunchPreferences.LegacyWidgets.key))
            if styles[activeProfileID]?.novaDrawer == true { return "nova" }
        }
        return "ios"
    }

    private func guideFamily(_ experience: String) -> String {
        experience == "gamebox" ? "gamebox" : "home"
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
            if guideFamily(basicGuideExperience) != guideFamily(guideExperience) {
                basicGuideStep = 0
            }
            basicGuideExperience = guideExperience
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
        // Clear both presentation and interaction in the same transaction.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            tourVisible = false
            tourResume = false
            tourCenter = false
            basicVisit = nil
            if skipped {
                tourCompleted = true
                if requiresBasicGuide { basicGuideState = 2 }
            }
        }
        if skipped && requiresBasicGuide {
            NotificationCenter.default.post(name: BloomBoxTourEvents.focus, object: "done")
        }
    }

    private func completeBasicGuide() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            tourVisible = false
            tourResume = false
            tourCenter = false
            basicVisit = nil
            basicGuideState = 2
        }
        NotificationCenter.default.post(name: BloomBoxTourEvents.focus, object: "done")
    }

    private func nextTourStep() {
        rememberTourTopic(currentTourTopic.id)
        UISelectionFeedbackGenerator().selectionChanged()
        if requiresBasicGuide {
            if basicGuideStep >= basicTopics.count - 1 {
                completeBasicGuide()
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
                onSkipStep: nextTourStep,
                onCenter: { if !requiresBasicGuide { tourCenter = true } },
                onExplore: exploreTour,
                onShortcut: finishTourShortcut)
                .transition(.identity)
        }
    }

    private var tourResumeButton: some View {
        HStack(spacing: 8) {
            Button {
                if let destination = basicVisit { finishBasicVisit(destination) }
                else { tourVisible = true; tourCenter = false; tourResume = false }
            } label: {
                Label(BloomBoxL10n.pick("Continuar guía", "Continue guide", useEnglish: BloomBoxL10n.isEnglish), systemImage: "graduationcap")
                    .font(.caption.weight(.semibold))
            }
            Button {
                if requiresBasicGuide { closeTour(skipped: true) }
                else { tourResume = false }
            } label: {
                Image(systemName: "xmark.circle.fill").font(.subheadline)
            }.accessibilityLabel(BloomBoxL10n.pick(
                requiresBasicGuide ? "Saltar tutorial" : "Ocultar guía",
                requiresBasicGuide ? "Skip tutorial" : "Hide guide",
                useEnglish: BloomBoxL10n.isEnglish))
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
        guard requiresBasicGuide, let visit = basicVisit else { return }
        let matches = visit == destination
            || (visit == "jit" && destination == "modules")
            || (visit == "modules" && destination == "jit")
        guard matches else { return }
        basicVisit = nil
        tourResume = false
        nextTourStep()
        tourVisible = requiresBasicGuide
    }

    private func handleTourActivation(_ note: Notification) {
        guard tourVisible, tourLayerAvailable, !tourCenter else { return }
        guard let key = note.userInfo?["key"] as? String else { return }
        let topic = currentTourTopic
        let expected = BloomBoxTourTopic.highlightKey(for: topic, required: requiresBasicGuide, experience: guideExperience)
        let gameBoxMenuFallback = requiresBasicGuide && guideExperience == "gamebox" && key == "gamebox:menu"
        let minimalInstall = requiresBasicGuide && guideExperience == "minimal" && topic.id == "install"
            && (key == "minimal:plus" || key == "minimal:install")
        guard key == expected || gameBoxMenuFallback || minimalInstall else { return }
        let longPress = (note.userInfo?["longPress"] as? Bool) == true
        if topic.id == "context" {
            return
        }
        if longPress { return }
        // Más only opens the Minimal menu. The visit starts on Instalar app.
        if minimalInstall && key == "minimal:plus" { return }
        acknowledgeTourControl()
    }

    private func acknowledgeTourControl() {
        if requiresBasicGuide {
            let id = currentTourTopic.id
            if id == "library" && guideExperience != "gamebox" {
                nextTourStep()
                return
            }
            guard let destination = currentTourTopic.destination else { return }
            basicVisit = destination
            tourVisible = false
            tourResume = true
            return
        }
        guard canExploreTour else { return }
        tourVisible = false
        tourResume = true
    }

    private func finishTourShortcut(_ destination: String) {
        if requiresBasicGuide { completeBasicGuide() }
        else {
            tourCompleted = true
            closeTour()
        }
        DispatchQueue.main.async {
            switch destination {
            case "learn":
                self.openLearningCenter()
            case "settings":
                self.sharedModel.selectedTab = .settings
            case "library", "install":
                NotificationCenter.default.post(name: BloomBoxTourEvents.explore, object: destination)
            default:
                break
            }
        }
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

    private func selectInterface(_ value: String) {
        minimalUpdatePreview = nil
        showMinimalUpdateChoice = false
        BloomBoxLaunchPreferences.setPreferredMode(
            value, profileID: activeProfileID, defaults: LCUtils.appGroupUserDefault)
        mode = BloomBoxLaunchPreferences.runtimeMode(for: value)
        interfaceSelection = value
    }

    private var interfaceAdditionalSettings: some View {
        VStack(spacing: 14) {
            Button {
                showModeSheet = false
                openLearningCenter()
            } label: {
                Label(BloomBoxL10n.pick("Centro de aprendizaje", "Learning center", useEnglish: BloomBoxL10n.isEnglish), systemImage: "graduationcap.fill")
                    .font(.headline).padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
            }.buttonStyle(.plain)
            NavigationLink(destination: BloomBoxDiagnosticsView().navigationBarHidden(false)) {
                Label(BloomBoxL10n.pick("Diagnósticos y recuperación", "Diagnostics and recovery", useEnglish: BloomBoxL10n.isEnglish), systemImage: "waveform.path.ecg")
                    .font(.headline)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
            }
            .buttonStyle(.plain)
            Toggle(isOn: $showGameBoxShortcut) {
                Label(BloomBoxL10n.pick("Mostrar botón GameBox en el escritorio", "Show GameBox button on Home", useEnglish: BloomBoxL10n.isEnglish),
                      systemImage: "gamecontroller.fill")
            }
            .tint(.cyan)
            .padding(16)
            .background(Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 16))
            Toggle(isOn: $protectBottomGestures) {
                Label(BloomBoxL10n.pick("Proteger gestos del borde inferior", "Protect bottom-edge gestures", useEnglish: BloomBoxL10n.isEnglish),
                      systemImage: "hand.draw.fill")
            }
            .tint(.cyan)
            .padding(16)
            .background(Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 16))
            Text(BloomBoxL10n.pick("Evita salidas accidentales del launcher. iOS puede pedir un segundo deslizamiento para ir al inicio. Puedes desactivarlo cuando quieras.", "Reduces accidental exits while using BloomBox. iOS may require a second swipe to go Home. You can turn this off anytime.", useEnglish: BloomBoxL10n.isEnglish))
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
        }
    }
}

@MainActor private enum BloomBoxLauncherSession {
    static var restored = false
}

// Source compatibility for the existing LiveContainer host.
typealias LiveBoardRootView = BloomBoxLauncherRootView

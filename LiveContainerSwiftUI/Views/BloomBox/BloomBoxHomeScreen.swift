import SwiftUI
import CryptoKit
import PhotosUI
import UniformTypeIdentifiers
import LocalAuthentication

struct BloomBoxHomeScreen: View {
    @AppStorage(BloomBoxLaunchPreferences.primaryKey, store: LiveContainerPreferencesAdapter.defaults)
    private var launcherPreference = "ios"
    @AppStorage(BloomBoxLaunchPreferences.homeAppearanceKey, store: LiveContainerPreferencesAdapter.defaults)
    private var iosHomeStyles = Data()
    private var iosHomeAppearance: BloomBoxLaunchPreferences.HomeAppearance {
        let old = LiveContainerPreferencesAdapter.defaults.data(forKey: BloomBoxLaunchPreferences.LegacyWidgets.key)
        return BloomBoxLaunchPreferences.HomeAppearance.read(iosHomeStyles, legacy: old)[themeActiveID] ?? .init()
    }
    private var homeTopBarStyle: String {
        launcherPreference == "ios" && iosHomeAppearance.novaTopBar ? "nova" : launcherPreference
    }
    let apps: [LCAppModel]
    let launch: (LCAppModel) -> Void
    let manage: (LCAppModel) -> Void
    let uninstall: (LCAppModel) -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void
    let openSideStore: () -> Void
    let openInstall: () -> Void
    let openTab: (LCTabIdentifier) -> Void
    let installInProgress: Bool
    let installProgress: Double
    let installCompleted: Bool
    let secondaryInstance: Bool
    var launchWithJIT: ((LCAppModel) -> Void)? = nil
    var openGameBox: () -> Void = {}
    var shortcut: ((LCAppModel) -> Void)? = nil
    var minimalModule: ((BloomBoxModulesPanel.Destination) -> Void)? = nil
    var minimalTools: ((String) -> Void)? = nil
    @AppStorage(BloomBoxLaunchPreferences.shortcutKey, store: LiveContainerPreferencesAdapter.defaults)
    private var showGameBoxShortcut = true
    @AppStorage(BloomBoxLaunchPreferences.shortcutXKey, store: LiveContainerPreferencesAdapter.defaults)
    private var gameBoxShortcutX = 0.87
    @AppStorage(BloomBoxLaunchPreferences.shortcutYKey, store: LiveContainerPreferencesAdapter.defaults)
    private var gameBoxShortcutY = 0.20
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.bloomBoxROMTiles) private var romTiles
    @ObservedObject private var appCustomization = LiveBoardAppCustomization.shared
    @State private var appearanceApp: LiveBoardAppearanceSelection?
    @State private var privateAppsSession: PrivateAppsSession?
    private struct PrivateAppsSession: Identifiable {
        let id = UUID()
        let profileID: String
        let launcher: String
        let inline: Bool
        let resumeBy: TimeInterval
    }
    private struct PrivateAppSelection {
        let app: LCAppModel
        let session: PrivateAppsSession
        let resumeBy: TimeInterval
        var sheetDismissed = false
    }
    // The authentication callback can outlive the View value that started it.
    // Read the latest scene phase from persistent state, not that old snapshot.
    @State private var privateAppsScenePhase: ScenePhase = .inactive
    @State private var privateAppsAwaitingForeground: PrivateAppsSession?
    @State private var privateAppsInlineSession: PrivateAppsSession?
    @State private var privateAppsAuthentication: LAContext?
    @State private var privateAppsError: String?
    @State private var pendingPrivateApp: PrivateAppSelection?
    private struct DockShortcutSelection: Identifiable {
        let id: String
    }
    @State private var dockShortcutSelection: DockShortcutSelection?
    @State private var dockShortcutQuery = ""
    @State private var jitSetup = false
    @State private var tweakStorePresented = false
    @State private var myTweaksPresented = false
    @State private var appStorePresented = false
    @State private var portStorePresented = false
    @State private var androidFilesPresented = false
    @State private var queuedPortAPK: URL?
    @AppStorage(BBSigner.key) private var signingProvider = ""
    @State private var showBariPanel = false
    private var usesBari: Bool { signingProvider == BBSigner.bari.rawValue }
    private func openSigner() {
        if usesBari { showBariPanel = true } else { openSideStore() }
    }
    @State private var modulesPresented = false
    @State private var themesPresented = false
    @State private var newsFilesPresented = false
    @State private var newsRAMPresented = false
    @State private var newsOpenSideStoreAfterRAMDismiss = false
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults)
    private var preferredLanguage = "system"
    private var englishUI: Bool {
        preferredLanguage == "en" ||
        (preferredLanguage == "system" &&
         (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en"))
    }
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeActiveID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeProfilesData = Data()
    private var profileAccentHex: String {
        BloomBoxProfileTheme.hex(activeID: themeActiveID, profilesData: themeProfilesData)
    }
    private var profileAccent: Color { BloomBoxWizardPalette.color(profileAccentHex) }

    @ObservedObject private var ramPlus = BloomBoxRAMPlus.shared
    @State private var pendingModuleDestination: BloomBoxModulesPanel.Destination?
    @State private var storeFocusedApp: LCAppModel?
    @State private var pendingAlertApp: LCAppModel?
    @State private var pendingAlertTweak: BloomBoxTweakEntry?
    @State private var pendingAlertJIT = false
    @State private var showTweakLevel3Alert = false
    @ObservedObject private var tweakCatalog = BloomBoxTweakCatalog.shared
    @AppStorage("LiveBoardHomeCategories", store: LiveContainerPreferencesAdapter.defaults) private var homeCategories = "[\"Games\",\"Ports\",\"Tools\"]"
    @State private var addingCategory = false
    @State private var categoryName = ""
    @State private var categoryApp: String?

    @AppStorage("LiveBoardHomeLayout", store: LiveContainerPreferencesAdapter.defaults) private var savedLayout = ""
    @AppStorage("LiveBoardFavorites", store: LiveContainerPreferencesAdapter.defaults) private var favorites = "[]"
    @AppStorage("LiveBoardCategories", store: LiveContainerPreferencesAdapter.defaults) private var categories = "{}"
    @AppStorage("LiveBoardLargeIcons", store: LiveContainerPreferencesAdapter.defaults) private var largeIcons = false
    @AppStorage("darkModeIcon", store: LiveContainerPreferencesAdapter.defaults) private var darkIcons = false
    @AppStorage("LiveBoardWallpaperStyle", store: LiveContainerPreferencesAdapter.defaults) private var wallpaperStyle = "black"
    @AppStorage("LiveBoardWallpaperFit", store: LiveContainerPreferencesAdapter.defaults) private var wallpaperFit = false
    @AppStorage("LiveBoardWallpaperDim", store: LiveContainerPreferencesAdapter.defaults) private var wallpaperDim = 0.1
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("LiveBoardReduceMotion", store: LiveContainerPreferencesAdapter.defaults) private var customReduceMotion = false
    @AppStorage("LiveBoardHiddenPages", store: LiveContainerPreferencesAdapter.defaults) private var hiddenPagesJSON = "[]"
    private var reduceMotion: Bool { systemReduceMotion || customReduceMotion }
    @AppStorage("BloomBoxBuiltInFolderMigrated", store: LiveContainerPreferencesAdapter.defaults)
    private var builtInFolderMigrated = false
    @AppStorage("BloomBoxWidgetMissingAppFallbacks", store: LiveContainerPreferencesAdapter.defaults)
    private var widgetFallbacksJSON = "{}"
    @AppStorage("BloomBoxLivingWidgetSettings", store: LiveContainerPreferencesAdapter.defaults)
    private var livingWidgetSettingsJSON = "{}"
    @State private var themeExportURL: URL?
    @State private var themeExportError: String?
    @State private var layout = BloomBoxHomeLayout()
    @State private var page = 1
    @State private var homeHasAppeared = false
    @AppStorage("BloomBoxAliveEnabled", store: LiveContainerPreferencesAdapter.defaults)
    private var aliveEnabled = true
    @AppStorage("BloomBoxAliveIdleEnabled", store: LiveContainerPreferencesAdapter.defaults)
    private var aliveIdleEnabled = true
    @State private var aliveStartupPlayed = false
    @State private var aliveBooting = false
    @State private var aliveIntroVisible = false
    @State private var aliveRevealed = true
    @State private var aliveStartupPage = 1
    @State private var aliveVisibleIcons: Set<String> = []
    @State private var alivePlayfulKey: String?
    @State private var alivePlayfulStyle = 0
    @State private var alivePlayfulActive = false
    @State private var aliveLastInteraction = Date()
    @State private var aliveSplashLine = "El desmadre está por comenzar."
    @AppStorage("BloomBoxAlivePreviousSplash", store: LiveContainerPreferencesAdapter.defaults)
    private var alivePreviousSplash = ""
    @AppStorage("ManzanaNote", store: LiveContainerPreferencesAdapter.defaults) private var miniatureNote = ""
    @State private var miniatureWidgetPhoto: UIImage?
    @State private var desktopSettings = false
    @State private var editing = false
    // Recorded only for successful new guest installs. Existing icons stay unchanged.
    @AppStorage("BloomBoxPendingGiftKeysV1", store: LiveContainerPreferencesAdapter.defaults)
    private var giftKeysJSON = "[]"
    @StateObject private var giftSnapshot = BloomIDSnapshot()
    private var unopenedGiftKeys: Set<String> { giftSnapshot.read(giftKeysJSON) }
    private func refreshNewInstallGift(_ notification: Notification) {
        // The model and the notification can be published in the same SwiftUI
        // update pass. Never drop the event just because appMap is still stale.
        guard notification.object is String else { return }
        // An external UserDefaults.set does not always refresh @AppStorage in
        // the currently mounted Home view. Explicitly update its SwiftUI state
        // before the overlay disappears, without requiring an app restart.
        let current = LiveContainerPreferencesAdapter.defaults
            .string(forKey: "BloomBoxPendingGiftKeysV1") ?? "[]"
        if giftKeysJSON != current { giftKeysJSON = current }
        reconcile()
    }
    private func revealGift(_ key: String) {
        var pending = unopenedGiftKeys
        guard pending.remove(key) != nil else { return }
        if let data = try? JSONEncoder().encode(Array(pending).sorted()),
           let text = String(data: data, encoding: .utf8) {
            withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.65)) {
                giftKeysJSON = text
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
    @State private var showWidgetGallery = false
    @State private var selectedWidgetID: String?
    @AppStorage("ManzanaPageWidgets", store: LiveContainerPreferencesAdapter.defaults) private var pageWidgetsJSON = "{}"
    @AppStorage("BloomBoxPlacedWidgetsV2", store: LiveContainerPreferencesAdapter.defaults) private var placedWidgetsJSON = "{}"
    @AppStorage("BloomBoxPlacedWidgetsMigrated", store: LiveContainerPreferencesAdapter.defaults) private var placedWidgetsMigrated = false
    @State private var widgetMediaID: String?
    @State private var widgetMediaChoicePresented = false
    @State private var pendingWidgetMediaAfterGallery: String?
    @State private var widgetMediaImporting = false
    @State private var choosingWidgetFile = false
    @State private var choosingWidgetPhoto = false
    @State private var editingWidgetNote = false
    @State private var widgetMediaError: String?
    @State private var startupNoticesEnabled = false
    @State private var pendingRemovalKey: String?
    @State private var pendingUninstall: LCAppModel?
    @State private var pendingHuskUninstall: HuskGame?
    @State private var pendingTweakApp: LCAppModel?
    @State private var mediaTagsVersion = 0
    @State private var simultaneousAudioVersion = 0
    @State private var choosingAppTweak = false
    @State private var appTweakError: String?
    @State private var networkNoticeText: String?
    @State private var networkNoticeToken = UUID()
    @State private var removedIcon: String?
    @State private var pageManager = false
    @State private var pendingPageRemoval: Int?
    @State private var desktopAction: DesktopAction?
    @State private var searching = false
    @State private var query = ""
    @State private var libraryQuery = ""
    @AppStorage("ManzanaLibraryRecents", store: LiveContainerPreferencesAdapter.defaults) private var libraryRecentsJSON = "[]"
    @FocusState private var librarySearchFocused: Bool
    @State private var expandedLibraryCategory: LibrarySection?
    @AppStorage("BloomBoxContextMenuIOSV1", store: LiveContainerPreferencesAdapter.defaults) private var contextMenuOrder = ""
    @State private var customizing = false
    @State private var iconCustomization = false
    @State private var choosingWallpaper = false
    @State private var choosingWallpaperSource = false
    @State private var wallpaperPreview: BloomBoxWallpaperCandidate?
    @State private var choosingMotionWallpaper = false
    @State private var choosingMotionWallpaperPhotos = false
    @State private var importingMotionWallpaper = false
    @AppStorage("ManzanaMotionWallpaper", store: LiveContainerPreferencesAdapter.defaults) private var motionWallpaper = ""
    @AppStorage("ManzanaPauseWallpaper", store: LiveContainerPreferencesAdapter.defaults) private var pauseWallpaper = false
    @State private var wallpaper: UIImage?
    @State private var wallpaperError: String?
    @State private var openFolder: String?
    @State private var folderPage = 0
    @State private var renameKey: String?
    @State private var renameValue = ""
    @State private var newFolderApp: String?
    @State private var folderName = ""

    private struct LibrarySection: Identifiable {
        let title: String
        let keys: [String]
        var id: String { title }
    }

    private static let sideStoreKey = "manzana:sidestore"
    private static let installKey = "manzana:install"
    private static let tweakStoreKey = "manzana:tweakstore"
    private static let appStoreKey = "manzana:appstore"
    private static let portStoreKey = "manzana:portstore"
    private static let androidFilesKey = "manzana:androidfiles"
    private static let modulesKey = "manzana:modules"
    // Permanent shortcut ID for future theme export and import.
    private static let themesKey = "manzana:themes"

    // Original, short rotating splash messages — reminiscent of playful game menus.
    private static let aliveSplashLines = [
        "El desmadre está por comenzar.",
        "Más vivo que nunca. 🫧",
        "¿Y si le movemos a todo?",
        "No despiertes a los widgets.",
        "40 GB… yo no fui. 👀",
        "Cuidado: iconos hiperactivos.",
        "JIT me if you can. ⚡",
        "La RAM no crece en árboles.",
        "La ola ya viene. 🌊",
        "Si brinca, no es un bug.",
        "Yamcha no vio venir esto.",
        "Modo travesura activado.",
        "¿Quién dejó suelto al Dock?",
        "No es magia, es BloomBox.",
        "Se aceptan ideas locas.",
        "Despertando a los iconos…",
        "Tu iPhone no esperaba esto.",
        "Esto se está poniendo bueno.",
        "¡Ya llegó el relajo!",
        "100 % hecho con desmadre.",
        "Más personalidad, menos menús.",
        "¿Otra IPA? Va, dale.",
        "Los widgets tienen sueño.",
        "Si tiembla, saluda.",
        "La siguiente pantalla te espera."
    ]
    private enum DesktopAction { case edit, widgets, pages, icons, customize, interface }

    private struct HuskGame: Identifiable, Equatable, Sendable {
        var id: String { key }
        let key: String
        let title: String
        let directory: URL
        let containerFolder: String
        let launchURL: URL
    }
    @State private var huskGames: [HuskGame] = []
    @State private var huskScanRevision = 0
    @State private var huskStartingGame: HuskGame?
    @State private var huskLaunchingKey: String?
    @State private var huskStartingNote = ""
    @State private var huskJITGateActive = false
    @State private var orientationGame: HuskGame?
    @State private var askForThisLaunch = false
    @State private var huskError: String?
    private var husk: LCAppModel? {
        sharedModel.apps.first { $0.bundleIdentifier == "com.husk.app" && (!$0.appInfo.isLocked || sharedModel.isHiddenAppUnlocked) }
    }
    private func huskLocation() -> (root: URL, folder: String)? {
        guard let host = husk else { return nil }
        let profile = BloomBoxProfileStore.active
        let folder: String?
        if profile.id == BloomBoxUserProfile.primaryID {
            folder = host.uiDefaultDataFolder ?? host.appInfo.dataUUID ?? host.uiContainers.first?.folderName
        } else {
            let guestKey = (host.uiIsShared ? "shared/" : "private/") + (host.appInfo.relativeBundlePath ?? "") + "/" + host.bundleIdentifier
            folder = BloomBoxProfileStore.mapping(for: profile.id, appKey: guestKey)
                ?? host.uiContainers.first(where: { $0.name.hasPrefix("[BloomBox:\(profile.id)]") && $0.appIdentifier == host.bundleIdentifier })?.folderName
        }
        guard let container = host.uiContainers.first(where: { $0.folderName == folder }) else { return nil }
        return (container.containerURL.appendingPathComponent("Documents/TranslationLayer"), container.folderName)
    }

    private func refreshHuskGames() {
        if minimalTools != nil {
            huskScanRevision &+= 1
            return
        }
        // Desktop reconciliation consumes this inventory synchronously.
        guard let location = huskLocation() else { huskGames = []; return }
        huskGames = Self.readHuskGames(root: location.root, folderName: location.folder)
    }

    private func loadMinimalHuskGames() async {
        guard !Task.isCancelled else { return }
        guard let location = huskLocation() else {
            if !huskGames.isEmpty { huskGames = [] }
            consumePendingHuskLaunch()
            return
        }
        if huskGames.first.map({ $0.containerFolder != location.folder }) == true { huskGames = [] }
        let worker = Task.detached(priority: .utility) {
            Self.readHuskGames(root: location.root, folderName: location.folder)
        }
        let result = await withTaskCancellationHandler(operation: { await worker.value },
                                                       onCancel: { worker.cancel() })
        guard !Task.isCancelled, huskLocation()?.root == location.root else { return }
        if huskGames != result { huskGames = result }
        consumePendingHuskLaunch()
    }

    private nonisolated static func readHuskGames(root: URL, folderName: String) -> [HuskGame] {
        let fm = FileManager.default
        let interval = BloomPerformance.begin("MinimalHuskScan")
        defer { BloomPerformance.end("MinimalHuskScan", interval) }
        let directories = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return directories.compactMap { directory -> HuskGame? in
            guard !Task.isCancelled, let names = try? fm.contentsOfDirectory(atPath: directory.path),
                  names.contains(where: { $0.lowercased().hasSuffix(".apk") }) else { return nil }
            let id = directory.lastPathComponent
            var link = URLComponents()
            link.scheme = "husk"
            link.host = "open_app"
            link.queryItems = [URLQueryItem(name: "unique_identifier", value: id)]
            guard let url = link.url else { return nil }
            let label = try? String(contentsOf: directory.appendingPathComponent("label.txt"), encoding: .utf8)
            return HuskGame(key: "husk/" + folderName + "/" + id, title: label ?? id,
                            directory: directory, containerFolder: folderName, launchURL: url)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // Read the live registry directly: the immutable parent snapshot may remain
    // unchanged while an installer or embedded SideStore returns to Home.
    private var currentGuests: [LCAppModel] {
        if usesBari { return LiveContainerHomeAdapter.eligibleGuests(sharedModel.apps) }
        return sharedModel.apps + apps.filter { LiveContainerHomeAdapter.isEmbeddedSigner($0) }
    }
    private var appKeys: [String] {
        LiveContainerHomeAdapter.visibleKeys(currentGuests) + huskGames.map(\.key)
            + [Self.sideStoreKey, Self.installKey, Self.tweakStoreKey, Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey]
    }
    private var appMap: [String: LCAppModel] {
        LiveContainerHomeAdapter.modelsByKey(currentGuests)
    }
    private var hostActions: LiveContainerHomeActions {
        LiveContainerHomeActions(guests: currentGuests, open: launch, openJIT: launchWithJIT,
                                 manage: manage, uninstall: uninstall)
    }
    private func performGuest(_ command: BloomBoxHomeGuestCommand,
                              selected: LCAppModel? = nil) {
        hostActions.perform(command, selected: selected)
    }
    private var homeNavigation: BloomBoxHomeNavigation {
        BloomBoxHomeNavigation(pageCount: layout.pages.count, currentPage: page,
                               hiddenJSON: hiddenPagesJSON)
    }
    private var hiddenPageIndices: Set<Int> { homeNavigation.hidden }
    private var visiblePageIndices: [Int] { homeNavigation.visible }
    private var libraryPageIndex: Int { homeNavigation.libraryPage }
    private var recentLibraryKeys: [String] {
        (try? JSONDecoder().decode([String].self, from: Data(libraryRecentsJSON.utf8))) ?? []
    }
    private var favoriteKeys: [String] { BloomBoxHomeAppPolicy.favorites(from: favorites) }
    private var wallpaperURL: URL { BloomBoxHomeWallpaper.url }

    private var newsGameNames: [String: String] {
        var result: [String: String] = [:]
        let guests = currentGuests
        let models = LiveContainerHomeAdapter.modelsByKey(guests)
        for app in guests {
            let key = LiveContainerHomeAdapter.key(app)
            result[key] = title(key, appsByKey: models)
        }
        return result
    }

    private func gameBoxShortcut(width: CGFloat, height: CGFloat) -> some View {
        let startX = width * min(0.89, max(0.11, gameBoxShortcutX))
        let startY = height * min(0.78, max(0.16, gameBoxShortcutY))
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            openGameBox()
        } label: {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(profileAccent)
                .frame(width: 57, height: 57)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(profileAccent.opacity(0.58), lineWidth: 1.3))
                .shadow(color: profileAccent.opacity(0.28), radius: 15, y: 5)
        }
        .buttonStyle(.plain)
        .bloomBoxTourAnchor("gamebox")
        .modifier(BloomShortcutMovement(x: startX, y: startY) { delta in
            gameBoxShortcutX = min(0.89, max(0.11, (startX + delta.width) / max(1, width)))
            gameBoxShortcutY = min(0.78, max(0.16, (startY + delta.height) / max(1, height)))
        })
        .contextMenu {
            Button(BloomBoxL10n.pick("Ocultar botón GameBox", "Hide GameBox button", useEnglish: englishUI),
                   systemImage: "eye.slash") { showGameBoxShortcut = false }
        }
        .accessibilityIdentifier("bloombox.home.gamebox.shortcut")
        .accessibilityLabel(BloomBoxL10n.pick("Abrir GameBox, arrastra para mover", "Open GameBox, drag to move", useEnglish: englishUI))
    }

    private var sharedNewsPage: some View {
        BloomBoxNewsPage(openSettings: { desktopSettings = true },
                                     openGameBox: openGameBox,
                                     openInstall: openInstall,
                                     openInterface: openInterface,
                                     gameNames: newsGameNames,
                                     openShortcut: { shortcut in
                                         switch shortcut {
                                         case .apkStore: portStorePresented = true
                                         case .appStore: appStorePresented = true
                                         case .tweakStore: storeFocusedApp = nil; tweakStorePresented = true
                                         case .myTweaks: myTweaksPresented = true
                                         case .themes: themesPresented = true
                                         case .modules: modulesPresented = true
                                         case .sideStore: openSigner()
                                         case .files: newsFilesPresented = true
                                         case .ramPlus: newsRAMPresented = true
                                         case .settings: openTab(.settings)
                                         }
                                     })
    }

    // Minimal shares the Home profile inventory, orientation picker and launch
    // path, without starting desktop layout reconciliation or desktop gestures.
    var body: some View {
        launcherContent
        .environment(\.bloomBoxOpenPrivateApps, openPrivateApps)
        .sheet(item: $privateAppsSession, onDismiss: privateAppsDidDismiss) { session in
            BloomBoxPrivateAppsSheet(
                english: englishUI,
                darkIcons: darkIcons,
                close: closePrivateApps,
                select: { app in
                    guard privateAppsSession?.id == session.id,
                          privateAppsIsForeground, isCurrentPrivateAppsSession(session),
                          app.appInfo.isHidden, isInstalledHiddenApp(app) else { return }
                    pendingPrivateApp = PrivateAppSelection(
                        app: app, session: session,
                        resumeBy: ProcessInfo.processInfo.systemUptime + 3
                    )
                    privateAppsSession = nil
                },
                unhide: { app in
                    guard privateAppsSession?.id == session.id,
                          privateAppsIsForeground, isCurrentPrivateAppsSession(session),
                          app.appInfo.isHidden, isInstalledHiddenApp(app) else { return }
                    await app.toggleHidden()
                }
            )
            .environmentObject(sharedModel)
        }
        .alert(BloomBoxL10n.pick("Acceso privado", "Private access", useEnglish: englishUI), isPresented: Binding(
            get: { privateAppsError != nil },
            set: { if !$0 { privateAppsError = nil } }
        )) {
            Button(BloomBoxL10n.pick("Aceptar", "OK", useEnglish: englishUI), role: .cancel) { privateAppsError = nil }
        } message: {
            Text(privateAppsError ?? "")
        }
        .onAppear { privateAppsScenePhase = scenePhase }
        .task(id: privateAppsAwaitingForeground?.id) {
            guard let pending = privateAppsAwaitingForeground, pending.inline else { return }
            await finishInlinePrivateAppsUnlock(pending)
        }
        .onChange(of: scenePhase) { phase in
            privateAppsScenePhase = phase
            if phase == .background || (phase != .active && privateAppsInlineSession != nil) {
                closePrivateApps()
            }
            if phase == .active { resumePrivateAppsIfActive() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if privateAppsInlineSession != nil { closePrivateApps() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            closePrivateApps()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            resumePrivateAppsIfActive()
        }
        .onChange(of: themeActiveID) { _ in closePrivateApps() }
        .onChange(of: launcherPreference) { _ in closePrivateApps() }
        .onDisappear { closePrivateApps() }
        .confirmationDialog("Desinstalar aplicación", isPresented: Binding(
            get: { pendingUninstall != nil },
            set: { if !$0 { pendingUninstall = nil } }
        ), titleVisibility: .visible) {
            if let app = pendingUninstall {
                if LiveContainerHomeAdapter.isShared(app) {
                    Button("Abrir ajustes para convertir a privada") {
                        pendingUninstall = nil
                        performGuest(.manage(key: LiveContainerHomeAdapter.key(app)), selected: app)
                    }
                } else {
                    Button("Desinstalar app", role: .destructive) {
                        pendingUninstall = nil
                        performGuest(.uninstall(key: LiveContainerHomeAdapter.key(app)), selected: app)
                    }
                }
            }
            Button("Cancelar", role: .cancel) { pendingUninstall = nil }
        } message: {
            if pendingUninstall.map { LiveContainerHomeAdapter.isShared($0) } == true {
                Text("Esta app está compartida entre instancias de LiveContainer. Por seguridad, conviértela a app privada desde sus ajustes antes de desinstalarla.")
            } else {
                Text("Se quitará la app de LiveContainer y del escritorio de BloomBox. Sus carpetas de datos se conservarán. Esta acción no se puede deshacer.")
            }
        }
        .confirmationDialog(BloomBoxL10n.pick("Desinstalar app Android", "Uninstall Android app", useEnglish: englishUI), isPresented: Binding(
            get: { pendingHuskUninstall != nil },
            set: { if !$0 { pendingHuskUninstall = nil } }
        ), titleVisibility: .visible) {
            if let game = pendingHuskUninstall {
                Button(englishUI ? "Uninstall \(game.title)" : "Desinstalar \(game.title)", role: .destructive) {
                    pendingHuskUninstall = nil
                    uninstallHuskGame(game)
                }
            }
            Button(BloomBoxL10n.pick("Cancelar", "Cancel", useEnglish: englishUI), role: .cancel) {
                pendingHuskUninstall = nil
            }
        } message: {
            Text(englishUI
                 ? "The APK, its settings, and all local game data stored in Husk will be permanently deleted. This cannot be undone."
                 : "Se borrarán definitivamente la APK, sus ajustes y todos los datos locales del juego guardados en Husk. No se puede deshacer.")
        }
            .modifier(BloomBoxTopBarHost(launcher: homeTopBarStyle))
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxHuskLibraryChanged"))) { _ in refreshHuskGames() }
            // Husk can also install an APK inside its own guest process.
            // Refresh Home as soon as that guest exits, without relaunching BloomBox.
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxGuestSceneDidExit"))) { _ in
                refreshHuskGames()
            }
            .onChange(of: sharedModel.isHiddenAppUnlocked) { _ in refreshHuskGames() }
            .onChange(of: themeActiveID) { _ in refreshHuskGames() }
            .onChange(of: husk?.appInfo.relativeBundlePath) { _ in refreshHuskGames() }
            .sheet(item: $orientationGame) { game in
                VStack(spacing: 18) {
                    Text(game.title).font(.headline)
                    Text(BloomBoxL10n.pick("Orientación al abrir", "Launch orientation", useEnglish: englishUI))
                    ForEach(["portrait", "landscape", "hybrid"], id: \.self) { mode in
                        if mode != "hybrid" || !askForThisLaunch {
                            Button(orientationTitle(mode)) {
                                if !askForThisLaunch { UserDefaults.standard.set(mode, forKey: orientationKey(game)) }
                                if mode == "hybrid" { askForThisLaunch = true }
                                else { orientationGame = nil; openHuskGame(game, mode: mode) }
                            }.buttonStyle(.bordered)
                        }
                    }
                    Button(BloomBoxL10n.pick("Cancelar", "Cancel", useEnglish: englishUI)) { orientationGame = nil }
                }.padding()
            }
            .alert("Husk", isPresented: Binding(get: { huskError != nil }, set: { if !$0 { huskError = nil } })) {
                Button("OK") { huskError = nil }
            } message: { Text(huskError ?? "") }
    }

    @MainActor private func openPrivateApps() {
        authenticatePrivateApps(inline: false)
    }

    @MainActor private func authenticatePrivateApps(inline: Bool) {
        guard privateAppsAuthentication == nil, privateAppsSession == nil, privateAppsInlineSession == nil,
              !inline || minimalTools != nil,
              privateAppsIsForeground, !installInProgress else { return }
        // A fresh unlock explicitly supersedes unfinished work from the old sheet.
        privateAppsAwaitingForeground = nil
        pendingPrivateApp = nil
        let profileID = themeActiveID
        let launcher = launcherPreference
        let context = LAContext()
        var error: NSError?
        // Require device-owner authentication every time this private sheet opens.
        // Unlike the classic list's helper, never accept an unset device passcode.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            privateAppsError = englishUI
                ? "Set a device passcode to open private apps."
                : "Configura un código en el iPhone para abrir las apps privadas."
            return
        }
        privateAppsAuthentication = context
        Task { @MainActor in
            defer {
                if privateAppsAuthentication === context { privateAppsAuthentication = nil }
            }
            do {
                let reason = BloomBoxL10n.pick("Abre tus apps ocultas en BloomBox.", "Open your hidden apps in BloomBox.", useEnglish: englishUI)
                guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason),
                      privateAppsAuthentication === context else { return }
                privateAppsAwaitingForeground = PrivateAppsSession(
                    profileID: profileID, launcher: launcher, inline: inline,
                    resumeBy: ProcessInfo.processInfo.systemUptime + 3
                )
                resumePrivateAppsIfActive()
            } catch let error as LAError {
                guard privateAppsAuthentication === context else { return }
                switch error.code {
                case .userCancel, .appCancel, .systemCancel: break
                default:
                    privateAppsError = BloomBoxL10n.pick("No se pudo verificar tu identidad.", "Could not verify your identity.", useEnglish: englishUI)
                }
            } catch {
                guard privateAppsAuthentication === context else { return }
                privateAppsError = BloomBoxL10n.pick("No se pudo verificar tu identidad.", "Could not verify your identity.", useEnglish: englishUI)
            }
        }
    }

    @MainActor private func closePrivateApps() {
        privateAppsAuthentication?.invalidate()
        privateAppsAuthentication = nil
        privateAppsAwaitingForeground = nil
        pendingPrivateApp = nil
        privateAppsInlineSession = nil
        privateAppsSession = nil
    }

    @MainActor private var privateAppsIsForeground: Bool {
        privateAppsScenePhase == .active && UIApplication.shared.applicationState == .active
    }

    private func isCurrentPrivateAppsSession(_ session: PrivateAppsSession) -> Bool {
        session.profileID == themeActiveID && session.launcher == launcherPreference
    }

    private func isInstalledHiddenApp(_ app: LCAppModel) -> Bool {
        sharedModel.hiddenApps.contains { $0 === app }
    }

    @MainActor private func finishInlinePrivateAppsUnlock(_ pending: PrivateAppsSession) async {
        // LocalAuthentication may finish before the system prompt and its two
        // activation notifications settle. Wait for two foreground samples.
        var wasActive = false
        while !Task.isCancelled {
            do { try await Task.sleep(nanoseconds: 90_000_000) } catch { return }
            guard !Task.isCancelled, privateAppsAwaitingForeground?.id == pending.id,
                  isCurrentPrivateAppsSession(pending), !installInProgress else { return }
            guard ProcessInfo.processInfo.systemUptime <= pending.resumeBy else {
                privateAppsAwaitingForeground = nil
                if privateAppsIsForeground {
                    privateAppsError = BloomBoxL10n.pick(
                        "No se abrió el acceso privado. Toca el candado para intentar de nuevo.",
                        "Private access did not open. Tap the lock to try again.", useEnglish: englishUI)
                }
                return
            }
            let activeNow = privateAppsIsForeground
            if wasActive && activeNow {
                resumePrivateAppsIfActive(allowInline: true)
                return
            }
            wasActive = activeNow
        }
    }

    @MainActor private func resumePrivateAppsIfActive(allowInline: Bool = false) {
        guard privateAppsIsForeground else { return }
        if let session = privateAppsAwaitingForeground {
            guard !session.inline || allowInline else { return }
            privateAppsAwaitingForeground = nil
            guard isCurrentPrivateAppsSession(session), privateAppsSession == nil,
                  !installInProgress,
                  ProcessInfo.processInfo.systemUptime <= session.resumeBy else { return }
            if session.inline {
                guard minimalTools != nil else { return }
                privateAppsInlineSession = session
            } else {
                privateAppsSession = session
            }
        }
        openSelectedPrivateApp()
    }

    @MainActor private func privateAppsDidDismiss() {
        // Manual dismissal never stages a selection. Only launch after the
        // system sheet has finished closing and the launcher is active again.
        pendingPrivateApp?.sheetDismissed = true
        openSelectedPrivateApp()
    }

    @MainActor private func openSelectedPrivateApp() {
        guard privateAppsIsForeground, privateAppsSession == nil,
              let selection = pendingPrivateApp, selection.sheetDismissed else { return }
        pendingPrivateApp = nil
        let app = selection.app
        guard isCurrentPrivateAppsSession(selection.session), !installInProgress,
              ProcessInfo.processInfo.systemUptime <= selection.resumeBy,
              app.appInfo.isHidden, isInstalledHiddenApp(app) else { return }
        performGuest(.open(key: LiveContainerHomeAdapter.key(app), jit: false), selected: app)
    }

    @MainActor private var minimalPrivateDrawerAccess: MinimalPrivateDrawerAccess {
        let session = privateAppsInlineSession
        let permitted = privateAppsIsForeground && !installInProgress &&
            session.map { isCurrentPrivateAppsSession($0) } == true
        // UI-only indication: never expose any private app data while waiting.
        let preparing = privateAppsAwaitingForeground.map {
            $0.inline && isCurrentPrivateAppsSession($0)
        } == true && !installInProgress
        return MinimalPrivateDrawerAccess(
            unlocked: permitted,
            preparing: preparing,
            apps: permitted ? sharedModel.hiddenApps.filter { $0.appInfo.isHidden }.map { app in
                MinimalPrivateDrawerApp(
                    id: ObjectIdentifier(app), displayName: app.displayName,
                    icon: { dark in AnyView(LiveBoardIconImage(app: app, dark: dark)) },
                    launch: {
                        guard let session, privateAppsInlineSession?.id == session.id,
                              privateAppsIsForeground, !installInProgress, isCurrentPrivateAppsSession(session),
                              app.appInfo.isHidden, isInstalledHiddenApp(app) else { return }
                        closePrivateApps()
                        performGuest(.open(key: LiveContainerHomeAdapter.key(app), jit: false), selected: app)
                    },
                    unhide: {
                        guard let session, privateAppsInlineSession?.id == session.id,
                              privateAppsIsForeground, !installInProgress, isCurrentPrivateAppsSession(session),
                              app.appInfo.isHidden, isInstalledHiddenApp(app) else { return }
                        await app.toggleHidden()
                    })
            } : [],
            unlock: { authenticatePrivateApps(inline: true) },
            lock: closePrivateApps
        )
    }

    @ViewBuilder private var launcherContent: some View {
        if let minimalTools {
            BloomBoxMinimalView(apps: apps, launch: launch, openInterface: openInterface,
                                openTool: minimalTools, openGameBox: openGameBox, manage: manage, shortcut: shortcut,
                                uninstall: { pendingUninstall = $0 },
                                androidMenu: { key in
                                    guard let game = huskGames.first(where: { $0.key == key }) else { return AnyView(EmptyView()) }
                                    return AnyView(huskMenu(game, minimal: true))
                                }, openModule: minimalModule, androidApps: minimalAndroidApps,
                                launchAndroid: { key in
                                    guard husk != nil, huskGames.contains(where: { $0.key == key }) else { return }
                                    launchLibraryKey(key)
                                })
                .environment(\.minimalInstallVisible, installInProgress)
                .environment(\.minimalPrivateDrawerAccess, minimalPrivateDrawerAccess)
                .allowsHitTesting(!installInProgress && huskStartingGame == nil)
                .accessibilityHidden(installInProgress)
                .overlay { huskProgress }
                .overlay {
                    if installInProgress {
                        MinimalFlask(progress: installCompleted ? 1 : installProgress,
                                     hex: BloomBoxProfileStore.active.accentHex)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .task(id: huskScanRevision) { await loadMinimalHuskGames() }
                .onChange(of: scenePhase) { if $0 == .active { refreshHuskGames() } }
                .background(LiveBoardOrientationLock(mask: .portrait))
        } else {
            desktopContent
        }
    }

    private var minimalAndroidApps: [LiveContainerHomeAdapter.InstalledAndroidApp] {
        guard husk != nil else { return [] }
        return huskGames.map {
            .init(key: $0.key, title: $0.title, iconURL: $0.directory.appendingPathComponent("icon.png"))
        }
    }

    private func consumePendingHuskLaunch() {
        // A GameBox APK selection returns to Home, which owns Husk's
        // orientation prompt, JIT gate and native launch implementation.
        let preferences = LiveContainerPreferencesAdapter.defaults
        if let pendingKey = preferences.string(forKey: "BloomBoxPendingHuskLaunchKey") {
            preferences.removeObject(forKey: "BloomBoxPendingHuskLaunchKey")
            if huskGames.contains(where: { $0.key == pendingKey }) {
                DispatchQueue.main.async { launchLibraryKey(pendingKey) }
            } else {
                huskError = englishUI
                    ? "This Android app is no longer installed in the active profile."
                    : "Esta app Android ya no está instalada en el perfil activo."
            }
        }
    }

    @ViewBuilder private var huskProgress: some View {
        if let game = huskStartingGame {
            ZStack {
                Color.black.opacity(0.62).ignoresSafeArea()
                VStack(spacing: 16) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.system(size: 54)).foregroundStyle(profileAccent)
                    Text(englishUI ? "Starting \(game.title)" : "Iniciando \(game.title)")
                        .font(.title2.bold()).multilineTextAlignment(.center)
                    ProgressView().tint(profileAccent).scaleEffect(1.25)
                    Text(huskStartingNote)
                        .font(.subheadline).multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    if huskJITGateActive {
                        Text(BloomBoxL10n.pick("Esta pantalla se cerrará al confirmar JIT.", "This screen will close when JIT is confirmed.", useEnglish: englishUI))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(28).frame(maxWidth: 310)
                .background {
                    RoundedRectangle(cornerRadius: 30).fill(.ultraThinMaterial)
                }
            }
            .zIndex(40)
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func standardDesktop(size: CGSize, safe: EdgeInsets) -> some View {
        let style = launcherPreference == "ios" ? iosHomeAppearance : .init()
        if style.usesDockStrip {
            GeometryReader { full in
                let bottom = max(safe.bottom, full.size.height - size.height)
                let edges = EdgeInsets(top: 0, leading: safe.leading, bottom: bottom,
                                       trailing: safe.trailing)
                desktopPages(size: size, style: style, edges: edges)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        } else {
            desktopPages(size: size, style: style, edges: EdgeInsets())
        }
    }

    private func desktopPages(size: CGSize, style: BloomBoxLaunchPreferences.HomeAppearance,
                              edges: EdgeInsets) -> some View {
        // Dock belongs to each Home page, not a floating overlay.
        // Swiping to News or App Library moves the Dock away with Home.
        TabView(selection: $page) {
            sharedNewsPage
                .padding(edges)
                .tag(0)
            ForEach(visiblePageIndices, id: \.self) { index in
                BloomBoxHomeComposition(style: pageAppearance(style, index: index), profile: themeActiveID, height: size.height,
                    dockInsets: edges, largeIcons: largeIcons, editing: editing,
                    active: page == index + 1 && !pageManager && !searching && openFolder == nil,
                    movePinnedWeather: { movePinnedWeatherToGrid(on: index) },
                    search: { beginSearch() }) { available in
                    homePage(index, width: size.width, height: available)
                } navigation: {
                    pageControl(style: style)
                } dock: {
                    dock(width: size.width, homePageIndex: index, style: style).padding(.horizontal, 12)
                } shortcut: {
                    dockShortcutButton
                }
                .frame(width: size.width + edges.leading + edges.trailing, height: size.height + edges.bottom)
                .environment(\.liveBoardPageVisible, page == index + 1 && !pageManager && openFolder == nil && !searching)
                .tag(index + 1)
            }
            Group {
                if iosHomeAppearance.novaDrawer { novaStyleLibrary(width: size.width) }
                else { appLibrary(width: size.width) }
            }
            .padding(edges)
            .tag(libraryPageIndex)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .blur(radius: openFolder == nil ? 0 : 18)
        .blur(radius: searching ? 14 : 0)
        .allowsHitTesting(!searching && !installInProgress && huskStartingGame == nil)
        .accessibilityHidden(searching || installInProgress || huskStartingGame != nil)
    }

    private func pageAppearance(_ style: BloomBoxLaunchPreferences.HomeAppearance, index: Int)
        -> BloomBoxLaunchPreferences.HomeAppearance {
        guard style.widgets.showsWeather,
              placedWidgets[index, default: []].contains(where: { $0.kind == "weather" }) else { return style }
        var visible = style
        visible.widgets.showsWeather = false
        return visible
    }

    private func desktopCanvas(size: CGSize, safe: EdgeInsets) -> some View {
        ZStack(alignment: .top) {
            standardDesktop(size: size, safe: safe)
            if installInProgress {
                BloomBoxHomeInstallationNotice(progress: installProgress,
                                                completed: installCompleted,
                                                reduceMotion: reduceMotion,
                                                accentColor: profileAccent)
                .transition(.opacity)
                .zIndex(30)
            }
            huskProgress
            if aliveEnabled && aliveBooting && aliveStartupPage == page && !reduceMotion {
                BloomBoxHomeWelcome(message: aliveSplashLine, visible: aliveIntroVisible)
                    .zIndex(20)
            }
            if editing && !searching {
                BloomBoxHomeEditorToolbar(
                    exportURL: $themeExportURL,
                    addWidget: { showWidgetGallery = true },
                    customize: { iconCustomization = true },
                    exportTheme: exportCurrentTheme,
                    addPage: addPage,
                    managePages: { pageManager = true },
                    openLibrary: {
                        finishEditing()
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                            page = libraryPageIndex
                        }
                    },
                    finish: finishEditing
                )
                .zIndex(15)
            }
            if let exportError = themeExportError {
                Color.clear.frame(width: 0, height: 0).alert("Exportar tema", isPresented: Binding(
                    get: { themeExportError != nil }, set: { if !$0 { themeExportError = nil } })) {
                    Button("Aceptar", role: .cancel) { themeExportError = nil }
                } message: { Text(exportError) }
            }
            if searching { searchOverlay(height: size.height) }
            if let id = openFolder, let folder = layout.folders.first(where: { $0.id == id }) {
                folderOverlay(folder, width: size.width)
            }
            if showGameBoxShortcut && !editing && !searching &&
                !pageManager && !customizing && !desktopSettings &&
                openFolder == nil && page > 0 && page < libraryPageIndex {
                gameBoxShortcut(width: size.width, height: size.height)
                    .zIndex(16)
            }
        }
    }

    private func desktopViewport(size: CGSize, safe: EdgeInsets) -> some View {
        let appearance = launcherPreference == "ios" ? iosHomeAppearance : .init()
        return desktopCanvas(size: size, safe: safe)
            .foregroundColor(.white)
            .frame(width: size.width, height: size.height)
            .backgroundPreferenceValue(BloomBoxDockStripBounds.self) { bounds in
                // Outside the fixed viewport and TabView, with exactly the same
                // physical edges as the wallpaper, including the home indicator.
                BloomBoxDockBackdrop(wallpaper: wallpaperContent(paused: pageManager),
                    style: appearance, bounds: bounds,
                    wallpaperBlur: openFolder != nil ? 24 : ((searching || page == libraryPageIndex) ? 14 : 0),
                    libraryVisible: page == libraryPageIndex, animate: !reduceMotion)
                    .ignoresSafeArea()
            }
            .coordinateSpace(name: "bloombox.alive.viewport")
            .onPreferenceChange(BloomBoxAliveIconFrames.self) { frames in
                let viewport = CGRect(origin: .zero, size: size)
                let visible = Set(frames.compactMap { name, rect -> String? in
                    rect.width > 0 && rect.height > 0 && rect.intersects(viewport) ? name : nil
                })
                if visible != aliveVisibleIcons {
                    aliveVisibleIcons = visible
                    if let current = alivePlayfulKey, !visible.contains(current) {
                        alivePlayfulKey = nil
                        alivePlayfulActive = false
                    }
                }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                stopAlivePlayfulness()
                guard !searching, !editing, !installInProgress, huskStartingGame == nil,
                      openFolder == nil, page > 0, page < libraryPageIndex,
                      abs(value.translation.height) > abs(value.translation.width) * 1.4 else { return }
                let profileStyle = launcherPreference == "ios" ? iosHomeAppearance : .init()
                let style = pageAppearance(profileStyle, index: page - 1)
                if style.scrollsGrid(height: size.height, large: largeIcons, editing: editing) {
                    // Vertical drags in the scrolling icon grid belong to the scroll view.
                    let end = size.height - style.footerHeight(large: largeIcons)
                    if end - style.topHeight < BloomBoxLaunchPreferences.HomeAppearance.shortGridHeight ||
                        (value.startLocation.y >= style.topHeight && value.startLocation.y < end) { return }
                }
                if value.translation.height > 65 { beginSearch() }
                else if iosHomeAppearance.novaDrawer && value.translation.height < -65 {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        page = libraryPageIndex
                    }
                }
            })
    }

    private func desktopInteraction(size: CGSize, safe: EdgeInsets) -> some View {
        desktopViewport(size: size, safe: safe)
            .onChange(of: scenePhase) { phase in
                stopAlivePlayfulness()
                if phase == .active { ramPlus.refresh(); refreshHuskGames() }
                if phase == .active, #available(iOS 16.2, *) {
                    Task { await ManzanaExpiryReminderCenter.shared.synchronize() }
                }
            }
            .onChange(of: page) { _ in stopAlivePlayfulness() }
            .onChange(of: editing) { _ in stopAlivePlayfulness() }
            .onChange(of: searching) { _ in stopAlivePlayfulness() }
            .onChange(of: openFolder) { _ in stopAlivePlayfulness() }
            .onChange(of: aliveEnabled) { enabled in
                if !enabled {
                    aliveBooting = false
                    aliveIntroVisible = false
                    aliveRevealed = true
                    stopAlivePlayfulness()
                }
            }
    }

    private func desktopLibrary(size: CGSize, safe: EdgeInsets) -> some View {
        desktopInteraction(size: size, safe: safe)
            .onReceive(NotificationCenter.default.publisher(for:
                Notification.Name("BloomBoxNewInstallGiftCreated"))) { notification in
                refreshNewInstallGift(notification)
                // The install event can precede SwiftUI's next render. Reconcile on
                // the following main-queue turn once the live guest list is updated.
                DispatchQueue.main.async { reconcile() }
            }
            .onChange(of: appKeys) { _ in reconcile() }
            // Observe the installed guest registry itself, not only the parent
            // View's app array, which can stay stale while an install sheet closes.
            .onChange(of: sharedModel.apps.map { LiveContainerHomeAdapter.key($0) }) { _ in
                reconcile()
            }
            .onChange(of: layout) {
                savedLayout = $0.encoded
                page = min(page, libraryPageIndex)
            }
            .sheet(isPresented: $themesPresented) {
                BloomBoxThemeStoreView(onApply: { data in
                    try applyImportedTheme(data)
                })
            }
    }

    private func desktopDidAppear() {
        refreshHuskGames()
        ramPlus.refresh()
        Task { await tweakCatalog.refreshIfNeeded() }
        // Only a genuinely fresh Home receives the owner's Kirby preset.
        // Existing desktop layouts and user wallpapers are never overwritten.
        do {
            if let firstLayout = try BloomBoxBundledThemes.applyOnFreshInstall(
                defaults: LiveContainerPreferencesAdapter.defaults, appKeys: appKeys,
                favorites: favoriteKeys, wallpaperURL: wallpaperURL) {
                layout = firstLayout
                savedLayout = firstLayout.encoded
                syncImportedThemePreferences()
                builtInFolderMigrated = true
            }
        } catch {
            NSLog("BloomBox: couldn't load the starter theme: %@", error.localizedDescription)
        }
        layout = BloomBoxHomeLayout.decode(savedLayout)
        reconcile()
        migrateLegacyPageWidgets()
        restoreWidgetSpace()
        homeHasAppeared = true
        wallpaper = UIImage(contentsOfFile: wallpaperURL.path)
        if #available(iOS 16.2, *) {
            Task { await ManzanaExpiryReminderCenter.shared.synchronize() }
        }
        // Recover from hidden or stale pages without losing saved widgets.
        let navigation = homeNavigation
        if hiddenPagesJSON != navigation.encodedHidden {
            hiddenPagesJSON = navigation.encodedHidden
        }
        page = navigation.safePage
        startBloomBoxAlive()
        consumePendingHuskLaunch()
    }

    private func desktopStartupNotices() async {
        // Noncritical popups and status notices are intentionally quiet
        // for the first 10 seconds. App launches/security prompts are not delayed.
        do { try await Task.sleep(nanoseconds: 10_000_000_000) }
        catch { return }
        startupNoticesEnabled = true
    }

    private func desktopIdleLoop() async {
        // Task cancellation also stops this loop when the screen goes away.
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: UInt64.random(in: 9...16) * 1_000_000_000)
            } catch { break }
            guard scenePhase == .active, aliveEnabled, aliveIdleEnabled,
                  Date().timeIntervalSince(aliveLastInteraction) >= 5,
                  !reduceMotion, !aliveBooting, !editing, !searching,
                  openFolder == nil, !pageManager, !customizing,
                  !desktopSettings, !appStorePresented, !portStorePresented, !tweakStorePresented,
                  !modulesPresented, !jitSetup,
                  page > 0, page < libraryPageIndex,
                  layout.pages.indices.contains(page - 1) else { continue }
            guard triggerAliveIconTrick() else { continue }
            let selectedKey = alivePlayfulKey
            do { try await Task.sleep(nanoseconds: 620_000_000) } catch { break }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.60)) {
                alivePlayfulActive = false
            }
            do { try await Task.sleep(nanoseconds: 400_000_000) } catch { break }
            if alivePlayfulKey == selectedKey { alivePlayfulKey = nil }
        }
    }

    private func desktopLifecycle(size: CGSize, safe: EdgeInsets) -> some View {
        desktopLibrary(size: size, safe: safe)
            .onAppear(perform: desktopDidAppear)
            .task { await desktopStartupNotices() }
            .task(id: scenePhase) { await desktopIdleLoop() }
    }

    private var desktopPageManagerCover: some View {
        GeometryReader { geometry in
            ZStack {
                wallpaperBackground(paused: false)
                Color.black.opacity(0.22).ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        Button { pageManager = false } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 21, weight: .semibold))
                                .frame(width: 70, height: 45)
                                .liveBoardGlass(radius: 23)
                        }
                        .accessibilityLabel("Listo")
                    }
                    .padding(.horizontal, 25)
                    .padding(.top, 15)

                    ScrollView {
                        LazyVGrid(columns: [
                            GridItem(.flexible(), spacing: 22),
                            GridItem(.flexible(), spacing: 22)
                        ], alignment: .center, spacing: 24) {
                            ForEach([-1] + Array(layout.pages.indices), id: \.self) { index in
                                VStack(spacing: 12) {
                                    Button {
                                        if index == -1 {
                                            page = 0
                                            pageManager = false
                                        } else {
                                            selectPageFromOverview(index)
                                        }
                                    } label: {
                                        Group {
                                            if index == -1 {
                                                widgetPageMiniature()
                                            } else {
                                                pageMiniature(index)
                                                    .opacity(hiddenPageIndices.contains(index) ? 0.55 : 1)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        if index >= 0 && layout.pages.count > 1 {
                                            Button(role: .destructive) {
                                                if layout.pages[index].allSatisfy({ $0 == nil }) { removePage(index) }
                                                else { pendingPageRemoval = index }
                                            } label: { Label("Eliminar página", systemImage: "trash") }
                                        }
                                    }
                                    .accessibilityLabel(index == -1
                                        ? BloomBoxL10n.t("Página de widgets")
                                        : (englishUI ? "Page \(index + 1). Long-press to delete" : "Página \(index + 1). Mantén pulsado para eliminarla"))
                                    if index == -1 {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 29, weight: .light))
                                            .foregroundStyle(.white)
                                            .frame(width: 45, height: 42)
                                            .liveBoardGlass(radius: 22)
                                            .accessibilityLabel(BloomBoxL10n.t("Página de widgets siempre disponible"))
                                    } else {
                                        Button { togglePageVisibility(index) } label: {
                                            Image(systemName: hiddenPageIndices.contains(index)
                                                  ? "circle" : "checkmark.circle.fill")
                                                .font(.system(size: 29, weight: .light))
                                                .foregroundStyle(.white)
                                                .frame(width: 45, height: 42)
                                                .liveBoardGlass(radius: 22)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(hiddenPageIndices.contains(index)
                                            ? (englishUI ? "Show page \(index + 1)" : "Mostrar página \(index + 1)")
                                            : (englishUI ? "Hide page \(index + 1)" : "Ocultar página \(index + 1)"))
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 25)
                        .padding(.top, max(70, min(310, geometry.size.height * 0.22)))
                        .padding(.bottom, 30)
                    }
                    // Compatible with deployment targets older than iOS 16.

                    HStack(spacing: 22) {
                        Button {
                            addPage()
                        } label: {
                            Label("Añadir página", systemImage: "plus")
                        }
                        Button {
                            if layout.pages.count > 1 {
                                let index = min(max(0, page - 1), layout.pages.count - 1)
                                if layout.pages[index].allSatisfy({ $0 == nil }) { removePage(index) }
                                else { pendingPageRemoval = index }
                            }
                        } label: {
                            Label("Eliminar página", systemImage: "trash")
                        }
                        .disabled(layout.pages.count < 2)
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.plain)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 18)
                    .liveBoardGlass(radius: 24, interactive: false)
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(LinearGradient(
                                colors: [.white.opacity(0.40), .white.opacity(0.08), .white.opacity(0.24)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            ), lineWidth: 0.8)
                    }
                    .padding(.bottom, 20)
                }
            }
            .foregroundStyle(.white)
        }
        .onAppear {
            let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Manzana", isDirectory: true)
                .appendingPathComponent("widget-photo.jpg")
            miniatureWidgetPhoto = UIImage(contentsOfFile: url.path)
        }
        .confirmationDialog("Eliminar página", isPresented: Binding(
            get: { pendingPageRemoval != nil },
            set: { if !$0 { pendingPageRemoval = nil } }
        ), titleVisibility: .visible) {
            Button("Eliminar página y conservar sus iconos", role: .destructive) {
                if let index = pendingPageRemoval { removePage(index) }
                pendingPageRemoval = nil
            }
            Button("Cancelar", role: .cancel) { pendingPageRemoval = nil }
        } message: {
            Text("Los iconos se reubicarán en otra página sin desinstalar aplicaciones.")
        }
    }

    private var desktopGeometry: some View {
        GeometryReader { geometry in
            desktopLifecycle(size: geometry.size, safe: geometry.safeAreaInsets)
        }
    }

    private var desktopTourObservers: some View {
        desktopGeometry
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.focus)) { note in
            guard let intent = note.object as? String else { return }
            librarySearchFocused = false
            libraryQuery = ""
            switch intent {
            case "library":
                page = (visiblePageIndices.first ?? 0) + 1
            case "install", "context", "modules", "jit":
                let key = intent == "install" ? Self.installKey :
                    (intent == "context" ? Self.appStoreKey : Self.modulesKey)
                page = libraryPageIndex
                libraryQuery = title(key)
            case "settings": page = 0
            case "basicfinish", "done": page = (visiblePageIndices.first ?? 0) + 1
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.explore)) { note in
            guard let destination = note.object as? String, !installInProgress, huskStartingGame == nil else { return }
            switch destination {
            case "install": openInstall()
            case "appstore": appStorePresented = true
            case "apkstore": portStorePresented = true
            case "files": androidFilesPresented = true
            case "modules": modulesPresented = true
            case "jit": jitSetup = true
            case "tweaks": storeFocusedApp = nil; tweakStorePresented = true
            case "themes": themesPresented = true
            case "library": page = libraryPageIndex
            case "news": page = 0
            case "desktop": desktopSettings = true
            case "widgets": showWidgetGallery = true
            default: break
            }
        }
    }

    private var desktopStatusOverlays: some View {
        desktopTourObservers
        .overlay(alignment: .bottom) {
            if ramPlus.needsAttention && startupNoticesEnabled {
                Button { modulesPresented = true } label: {
                    Label("RAM+ solicitada, pero el permiso no está confirmado. Toca para revisar.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(14)
                        .background {
                            RoundedRectangle(cornerRadius: 18).fill(.regularMaterial)
                        }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 100)
                .accessibilityIdentifier("bloombox.ram.warning")
            }
        }
        .overlay { if importingMotionWallpaper { ProgressView("Preparando fondo…").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20)) } }
        .overlay(alignment: .top) {
            if startupNoticesEnabled, let networkNoticeText {
                HStack(spacing: 12) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(BloomBoxL10n.t(networkNoticeText))
                            .font(.system(size: 14, weight: .semibold))
                        Text("Se aplica al reiniciar BloomBox. Algunas conexiones de iCloud pueden continuar.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { self.networkNoticeText = nil }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .accessibilityLabel("Cerrar aviso")
                }
                .foregroundStyle(.white)
                .padding(14)
                .background {
                    RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial)
                }
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.25)))
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(99)
            }
        }
        .background(LiveBoardOrientationLock(mask: .portrait))
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var desktopPageControls: some View {
        desktopStatusOverlays
        .confirmationDialog("Editar icono", isPresented: Binding(
            get: { pendingRemovalKey != nil },
            set: { if !$0 { pendingRemovalKey = nil } }
        ), titleVisibility: .visible) {
            if let key = pendingRemovalKey {
                if let app = appMap[key] {
                    Button("Quitar de la pantalla de inicio", role: .destructive) {
                        removeFromHome(key)
                    }
                    if !LiveContainerHomeAdapter.isEmbeddedSigner(app) {
                        Button("Administrar o desinstalar…") {
                            pendingRemovalKey = nil
                            finishEditing()
                            performGuest(.manage(key: LiveContainerHomeAdapter.key(app)), selected: app)
                        }
                    }
                } else if layout.folders.contains(where: { $0.id == key }) {
                    Button("Deshacer carpeta", role: .destructive) {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                            layout.dissolveFolder(key)
                            reconcile()
                        }
                        pendingRemovalKey = nil
                    }
                }
            }
            Button("Cancelar", role: .cancel) { pendingRemovalKey = nil }
        } message: {
            Text("Quitar un icono del inicio no desinstala la aplicación ni borra sus datos.")
        }
        .fullScreenCover(isPresented: $pageManager) { desktopPageManagerCover }
    }

    private var desktopCollections: some View {
        desktopPageControls
        .alert("New Home category", isPresented: $addingCategory) {
            TextField("Category name", text: $categoryName)
            Button("Add") {
                let value = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty, value.count <= 30 else { return }
                homeCategories = BloomBoxHomeAppPolicy.addingCategory(value, to: homeCategories)
                if let key = categoryApp { setCategory(value, key: key) }
            }
            Button("Cancel", role: .cancel) { }
        }
        .sheet(isPresented: $desktopSettings, onDismiss: performDesktopAction) {
            if #available(iOS 16.4, *) {
                controls
                    .presentationDetents([.height(455), .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(34)
            } else if #available(iOS 16.0, *) {
                controls
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            } else {
                controls
            }
        }
        .sheet(item: $expandedLibraryCategory) { section in
            NavigationView {
                ZStack {
                    // The App Library category is a full-screen folder.
                    // Its backdrop follows the actual user wallpaper, not
                    // the previous opaque system-gray sheet background.
                    wallpaperBackground(paused: true)
                        .blur(radius: 28)
                        .overlay(Color.black.opacity(0.18))
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 4), spacing: 24) {
                            ForEach(section.keys, id: \.self) { key in
                                libraryLaunchIcon(key, size: 64, label: true)
                            }
                        }
                        .padding(20)
                    }
                }
                .navigationTitle(BloomBoxL10n.t(section.title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Listo") { expandedLibraryCategory = nil }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(item: $dockShortcutSelection) { selection in
            dockShortcutPicker(profileID: selection.id)
        }
        .sheet(isPresented: $jitSetup, onDismiss: {
            NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "jit")
        }) { LiveBoardJITSetup() }
        .sheet(isPresented: $tweakStorePresented, onDismiss: { storeFocusedApp = nil }) {
            BloomBoxTweakStore(apps: currentGuests, focusedApp: storeFocusedApp)
        }
    }

    private var desktopStoreSheets: some View {
        desktopCollections
        .sheet(isPresented: $myTweaksPresented) {
            NavigationView {
                BloomBoxMyTweaksView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: englishUI)) { myTweaksPresented = false }
                        }
                    }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $appStorePresented) {
            BloomBoxAppStore(apps: currentGuests, openSources: {
                appStorePresented = false
                openTab(.sources)
            })
        }
        .sheet(isPresented: $portStorePresented, onDismiss: {
            if let url = queuedPortAPK {
                queuedPortAPK = nil
                NotificationCenter.default.post(
                    name: Notification.Name("BloomBoxPortStoreInstallAPK"), object: url)
            }
        }) {
            BloomBoxPortStore(hasHusk: husk != nil, onAPKReady: { url in
                queuedPortAPK = url
                portStorePresented = false
            })
        }
        .fullScreenCover(isPresented: $showBariPanel) { BBSigningPanel().ignoresSafeArea() }
        .sheet(isPresented: $newsFilesPresented) {
            BloomBoxFilesHubView()
        }
        .sheet(isPresented: $androidFilesPresented) { BloomBoxFilesHubView() }
        .sheet(isPresented: $newsRAMPresented, onDismiss: {
            if newsOpenSideStoreAfterRAMDismiss {
                newsOpenSideStoreAfterRAMDismiss = false
                openSideStore()
            }
        }) {
            NavigationView {
                BloomBoxRAMPlusView {
                    newsOpenSideStoreAfterRAMDismiss = true
                    newsRAMPresented = false
                }
                .navigationTitle("RAM+")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: englishUI)) { newsRAMPresented = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $modulesPresented, onDismiss: {
            performModuleAction()
            NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "modules")
        }) {
            BloomBoxModulesPanel(apps: LiveContainerHomeAdapter.moduleGuests(currentGuests, sharedModel: sharedModel)) { destination in
                pendingModuleDestination = destination
                modulesPresented = false
            }
            .modifier(BloomBoxModulesSheetBackground())
        }
    }

    private var desktopWidgetSheets: some View {
        desktopStoreSheets
        .alert("Compatibilidad · Nivel 3 (máximo)", isPresented: $showTweakLevel3Alert) {
            Button("Instalar corrección") {
                storeFocusedApp = pendingAlertApp
                showTweakLevel3Alert = false
                tweakStorePresented = true
            }
            Button("Abrir de todas formas") {
                if let app = pendingAlertApp {
                    performGuest(.open(key: LiveContainerHomeAdapter.key(app), jit: pendingAlertJIT), selected: app)
                }
                pendingAlertApp = nil
                pendingAlertTweak = nil
            }
            Button("Cancelar", role: .cancel) {
                pendingAlertApp = nil
                pendingAlertTweak = nil
            }
        } message: {
            Text(pendingAlertTweak?.localizedAlertMessage(english: englishUI) ??
                 BloomBoxL10n.t("La app necesita una corrección de compatibilidad para abrir correctamente."))
        }
        .sheet(isPresented: $customizing) { customizeSheet }
        .sheet(isPresented: $iconCustomization) { iconCustomizationSheet }
        .sheet(isPresented: $showWidgetGallery, onDismiss: {
            // A picker cannot be presented while the gallery sheet is
            // dismissing. Launch the media choice only once it is gone.
            if let target = pendingWidgetMediaAfterGallery {
                pendingWidgetMediaAfterGallery = nil
                requestWidgetMedia(for: target)
            }
        }) {
            if page > 0 && page <= layout.pages.count {
                widgetAddSheet
            } else {
                BloomBoxWidgetGallery()
            }
        }
        .modifier(BloomBoxWidgetMediaPresentation(
            sourcePresented: $widgetMediaChoicePresented,
            photoPresented: $choosingWidgetPhoto,
            filePresented: $choosingWidgetFile,
            importing: $widgetMediaImporting,
            openPhotos: { beginWidgetMediaImport(fromPhotos: true) },
            openFiles: { beginWidgetMediaImport(fromPhotos: false) },
            cancel: { widgetMediaID = nil },
            photoResult: handleWidgetPhotoResult,
            fileResult: handleWidgetFileResult
        ))
        .sheet(isPresented: $editingWidgetNote) {
            NavigationView {
                TextEditor(text: $miniatureNote)
                    .padding()
                    .navigationTitle("Notas")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { editingWidgetNote = false }
                        }
                    }
            }.navigationViewStyle(.stack)
        }
        .alert("Widget de foto o GIF", isPresented: Binding(
            get: { widgetMediaError != nil },
            set: { if !$0 { widgetMediaError = nil } }
        )) {
            Button("Aceptar") { widgetMediaError = nil }
        } message: {
            Text(BloomBoxL10n.t(widgetMediaError ?? ""))
        }
    }

    private var desktopWallpaperSheets: some View {
        desktopWidgetSheets
        .sheet(isPresented: $choosingMotionWallpaperPhotos) {
            BloomBoxMotionWallpaperPhotosPicker { result in
                choosingMotionWallpaperPhotos = false
                guard let result else { return }
                switch result {
                case .success(let name):
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        wallpaperPreview = BloomBoxWallpaperCandidate(payload: .motion(name))
                    }
                case .failure(let error): wallpaperError = error.localizedDescription
                }
            }
        }
        .confirmationDialog(BloomBoxL10n.pick("Elegir fondo de pantalla", "Choose wallpaper", useEnglish: englishUI), isPresented: $choosingWallpaperSource, titleVisibility: .visible) {
            Button(BloomBoxL10n.pick("Fotos", "Photos", useEnglish: englishUI)) { choosingWallpaper = true }
            Button(BloomBoxL10n.pick("Archivos", "Files", useEnglish: englishUI)) { choosingMotionWallpaper = true }
            Button(BloomBoxL10n.pick("Cancelar", "Cancel", useEnglish: englishUI), role: .cancel) {}
        }
        .fileImporter(isPresented: $choosingMotionWallpaper, allowedContentTypes: [.image, .movie]) { result in
            switch result {
            case .success(let url):
                prepareWallpaper { try BloomBoxWallpaperCandidate.fromFile(url) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { wallpaperError = error.localizedDescription }
            }
        }
        .sheet(isPresented: $choosingWallpaper) {
            BloomBoxMediaPhotosPicker { data, picked in
                choosingWallpaper = false
                guard let data else {
                    if picked { wallpaperError = BloomBoxL10n.pick("No se pudo cargar la imagen.", "Unable to load image.", useEnglish: englishUI) }
                    return
                }
                prepareWallpaper(afterPhotoPicker: true) { try BloomBoxWallpaperCandidate.fromData(data) }
            }
        }
        .sheet(item: $wallpaperPreview) { candidate in
            BloomBoxWallpaperPreview(candidate: candidate, english: englishUI, apply: {
                applyWallpaper(candidate)
                wallpaperPreview = nil
            }, cancel: {
                candidate.discard()
                wallpaperPreview = nil
            })
        }
        .sheet(item: $appearanceApp) { app in LiveBoardAppAppearance(app: app.app) }
    }

    private var desktopContent: some View {
        desktopWallpaperSheets
        .modifier(BloomBoxHomeNameDialogs(
            renameKey: $renameKey, renameValue: $renameValue,
            newFolderKey: $newFolderApp, folderName: $folderName,
            englishUI: englishUI,
            onRename: { key, name in
                if let index = layout.folders.firstIndex(where: { $0.id == key }) {
                    if !name.isEmpty { layout.folders[index].name = name }
                } else if let app = appMap[key] {
                    LiveContainerHomeAdapter.rename(app, to: name, using: appCustomization)
                    layout.aliases[key] = nil
                }
            },
            onCreateFolder: { key, name in
                layout.createFolder(name: name, app: key)
                reconcile()
            }
        ))
        .alert("Wallpaper", isPresented: Binding(get: { wallpaperError != nil }, set: { if !$0 { wallpaperError = nil } })) {
            Button("OK") { wallpaperError = nil }
        } message: { Text(wallpaperError ?? "") }
        .fileImporter(isPresented: $choosingAppTweak,
                      allowedContentTypes: [.dylib, .lcFramework],
                      allowsMultipleSelection: true) { result in
            guard let app = pendingTweakApp else { return }
            switch result {
            case .success(let urls):
                installTweakFiles(urls, for: app)
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    appTweakError = error.localizedDescription
                }
            }
            pendingTweakApp = nil
        }
        .alert("No se pudo añadir el Tweak",
               isPresented: Binding(get: { appTweakError != nil },
                                    set: { if !$0 { appTweakError = nil } })) {
            Button("Aceptar") { appTweakError = nil }
        } message: {
            Text(BloomBoxL10n.t(appTweakError ?? ""))
        }
    }

    private func prepareWallpaper(afterPhotoPicker: Bool = false,
                                  load: @escaping @Sendable () throws -> BloomBoxWallpaperCandidate) {
        guard !importingMotionWallpaper else { return }
        importingMotionWallpaper = true
        Task { @MainActor in
            defer { importingMotionWallpaper = false }
            do {
                let candidate = try await Task.detached(priority: .userInitiated, operation: load).value
                if afterPhotoPicker { try? await Task.sleep(nanoseconds: 350_000_000) }
                wallpaperPreview = candidate
            } catch { wallpaperError = error.localizedDescription }
        }
    }

    private func applyWallpaper(_ candidate: BloomBoxWallpaperCandidate) {
        do {
            switch candidate.payload {
            case .photo(let data):
                guard let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                try FileManager.default.createDirectory(at: wallpaperURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: wallpaperURL, options: .atomic)
                wallpaper = image
                wallpaperStyle = "photo"
            case .motion(let name):
                installMotionWallpaper(name)
            }
        } catch {
            candidate.discard()
            wallpaperError = error.localizedDescription
        }
    }

    private func installMotionWallpaper(_ name: String) {
        let old = motionWallpaper
        motionWallpaper = name
        wallpaperStyle = "motion"
        if old != name { BloomBoxMotionMedia.remove(old) }
    }

    private func wallpaperBackground(paused: Bool) -> some View {
        wallpaperContent(paused: paused).ignoresSafeArea()
    }

    private func wallpaperContent(paused: Bool) -> BloomBoxHomeWallpaper {
        BloomBoxHomeWallpaper(style: wallpaperStyle, motion: motionWallpaper, image: wallpaper,
                              fit: wallpaperFit, dim: wallpaperDim,
                              paused: pauseWallpaper || reduceMotion || paused || customizing || wallpaperPreview != nil)
    }

    /// Native Home page management shows the wallpaper once, behind floating
    /// glass previews. A miniature is material, not another wallpaper image.
    // MARK: - App Library: final page of Manzana's Home
    // Only guests installed in LiveContainer are listed, not unrelated iOS apps.
    // Classification, favorites, recents and search are owned by BloomBox's
    // portable library policy rather than baked into the SwiftUI Home view.
    private func libraryEntries() -> [BloomBoxAppLibraryPolicy.Entry] {
        let appsByKey = appMap
        let builtIns = Set([
            Self.sideStoreKey, Self.installKey, Self.tweakStoreKey,
            Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey,
            Self.androidFilesKey
        ])
        return appKeys.map { key in
            BloomBoxAppLibraryPolicy.Entry(
                key: key,
                name: title(key, appsByKey: appsByKey),
                bundleID: appsByKey[key]?.bundleIdentifier ?? "",
                isBuiltIn: builtIns.contains(key)
            )
        } + romTiles.games.map { game in
            BloomBoxAppLibraryPolicy.Entry(key: BloomBoxROMTiles.key(game), name: game.title,
                                          bundleID: "bloombox.rpglegacy", isBuiltIn: false)
        }
    }

    private var librarySections: [LibrarySection] {
        var assigned = BloomBoxHomeAppPolicy.assignedCategories(from: categories)
        for game in romTiles.games { assigned[BloomBoxROMTiles.key(game)] = "Juegos" }
        return BloomBoxAppLibraryPolicy.sections(
            entries: libraryEntries(),
            favorites: favoriteKeys,
            recent: recentLibraryKeys,
            assigned: assigned
        ).map { LibrarySection(title: $0.title, keys: $0.keys) }
    }

    private var librarySearchMatches: [String] {
        BloomBoxAppLibraryPolicy.search(libraryEntries(), query: libraryQuery)
    }

    private func novaStyleLibrary(width: CGFloat) -> some View {
        let iconSize = min(54, max(32, (width - 32) / 5 - 12))
        let entries = libraryQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? libraryEntries().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.key)
            : librarySearchMatches
        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    libraryQuery = ""
                    librarySearchFocused = false
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        page = (visiblePageIndices.first ?? 0) + 1
                    }
                } label: {
                    Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(BloomBoxL10n.pick("Volver al inicio", "Back to Home", useEnglish: englishUI))
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    TextField(BloomBoxL10n.pick("Buscar apps", "Search apps", useEnglish: englishUI), text: $libraryQuery)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .focused($librarySearchFocused)
                        .submitLabel(.search)
                    if !libraryQuery.isEmpty {
                        Button { libraryQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(BloomBoxL10n.pick("Borrar búsqueda", "Clear search", useEnglish: englishUI))
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background(.white.opacity(0.09), in: Capsule())
                Button(action: openInstall) {
                    Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(BloomBoxL10n.pick("Instalar app", "Install app", useEnglish: englishUI))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.top, 12)
            BloomBoxPrivateAppsAccessButton(english: englishUI)
                .padding(.horizontal, 14)
            if entries.isEmpty {
                Text(BloomBoxL10n.pick("No se encontraron aplicaciones", "No matching apps", useEnglish: englishUI))
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    BloomBoxHomeDrawerGrid(style: iosHomeAppearance) {
                        ForEach(entries, id: \.self) { key in
                            libraryLaunchIcon(key, size: iconSize, label: true)
                                .frame(maxWidth: .infinity, minHeight: iconSize + 24, alignment: .top)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(red: 0.09, green: 0.10, blue: 0.12).ignoresSafeArea())
        .accessibilityIdentifier("bloombox.ios.novaDrawer")
    }

    private func appLibrary(width: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22))
                    TextField("Biblioteca de apps", text: $libraryQuery)
                        .font(.system(size: 21))
                        .disableAutocorrection(true)
                        .textInputAutocapitalization(.never)
                        .focused($librarySearchFocused)
                        .submitLabel(.search)
                    if !libraryQuery.isEmpty {
                        Button { libraryQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.accessibilityLabel("Borrar búsqueda")
                    }
                }
                .padding(.horizontal, 19)
                .frame(height: 56)
                .liveBoardGlass(radius: 28, interactive: false)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 0.7)
                }
                .contentShape(RoundedRectangle(cornerRadius: 28))
                .padding(.horizontal, 22)
                .padding(.top, 20)
                if libraryQuery.isEmpty {
                    BloomBoxPrivateAppsAccessButton(english: englishUI)
                        .padding(.horizontal, 22)
                    BloomBoxHomeDrawerGrid(style: iosHomeAppearance) {
                        ForEach(librarySections) { section in
                            VStack(spacing: 9) {
                                librarySectionTile(section)
                                Text(BloomBoxL10n.t(section.title))
                                    .font(.system(size: 14, weight: .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.horizontal, 23)
                } else if librarySearchMatches.isEmpty {
                    Text("No se encontraron aplicaciones")
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(librarySearchMatches, id: \.self) { key in
                            Button {
                                librarySearchFocused = false
                                launchLibraryKey(key)
                            } label: {
                                HStack(spacing: 14) {
                                    miniatureIcon(key, size: 43)
                                        .bloomBoxTourAnchor(key)
                                    Text(title(key))
                                        .font(.system(size: 17))
                                    Spacer()
                                }
                                .padding(8)
                            }
                            .buttonStyle(.plain)
                            .liveBoardGlass(radius: 17, interactive: false)
                        }
                    }
                    .padding(.horizontal, 22)
                }
            }
            .padding(.bottom, 80)
        }
        .onTapGesture { if librarySearchFocused { librarySearchFocused = false } }
        .accessibilityIdentifier("manzana.app-library")
    }

    private func librarySectionTile(_ section: LibrarySection) -> some View {
        GeometryReader { geometry in
            let gap: CGFloat = 8
            let pad: CGFloat = 11
            let size = (geometry.size.width - pad * 2 - gap) / 2
            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    libraryTileSlot(section, offset: 0, size: size)
                    libraryTileSlot(section, offset: 1, size: size)
                }
                HStack(spacing: gap) {
                    libraryTileSlot(section, offset: 2, size: size)
                    Button {
                        expandedLibraryCategory = section
                    } label: {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 2), spacing: 3) {
                            ForEach(3..<7, id: \.self) { index in
                                if section.keys.indices.contains(index) {
                                    miniatureIcon(section.keys[index], size: (size - 4) / 2)
                                        .frame(width: (size - 4) / 2, height: (size - 4) / 2)
                                } else {
                                    Color.white.opacity(0.07)
                                        .frame(width: (size - 4) / 2, height: (size - 4) / 2)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                            }
                        }
                    }
                    .frame(width: size, height: size)
                    .buttonStyle(.plain)
                    .accessibilityLabel(BloomBoxL10n.isEnglish ? "Open \(BloomBoxL10n.t(section.title))" : "Abrir categoría \(section.title)")
                }
            }
            .padding(pad)
            .liveBoardGlass(radius: 25, interactive: false)
            .overlay {
                RoundedRectangle(cornerRadius: 25, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(0.43), .white.opacity(0.10), .white.opacity(0.25)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ), lineWidth: 0.9)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func libraryTileSlot(_ section: LibrarySection, offset: Int, size: CGFloat) -> some View {
        if section.keys.indices.contains(offset) {
            libraryLaunchIcon(section.keys[offset], size: size, label: false)
                .frame(width: size, height: size)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }

    private func libraryLaunchIcon(_ key: String, size: CGFloat, label: Bool) -> some View {
        Button { launchLibraryKey(key) } label: {
            VStack(spacing: 5) {
                miniatureIcon(key, size: size)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
                if label {
                    Text(title(key))
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let rom = romTiles.game(for: key) { BloomBoxROMRemovalAction(game: rom) }
            else if let game = huskGames.first(where: { $0.key == key }) { huskMenu(game) }
            else if let app = appMap[key] {
                appMenu(key, app: app)
            }
        }
        .modifier(BloomBoxROMTileDrag(key: key))
        .bloomBoxTourAnchor(key)
        .accessibilityLabel(BloomBoxL10n.isEnglish ? "Open \(title(key))" : "Abrir \(title(key))")
    }


    private func requestLaunch(_ app: LCAppModel, jit: Bool = false) {
        let stableKey = LiveContainerHomeAdapter.key(app)
        guard !LiveContainerHomeAdapter.isEmbeddedSigner(app) else {
            performGuest(.open(key: stableKey, jit: false), selected: app)
            return
        }
        Task { @MainActor in
            // Don't block Launch with JIT behind a network request that can take
            // 12+ seconds and make the button look dead. Use the already verified
            // catalog now, and update it for future launches in the background.
            // The catalog is also refreshed when the Home screen appears.
            Task { await tweakCatalog.refreshIfNeeded() }
            if let tweak = tweakCatalog.criticalMissing(for: app) {
                pendingAlertApp = app
                pendingAlertTweak = tweak
                pendingAlertJIT = jit
                showTweakLevel3Alert = true
            } else {
                performGuest(.open(key: stableKey, jit: jit), selected: app)
            }
        }
    }

    private func orientationKey(_ game: HuskGame) -> String { "BloomBoxOrientation/" + game.key }
    private func orientationTitle(_ mode: String) -> String {
        switch mode {
        case "portrait": return BloomBoxL10n.pick("Vertical", "Portrait", useEnglish: englishUI)
        case "landscape": return BloomBoxL10n.pick("Horizontal", "Landscape", useEnglish: englishUI)
        default: return BloomBoxL10n.pick("Híbrido · preguntar siempre", "Hybrid · ask every time", useEnglish: englishUI)
        }
    }
    // The JIT helper may be waiting for a breakpoint from the game. Wait for
    // debugger attachment, NOT full JIT completion: delaying gameplay until
    // completion can deadlock Husk and leave the JIT UI spinning indefinitely.
    @MainActor private func waitForHuskDebugger(
        appName: String, startedAt: Date
    ) async throws -> Bool {
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            try Task.checkCancellation()
            let attempt = BloomBoxJITLogStore.shared.attempts.first {
                $0.appName == appName && $0.createdAt >= startedAt.addingTimeInterval(-1)
            }
            if let attempt {
                switch attempt.status {
                case "debugger_attached", "awaiting_guest", "completed":
                    huskStartingNote = BloomBoxL10n.pick("Depurador conectado. Abriendo el juego…", "Debugger connected. Starting the game…", useEnglish: englishUI)
                    return true
                case "failed", "interrupted", "timed_out_attached":
                    throw englishUI
                        ? "The JIT helper failed. Check Modules > JIT and retry."
                        : "El JIT falló. Revisa Módulos > JIT y vuelve a intentarlo."
                default:
                    break
                }
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        // This is NOT a JIT-success signal. Keep the helper running and
        // start the game anyway so guest breakpoints can complete its protocol.
        huskStartingNote = englishUI
            ? "JIT is still pending. Starting the game to continue…"
            : "JIT sigue pendiente. Abriendo el juego para continuar…"
        return false
    }

    // Launching gameplay is needed to trigger Husk's BRK. Waiting happens
    // AFTER delivery, so the visible gate cannot deadlock the JIT protocol.
    @MainActor private func waitForHuskJITReady(
        appName: String, startedAt: Date
    ) async throws {
        while true {
            try Task.checkCancellation()
            let attempt = BloomBoxJITLogStore.shared.attempts.first {
                $0.appName == appName && $0.createdAt >= startedAt.addingTimeInterval(-1)
            }
            if let attempt {
                switch attempt.status {
                case "jit_ready", "completed":
                    huskStartingNote = BloomBoxL10n.pick("JIT confirmado. Abriendo tu juego…", "JIT confirmed. Opening your game…", useEnglish: englishUI)
                    return
                case "failed", "interrupted", "timed_out_attached":
                    throw englishUI
                        ? "JIT was not confirmed. Check Modules > JIT to see the error and retry."
                        : "JIT no se confirmó. Revisa el error en Módulos > JIT y vuelve a intentar."
                default:
                    break
                }
            }
            // Safety fallback for a dead helper: error, never a fake success.
            if Date().timeIntervalSince(startedAt) > 315 {
                throw englishUI
                    ? "JIT did not confirm within the helper's timeout. Check the log and retry."
                    : "JIT no se confirmó antes de agotarse el tiempo. Revisa el registro e intenta otra vez."
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    // The LiveProcess scene can be a little later than the PID callback.
    // especially when the debugger is attaching. Retry only the delivery,
    // never spawn Husk a second time.
    @available(iOS 16.1, *)
    @MainActor private func deliverHuskGameLink(_ game: HuskGame) async throws -> Bool {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            try Task.checkCancellation()
            if AppSceneViewController.bloomBoxSendURL(
                game.launchURL.absoluteString, toContainer: game.containerFolder) {
                return true
            }
            try await Task.sleep(nanoseconds: 150_000_000)
        } while Date() < deadline
        return false
    }

    private func openHuskGame(_ game: HuskGame, mode: String) {
        guard let host = husk, huskGames.contains(where: { $0.key == game.key }),
              huskLaunchingKey == nil else { return }
        huskLaunchingKey = game.key
        let usageProfile = themeActiveID
        Task { @MainActor in
            defer {
                if #available(iOS 16.1, *) {
                    AppSceneViewController.bloomBoxEndStartup(forContainer: game.containerFolder)
                }
                if huskLaunchingKey == game.key { huskLaunchingKey = nil }
                huskJITGateActive = false
            }
            let appKey = host.appInfo.relativeBundlePath ?? ""
            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }.first { $0.isKeyWindow }
            let started = Date()
            huskStartingGame = game
            huskJITGateActive = false
            huskStartingNote = BloomBoxL10n.pick("Preparando Husk…", "Preparing Husk…", useEnglish: englishUI)
            do {
                // Husk reads its own settings.json; the enclosing BloomBox scene
                // needs the same mask or its portrait lock wins on iPhone.
                let url = game.directory.appendingPathComponent("settings.json")
                var settings: [String: Any] = [:]
                if FileManager.default.fileExists(atPath: url.path) {
                    guard let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
                        throw "No se pudieron leer los ajustes de Husk."
                    }
                    settings = saved
                }
                guard mode == "portrait" || mode == "landscape" else {
                    throw "Selecciona una orientación para abrir el juego."
                }
                settings["orientation"] = mode
                try JSONSerialization.data(withJSONObject: settings).write(to: url, options: .atomic)
                LiveBoardOrientation.beginGuest(appKey: appKey,
                    mask: mode == "landscape" ? .landscape : .portrait, window: window)

                let defaults = LiveContainerPreferencesAdapter.defaults
                let jitPolicy = BloomBoxJITGuestPolicy.mode(for: appKey, defaults: defaults)
                let wantsJIT = BloomBoxJITGuestPolicy.wantsJIT(
                    automatic: host.appInfo.isJITNeeded || host.appInfo.is32bit,
                    forced: nil, mode: jitPolicy)
                let builtInEnabled = defaults.object(forKey: "BloomBoxJITMainEnabled") == nil ||
                    defaults.bool(forKey: "BloomBoxJITMainEnabled")
                let stagedJIT = wantsJIT && builtInEnabled &&
                    defaults.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue
                huskJITGateActive = stagedJIT

                // Give UIKit a layout pass before LiveProcess builds its guest
                // scene; otherwise an iPhone can create it as portrait forever.
                try await Task.sleep(nanoseconds: 250_000_000)

                if #available(iOS 16.1, *), MultitaskManager.isUsing(container: game.containerFolder) {
                    // Husk is already running. Forward the game link into its
                    // existing scene without launching another JIT session.
                    guard try await deliverHuskGameLink(game) else {
                        throw englishUI ? "Husk is busy. Close its existing window and retry."
                            : "Husk está ocupado. Cierra su ventana y vuelve a intentarlo."
                    }
                } else if stagedJIT, #available(iOS 16.1, *) {
                    BloomBoxNikaidoRuntime.prepareAndroid(container: game.containerFolder, gameKey: game.key)
                    huskStartingNote = BloomBoxL10n.pick("Activando el depurador JIT…", "Starting the JIT debugger…", useEnglish: englishUI)
                    // Start Husk WITHOUT the game link so the debugger can
                    // attach first. Then forward the link on the first attach
                    // marker: some Husk JIT scripts finish only after gameplay.
                    defaults.set(MultitaskMode.virtualWindow.rawValue, forKey: "LCMultitaskMode")
                    defaults.set(true, forKey: "LCMaxOneAppOnStage")
                    UserDefaults.standard.set(true, forKey: "LCLaunchMultitaskMaximized")
                    UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
                    AppSceneViewController.bloomBoxBeginStartup(
                        forContainer: game.containerFolder, title: game.title)
                    try await host.runApp(multitask: true, containerFolderName: game.containerFolder)
                    let debuggerConnected = try await waitForHuskDebugger(
                        appName: host.appInfo.displayName(), startedAt: started)
                    if !debuggerConnected {
                        // Never mark JIT completed solely because we sent the
                        // game link. The real helper remains the source of truth.
                        NSLog("[BloomBox] Husk debugger not yet confirmed; launching guest game.")
                    }
                    MinimalUsage.record(game.key, profile: usageProfile)
                let remaining = max(0, 3 - Date().timeIntervalSince(started))
                    if remaining > 0 {
                        try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                    }
                    guard try await deliverHuskGameLink(game) else {
                        throw englishUI ? "Husk did not expose its running game scene. Close Husk and retry."
                            : "No se encontró la ventana activa de Husk. Ciérralo y vuelve a intentarlo."
                    }
                    // Husk can finish its executable-memory handshake before the
                    // debugger session ends. Only that real signal clears the UI.
                    huskStartingNote = BloomBoxL10n.pick("Esperando confirmación de JIT…", "Waiting for JIT confirmation…", useEnglish: englishUI)
                    try await waitForHuskJITReady(appName: host.appInfo.displayName(), startedAt: started)
                } else {
                    // External JIT providers do not offer a reliable local
                    // attachment signal. Preserve the existing launch path.
                    if #available(iOS 16.0, *) {
                        BloomBoxNikaidoRuntime.prepareAndroid(container: game.containerFolder, gameKey: game.key)
                    }
                    try await host.runApp(urlStr: game.launchURL.absoluteString)
                }
                if #available(iOS 16.0, *) {
                    BloomBoxNikaidoRuntime.androidDelivered(container: game.containerFolder, gameKey: game.key)
                }
                let remaining = max(0, 3 - Date().timeIntervalSince(started))
                if remaining > 0 {
                    try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                }
            } catch {
                if #available(iOS 16.0, *) {
                    BloomBoxNikaidoRuntime.cancelAndroid(container: game.containerFolder, gameKey: game.key)
                }
                LiveBoardOrientation.endGuest(appKey: appKey, window: window)
                huskError = error.localizedDescription
            }
            if huskStartingGame?.key == game.key {
                withAnimation(.easeOut(duration: 0.28)) { huskStartingGame = nil }
            }
        }
    }
    // Match Husk's TranslationLayer.remove: remove the installed app folder, not just its icon.
    // Resolve the active Husk container again at confirmation time so a stale menu or a
    // switched BloomBox profile can never delete a different container's files.
    private func uninstallHuskGame(_ game: HuskGame) {
        guard let host = husk,
              !host.isAppRunning,
              huskLaunchingKey == nil,
              huskStartingGame == nil,
              let current = huskGames.first(where: { $0.key == game.key }),
              current.directory.standardizedFileURL == game.directory.standardizedFileURL,
              let container = host.uiContainers.first(where: { $0.folderName == game.containerFolder })
        else {
            huskError = englishUI
                ? "Close Husk and make sure this game is still installed before uninstalling."
                : "Cierra Husk y comprueba que el juego siga instalado antes de desinstalarlo."
            return
        }

        let root = container.containerURL
            .appendingPathComponent("Documents/TranslationLayer", isDirectory: true)
            .standardizedFileURL
        let target = root.appendingPathComponent(game.directory.lastPathComponent, isDirectory: true)
            .standardizedFileURL
        // Only a real direct child of TranslationLayer can be removed. Refuse
        // symlinks, unexpected paths and stale model entries.
        guard target.deletingLastPathComponent() == root,
              target == game.directory.standardizedFileURL,
              !target.lastPathComponent.isEmpty,
              let properties = try? target.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              properties.isDirectory == true,
              properties.isSymbolicLink != true,
              target.resolvingSymlinksInPath().deletingLastPathComponent() ==
                  root.resolvingSymlinksInPath()
        else {
            huskError = englishUI
                ? "The Android app folder could not be verified. Nothing was deleted."
                : "No se pudo verificar la carpeta de la app Android. No se borró nada."
            refreshHuskGames()
            return
        }

        do {
            try FileManager.default.removeItem(at: target)
            UserDefaults.standard.removeObject(forKey: orientationKey(game))
            refreshHuskGames()
            layout.removePlacement(game.key)
            reconcile()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            huskError = (BloomBoxL10n.pick("No se pudo desinstalar: ", "Uninstall failed: ", useEnglish: englishUI))
                + error.localizedDescription
            refreshHuskGames()
        }
    }

    @ViewBuilder private func huskMenu(_ game: HuskGame, minimal: Bool = false) -> some View {
        ForEach(BloomBoxContextMenuPreferences.read(contextMenuOrder, nova: false).visible, id: \.self) { item in
            switch item {
            case "orientation":
                Menu(BloomBoxL10n.pick("Orientación", "Orientation", useEnglish: englishUI), systemImage: "rotate.right") {
                    ForEach(["portrait", "landscape", "hybrid"], id: \.self) { mode in
                        Button { UserDefaults.standard.set(mode, forKey: orientationKey(game)) } label: {
                            if UserDefaults.standard.string(forKey: orientationKey(game)) == mode {
                                Label(orientationTitle(mode), systemImage: "checkmark")
                            } else { Text(orientationTitle(mode)) }
                        }
                    }
                }
            case "uninstall":
                Button(role: .destructive) {
                    pendingHuskUninstall = game
                } label: { Label(BloomBoxL10n.pick("Desinstalar app", "Uninstall app", useEnglish: englishUI), systemImage: "trash") }
            default:
                if !minimal { placementMenuItem(item, key: game.key) }
            }
        }
    }

    private func launchLibraryKey(_ key: String) {
        if let rom = romTiles.games.first(where: { BloomBoxROMTiles.key($0) == key }) {
            romTiles.open(rom)
        } else if key == Self.sideStoreKey { openSigner() }
        else if key == Self.installKey { openInstall() }
        else if key == Self.tweakStoreKey { storeFocusedApp = nil; tweakStorePresented = true }
        else if key == Self.appStoreKey { appStorePresented = true }
        else if key == Self.portStoreKey { portStorePresented = true }
        else if key == Self.androidFilesKey { androidFilesPresented = true }
        else if key == Self.modulesKey { modulesPresented = true }
        else if key == Self.themesKey { themesPresented = true }
        else if let game = huskGames.first(where: { $0.key == key }) {
            let mode = UserDefaults.standard.string(forKey: orientationKey(game))
            if mode == "portrait" || mode == "landscape" { openHuskGame(game, mode: mode!) }
            else { askForThisLaunch = mode == "hybrid"; orientationGame = game }
        }
        else if let app = appMap[key] {
            if unopenedGiftKeys.contains(key) { revealGift(key) }
            else { requestLaunch(app) }
        }
    }

    private func pageMiniature(_ index: Int) -> some View {
        GeometryReader { geometry in
            let iconSize = min(34, max(15, geometry.size.width / 5.25))
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.clear)
                    .liveBoardGlass(radius: 24, interactive: false)
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    VStack(spacing: 0) {
                        if !widgets(on: index).isEmpty {
                            HStack {
                                ForEach(widgets(on: index)) { widget in
                                    Image(systemName: widget.kind == "clock" ? "clock" : widget.kind == "media" ? "photo" : "note.text")
                                        .font(.caption).frame(maxWidth: .infinity).padding(6).liveBoardGlass(radius: 8)
                                }
                            }.padding(8)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 4), spacing: 7) {
                            ForEach(0..<BloomBoxHomeLayout.capacity, id: \.self) { slot in
                                if let key = layout.pages[index][slot] {
                                    miniatureIcon(key, size: iconSize)
                                } else {
                                    Color.clear.frame(width: iconSize, height: iconSize)
                                }
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.top, 15)
                        Spacer(minLength: 3)
                        HStack(spacing: 7) {
                            ForEach(0..<4, id: \.self) { slot in
                                if layout.dock.indices.contains(slot) {
                                    miniatureIcon(layout.dock[slot], size: iconSize * 0.8)
                                } else {
                                    Color.clear.frame(width: iconSize * 0.8, height: iconSize * 0.8)
                                }
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity)
                        .liveBoardGlass(radius: 13, interactive: false)
                        .padding(.horizontal, 7)
                        .padding(.bottom, 11)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(0.52), .white.opacity(0.12), .white.opacity(0.30)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ), lineWidth: 0.9)
            }
        }
        .aspectRatio(0.54, contentMode: .fit)
        .modifier(LiveBoardEditWobble(active: pageManager && !reduceMotion,
                                     phase: 0.4, speed: 7, amplitude: 0.85))
    }

    private func widgetPageMiniature() -> some View {
        GeometryReader { geometry in
            let pad: CGFloat = 12
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.clear)
                    .liveBoardGlass(radius: 24, interactive: false)
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    VStack(spacing: 9) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(BloomBoxL10n.t("Reloj"))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                            Text(timeline.date, format: .dateTime.hour().minute())
                                .font(.system(size: 30, weight: .light, design: .rounded))
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .frame(height: geometry.size.height * 0.24)
                        .liveBoardGlass(radius: 13, interactive: false)
                        HStack(spacing: 8) {
                            Group {
                                if let photo = miniatureWidgetPhoto {
                                    Image(uiImage: photo)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.system(size: 25))
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: geometry.size.height * 0.27)
                            .clipped()
                            .liveBoardGlass(radius: 13, interactive: false)
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: "note.text")
                                Text(miniatureNote.isEmpty ? BloomBoxL10n.t("Notas") : miniatureNote)
                                    .lineLimit(3)
                            }
                            .font(.system(size: 9))
                            .padding(9)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .frame(height: geometry.size.height * 0.27)
                            .liveBoardGlass(radius: 13, interactive: false)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, pad)
                    .padding(.top, 18)
                    .padding(.bottom, 12)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(0.52), .white.opacity(0.12), .white.opacity(0.30)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ), lineWidth: 0.9)
            }
        }
        .aspectRatio(0.54, contentMode: .fit)
        .modifier(LiveBoardEditWobble(active: pageManager && !reduceMotion,
                                     phase: 0.4, speed: 7, amplitude: 0.85))
    }

    @ViewBuilder private func miniatureIcon(_ key: String, size: CGFloat) -> some View {
        if let folder = layout.folders.first(where: { $0.id == key }) {
            RoundedRectangle(cornerRadius: size * 0.23)
                .fill(.ultraThinMaterial)
                .overlay {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 2), spacing: 1) {
                        ForEach(Array(folder.apps.prefix(4)), id: \.self) { child in
                            if let app = appMap[child] {
                                LiveBoardIconImage(app: app, dark: darkIcons)
                                    .frame(width: size * 0.38, height: size * 0.38)
                                    .clipShape(RoundedRectangle(cornerRadius: 2))
                            }
                        }
                    }
                    .padding(3)
                }
                .frame(width: size, height: size)
        } else if key == Self.sideStoreKey {
            if usesBari {
                Image(systemName: "signature").font(.title).frame(width: size, height: size)
                    .foregroundStyle(.white).background(Color.indigo)
            } else if let icon = LiveContainerHomeAdapter.builtInSignerIcon(dark: darkIcons) {
                Image(uiImage: icon).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
            } else {
                Image(systemName: "square.stack.fill")
                    .frame(width: size, height: size)
            }
        } else if key == Self.modulesKey {
            BloomBoxModulesIcon(size: size)
        } else if key == Self.themesKey {
            BloomBoxThemesIcon(size: size)
        } else if key == Self.appStoreKey {
            Image(systemName: "bag.fill")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(red: 0.20, green: 0.55, blue: 0.77),
                            in: RoundedRectangle(cornerRadius: size * 0.23))
        } else if key == Self.portStoreKey {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(red: 0.42, green: 0.30, blue: 0.78),
                            in: RoundedRectangle(cornerRadius: size * 0.23))
        } else if key == Self.androidFilesKey {
            BloomBoxAndroidFolderIcon(size: size)
        } else if key == Self.tweakStoreKey {
            Image(systemName: "puzzlepiece.extension.fill")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(red: 0.48, green: 0.32, blue: 0.76),
                            in: RoundedRectangle(cornerRadius: size * 0.23))
        } else if key == Self.installKey {
            Image(systemName: "square.and.arrow.down.fill")
                .font(.system(size: size * 0.5))
                .frame(width: size, height: size)
                .background(Color.cyan, in: RoundedRectangle(cornerRadius: size * 0.23))
        } else if let rom = romTiles.games.first(where: { BloomBoxROMTiles.key($0) == key }) {
            BloomBoxROMIcon(image: romTiles.icons[rom.id], size: size)
        } else if let game = huskGames.first(where: { $0.key == key }) {
            if let image = BloomMemory.shared.android(game.directory.appendingPathComponent("icon.png")) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size)
            } else {
                Image(systemName: "gamecontroller.fill").foregroundStyle(.white)
                    .frame(width: size, height: size).background(Color.indigo)
            }
        } else if let app = appMap[key] {
            LiveBoardIconImage(app: app, dark: darkIcons)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
        } else {
            RoundedRectangle(cornerRadius: size * 0.23)
                .fill(.white.opacity(0.22))
                .frame(width: size, height: size)
        }
    }

    private func persistHiddenPages(_ indices: Set<Int>) {
        let valid = indices.filter { layout.pages.indices.contains($0) }.sorted()
        if let data = try? JSONEncoder().encode(valid), let value = String(data: data, encoding: .utf8) {
            hiddenPagesJSON = value
        }
    }

    private func togglePageVisibility(_ index: Int) {
        guard let updated = homeNavigation.toggledVisibility(at: index) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            hiddenPagesJSON = updated.encodedHidden
            page = updated.safePage
        }
    }

    private func selectPageFromOverview(_ index: Int) {
        guard let updated = homeNavigation.selectedFromOverview(index) else { return }
        hiddenPagesJSON = updated.encodedHidden
        page = updated.safePage
        pageManager = false
    }

    private var pageWidgets: [Int: [String]] {
        (try? JSONDecoder().decode([Int: [String]].self, from: Data(pageWidgetsJSON.utf8))) ?? [:]
    }
    private var placedWidgets: [Int: [BloomBoxPlacedWidget]] {
        (try? JSONDecoder().decode([Int: [BloomBoxPlacedWidget]].self,
                                   from: Data(placedWidgetsJSON.utf8))) ?? [:]
    }
    private func savePlacedWidgets(_ values: [Int: [BloomBoxPlacedWidget]]) {
        if let data = try? JSONEncoder().encode(values),
           let encoded = String(data: data, encoding: .utf8) {
            placedWidgetsJSON = encoded
        }
    }
    private func widgets(on index: Int) -> [BloomBoxPlacedWidget] {
        placedWidgets[index] ?? []
    }
    private func occupiedCells(on index: Int, excluding id: String? = nil) -> Set<Int> {
        widgets(on: index).filter { $0.id != id }.reduce(into: Set<Int>()) { cells, widget in
            cells.formUnion(BloomBoxWidgetGrid.cells(slot: widget.slot,
                           columns: widget.columns, rows: widget.rows) ?? [])
        }
    }
    private func migrateLegacyPageWidgets() {
        guard !placedWidgetsMigrated else { return }
        var all = placedWidgets
        for (index, values) in pageWidgets where layout.pages.indices.contains(index) {
            for kind in values where ["clock", "photo", "notes"].contains(kind) {
                let occupied = all[index, default: []].reduce(into: Set<Int>()) { result, widget in
                    result.formUnion(BloomBoxWidgetGrid.cells(slot: widget.slot,
                                    columns: widget.columns, rows: widget.rows) ?? [])
                }
                guard let slot = BloomBoxWidgetGrid.firstAvailable(
                    columns: 4, rows: 2, occupied: occupied) else { continue }
                var migrated = BloomBoxPlacedWidget(kind: kind == "photo" ? "media" : kind,
                                                    slot: slot, columns: 4, rows: 2)
                if kind == "photo" {
                    let oldPhoto = FileManager.default.urls(for: .applicationSupportDirectory,
                                                            in: .userDomainMask)[0]
                        .appendingPathComponent("BloomBox/widget-photo.jpg")
                    if let data = try? Data(contentsOf: oldPhoto),
                       let file = try? BloomBoxWidgetMedia.importData(data) {
                        migrated.mediaName = file
                    }
                }
                all[index, default: []].append(migrated)
            }
        }
        savePlacedWidgets(all)
        placedWidgetsMigrated = true
    }
    private func movePinnedWeatherToGrid(on index: Int) {
        guard editing, launcherPreference == "ios", page == index + 1 else { return }
        var styles = BloomBoxLaunchPreferences.HomeAppearance.load(LiveContainerPreferencesAdapter.defaults)
        guard var style = styles[themeActiveID], style.widgets.showsWeather,
              !widgets(on: index).contains(where: { $0.kind == "weather" }) else { return }
        style.widgets.showsWeather = false
        styles[themeActiveID] = style
        guard let updatedAppearance = BloomBoxLaunchPreferences.HomeAppearance.write(styles) else { return }

        let existing = Set(placedWidgets.values.joined().filter { $0.kind == "weather" }.map { $0.id })
        addPlacedWidget("weather")
        // Do not remove the pinned indicator if the placement failed.
        guard let added = widgets(on: page - 1).first(where: { $0.kind == "weather" && !existing.contains($0.id) }) else { return }
        iosHomeStyles = updatedAppearance
        selectedWidgetID = added.id
    }

    private func addPlacedWidget(_ kind: String, columns: Int = 2, rows: Int = 2, clockStyle: String? = nil) {
        guard page > 0, layout.pages.indices.contains(page - 1) else { return }
        var all = placedWidgets
        let free = BloomBoxWidgetPlacement.freePosition(
            columns: columns, rows: rows, preferredPage: page - 1,
            visiblePages: visiblePageIndices, in: all
        )
        // Invalid widget dimensions should never create an empty Home page.
        guard free != nil ||
              BloomBoxWidgetGrid.cells(slot: 0, columns: columns, rows: rows) != nil else {
            return
        }
        if free == nil {
            layout.pages.append(Array(repeating: nil, count: BloomBoxHomeLayout.capacity))
        }
        let target = free?.page ?? (layout.pages.count - 1)
        let slot = free?.slot ?? 0
        var widget = BloomBoxPlacedWidget(kind: kind, slot: slot,
                                         columns: columns, rows: rows)
        widget.clockStyle = clockStyle
        if kind == "weather" { widget.glass = false }
        all[target, default: []].append(widget)
        savePlacedWidgets(all)
        moveIconsOutOfWidgetArea()
        page = target + 1
        if kind == "media" {
            // Do not chain a second modal on top of the Add Widget gallery.
            pendingWidgetMediaAfterGallery = widget.id
        }
    }
    private func requestWidgetMedia(for id: String) {
        guard placedWidgets.values.flatMap({ $0 }).contains(where: { $0.id == id && $0.kind == "media" }) else {
            widgetMediaError = "El widget ya no está disponible. Crea uno nuevo o vuelve a intentarlo."
            return
        }
        widgetMediaID = id
        widgetMediaChoicePresented = true
    }
    private func beginWidgetMediaImport(fromPhotos: Bool) {
        // SwiftUI dismisses the confirmation dialog before opening the picker.
        // Keep widgetMediaID until the imported data is assigned.
        widgetMediaChoicePresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard widgetMediaID != nil else { return }
            if fromPhotos { choosingWidgetPhoto = true }
            else { choosingWidgetFile = true }
        }
    }
    private func handleWidgetPhotoResult(_ data: Data?, pickedItem: Bool) {
        choosingWidgetPhoto = false
        guard let data else {
            widgetMediaID = nil
            if pickedItem {
                widgetMediaError = "No pude leer esta imagen desde Fotos. Prueba con otra o impórtala desde Archivos."
            }
            return
        }
        importWidgetMedia(data: data)
    }
    private func handleWidgetFileResult(_ result: Result<URL, Error>) {
        switch result {
        case .success(let file):
            guard let target = widgetMediaID else {
                widgetMediaError = "No se encontró el widget. Vuelve a tocar la imagen para importarla."
                return
            }
            widgetMediaImporting = true
            Task {
                defer { widgetMediaImporting = false; widgetMediaID = nil }
                do {
                    let name = try await Task.detached(priority: .userInitiated) {
                        try BloomBoxWidgetMedia.importFile(file)
                    }.value
                    setWidgetMedia(target, name: name)
                } catch {
                    widgetMediaError = error.localizedDescription
                }
            }
        case .failure(let error):
            widgetMediaID = nil
            widgetMediaError = error.localizedDescription
        }
    }
    private func importWidgetMedia(data: Data) {
        guard let target = widgetMediaID else {
            widgetMediaError = "Se perdió la selección del widget. Vuelve a intentarlo."
            return
        }
        widgetMediaImporting = true
        Task {
            defer { widgetMediaImporting = false; widgetMediaID = nil }
            do {
                let name = try await Task.detached(priority: .userInitiated) {
                    try BloomBoxWidgetMedia.importData(data)
                }.value
                setWidgetMedia(target, name: name)
            } catch {
                widgetMediaError = error.localizedDescription
            }
        }
    }

    private func setWidgetMedia(_ id: String, name: String) {
        var all = placedWidgets
        var updated = false
        for index in all.keys {
            guard let position = all[index]?.firstIndex(where: { $0.id == id }) else { continue }
            all[index]?[position].mediaName = name
            updated = true
        }
        if updated {
            savePlacedWidgets(all)
        } else {
            // Never leak the import if its target was deleted mid-operation.
            if let url = BloomBoxWidgetMedia.url(for: name) {
                try? FileManager.default.removeItem(at: url)
            }
            widgetMediaError = "No se pudo asignar la imagen: el widget ya no existe."
        }
    }
    private func updateWidget(_ id: String, change: (inout BloomBoxPlacedWidget) -> Void) {
        var all = placedWidgets
        for index in all.keys {
            if let position = all[index]?.firstIndex(where: { $0.id == id }) {
                change(&all[index]![position])
                savePlacedWidgets(all)
                return
            }
        }
    }
    private func removePlacedWidget(_ id: String) {
        var all = placedWidgets
        let original = all.values.flatMap { $0 }.first { $0.id == id }
        for index in all.keys { all[index]?.removeAll { $0.id == id } }
        savePlacedWidgets(all)
        if let name = original?.mediaName,
           let file = BloomBoxWidgetMedia.url(for: name),
           !all.values.flatMap({ $0 }).contains(where: { $0.mediaName == name }) {
            try? FileManager.default.removeItem(at: file)
        }
    }
    private func resizeWidget(_ id: String, columns: Int, rows: Int) {
        guard let plan = BloomBoxWidgetPlacement.resize(
            id, columns: columns, rows: rows, in: placedWidgets
        ) else {
            widgetMediaError = "No hay espacio para ese tamaño. Prueba otra página."
            return
        }
        savePlacedWidgets(plan.pages)
        moveIconsOutOfWidgetArea()
        selectedWidgetID = id
    }

    private func movePlacedWidget(_ id: String, to targetPage: Int, slot: Int?) {
        guard layout.pages.indices.contains(targetPage) else { return }
        guard let plan = BloomBoxWidgetPlacement.move(
            id, to: targetPage, requestedSlot: slot, in: placedWidgets
        ) else {
            widgetMediaError = "No cabe ese widget en la página seleccionada."
            return
        }
        savePlacedWidgets(plan.pages)
        moveIconsOutOfWidgetArea()
        page = plan.page + 1
        selectedWidgetID = id
        UISelectionFeedbackGenerator().selectionChanged()
    }
    private func moveIconsOutOfWidgetArea() {
        layout = BloomBoxHomeIconReflow.apply(
            to: layout, widgets: placedWidgets, hiddenPages: hiddenPageIndices
        )
    }
    private func restoreWidgetSpace() { moveIconsOutOfWidgetArea() }

    private var widgetAddSheet: some View {
        NavigationView {
            List {
                Section("Relojes · BloomBox") {
                    Button { addPlacedWidget("clock", clockStyle: "minimal"); showWidgetGallery = false } label: {
                        Label("Minimalista · hora y fecha", systemImage: "clock")
                    }
                    Button { addPlacedWidget("clock", clockStyle: "flip"); showWidgetGallery = false } label: {
                        Label("Flip · números retro", systemImage: "rectangle.split.2x1")
                    }
                    Button { addPlacedWidget("clock", clockStyle: "analog"); showWidgetGallery = false } label: {
                        Label("Analógico · manecillas", systemImage: "clock.fill")
                    }
                    Button { addPlacedWidget("clock", clockStyle: "pixel"); showWidgetGallery = false } label: {
                        Label("Pixel · estilo videojuego", systemImage: "gamecontroller.fill")
                    }
                }
                Section("Añade tantos como quieras") {
                    Button { addPlacedWidget("weather"); showWidgetGallery = false } label: {
                        Label {
                            Text(BloomBoxL10n.t("Clima"))
                        } icon: {
                            if let image = BloomBoxWeatherIcon.cloudy.image {
                                Image(uiImage: image).renderingMode(.template).resizable().scaledToFit()
                                    .frame(width: 24, height: 24)
                            }
                        }
                    }.accessibilityIdentifier("bloombox.widgets.add.weather")
                    if iosHomeAppearance.city.isEmpty {
                        NavigationLink {
                            BloomBoxIPhoneAppearanceView()
                        } label: {
                            Text(BloomBoxL10n.homePhraseUI(
                                "Configurar ciudad del clima", "Set weather city", "Configurar cidade do clima"))
                        }
                    }
                    Button { addPlacedWidget("notes"); showWidgetGallery = false } label: {
                        Label("Notas", systemImage: "note.text")
                    }
                    Button { addPlacedWidget("media"); showWidgetGallery = false } label: {
                        Label("Imagen o GIF animado", systemImage: "photo.on.rectangle.angled")
                    }
                }
                Section {
                    Text("Toca un widget para seleccionarlo. Arrastra el botón de flechas para moverlo y toca ••• para cambiar tamaño, imagen o fondo. Pulsa Listo al terminar.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Añadir widget")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { showWidgetGallery = false }
                }
            }
        }.navigationViewStyle(.stack)
    }

    private func stopAlivePlayfulness() {
        aliveLastInteraction = Date()
        guard alivePlayfulKey != nil || alivePlayfulActive else { return }
        alivePlayfulKey = nil
        alivePlayfulActive = false
    }

    private func currentThemeData(localRecovery: Bool = false) throws -> Data {
        try BloomBoxThemePackage.capture(defaults: LiveContainerPreferencesAdapter.defaults,
                                          profileID: themeActiveID, wallpaperURL: wallpaperURL,
                                          localRecovery: localRecovery)
    }

    private func exportCurrentTheme() {
        do {
            let data = try currentThemeData()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("BloomBox-Theme.bbtheme")
            try data.write(to: url, options: .atomic)
            themeExportURL = url
        } catch {
            themeExportError = BloomBoxL10n.t("No se pudo exportar el tema") + ": \(error.localizedDescription)"
        }
    }

    private func syncImportedThemePreferences() {
        // Read imported values synchronously before widget reflow/first render.
        // @AppStorage also observes them on subsequent updates.
        let defaults = LiveContainerPreferencesAdapter.defaults
        iosHomeStyles = defaults.data(forKey: BloomBoxLaunchPreferences.homeAppearanceKey) ?? Data()
        placedWidgetsJSON = defaults.string(forKey: "BloomBoxPlacedWidgetsV2") ?? "{}"
        livingWidgetSettingsJSON = defaults.string(forKey: "BloomBoxLivingWidgetSettings") ?? "{}"
        widgetFallbacksJSON = defaults.string(forKey: "BloomBoxWidgetMissingAppFallbacks") ?? "{}"
        hiddenPagesJSON = defaults.string(forKey: "LiveBoardHiddenPages") ?? "[]"
        motionWallpaper = defaults.string(forKey: "ManzanaMotionWallpaper") ?? ""
        wallpaperStyle = defaults.string(forKey: "LiveBoardWallpaperStyle") ?? "black"
    }

    private func applyImportedTheme(_ data: Data) throws {
        // Validate and save a recovery copy before applying any new visual settings.
        _ = try BloomBoxThemePackage.read(data)
        let old = try currentThemeData(localRecovery: true)
        _ = try BloomBoxThemeLibrary.save(old, named: "Recovery", recovery: true)
        let newLayout = try BloomBoxThemePackage.apply(
            data, defaults: LiveContainerPreferencesAdapter.defaults,
            currentLayout: layout, appKeys: appKeys, favorites: favoriteKeys,
            wallpaperURL: wallpaperURL, profileID: themeActiveID)
        layout = newLayout
        savedLayout = newLayout.encoded
        syncImportedThemePreferences()
        wallpaper = UIImage(contentsOfFile: wallpaperURL.path)
        page = homeNavigation.firstVisiblePage
        selectedWidgetID = nil
        finishEditing()
    }

    private func aliveEligibleIconKeys() -> [String] {
        guard page > 0, page < libraryPageIndex,
              layout.pages.indices.contains(page - 1) else { return [] }

        let builtinIcons: Set<String> = [
            Self.sideStoreKey, Self.installKey, Self.tweakStoreKey,
            Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey
        ]
        // The top three rows remain visible even if TabView does not send geometry.
        // Never choose an icon hidden beneath a media/widget tile.
        let blocked = occupiedCells(on: page - 1)
        let desktopKeys = layout.pages[page - 1].enumerated().compactMap { slot, entry -> String? in
            guard let key = entry,
                  appMap[key] != nil || builtinIcons.contains(key) ||
                    layout.folders.contains(where: { $0.id == key }),
                  !blocked.contains(slot) else { return nil }
            return aliveVisibleIcons.contains(key) || slot < 12 ? key : nil
        }
        // Dock icons are visible on every home page and participate in the same random motion.
        return Array(Set(desktopKeys + layout.dock))
    }

    @discardableResult
    private func triggerAliveIconTrick() -> Bool {
        guard aliveEnabled, aliveIdleEnabled, !reduceMotion,
              !aliveBooting, !editing, !searching,
              openFolder == nil, !pageManager, scenePhase == .active,
              let chosen = aliveEligibleIconKeys().randomElement() else {
            return false
        }
        alivePlayfulKey = chosen
        alivePlayfulStyle = Int.random(in: 0...2)
        withAnimation(.spring(response: 0.22, dampingFraction: 0.36)) {
            alivePlayfulActive = true
        }
        return true
    }

    private func startBloomBoxAlive() {
        guard !aliveStartupPlayed else { return }
        aliveStartupPlayed = true
        guard aliveEnabled, !reduceMotion,
              page > 0, page < libraryPageIndex else { return }
        aliveStartupPage = page
        // Never show the same phrase on consecutive starts.
        let choices = Self.aliveSplashLines.filter { $0 != alivePreviousSplash }
        aliveSplashLine = (choices.isEmpty ? Self.aliveSplashLines : choices).randomElement()
            ?? "El desmadre está por comenzar."
        alivePreviousSplash = aliveSplashLine
        stopAlivePlayfulness()
        aliveBooting = true
        aliveIntroVisible = true
        aliveRevealed = false
        // Welcome -> transparent horizontal wave. UI stays tappable throughout.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.67) {
            guard aliveBooting else { return }
            aliveIntroVisible = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) {
                guard aliveBooting else { return }
                aliveRevealed = true
                // UIKit feedback was previously too soft and arrived without
                // preparing the engine; prewarm each clearly separated tick.
                // Four pulses only, matched to the actual Dock entrances.
                for slot in 0..<min(layout.dock.count, 4) {
                    let offset = 0.69 + Double(slot) * 0.16
                    DispatchQueue.main.asyncAfter(deadline: .now() + offset - 0.09) {
                        guard aliveBooting, aliveStartupPage == page, !reduceMotion,
                              !editing, !searching, openFolder == nil,
                              UIApplication.shared.applicationState == .active else { return }
                        let haptic = UIImpactFeedbackGenerator(style: .medium)
                        haptic.prepare()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                            guard aliveBooting, aliveStartupPage == page, !reduceMotion,
                                  !editing, !searching, openFolder == nil,
                                  UIApplication.shared.applicationState == .active else { return }
                            haptic.impactOccurred(intensity: 1.0)
                        }
                    }
                }
                // Final dock icon has entered before we end the startup gate.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.85) {
                    aliveBooting = false
                }
            }
        }
    }

    private func aliveEntrance(for pageIndex: Int, delay: Double, key: String? = nil) -> BloomBoxAliveEntrance {
        let enabled = aliveEnabled && !reduceMotion && aliveBooting &&
                      aliveStartupPage == pageIndex + 1 && page == pageIndex + 1
        return BloomBoxAliveEntrance(
            entranceEnabled: enabled, revealed: !enabled || aliveRevealed,
            delay: delay, playfulStyle: key == alivePlayfulKey ? alivePlayfulStyle : nil,
            playfulActive: key == alivePlayfulKey && alivePlayfulActive &&
                           aliveIdleEnabled && !editing && !reduceMotion
        )
    }

    private func homePage(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
        let cellWidth = (width - 28) / 4
        let pitch = min(editing ? 92 : 99,
                        max(72, (height - (editing ? 69 : 39)) / 6))
        return homeIconGrid(index, width: width, height: height)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(widgets(on: index)) { widget in
                        homeWidgetTile(widget, pageIndex: index,
                                       cellWidth: cellWidth, pitch: pitch)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
    }

    /// Keep each GIF tile in its own SwiftUI expression so the huge Home
    /// screen does not time out when type-checking drag + context menus.
    private struct LivingSettings: Codable {
        var mode: String = "float"
        var speed: Double = 75
        var travel: Double = 60
        var depth: Bool? = nil
        var glow: Bool? = nil
        var adaptiveGlass: Bool? = nil
        // Nil preserves old themes. "auto" samples the first image/GIF frame once.
        var glowColor: String? = nil
        var pixelFollowGlow: Bool? = nil
    }

    private func livingSettings(for id: String) -> LivingSettings {
        let values = (try? JSONDecoder().decode([String: LivingSettings].self,
            from: Data(livingWidgetSettingsJSON.utf8))) ?? [:]
        return values[id] ?? LivingSettings()
    }

    private func setLivingSettings(_ id: String, change: (inout LivingSettings) -> Void) {
        var values = (try? JSONDecoder().decode([String: LivingSettings].self,
            from: Data(livingWidgetSettingsJSON.utf8))) ?? [:]
        var settings = values[id] ?? LivingSettings()
        change(&settings)
        values[id] = settings
        if let data = try? JSONEncoder().encode(values),
           let json = String(data: data, encoding: .utf8) {
            livingWidgetSettingsJSON = json
        }
    }

    private func homeWidgetTile(_ widget: BloomBoxPlacedWidget,
                                pageIndex index: Int,
                                cellWidth: CGFloat, pitch: CGFloat) -> some View {
        let w = CGFloat(widget.columns) * cellWidth - 5
        let h = CGFloat(widget.rows) * pitch - 5
        let living = livingSettings(for: widget.id)
        let accent = BloomBoxWidgetGlowPalette.color(living.glowColor, for: widget)
        let pixelAccent: Color? = (living.pixelFollowGlow ?? false) && widget.clockStyle == "pixel"
            ? accent : nil
        let delay = Double(widget.slot % 4) * 0.145
            + Double(widget.slot / 4) * 0.026
        let refreshesWeather = widget.kind == "weather" && !editing && widget.tapActionKey == nil
        return Group {
            if widget.kind == "weather" {
                BloomBoxHomeWeatherBadge(style: iosHomeAppearance, profile: themeActiveID,
                    active: page == index + 1 && !editing && !searching && openFolder == nil,
                    preview: false, placed: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if widget.glass { RoundedRectangle(cornerRadius: 19).fill(.ultraThinMaterial) }
                    }
            } else {
                BloomBoxGridWidgetView(widget: widget, width: w, height: h,
                                       active: page == index + 1, clockAccentColor: pixelAccent)
            }
        }
            .allowsHitTesting(refreshesWeather)
            .frame(width: w, height: h)
            .overlay {
                // Weather owns its refresh button while browsing. Editing and
                // explicit shortcuts use the same surface as the other widgets.
                if !refreshesWeather {
                    Rectangle().fill(Color.clear).contentShape(Rectangle())
                        .onTapGesture {
                            if selectedWidgetID != widget.id { selectedWidgetID = widget.id }
                            if !editing, widget.tapActionKey != nil {
                                runWidgetTapAction(widget)
                            } else if !editing && widget.kind == "media" && widget.mediaName == nil {
                                requestWidgetMedia(for: widget.id)
                            } else if !editing {
                                enterEditMode()
                            }
                        }
                }
            }
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: 19)
                        .strokeBorder(selectedWidgetID == widget.id ? Color.cyan : Color.white.opacity(0.55),
                                      style: StrokeStyle(lineWidth: 2, dash: selectedWidgetID == widget.id ? [] : [5, 4]))
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if editing { editWidgetOptionsHandle(widget, pageIndex: index) }
            }
            .modifier(BloomBoxWidgetInteraction(editing: editing, select: {
                // Avoid invalidating the entire Home tree on every finger sample.
                if selectedWidgetID != widget.id { selectedWidgetID = widget.id }
            }, move: { translation in
                let column = min(4 - widget.columns, max(0,
                    widget.slot % 4 + Int((translation.width / cellWidth).rounded())))
                let row = min(6 - widget.rows, max(0,
                    widget.slot / 4 + Int((translation.height / pitch).rounded())))
                let slot = row * 4 + column
                guard let cells = BloomBoxWidgetGrid.cells(slot: slot, columns: widget.columns, rows: widget.rows),
                      cells.isDisjoint(with: occupiedCells(on: index, excluding: widget.id)) else {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    return
                }
                movePlacedWidget(widget.id, to: index, slot: slot)
            }, menu: {
                homeWidgetMenu(widget, pageIndex: index)
            }))
            // Position the entire interaction surface, including every gesture.
            .offset(x: 14 + CGFloat(widget.slot % 4) * cellWidth,
                    y: (editing ? 50 : 20) + CGFloat(widget.slot / 4) * pitch)
            .modifier(BloomBoxLivingMotion(mode: living.mode, speed: living.speed, travel: living.travel,
                enabled: scenePhase == .active && page == index + 1 && !editing && !reduceMotion && !searching))
            .shadow(color: (living.depth ?? false) && !editing ? Color.black.opacity(0.38) : .clear,
                    radius: (living.depth ?? false) && !editing ? 15 : 0, x: 0, y: 12)
            .shadow(color: (living.glow ?? false) && !editing ? accent.opacity(0.48) : .clear,
                    radius: (living.glow ?? false) && !editing ? 20 : 0, x: 0, y: 8)
            .overlay {
                if (living.adaptiveGlass ?? false) && widget.glass && !editing {
                    RoundedRectangle(cornerRadius: 19)
                        .strokeBorder(accent.opacity(0.34), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .zIndex(selectedWidgetID == widget.id ? 2 : 1)
            // Animate the entire interactive tile, not only its disabled
            // GIF/photo content. Editing still tracks the finger instantly.
            .modifier(aliveEntrance(for: index, delay: delay))
            .accessibilityIdentifier("bloombox.widget.\(widget.id)")
    }

    /// Normal taps launch the configured target. Editing/dragging do not.
    private func setWidgetFallback(_ id: String, value: String?) {
        var values = (try? JSONDecoder().decode([String: String].self,
            from: Data(widgetFallbacksJSON.utf8))) ?? [:]
        values[id] = value
        if let data = try? JSONEncoder().encode(values),
           let string = String(data: data, encoding: .utf8) {
            widgetFallbacksJSON = string
        }
    }

    private func runWidgetTapAction(_ widget: BloomBoxPlacedWidget) {
        guard !editing, let target = widget.tapActionKey else { return }
        switch target {
        case "widget:jit": jitSetup = true
        case "widget:desktop": desktopSettings = true
        case "widget:wallpaper": customizing = true
        case "widget:interface": openInterface()
        case "widget:apps": openManagement()
        case "widget:settings": openTab(.settings)
        case "widget:sources": openTab(.sources)
        case Self.sideStoreKey, Self.installKey, Self.tweakStoreKey,
             Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey:
            launchLibraryKey(target)
        default:
            guard let app = appMap[target] else {
                let fallbacks = (try? JSONDecoder().decode([String: String].self,
                    from: Data(widgetFallbacksJSON.utf8))) ?? [:]
                if fallbacks[widget.id] == "appstore" {
                    launchLibraryKey(Self.appStoreKey)
                } else if fallbacks[widget.id] == "installer" {
                    launchLibraryKey(Self.installKey)
                } else {
                    widgetMediaError = "La aplicación asignada no está instalada. Configura una acción alternativa en el menú del widget."
                }
                return
            }
            requestLaunch(app)
        }
    }

    private func editWidgetOptionsHandle(_ widget: BloomBoxPlacedWidget,
                                         pageIndex index: Int) -> some View {
        Menu {
            homeWidgetMenu(widget, pageIndex: index)
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.title3)
                .foregroundStyle(.white)
                .padding(7)
                .background(.black.opacity(0.72), in: Circle())
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Opciones del widget")
    }

    @ViewBuilder private func homeWidgetMenu(_ widget: BloomBoxPlacedWidget,
                                             pageIndex index: Int) -> some View {
        Menu("Acción al tocar", systemImage: "hand.tap.fill") {
            Button {
                updateWidget(widget.id) { $0.tapActionKey = nil }
            } label: { Label("Comportamiento normal", systemImage: "hand.tap") }
            Menu("Apps de BloomBox", systemImage: "square.grid.2x2.fill") {
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = Self.appStoreKey }
                } label: { Label("App Store", systemImage: "bag.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = Self.portStoreKey }
                } label: { Label("ApkStore", systemImage: "gamecontroller.fill") }
                Button(BloomBoxL10n.pick("Archivos Android", "Android Files", useEnglish: englishUI),
                       systemImage: "folder.badge.gearshape") {
                    updateWidget(widget.id) { $0.tapActionKey = Self.androidFilesKey }
                }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = Self.modulesKey }
                } label: { Label("Módulos", systemImage: "square.stack.3d.up.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = Self.tweakStoreKey }
                } label: { Label("Tweak Store", systemImage: "puzzlepiece.extension.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = Self.sideStoreKey }
                } label: { Label(usesBari ? "BariStore" : "SideStore", systemImage: usesBari ? "signature" : "square.stack.3d.up.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = Self.installKey }
                } label: { Label("Instalar app", systemImage: "square.and.arrow.down.fill") }
            }
            Menu("Herramientas y módulos", systemImage: "slider.horizontal.3") {
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = "widget:jit" }
                } label: { Label("JIT", systemImage: "bolt.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = "widget:desktop" }
                } label: { Label("Escritorio", systemImage: "square.grid.3x3.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = "widget:wallpaper" }
                } label: { Label("Wallpapers", systemImage: "photo.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = "widget:interface" }
                } label: { Label("Personalizar interfaz", systemImage: "paintbrush.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = "widget:apps" }
                } label: { Label("Administrar apps", systemImage: "square.grid.2x2.fill") }
                Button {
                    updateWidget(widget.id) { $0.tapActionKey = "widget:settings" }
                } label: { Label("Ajustes", systemImage: "gearshape.fill") }
            }
            Menu("Abrir app instalada", systemImage: "app.badge") {
                ForEach(appKeys.filter { appMap[$0] != nil }.sorted {
                    title($0).localizedCaseInsensitiveCompare(title($1)) == .orderedAscending
                }, id: \.self) { key in
                    Button(title(key)) {
                        updateWidget(widget.id) { $0.tapActionKey = key }
                    }
                }
            }
        }
        if let target = widget.tapActionKey, !target.hasPrefix("widget:"),
           !target.hasPrefix("manzana:") {
            Menu("Si falta la app", systemImage: "arrow.triangle.branch") {
                Button {
                    setWidgetFallback(widget.id, value: "appstore")
                } label: { Label("Abrir App Store de BloomBox", systemImage: "bag.fill") }
                Button {
                    setWidgetFallback(widget.id, value: "installer")
                } label: { Label("Abrir instalador de BloomBox", systemImage: "square.and.arrow.down") }
                Button {
                    setWidgetFallback(widget.id, value: nil)
                } label: { Label("Solo mostrar aviso", systemImage: "exclamationmark.bubble") }
            }
        }
        Button {
            selectedWidgetID = widget.id
            enterEditMode()
        } label: { Label("Mover widget", systemImage: "hand.draw.fill") }
        if widget.kind == "notes" {
            Button {
                editingWidgetNote = true
            } label: { Label("Editar nota", systemImage: "square.and.pencil") }
        }
        if widget.kind == "media" {
            Button {
                requestWidgetMedia(for: widget.id)
            } label: { Label("Cambiar imagen o GIF", systemImage: "photo.badge.plus") }
            Button(englishUI ? (widget.fill ? "Show full image" : "Fill widget")
                             : (widget.fill ? "Mostrar imagen completa" : "Rellenar widget"),
                   systemImage: "arrow.up.left.and.arrow.down.right") {
                updateWidget(widget.id) { $0.fill.toggle() }
            }
        }
        if widget.kind == "clock" {
            Menu("Estilo de reloj", systemImage: "clock") {
                Button("Minimalista") { updateWidget(widget.id) { $0.clockStyle = "minimal" } }
                Button("Flip retro") { updateWidget(widget.id) { $0.clockStyle = "flip" } }
                Button("Analógico") { updateWidget(widget.id) { $0.clockStyle = "analog" } }
                Button("Pixel") { updateWidget(widget.id) { $0.clockStyle = "pixel" } }
            }
            Menu("Color del reloj", systemImage: "paintpalette") {
                Button("Blanco") { updateWidget(widget.id) { $0.clockTint = "white" } }
                Button("Menta") { updateWidget(widget.id) { $0.clockTint = "mint" } }
                Button("Rosa") { updateWidget(widget.id) { $0.clockTint = "pink" } }
                Button("Ámbar") { updateWidget(widget.id) { $0.clockTint = "amber" } }
            }
            Menu("Formato de hora", systemImage: "textformat.123") {
                Button("24 horas") { updateWidget(widget.id) { $0.clock24Hour = true } }
                Button("12 horas") { updateWidget(widget.id) { $0.clock24Hour = false } }
            }
            if widget.clockStyle == "pixel" {
                Menu("Brillo Pixel Time", systemImage: "sun.max") {
                    ForEach([0, 25, 50, 75, 100], id: \.self) { value in
                        Button("\(value)%") {
                            updateWidget(widget.id) { $0.pixelGlow = Double(value) / 100 }
                        }
                    }
                }
                Button("Animar barra Pixel Time · activar/desactivar") {
                    updateWidget(widget.id) { $0.pixelAnimatedBar = !($0.pixelAnimatedBar ?? false) }
                }
                Button((livingSettings(for: widget.id).pixelFollowGlow ?? false)
                    ? "Pixel Time: volver a su color original"
                    : "Pixel Time: usar el color del brillo") {
                    setLivingSettings(widget.id) { $0.pixelFollowGlow = !($0.pixelFollowGlow ?? false) }
                }
            }
        }
        Menu("Living Widget · Movimiento", systemImage: "sparkles.rectangle.stack") {
            Button("Sin movimiento") { setLivingSettings(widget.id) { $0.mode = "none" } }
            Button("Flotar ↕") { setLivingSettings(widget.id) { $0.mode = "float" } }
            Button("Izquierda y derecha ↔") { setLivingSettings(widget.id) { $0.mode = "horizontal" } }
            Button("Paseo suave ✦") { setLivingSettings(widget.id) { $0.mode = "wander" } }
            Menu("Velocidad") {
                ForEach([10, 25, 50, 75, 100], id: \.self) { value in
                    Button("\(value)%") { setLivingSettings(widget.id) { $0.speed = Double(value) } }
                }
            }
            Menu("Recorrido") {
                ForEach([10, 25, 40, 60, 80, 100], id: \.self) { value in
                    Button("\(value)%") { setLivingSettings(widget.id) { $0.travel = Double(value) } }
                }
            }
        }
        Menu("Profundidad y cristal", systemImage: "square.3.layers.3d") {
            Button("Sombra flotante · activar/desactivar") {
                setLivingSettings(widget.id) { $0.depth = !($0.depth ?? false) }
            }
            Button("Brillo inferior · activar/desactivar") {
                setLivingSettings(widget.id) { $0.glow = !($0.glow ?? false) }
            }
            Button("Borde del color del brillo · activar/desactivar") {
                setLivingSettings(widget.id) { $0.adaptiveGlass = !($0.adaptiveGlass ?? false) }
            }
            Menu("Color del brillo", systemImage: "paintpalette.fill") {
                Button("Automático · imagen o reloj") {
                    setLivingSettings(widget.id) { $0.glowColor = "auto"; $0.glow = true }
                }
                Button("Menta") {
                    setLivingSettings(widget.id) { $0.glowColor = "mint"; $0.glow = true }
                }
                Button("Azul") {
                    setLivingSettings(widget.id) { $0.glowColor = "blue"; $0.glow = true }
                }
                Button("Rosa") {
                    setLivingSettings(widget.id) { $0.glowColor = "pink"; $0.glow = true }
                }
                Button("Ámbar") {
                    setLivingSettings(widget.id) { $0.glowColor = "amber"; $0.glow = true }
                }
                Button("Rojo") {
                    setLivingSettings(widget.id) { $0.glowColor = "red"; $0.glow = true }
                }
                Button("Blanco") {
                    setLivingSettings(widget.id) { $0.glowColor = "white"; $0.glow = true }
                }
            }
        }
        Menu("Tamaño del widget", systemImage: "arrow.up.left.and.arrow.down.right") {
            Button("Pequeño · 1×1") { resizeWidget(widget.id, columns: 1, rows: 1) }
            Button("Cuadrado · 2×2") { resizeWidget(widget.id, columns: 2, rows: 2) }
            Button("Ancho · 4×2") { resizeWidget(widget.id, columns: 4, rows: 2) }
            Button("Grande · 4×4") { resizeWidget(widget.id, columns: 4, rows: 4) }
        }
        Button(widget.glass ? "Sin Liquid Glass" : "Activar Liquid Glass",
               systemImage: "square.on.square") {
            updateWidget(widget.id) { $0.glass.toggle() }
        }
        Menu("Mover a página", systemImage: "rectangle.on.rectangle") {
            ForEach(layout.pages.indices, id: \.self) { target in
                Button(englishUI ? "Page \(target + 1)" : "Página \(target + 1)") {
                    movePlacedWidget(widget.id, to: target, slot: nil)
                }.disabled(target == index)
            }
        }
        Button(role: .destructive) {
            removePlacedWidget(widget.id)
        } label: { Label("Eliminar widget", systemImage: "trash") }
    }

    private func homeIconGrid(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
        let occupied = occupiedCells(on: index)
        let models = appMap
        let cellWidth = (width - 28) / 4
        let pitch = min(editing ? 92 : 99, max(72, (height - (editing ? 69 : 39)) / 6))
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<4, id: \.self) { column in
                        let slot = row * 4 + column
                        let key = layout.pages[index][slot]
                        ZStack(alignment: .top) {
                            if let key, !occupied.contains(slot) {
                                homeItem(key, showLabel: !largeIcons, models: models)
                                    .modifier(aliveEntrance(for: index,
                                        delay: Double(column) * 0.145 + Double(row) * 0.026,
                                        key: key))
                                    .background {
                                        GeometryReader { iconGeometry in
                                            Color.clear.preference(
                                                key: BloomBoxAliveIconFrames.self,
                                                value: page == index + 1
                                                    ? [key: iconGeometry.frame(in: .named("bloombox.alive.viewport"))]
                                                    : [:])
                                        }
                                    }
                                    .transition(reduceMotion ? .opacity : .scale(scale: 0.25).combined(with: .opacity))
                            }
                            else {
                                Color.clear.frame(width: largeIcons ? 76 : 64, height: largeIcons ? 76 : 80)
                                    .contentShape(Rectangle())
                                    .onLongPressGesture(minimumDuration: 0.48, maximumDistance: 14, perform: enterEditMode)
                            }
                        }
                        .frame(width: cellWidth, height: pitch, alignment: .top)
                        .contentShape(Rectangle())
                        .onDrop(of: [UTType.text], delegate: LiveBoardMoveDropDelegate { providers in
                            acceptHomeDrop(providers, pageIndex: index, slot: slot)
                        })
                    }
                }
            }
            Spacer(minLength: 0)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.48, maximumDistance: 14, perform: enterEditMode)
        }
        .padding(.horizontal, 14)
        .padding(.top, editing ? 50 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            // Background hit-testing only: gestures on app icons keep their context menus.
            Color.clear.contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.48, maximumDistance: 14, perform: enterEditMode)
        }
    }

    private func homeItem(_ key: String, showLabel: Bool, models: [String: LCAppModel]) -> some View {
        Group {
            if let folder = layout.folders.first(where: { $0.id == key }) {
                folderIcon(folder, showLabel: showLabel, models: models)
            } else if [Self.sideStoreKey, Self.installKey, Self.tweakStoreKey, Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey].contains(key) {
                shortcutIcon(key, showLabel: showLabel)
            } else if let game = huskGames.first(where: { $0.key == key }) {
                if unopenedGiftKeys.contains(key) && !editing {
                    BloomBoxHomeGiftIcon(name: game.title, size: largeIcons ? 76 : 64,
                                         showLabel: showLabel, reduceMotion: reduceMotion) {
                        revealGift(key)
                    }
                } else {
                    Button { if !editing { launchLibraryKey(key) } } label: {
                        VStack(spacing: 4) {
                            miniatureIcon(key, size: largeIcons ? 76 : 64)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            if showLabel { Text(game.title).font(.caption).lineLimit(1).foregroundStyle(.white) }
                        }
                    }.buttonStyle(LiveBoardHomePressStyle(reduceMotion: reduceMotion))
                    .contextMenu { huskMenu(game) }
                }
            } else if let app = models[key] {
                if unopenedGiftKeys.contains(key) && !editing {
                    BloomBoxHomeGiftIcon(name: title(key, appsByKey: models), size: largeIcons ? 76 : 64,
                                         showLabel: showLabel, reduceMotion: reduceMotion) {
                        revealGift(key)
                    }
                } else {
                    LiveBoardHomeIcon(app: app, title: title(key, appsByKey: models), size: largeIcons ? 76 : 64,
                                      showLabel: showLabel, dark: darkIcons, editing: editing,
                                      reduceMotion: reduceMotion, action: {
                        if editing { return }
                        requestLaunch(app)
                    })
                    .contextMenu { appMenu(key, app: app) }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if editing && (models[key] != nil || layout.folders.contains(where: { $0.id == key })) {
                Button { pendingRemovalKey = key } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.9))
                        .frame(width: 25, height: 25)
                        .background(Circle().fill(Color(white: 0.82)))
                }
                .buttonStyle(.plain)
                .offset(x: -7, y: -8)
                .zIndex(2)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
                .accessibilityLabel(BloomBoxL10n.isEnglish ? "Remove options for \(title(key, appsByKey: models))" : "Opciones para quitar \(title(key, appsByKey: models))")
            }
        }
        .onDrag { NSItemProvider(object: key as NSString) }
        .accessibilityIdentifier("home.icon.\(key)")
    }

    private func shortcutIcon(_ key: String, showLabel: Bool) -> some View {
        let size: CGFloat = largeIcons ? 76 : 64
        let isSideStore = key == Self.sideStoreKey
        let isTweakStore = key == Self.tweakStoreKey
        let isAppStore = key == Self.appStoreKey
        let isPortStore = key == Self.portStoreKey
        let isAndroidFiles = key == Self.androidFilesKey
        let isModules = key == Self.modulesKey
        let isThemes = key == Self.themesKey
        return Button {
            guard !editing else { return }
            if isSideStore { openSigner() }
            else if isTweakStore { tweakStorePresented = true }
            else if isAppStore { appStorePresented = true }
            else if isPortStore { portStorePresented = true }
            else if isAndroidFiles { androidFilesPresented = true }
            else if isModules { modulesPresented = true }
            else if isThemes { themesPresented = true }
            else { openInstall() }
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    if isModules {
                        BloomBoxModulesIcon(size: size)
                    } else if isThemes {
                        BloomBoxThemesIcon(size: size)
                    } else if isAndroidFiles {
                        BloomBoxAndroidFolderIcon(size: size)
                    } else {
                        RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                            .fill(isSideStore ? Color(red: 0.14, green: 0.26, blue: 0.69)
                                               : isTweakStore ? Color(red: 0.48, green: 0.32, blue: 0.76)
                                               : isAppStore ? Color(red: 0.20, green: 0.55, blue: 0.77)
                                               : isPortStore ? Color(red: 0.42, green: 0.30, blue: 0.78)
                                               : Color(red: 0.12, green: 0.58, blue: 0.76))
                        if isSideStore && usesBari {
                            Image(systemName: "signature").font(.title).foregroundStyle(.white)
                        } else if isSideStore, let icon = LiveContainerHomeAdapter.builtInSignerIcon(dark: darkIcons) {
                            Image(uiImage: icon).resizable().scaledToFill()
                                .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
                        } else {
                            Image(systemName: isSideStore ? "square.stack.3d.up.fill" : isTweakStore ? "puzzlepiece.extension.fill" : isAppStore ? "bag.fill" : isPortStore ? "gamecontroller.fill" : "square.and.arrow.down.fill")
                                .font(.system(size: size * 0.44, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .frame(width: size, height: size)
                .modifier(BloomBoxIconTreatment())
                .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
                .modifier(LiveBoardEditWobble(active: editing && !reduceMotion,
                         phase: isSideStore ? 0.7 : 2.1))
                if showLabel {
                    Text(title(key))
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                        .frame(width: 82)
                }
            }
        }
        .buttonStyle(LiveBoardHomePressStyle(reduceMotion: reduceMotion))
        .contextMenu { placementMenu(key) }
        .bloomBoxTourAnchor(key)
        .accessibilityLabel(isThemes ? BloomBoxL10n.t("Temas") : title(key))
    }

    @ViewBuilder private func placementMenu(_ key: String) -> some View {
        ForEach(BloomBoxContextMenuPreferences.read(contextMenuOrder, nova: false).visible, id: \.self) { item in
            placementMenuItem(item, key: key)
        }
    }

    @ViewBuilder private func placementMenuItem(_ item: String, key: String) -> some View {
        switch item {
        case "edit":
            Button {
                enterEditMode()
            } label: { Label(BloomBoxL10n.pick("Editar pantalla de inicio", "Edit Home Screen", useEnglish: englishUI), systemImage: "square.grid.3x3") }
        case "dock":
            if layout.dock.contains(key) {
                Button {
                    layout.place(key, on: max(0, page - 1)); reconcile()
                } label: { Label(BloomBoxL10n.pick("Mover al escritorio", "Remove from Dock", useEnglish: englishUI), systemImage: "rectangle.bottomthird.inset.filled") }
            } else if layout.dock.count < 4 {
                Button {
                    layout.putInDock(key); reconcile()
                } label: { Label(BloomBoxL10n.pick("Añadir al Dock", "Add to Dock", useEnglish: englishUI), systemImage: "rectangle.bottomthird.inset.filled") }
            }
        case "page":
            Menu(BloomBoxL10n.pick("Mover a página", "Move to page", useEnglish: englishUI), systemImage: "rectangle.on.rectangle") {
                ForEach(layout.pages.indices, id: \.self) { index in
                    Button(englishUI ? "Page \(index + 1)" : "Página \(index + 1)") {
                        layout.place(key, on: index); page = index + 1; reconcile()
                    }
                }
            }
        case "folder":
            Menu(BloomBoxL10n.pick("Carpeta", "Folder", useEnglish: englishUI), systemImage: "folder") {
                Button {
                    newFolderApp = key
                    folderName = "BloomBox"
                } label: { Label(BloomBoxL10n.pick("Nueva carpeta", "New Folder", useEnglish: englishUI), systemImage: "folder.badge.plus") }
                ForEach(layout.folders) { folder in
                    Button {
                        layout.put(key, in: folder.id)
                        reconcile()
                    } label: { Label(folder.name, systemImage: "folder") }
                }
                if layout.folders.contains(where: { $0.apps.contains(key) }) {
                    Button {
                        layout.place(key, on: max(0, page - 1))
                        reconcile()
                    } label: { Label(BloomBoxL10n.pick("Sacar de carpeta", "Move Out of Folder", useEnglish: englishUI), systemImage: "folder.badge.minus") }
                }
            }
        default: EmptyView()
        }
    }

    private func appMenu(_ key: String, app: LCAppModel) -> some View {
        // The presentation reads only stable menu state. Host-specific calls
        // remain here until a LiveContainer adapter replaces this bridge.
        let guest = LiveContainerHomeAdapter.snapshot(app, displayName: title(key))
        // Touching a label refreshes the current context menu selection.
        _ = mediaTagsVersion
        _ = simultaneousAudioVersion
        let menuState = BloomBoxHomeContextMenu.State(
            isRunning: guest.isRunning,
            isSigning: guest.isSigning,
            isSideStore: guest.isEmbeddedSigner,
            englishUI: englishUI,
            isFavorite: favoriteKeys.contains(key),
            isInDock: layout.dock.contains(key),
            dockHasSpace: layout.dock.count < BloomBoxHomeLayout.dockCapacity,
            isInFolder: layout.folders.contains { $0.apps.contains(key) },
            networkBlocked: guest.isNetworkBlocked,
            simultaneousAudioEnabled: BloomBoxAudioMixStore.isEnabled(
                for: app.bundleIdentifier,
                defaults: LiveContainerPreferencesAdapter.defaults),
            pageIndices: Array(layout.pages.indices),
            folders: layout.folders.map { .init(id: $0.id, name: $0.name) },
            categories: BloomBoxHomeAppPolicy.categoryNames(from: homeCategories),
            mediaTag: BloomBoxMediaTagStore.selection(
                for: app.bundleIdentifier,
                defaults: LiveContainerPreferencesAdapter.defaults),
            menuOrder: BloomBoxContextMenuPreferences.read(contextMenuOrder, nova: false).visible
        )
        let actions = BloomBoxHomeContextMenu.Actions(
            launch: { requestLaunch(app) },
            launchJIT: launchWithJIT == nil ? nil : { requestLaunch(app, jit: true) },
            editHome: { enterEditMode() },
            rename: { renameValue = title(key); renameKey = key },
            changeIcon: { appearanceApp = LiveBoardAppearanceSelection(app: app) },
            toggleFavorite: {
                favorites = BloomBoxHomeAppPolicy.toggledFavorite(key, in: favorites)
            },
            moveToHome: { layout.place(key, on: max(0, page - 1)); reconcile() },
            moveToDock: { layout.putInDock(key); reconcile() },
            moveToPage: { index in layout.place(key, on: index); reconcile() },
            newPage: {
                let target = layout.pages.count
                layout.place(key, on: target)
                page = target + 1
                reconcile()
            },
            newFolder: { newFolderApp = key; folderName = "Apps" },
            moveToFolder: { folder in layout.put(key, in: folder); reconcile() },
            removeFromFolder: { layout.place(key, on: max(0, page - 1)); reconcile() },
            setCategory: { value in setCategory(value, key: key) },
            newCategory: { categoryApp = key; categoryName = ""; addingCategory = true },
            setMediaTag: { tag in
                BloomBoxMediaTagStore.set(tag, for: app.bundleIdentifier,
                                           defaults: LiveContainerPreferencesAdapter.defaults)
                mediaTagsVersion &+= 1
            },
            toggleNetwork: {
                let blocked = LiveContainerHomeAdapter.toggleNetwork(app)
                let name = guest.displayName
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    showNetworkNotice(blocked
                        ? (englishUI ? "Internet disabled for «\(name)»." : "«\(name)» ya no contará con acceso a Internet.")
                        : (englishUI ? "Internet restored for «\(name)»." : "«\(name)» volverá a tener acceso a Internet."))
                }
            },
            toggleSimultaneousAudio: {
                let previous = BloomBoxAudioMixStore.isEnabled(
                    for: app.bundleIdentifier,
                    defaults: LiveContainerPreferencesAdapter.defaults)
                BloomBoxAudioMixStore.setEnabled(!previous,
                    for: app.bundleIdentifier,
                    defaults: LiveContainerPreferencesAdapter.defaults)
                simultaneousAudioVersion &+= 1
                showNetworkNotice(englishUI
                    ? "Audio mixing \(!previous ? "enabled" : "disabled") for «\(guest.displayName)». Reopen the app to apply."
                    : "Audio simultáneo \(!previous ? "activado" : "desactivado") para «\(guest.displayName)». Vuelve a abrir la app.")
            },
            addTweak: {
                pendingTweakApp = app
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    if pendingTweakApp === app { choosingAppTweak = true }
                }
            },
            settings: { searching = false; performGuest(.manage(key: LiveContainerHomeAdapter.key(app)), selected: app) },
            uninstall: { pendingUninstall = app },
            removeFromHome: { removeFromHome(key) }
        )
        return Group {
            BloomBoxHomeContextMenu(state: menuState, actions: actions)
            BloomBoxGuestPrivacyMenu(app: app, english: englishUI)
            if let shortcut, BBGuestShortcut.eligible(app) {
                Button { shortcut(app) } label: {
                    Label(BloomBoxL10n.homePhraseUI("Añadir al inicio del iPhone", "Add to iPhone Home Screen", "Adicionar à Tela de Início do iPhone"), systemImage: "plus.app")
                }
            }
        }
    }

    private func showNetworkNotice(_ message: String) {
        let token = UUID()
        networkNoticeToken = token
        withAnimation(reduceMotion ? nil : .spring(response: 0.33, dampingFraction: 0.85)) {
            networkNoticeText = message
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            guard networkNoticeToken == token else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                networkNoticeText = nil
            }
        }
    }

    /// Keep picker feedback in the View, but all host filesystem and Mach-O
    /// handling lives in the LiveContainer bridge.
    private func installTweakFiles(_ urls: [URL], for app: LCAppModel) {
        if let failure = LiveContainerHomeAdapter.installTweakFiles(
            urls, for: app, sharedModel: sharedModel
        ) {
            appTweakError = failure
        }
    }

    private func dock(width: CGFloat, homePageIndex: Int,
                      style: BloomBoxLaunchPreferences.HomeAppearance) -> some View {
        let models = appMap
        let panelWidth = max(240, width - 24)
        let panelHeight = style.dockHeight(large: largeIcons)
        let cellWidth = (panelWidth - 16) / 4
        let icons = HStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { slot in
                ZStack {
                    if layout.dock.indices.contains(slot) {
                        homeItem(layout.dock[slot], showLabel: false, models: models)
                            .modifier(aliveEntrance(for: homePageIndex,
                                 delay: 0.69 + Double(slot) * 0.16, key: layout.dock[slot]))
                    } else {
                        Color.clear
                            .frame(width: largeIcons ? 76 : 64, height: largeIcons ? 76 : 64)
                    }
                }
                .frame(width: cellWidth, height: panelHeight)
                .contentShape(Rectangle())
                .onDrop(of: [UTType.text], delegate: LiveBoardMoveDropDelegate { providers in
                    acceptDrop(providers) { key in
                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                            _ = layout.moveToDock(key, at: slot, fallbackPage: homePageIndex)
                            reconcile()
                        }
                    }
                })
                .accessibilityIdentifier("home.dock.slot.\(slot)")
            }
        }
        return BloomBoxHomeDockSurface(style: style, large: largeIcons, width: panelWidth) { icons }
        .contentShape(RoundedRectangle(cornerRadius: 33))
        .bloomBoxTourAnchor("dock")
        .accessibilityIdentifier("home.dock")
    }

    private var dockShortcutKey: String? {
        guard let key = iosHomeAppearance.novaSearchShortcut,
              !layout.hidden.contains(key), appKeys.contains(key) else { return nil }
        return key
    }

    private var dockShortcutButton: some View {
        let shortcutKey = dockShortcutKey
        return Group {
            Button {
                if let shortcutKey { launchLibraryKey(shortcutKey) }
                else { presentDockShortcutPicker() }
            } label: {
                Image(systemName: "star.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 52, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shortcutKey.map { title($0) }
                                ?? (BloomBoxL10n.pick("Elegir app de acceso rápido", "Choose shortcut app", useEnglish: englishUI)))
            .accessibilityIdentifier("bloombox.ios.dockSearch.shortcut")
            .contextMenu {
                Button { presentDockShortcutPicker() } label: {
                    Label(BloomBoxL10n.pick("Cambiar acceso rápido", "Change shortcut", useEnglish: englishUI), systemImage: "star")
                }
                if shortcutKey != nil {
                    Button(role: .destructive) { setDockShortcut(nil, profileID: themeActiveID) } label: {
                        Label(BloomBoxL10n.pick("Quitar acceso rápido", "Remove shortcut", useEnglish: englishUI), systemImage: "xmark")
                    }
                }
            }
        }
    }

    private func presentDockShortcutPicker() {
        dockShortcutQuery = ""
        dockShortcutSelection = DockShortcutSelection(id: themeActiveID)
    }

    private func setDockShortcut(_ key: String?, profileID: String) {
        guard profileID == themeActiveID, launcherPreference == "ios" else { return }
        var styles = BloomBoxLaunchPreferences.HomeAppearance.load(LiveContainerPreferencesAdapter.defaults)
        guard var style = styles[profileID], style.novaSearchBar else { return }
        if let key, layout.hidden.contains(key) || !appKeys.contains(key) { return }
        style.novaSearchShortcut = key
        styles[profileID] = style
        if let data = BloomBoxLaunchPreferences.HomeAppearance.write(styles) { iosHomeStyles = data }
    }

    private func dockShortcutPicker(profileID: String) -> some View {
        let entries = libraryEntries().filter { !layout.hidden.contains($0.key) }
        let query = dockShortcutQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let keys = query.isEmpty
            ? entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.key)
            : BloomBoxAppLibraryPolicy.search(entries, query: query)
        let selectedKey = dockShortcutKey
        return NavigationStack {
            List {
                if iosHomeAppearance.novaSearchShortcut != nil {
                    Button(role: .destructive) {
                        setDockShortcut(nil, profileID: profileID)
                        dockShortcutSelection = nil
                    } label: {
                        Label(BloomBoxL10n.pick("Quitar acceso rápido", "Remove shortcut", useEnglish: englishUI), systemImage: "xmark")
                    }
                }
                if keys.isEmpty {
                    Text(BloomBoxL10n.pick("No se encontraron apps", "No apps found", useEnglish: englishUI))
                        .foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.self) { key in
                    Button {
                        setDockShortcut(key, profileID: profileID)
                        dockShortcutSelection = nil
                    } label: {
                        HStack {
                            Text(title(key))
                            Spacer()
                            if key == selectedKey { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            .searchable(text: $dockShortcutQuery, prompt: BloomBoxL10n.pick("Buscar apps", "Search apps", useEnglish: englishUI))
            .navigationTitle(BloomBoxL10n.pick("Acceso rápido del Dock", "Dock shortcut", useEnglish: englishUI))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(BloomBoxL10n.pick("Cancelar", "Cancel", useEnglish: englishUI)) { dockShortcutSelection = nil }
                }
            }
        }
    }

    private func pageControl(style: BloomBoxLaunchPreferences.HomeAppearance) -> some View {
        let simple = style.navigationStyle == .simple
        return HStack(spacing: simple ? 0 : 5) {
            Button { page = homeNavigation.firstVisiblePage } label: {
                Image(systemName: simple ? "house" : "house.fill")
                    .frame(width: simple ? 44 : 32, height: simple ? 44 : 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(BloomBoxL10n.homePhraseUI("Pantalla de inicio", "Home Screen", "Tela de Início"))
            if !style.novaSearchBar {
                Button { beginSearch() } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold)).frame(width: simple ? 44 : 28, height: simple ? 44 : 32).contentShape(Rectangle())
                }.accessibilityLabel(BloomBoxL10n.t("Buscar apps"))
            }
            if !simple {
                Rectangle().fill(.white.opacity(0.22)).frame(width: 0.5, height: 12).padding(.trailing, 3)
            }
            ForEach([0] + visiblePageIndices.map { $0 + 1 }, id: \.self) { index in
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        page = index
                    }
                } label: {
                    Circle().fill(.white.opacity(page == index ? 1 : 0.35))
                        .frame(width: 6, height: 6)
                        .frame(minWidth: simple ? 6 : 27, maxWidth: simple ? 44 : 27,
                               minHeight: simple ? 44 : 40, maxHeight: simple ? 44 : 40)
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(page == index ? .isSelected : [])
                .bloomBoxTourAnchor(index == 0 ? "news" : "page-\(index)")
                .accessibilityLabel(index == 0 ? BloomBoxL10n.homePhraseUI("Noticias", "News", "Notícias") : (englishUI ? "Page \(index)" : "Página \(index)"))
                // Do not attach a drop target to navigation buttons; it can
                // consume taps. Use the widget's "Mover a página" menu instead.
            }
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                    page = libraryPageIndex
                }
            } label: {
                Image(systemName: simple ? "square.grid.2x2" : "square.grid.2x2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(page == libraryPageIndex ? 1 : 0.55))
                    .frame(width: simple ? 44 : 21, height: simple ? 44 : 32).contentShape(Rectangle())
            }
            .bloomBoxTourAnchor("library")
            .accessibilityLabel(BloomBoxL10n.t("Biblioteca de apps"))
            if editing {
                Button { pageManager = true } label: {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: simple ? 44 : 24, height: simple ? 44 : 32).contentShape(Rectangle())
                }.accessibilityLabel(BloomBoxL10n.homePhraseUI("Gestionar páginas", "Manage pages", "Gerenciar páginas"))
                Button { addPage() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: simple ? 44 : 24, height: simple ? 44 : 32).contentShape(Rectangle())
                }.accessibilityLabel(BloomBoxL10n.homePhraseUI("Añadir página", "Add page", "Adicionar página"))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(height: simple ? 44 : 40)
        .blur(radius: openFolder == nil ? 0 : 18)
        .accessibilityIdentifier("home.pages")
    }

    @ViewBuilder private func folderIcon(_ folder: BloomBoxHomeLayout.Folder, showLabel: Bool, models: [String: LCAppModel]) -> some View {
        let size: CGFloat = largeIcons ? 76 : 64
        let folderTile = Button {
            guard !editing else { return }
            folderPage = 0
            withAnimation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.78)) {
                openFolder = folder.id
            }
        } label: {
            VStack(spacing: 5) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(0..<9, id: \.self) { slot in
                        Group {
                            if slot < folder.apps.count {
                                let key = folder.apps[slot]
                                if let app = models[key] {
                                    LiveBoardIconImage(app: app, dark: darkIcons)
                                } else if huskGames.contains(where: { $0.key == key }) {
                                    miniatureIcon(key, size: 16)
                                } else if [Self.modulesKey, Self.tweakStoreKey, Self.appStoreKey, Self.portStoreKey,
                                           Self.installKey, Self.sideStoreKey, Self.themesKey, Self.androidFilesKey].contains(key) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(key == Self.themesKey ? Color(red: 0.56, green: 0.30, blue: 0.84) :
                                                  key == Self.modulesKey ? Color.indigo :
                                                  key == Self.tweakStoreKey ? Color.purple :
                                                  key == Self.appStoreKey ? Color.blue :
                                                  key == Self.portStoreKey ? Color.purple :
                                                  key == Self.sideStoreKey ? Color(red: 0.14, green: 0.26, blue: 0.69) : Color.cyan)
                                        Image(systemName: key == Self.themesKey ? "square.on.square.fill" :
                                              key == Self.modulesKey ? "square.grid.2x2.fill" :
                                              key == Self.tweakStoreKey ? "puzzlepiece.extension.fill" :
                                              key == Self.appStoreKey ? "bag.fill" :
                                              key == Self.portStoreKey ? "gamecontroller.fill" :
                                              key == Self.installKey ? "square.and.arrow.down.fill" : "square.stack.3d.up.fill")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                } else { Color.clear }
                            } else { Color.clear }
                        }.aspectRatio(1, contentMode: .fit)
            .modifier(BloomBoxIconTreatment()).clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(6).frame(width: size, height: size)
                .liveBoardGlass(radius: size * 0.23)
                .modifier(LiveBoardEditWobble(active: editing && !reduceMotion,
                                                phase: Double(abs(folder.id.hashValue % 31)) / 7,
                                                speed: 8.0, amplitude: 1.0))
                if showLabel { Text(folder.name).font(.system(size: 12)).lineLimit(1).shadow(color: .black.opacity(0.8), radius: 2, y: 1).frame(width: 80) }
            }
        }.buttonStyle(.plain)
        if editing {
            // While editing it is a drag *source*, not a competing drop
            // target/context menu. The parent homeItem's onDrag can lift it.
            folderTile
                .accessibilityLabel(englishUI ? "\(folder.name), movable folder" : "\(folder.name), carpeta movible")
        } else {
            folderTile
                .contextMenu {
                    Button {
                        enterEditMode()
                    } label: { Label("Editar pantalla de inicio", systemImage: "square.grid.3x3") }
                    Button {
                        renameKey = folder.id; renameValue = folder.name
                    } label: { Label("Renombrar", systemImage: "pencil") }
                    Menu("Mover a página") {
                        ForEach(layout.pages.indices, id: \.self) { index in
                            Button(englishUI ? "Page \(index + 1)" : "Página \(index + 1)") {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                    layout.place(folder.id, on: index)
                                    reconcile()
                                }
                            }
                        }
                    }
                    Button(role: .destructive) {
                        layout.dissolveFolder(folder.id); reconcile()
                    } label: { Label("Eliminar carpeta", systemImage: "folder.badge.minus") }
                }
                .onDrop(of: [UTType.text], delegate: LiveBoardMoveDropDelegate { providers in
                    acceptDrop(providers) { key in layout.put(key, in: folder.id); reconcile() }
                })
                .accessibilityLabel(englishUI ? "\(folder.name), folder, \(folder.apps.count) apps" : "\(folder.name), carpeta, \(folder.apps.count) apps")
        }
    }

    private func folderOverlay(_ folder: BloomBoxHomeLayout.Folder, width: CGFloat) -> some View {
        let models = appMap
        return BloomBoxFolderPanel(
            folder: folder,
            width: width,
            reduceMotion: reduceMotion,
            page: $folderPage,
            icon: { key in homeItem(key, showLabel: !largeIcons, models: models) },
            rename: {
                renameKey = folder.id
                renameValue = folder.name
            },
            close: {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                    openFolder = nil
                }
            }
        )
    }

    // Personalización del escritorio, no un segundo menú de tiendas/módulos.
    // Sources, Tweaks, Apps, LiveContainer y JIT mantienen sus accesos propios.
    private var controls: some View {
        ZStack {
            BloomBoxProfileThemeBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(BloomBoxL10n.pick("A tu estilo", "Make it yours", useEnglish: englishUI))
                                .font(.system(size: 29, weight: .bold, design: .rounded))
                            Text(BloomBoxL10n.pick("Personaliza tu escritorio a tu gusto.", "Your Home Screen, your way.", useEnglish: englishUI))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.67))
                        }
                        Spacer(minLength: 4)
                        Button { desktopSettings = false } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        .accessibilityLabel(BloomBoxL10n.pick("Cerrar", "Close", useEnglish: englishUI))
                    }
                    .padding(.top, 25)

                    Text(BloomBoxL10n.pick("¿Qué quieres cambiar?", "What would you like to change?", useEnglish: englishUI))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.72))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 13) {
                            desktopHubTile(
                                BloomBoxL10n.pick("Fondos", "Wallpaper", useEnglish: englishUI),
                                symbol: "photo.on.rectangle.angled",
                                tint: Color(red: 1, green: 0.60, blue: 0.76),
                                action: .customize
                            )
                            desktopHubTile(
                                "Widgets",
                                symbol: "square.grid.2x2.fill",
                                tint: Color(red: 0.47, green: 0.81, blue: 1),
                                action: .widgets
                            )
                            desktopHubTile(
                                BloomBoxL10n.pick("Páginas", "Pages", useEnglish: englishUI),
                                symbol: "square.on.square",
                                tint: Color(red: 0.78, green: 0.69, blue: 1),
                                action: .pages
                            )
                            desktopHubTile(
                                BloomBoxL10n.pick("Iconos", "Icons", useEnglish: englishUI),
                                symbol: "app.fill",
                                tint: Color(red: 0.98, green: 0.84, blue: 0.49),
                                action: .icons
                            )
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("home.controls.shortcuts")

                    Button { requestDesktopAction(.edit) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "pencil")
                            Text(BloomBoxL10n.pick("Editar escritorio", "Edit Home Screen", useEnglish: englishUI))
                                .fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 18)
                        .frame(height: 52)
                        .foregroundStyle(BloomBoxProfileTheme.ink(for: profileAccentHex))
                        .background(
                            LinearGradient(colors: [profileAccent, profileAccent.opacity(0.82)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 17, style: .continuous)
                        )
                        .shadow(color: profileAccent.opacity(0.18), radius: 17, y: 6)
                    }
                    .accessibilityIdentifier("home.controls.edit")

                    Button { requestDesktopAction(.interface) } label: {
                        HStack {
                            Label(BloomBoxL10n.pick("Opciones de interfaz", "Interface options", useEnglish: englishUI),
                                  systemImage: "slider.horizontal.3")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(profileAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                    }
                    .accessibilityIdentifier("home.controls.interface")
                    .padding(.bottom, 12)
                }
                .padding(.horizontal, 22)
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .buttonStyle(.plain)
        .accessibilityIdentifier("bloombox.home.customize")
    }

    private func desktopHubTile(_ title: String, symbol: String,
                                tint: Color, action: DesktopAction) -> some View {
        Button { requestDesktopAction(action) } label: {
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 64, height: 64)
                    .background(profileAccent.opacity(0.15), in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(profileAccent.opacity(0.62), lineWidth: 1.2)
                    }
                    .shadow(color: profileAccent.opacity(0.16), radius: 12)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 74)
        }
        .accessibilityLabel(title)
    }

    private var searchResults: [LCAppModel] {
        BloomBoxHomeAppPolicy.matching(
            currentGuests, query: query,
            title: { title(LiveContainerHomeAdapter.key($0)) },
            bundleID: { LiveContainerHomeAdapter.snapshot($0, displayName: "").bundleIdentifier }
        )
    }
    private func beginSearch() {
        openFolder = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) { searching = true }
    }
    private func closeSearch() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { searching = false }
        query = ""
    }

    private func searchOverlay(height: CGFloat) -> some View {
        // The search view sees stable keys and names only. LiveContainer models
        // are used exclusively by this temporary adapter for icons and launch.
        let guests = LiveContainerHomeAdapter.searchModelsByKey(currentGuests)
        var used = Set<String>()
        let entries = searchResults.compactMap { app -> BloomBoxHomeSearchEntry? in
            let key = LiveContainerHomeAdapter.key(app)
            guard used.insert(key).inserted else { return nil }
            return BloomBoxHomeSearchEntry(
                key: key, title: title(key),
                isHidden: layout.hidden.contains(key)
            )
        }
        return BloomBoxHomeSearchPanel(
            query: $query, height: height, entries: entries, englishUI: englishUI,
            onLaunch: { key in
                guard let app = guests[key] else { return }
                requestLaunch(app)
            },
            onClose: closeSearch,
            icon: { key in
                if let app = guests[key] {
                    LiveBoardIconImage(app: app, dark: darkIcons)
                } else {
                    Image(systemName: "square.grid.2x2.fill")
                }
            },
            contextMenu: { key in
                if let app = guests[key] { searchMenu(key, app: app) }
            }
        )
    }
    @ViewBuilder private func searchMenu(_ key: String, app: LCAppModel) -> some View {
        if layout.hidden.contains(key) && BloomBoxContextMenuPreferences.read(contextMenuOrder, nova: false).visible.contains("home") {
            Button {
                layout.place(key, on: max(0, page - 1)); reconcile()
            } label: { Label("Add to Home Screen", systemImage: "plus") }
        }
        appMenu(key, app: app)
    }

    @ViewBuilder private var iconCustomizationSheet: some View {
        if #available(iOS 16.4, *) {
            BloomBoxIconCustomization().padding(12)
                .presentationDetents([.height(420), .medium])
                .presentationBackground(.clear)
                .presentationDragIndicator(.visible)
        } else { BloomBoxIconCustomization().padding() }
    }
    private var customizeSheet: some View {
        NavigationView {
            Form {
                NavigationLink {
                    BloomBoxIPhoneAppearanceView()
                } label: {
                    Label(BloomBoxL10n.t("Apariencia del iPhone"), systemImage: "iphone")
                }
                Section("Wallpaper") {
                    Button(BloomBoxL10n.pick("Elegir fondo de pantalla", "Choose wallpaper", useEnglish: englishUI)) {
                        customizing = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { choosingWallpaperSource = true }
                    }
                    .disabled(importingMotionWallpaper)
                    Button(BloomBoxL10n.pick("Elegir video (Fotos)", "Choose video (Photos)", useEnglish: englishUI)) {
                        customizing = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { choosingMotionWallpaperPhotos = true }
                    }
                    .disabled(importingMotionWallpaper)
                    if importingMotionWallpaper { ProgressView("Preparando fondo…") }
                    if !motionWallpaper.isEmpty { Toggle("Pausar fondo animado", isOn: $pauseWallpaper) }
                    Picker("Background", selection: $wallpaperStyle) {
                        Text("Negro (sin fondo preinstalado)").tag("black")
                        if wallpaper != nil { Text("Your photo").tag("photo") }
                        if !motionWallpaper.isEmpty { Text("Video / GIF").tag("motion") }
                    }
                    if wallpaperStyle == "photo" || wallpaperStyle == "motion" { Toggle("Mostrar fondo completo", isOn: $wallpaperFit) }
                    VStack(alignment: .leading) { Text("Dim wallpaper"); Slider(value: $wallpaperDim, in: 0...0.7) }
                }
                Section("Iconos") { BloomBoxIconCustomization() }
                Section("Appearance") {
                    Toggle("Large icons", isOn: $largeIcons)
                    Toggle("Reduce motion", isOn: $customReduceMotion)
                    Toggle("BloomBox Alive al iniciar", isOn: $aliveEnabled)
                    Toggle("Iconos traviesos en reposo", isOn: $aliveIdleEnabled)
                        .disabled(!aliveEnabled || reduceMotion)
                    Text("La ola va de izquierda a derecha. Los iconos solo se mueven cuando estás sin interactuar en la página visible.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle("Dark app icons", isOn: $darkIcons)
                }
                Section("BloomBox Alive") {
                    Button("Probar brinco de un icono") {
                        customizing = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) {
                            if triggerAliveIconTrick() {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.66) {
                                    withAnimation(.spring(response: 0.29, dampingFraction: 0.60)) {
                                        alivePlayfulActive = false
                                    }
                                    alivePlayfulKey = nil
                                }
                            }
                        }
                    }
                    .disabled(!aliveEnabled || !aliveIdleEnabled || reduceMotion)
                    Button("Repetir ola de bienvenida") {
                        customizing = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
                            aliveStartupPlayed = false
                            startBloomBoxAlive()
                        }
                    }
                    .disabled(!aliveEnabled || reduceMotion)
                    Text("La frase cambia en cada inicio. El brinco solo elige iconos visibles de la página actual.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Home Screen") {
                    Toggle(BloomBoxL10n.pick("Mostrar botón flotante de GameBox", "Show floating GameBox button", useEnglish: englishUI),
                           isOn: $showGameBoxShortcut)
                    Button("Edit Home Screen") { customizing = false; editing = true }
                    Button("Add Page") { addPage(); customizing = false; editing = true }
                    Button("App Management") { customizing = false; openManagement() }
                    Button("Interface Options") { customizing = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { openInterface() } }
                }
            }
            .navigationTitle("Customize")
            .navigationBarHidden(false)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { customizing = false } } }
        }.navigationViewStyle(.stack)
    }
    private func performModuleAction() {
        guard let destination = pendingModuleDestination else { return }
        pendingModuleDestination = nil
        switch destination {
        case .jit: jitSetup = true
        case .desktop: desktopSettings = true
        case .interface: openInterface()
        case .wallpaper: customizing = true
        case .apps: openManagement()
        case .settings: openTab(.settings)
        case .sidestore: openSigner()
        case .tweaks: storeFocusedApp = nil; tweakStorePresented = true
        }
    }

    private func performDesktopAction() {
        guard let action = desktopAction else { return }
        desktopAction = nil
        switch action {
        case .edit:
            if page <= 0 || page >= libraryPageIndex {
                page = (visiblePageIndices.first ?? 0) + 1
            }
            editing = true
        case .widgets:
            if page <= 0 || page >= libraryPageIndex {
                page = (visiblePageIndices.first ?? 0) + 1
            }
            showWidgetGallery = true
        case .pages: pageManager = true
        case .icons: iconCustomization = true
        case .customize: customizing = true
        case .interface: openInterface()
        }
    }

    private func requestDesktopAction(_ action: DesktopAction) {
        desktopAction = action
        desktopSettings = false
    }

    private func removeFromHome(_ key: String) {
        guard key != Self.sideStoreKey, key != Self.installKey else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
            layout.hide(key)
            reconcile()
        }
        pendingRemovalKey = nil
    }

    private func removePage(_ index: Int) {
        guard layout.pages.count > 1, layout.pages.indices.contains(index) else { return }
        let navigator = homeNavigation
        let movedIcons = layout.pages[index].contains { $0 != nil }
        let targetPage = min(index, layout.pages.count - 2)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) {
            if layout.removePage(at: index) {
                // Repair visibility before redistributing widgets; never move
                // a displaced widget into a Home page that is now hidden.
                if let updated = navigator.removedPage(at: index,
                                                       destinationContainsIcons: movedIcons,
                                                       newPageCount: layout.pages.count) {
                    hiddenPagesJSON = updated.encodedHidden
                    page = updated.safePage
                }
                let widgets = BloomBoxHomeNavigation.reindexWidgets(placedWidgets, removing: index)
                savePlacedWidgets(widgets.remaining)
                for widget in widgets.displaced {
                    moveWidgetToAvailablePage(widget, preferred: targetPage)
                }
                reconcile()
            }
        }
    }

    private func enterEditMode() {
        guard !editing, !searching, openFolder == nil else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            editing = true
        }
    }

    private func finishEditing() {
        selectedWidgetID = nil
        pendingRemovalKey = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            editing = false
        }
    }

    private func reconcile() {
        let appsByKey = appMap
        let hadSavedLayout = layout.initialized
        let knownKeys = Set(layout.pages.flatMap { $0.compactMap { $0 } }
            + layout.dock + layout.folders.flatMap { $0.apps } + layout.hidden)
        let needsShortcuts = [Self.sideStoreKey, Self.installKey, Self.tweakStoreKey, Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey]
            .filter { !knownKeys.contains($0) }
        // Only installed guest apps not seen before, never icons the user hid.
        let huskKeys = Set(huskGames.map(\.key))
        let newGuestKeys = hadSavedLayout
            ? appKeys.filter { (appsByKey[$0] != nil || huskKeys.contains($0)) && !knownKeys.contains($0) }
            : []
        layout.reconcile(appKeys, favorites: favoriteKeys)
        for key in needsShortcuts.reversed() {
            layout.place(key, on: 0)
        }
        if !builtInFolderMigrated {
            layout.groupBuiltInShortcuts([
                Self.modulesKey, Self.tweakStoreKey, Self.appStoreKey, Self.portStoreKey,
                Self.installKey, Self.sideStoreKey, Self.androidFilesKey
            ])
            builtInFolderMigrated = true
        }
        let visible = visiblePageIndices
        let stranded = huskGames.map(\.key).filter { key in
            guard let index = layout.pages.firstIndex(where: { $0.contains(key) }) else { return false }
            return !visible.contains(index)
        }
        if !newGuestKeys.isEmpty || !stranded.isEmpty {
            let prior = recentLibraryKeys
            let merged = Array(newGuestKeys.reversed()) + prior.filter { !newGuestKeys.contains($0) }
            if let data = try? JSONEncoder().encode(Array(merged.prefix(50))),
               let string = String(data: data, encoding: .utf8) {
                libraryRecentsJSON = string
            }
            let visible = visiblePageIndices
            let preferred = (page > 0 && visible.contains(page - 1))
                ? page - 1 : (visible.first ?? 0)
            if let target = layout.revealNewApps(
                newGuestKeys + stranded, visiblePages: visible, preferredPage: preferred
            ), homeHasAppeared {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                    page = target + 1
                }
            }
        }
        if placedWidgetsMigrated { moveIconsOutOfWidgetArea() }
    }
    private func title(_ key: String, appsByKey: [String: LCAppModel]? = nil) -> String {
        if let rom = romTiles.games.first(where: { BloomBoxROMTiles.key($0) == key }) { return rom.title }
        if key == Self.sideStoreKey { return usesBari ? "BariStore" : "SideStore" }
        if let game = huskGames.first(where: { $0.key == key }) { return game.title }
        if key == Self.installKey { return BloomBoxL10n.t("Instalar app") }
        if key == Self.tweakStoreKey { return "Tweak Store" }
        if key == Self.appStoreKey { return "App Store" }
        if key == Self.portStoreKey { return "ApkStore" }
        if key == Self.androidFilesKey { return BloomBoxL10n.pick("Archivos", "Files", useEnglish: englishUI) }
        if key == Self.modulesKey { return BloomBoxL10n.t("Módulos") }
        if key == Self.themesKey { return BloomBoxL10n.t("Temas") }
        if let folder = layout.folders.first(where: { $0.id == key }) { return folder.name }
        return (appsByKey ?? appMap)[key]
            .map { LiveContainerHomeAdapter.displayName($0, using: appCustomization) } ?? "App"
    }
    private func addPage() { layout.pages.append(Array(repeating: nil, count: BloomBoxHomeLayout.capacity)); page = layout.pages.count }
    private func setCategory(_ value: String?, key: String) {
        categories = BloomBoxHomeAppPolicy.assigningCategory(value, to: key, in: categories)
    }
    private func moveWidgetToAvailablePage(_ widget: BloomBoxPlacedWidget, preferred: Int) {
        var all = placedWidgets
        let free = BloomBoxWidgetPlacement.freePosition(
            columns: widget.columns, rows: widget.rows, preferredPage: preferred,
            visiblePages: visiblePageIndices, in: all
        )
        guard free != nil || BloomBoxWidgetGrid.cells(
            slot: 0, columns: widget.columns, rows: widget.rows
        ) != nil else { return }
        if free == nil {
            layout.pages.append(Array(repeating: nil, count: BloomBoxHomeLayout.capacity))
        }
        let target = free?.page ?? (layout.pages.count - 1)
        let chosen = free?.slot ?? 0
        var moved = widget
        moved.slot = chosen
        all[target, default: []].append(moved)
        savePlacedWidgets(all)
        moveIconsOutOfWidgetArea()
    }
    private func acceptHomeDrop(_ providers: [NSItemProvider], pageIndex: Int, slot: Int) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) })
        else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let key = object as? String else { return }
            DispatchQueue.main.async {
                if key.hasPrefix("bloombox-widget:") {
                    movePlacedWidget(String(key.dropFirst("bloombox-widget:".count)),
                                     to: pageIndex, slot: slot)
                } else {
                    guard appMap[key] != nil || huskGames.contains(where: { $0.key == key }) ||
                          layout.folders.contains(where: { $0.id == key }) ||
                          [Self.sideStoreKey, Self.installKey, Self.tweakStoreKey,
                           Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey].contains(key) else { return }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25,
                                                              dampingFraction: 0.85)) {
                        layout.place(key, on: pageIndex, slot: slot)
                        reconcile()
                        moveIconsOutOfWidgetArea()
                    }
                }
            }
        }
        return true
    }
    private func acceptPageDrop(_ providers: [NSItemProvider], pageIndex: Int) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) })
        else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let key = object as? String else { return }
            DispatchQueue.main.async {
                if key.hasPrefix("bloombox-widget:") {
                    movePlacedWidget(String(key.dropFirst("bloombox-widget:".count)),
                                     to: pageIndex, slot: nil)
                } else if appMap[key] != nil || huskGames.contains(where: { $0.key == key }) ||
                          layout.folders.contains(where: { $0.id == key }) ||
                          [Self.sideStoreKey, Self.installKey, Self.tweakStoreKey,
                           Self.appStoreKey, Self.portStoreKey, Self.modulesKey, Self.themesKey, Self.androidFilesKey].contains(key) {
                    layout.place(key, on: pageIndex)
                    page = pageIndex + 1
                    reconcile()
                    moveIconsOutOfWidgetArea()
                }
            }
        }
        return true
    }
    private func acceptDrop(_ providers: [NSItemProvider], apply: @escaping (String) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let key = value as? String else { return }
            DispatchQueue.main.async {
                guard appMap[key] != nil || huskGames.contains(where: { $0.key == key }) ||
                      key == Self.sideStoreKey || key == Self.installKey || key == Self.tweakStoreKey || key == Self.appStoreKey || key == Self.portStoreKey || key == Self.modulesKey || key == Self.themesKey || key == Self.androidFilesKey ||
                      layout.folders.contains(where: { $0.id == key }) else { return }
                apply(key)
            }
        }
        return true
    }
}


/// Visual-only shortcut. Future .bbtheme exports will retain this stable key.

// Source-compatible entry point for LiveContainer's existing host navigation.
// New launcher logic and UI are implemented in BloomBoxHomeScreen.
typealias LiveBoardHomeScreen = BloomBoxHomeScreen

// Android robot and folder: flat scalable artwork, without gradients or highlights.
private struct BloomBoxAndroidFolderIcon: View {
    let size: CGFloat
    private let green = Color(red: 0.05, green: 0.68, blue: 0.34)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).fill(green)
            HStack(spacing: size * 0.025) {
                ZStack {
                    BloomBoxAndroidRobotShape().fill(.white)
                    HStack(spacing: size * 0.047) {
                        Circle().fill(green).frame(width: size * 0.029, height: size * 0.029)
                        Circle().fill(green).frame(width: size * 0.029, height: size * 0.029)
                    }
                    .offset(y: -size * 0.087)
                }
                .frame(width: size * 0.38, height: size * 0.56)
                Image(systemName: "folder.fill")
                    .font(.system(size: size * 0.31, weight: .medium))
                    .foregroundStyle(.white)
                    .offset(y: size * 0.065)
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct BloomBoxAndroidRobotShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.24, y: h * 0.06))
        p.addLine(to: CGPoint(x: w * 0.29, y: h * 0.045))
        p.addLine(to: CGPoint(x: w * 0.40, y: h * 0.23))
        p.addLine(to: CGPoint(x: w * 0.35, y: h * 0.25))
        p.closeSubpath()
        p.move(to: CGPoint(x: w * 0.76, y: h * 0.06))
        p.addLine(to: CGPoint(x: w * 0.71, y: h * 0.045))
        p.addLine(to: CGPoint(x: w * 0.60, y: h * 0.23))
        p.addLine(to: CGPoint(x: w * 0.65, y: h * 0.25))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: w * 0.18, y: h * 0.20, width: w * 0.64, height: h * 0.27),
                         cornerSize: CGSize(width: w * 0.17, height: h * 0.17))
        p.addRoundedRect(in: CGRect(x: w * 0.18, y: h * 0.51, width: w * 0.64, height: h * 0.30),
                         cornerSize: CGSize(width: w * 0.06, height: h * 0.06))
        p.addRoundedRect(in: CGRect(x: w * 0.02, y: h * 0.52, width: w * 0.12, height: h * 0.26),
                         cornerSize: CGSize(width: w * 0.06, height: h * 0.06))
        p.addRoundedRect(in: CGRect(x: w * 0.86, y: h * 0.52, width: w * 0.12, height: h * 0.26),
                         cornerSize: CGSize(width: w * 0.06, height: h * 0.06))
        p.addRoundedRect(in: CGRect(x: w * 0.29, y: h * 0.78, width: w * 0.13, height: h * 0.18),
                         cornerSize: CGSize(width: w * 0.06, height: h * 0.06))
        p.addRoundedRect(in: CGRect(x: w * 0.58, y: h * 0.78, width: w * 0.13, height: h * 0.18),
                         cornerSize: CGSize(width: w * 0.06, height: h * 0.06))
        return p
    }
}

// Keep per-touch invalidation local. GestureState also resets on interruption.
private struct BloomShortcutMovement: ViewModifier {
    let x: CGFloat
    let y: CGFloat
    let commit: (CGSize) -> Void
    @GestureState private var translation: CGSize = .zero

    func body(content: Content) -> some View {
        content.position(x: x + translation.width, y: y + translation.height)
            .simultaneousGesture(DragGesture(minimumDistance: 8)
                .updating($translation) { value, state, _ in state = value.translation }
                .onEnded { commit($0.translation) })
    }
}


private struct BloomBoxROMTileDrag: ViewModifier {
    let key: String
    @ViewBuilder func body(content: Content) -> some View {
        if key.hasPrefix("rom-easyrpg/") || key.hasPrefix("rom-retroarch/") { content }
        else { content.onDrag { NSItemProvider(object: key as NSString) } }
    }
}

// Observe the presented sheet's lifecycle, not the launcher's scene phase
// during the Face ID dismissal and modal presentation transition.
private struct BloomBoxPrivateAppsSheet: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.scenePhase) private var scenePhase

    let english: Bool
    let darkIcons: Bool
    let close: @MainActor () -> Void
    let select: @MainActor (LCAppModel) -> Void
    let unhide: @MainActor (LCAppModel) async -> Void

    var body: some View {
        NavigationView {
            Group {
                if scenePhase == .active {
                    let hidden = sharedModel.hiddenApps.filter { $0.appInfo.isHidden }
                    if hidden.isEmpty {
                        Text(BloomBoxL10n.pick("No hay apps ocultas.", "No hidden apps.", useEnglish: english))
                            .foregroundStyle(.secondary)
                    } else {
                        List(hidden, id: \.self) { app in
                            Button { select(app) } label: {
                                HStack(spacing: 12) {
                                    LiveBoardIconImage(app: app, dark: darkIcons)
                                        .frame(width: 38, height: 38)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .accessibilityHidden(true)
                                    Text(app.appInfo.displayName())
                                        .foregroundStyle(.primary)
                                    Spacer(minLength: 8)
                                    Image(systemName: "arrow.up.right")
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .accessibilityHint(Text(BloomBoxL10n.pick("Abrir app", "Open app", useEnglish: english)))
                            .contextMenu {
                                Button {
                                    Task { @MainActor in
                                        guard scenePhase == .active else { return }
                                        await unhide(app)
                                    }
                                } label: {
                                    Label(BloomBoxL10n.pick("Mostrar app", "Unhide app", useEnglish: english), systemImage: "eye")
                                }
                            }
                        }
                    }
                } else {
                    // Never show private artwork while the scene is inactive.
                    ProgressView().accessibilityHidden(true)
                }
            }
            .navigationTitle(BloomBoxL10n.pick("Apps ocultas", "Hidden apps", useEnglish: english))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: english)) { close() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onChange(of: scenePhase) { phase in
            if phase == .background { close() }
        }
    }
}

private struct BloomBoxOpenPrivateAppsKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var bloomBoxOpenPrivateApps: () -> Void {
        get { self[BloomBoxOpenPrivateAppsKey.self] }
        set { self[BloomBoxOpenPrivateAppsKey.self] = newValue }
    }
}

struct BloomBoxPrivateAppsAccessButton: View {
    @Environment(\.bloomBoxOpenPrivateApps) private var open
    let english: Bool

    var body: some View {
        // Always the same control: no badges or visibility tied to hidden inventory.
        Button(action: open) {
            Label(BloomBoxL10n.pick("Acceso privado", "Private access", useEnglish: english), systemImage: "lock")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bloombox.privateApps.access")
    }
}

private struct BloomBoxGameBoxPrivacyGuestKey: EnvironmentKey {
    static let defaultValue: (String) -> LCAppModel? = { _ in nil }
}

extension EnvironmentValues {
    var bloomBoxGameBoxPrivacyGuest: (String) -> LCAppModel? {
        get { self[BloomBoxGameBoxPrivacyGuestKey.self] }
        set { self[BloomBoxGameBoxPrivacyGuestKey.self] = newValue }
    }
}

struct BloomBoxGuestPrivacyMenu: View {
    @ObservedObject var app: LCAppModel
    let english: Bool

    private var deviceAuthenticationAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    private var canEdit: Bool {
        let guest = LiveContainerHomeAdapter.snapshot(app, displayName: app.displayName)
        return !guest.isEmbeddedSigner && !app.appInfo.isHidden && !guest.isRunning && !guest.isSigning
            && deviceAuthenticationAvailable
    }

    var body: some View {
        if !LiveContainerHomeAdapter.isEmbeddedSigner(app) && !app.appInfo.isHidden {
            let locked = app.appInfo.isLocked
            Button {
                Task { @MainActor in
                    guard canEdit, app.appInfo.isLocked == locked else { return }
                    await app.setLocked(newLockState: !locked)
                    if app.uiIsLocked != app.appInfo.isLocked {
                        app.uiIsLocked = app.appInfo.isLocked
                    }
                }
            } label: {
                Label(locked
                    ? (BloomBoxL10n.pick("Quitar bloqueo", "Remove lock", useEnglish: english))
                    : (BloomBoxL10n.pick("Bloquear app", "Lock app", useEnglish: english)),
                    systemImage: locked ? "lock.open" : "lock")
            }
            .disabled(!canEdit)
            Button {
                Task { @MainActor in
                    guard canEdit else { return }
                    if !app.appInfo.isLocked {
                        await app.setLocked(newLockState: true)
                        guard app.appInfo.isLocked else { return }
                        app.uiIsLocked = true
                    }
                    guard canEdit, app.appInfo.isLocked else { return }
                    await app.toggleHidden()
                }
            } label: {
                Label(locked
                    ? (BloomBoxL10n.pick("Ocultar en BloomBox", "Hide in BloomBox", useEnglish: english))
                    : (BloomBoxL10n.pick("Bloquear y ocultar en BloomBox", "Lock and hide in BloomBox", useEnglish: english)),
                    systemImage: "eye.slash")
            }
            .disabled(!canEdit)
        }
    }
}

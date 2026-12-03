// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 adri23rep-stack. Original BloomBox console presentation.
//
// GameBox v2 is UI only: the host retains ownership of launch/JIT,
// orientation, signing, app settings and guest containers.
import SwiftUI
import UIKit
import PhotosUI
import ImageIO
import UniformTypeIdentifiers
import AudioToolbox
import AVFoundation
import GameController
import Network

/// Portable UI item. Only the existing host adapts installed guest metadata.
struct BloomBoxGameBoxEntry: Identifiable {
    let id: String
    let bundleID: String?
    let name: String
    let loadIcon: () -> UIImage?
    var icon: UIImage? { loadIcon() }
    let requiresJIT: Bool
}


/// The original controller-shaped reservation now opens Nikaido's native
/// GameController panel. The integration does not change launch/JIT ownership.
@available(iOS 16.0, *)
private struct BloomBoxNikaidoControllerSlot: View {
    let diameter: CGFloat
    let action: () -> Void
    var batteryPercent: Int? = nil

    var body: some View {
        Button(action: action) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: diameter * 0.39, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background {
                    Circle().fill(.ultraThinMaterial).opacity(0.38)
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            if let batteryPercent {
                Text("\(batteryPercent)%")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(batteryPercent < 20 ? .orange : .white)
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .background(.black.opacity(0.86), in: Capsule())
                    .offset(x: 9, y: 5)
            }
        }
        .overlay {
            if let batteryPercent {
                Circle()
                    .trim(from: 0, to: CGFloat(batteryPercent) / 100)
                    .stroke(batteryPercent < 20 ? Color.orange : Color.mint,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: diameter + 3, height: diameter + 3)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(BloomBoxGameBoxL10n.t("Nikaido · Ajustes del control") +
                            (batteryPercent.map { BloomBoxGameBoxL10n.t(", batería ") + String($0) + "%" } ?? ""))
        .accessibilityHint("Luces, gatillos adaptativos y perfiles por juego")
        .bloomBoxTourAnchor("gamebox:controller")
    }
}

@available(iOS 16.0, *)
struct BloomBoxGameBoxV2Screen: View {
    let entries: [BloomBoxGameBoxEntry]
    let launch: (String) -> Void
    let launchWithJIT: (String) -> Void
    let manage: (String) -> Void
    let backToHome: () -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void
    let openInstall: () -> Void
    let openTools: (String) -> Void
    @Environment(\.bloomBoxTourCollect) private var tourCollect

    @StateObject private var artwork = BloomBoxArtworkLibrary()
    @StateObject private var playniteSwitch = BloomBoxPlayniteSwitchThemeStore()
    @State private var importingPlayniteFile = false
    @State private var playniteInstallInProgress = false
    @State private var playniteNotice: String?
    private var carouselVisible: Bool {
        nativeScenePhase == .active && !glassMenuOpen && !nativeSettings &&
            !nativeGameOptions && !choosingTheme && !showProfileSwitcher &&
            !showDiagnostics && !showExpiryReminders && !nativeNews && !nativeAlbum &&
            !quickMenu && !showNikaidoPanel && !artworkIntroVisible
    }

    private var artworkPrefetchKey: String? {
        guard carouselVisible, !isCarouselDragging, !safeGraphics, !launchPending else { return nil }
        return focusedKey
    }

    private var animateSwitchFocus: Bool { carouselVisible && isSwitchTheme && !reduceMotion }

    @State private var switchFocusPulse = false
    @ObservedObject private var wallpaperRules = BloomBoxRemoteWallpaperRules.shared
    @AppStorage("BloomBoxGameBoxAutoBackgrounds", store: LiveContainerPreferencesAdapter.defaults)
    private var autoBackgrounds = true
    // Theme selection affects GameBox presentation only, never app launch/JIT.
    @AppStorage("BloomBoxGameBoxThemeID", store: LiveContainerPreferencesAdapter.defaults)
    private var selectedThemeID = "glass"
    @State private var choosingTheme = false
    @State private var themeSelection: BloomBoxGameBoxTheme = .glass
    @State private var themeFilter = 0
    @State private var themeLargePreview = false
    @AppStorage("BloomBoxGameBoxFavoriteThemesV1", store: LiveContainerPreferencesAdapter.defaults)
    private var favoriteThemes = ""
    @AppStorage("BloomBoxGameBoxNativeSwitchLight", store: LiveContainerPreferencesAdapter.defaults)
    private var classicSwitchLight = false
    @AppStorage("BloomBoxGameBoxNSWHomeLight", store: LiveContainerPreferencesAdapter.defaults)
    private var nswHomeLight = false
    @StateObject private var nswAudio = BloomBoxNSWAudio()
    private var nativeSwitchLight: Bool {
        get { nswHome ? nswHomeLight : classicSwitchLight }
        nonmutating set { if nswHome { nswHomeLight = newValue } else { classicSwitchLight = newValue } }
    }
    @State private var nativeGameOptions = false
    @State private var nativeSettings = false
    @State private var glassSettings = false
    @State private var glassSettingsCategory: Int?
    @State private var glassFocus = 0
    @State private var glassAppID: String?
    @State private var glassAppPage = 0
    private var glassTheme: Bool { !nativeSwitch && !isSwitchTheme }
    private var glassMenuOpen: Bool { glassSettings || glassAppID != nil }
    @State private var nativeSettingsCategory = 0
    @State private var nativeSettingsRow = 0
    @State private var nativeSettingsDetailFocus = false
    @State private var nativeSettingsConfirmClear = false
    @State private var nativeSettingsConfirmRemove = false
    @AppStorage("BloomBoxGameBoxNativeIconSize", store: LiveContainerPreferencesAdapter.defaults)
    private var nativeIconSize = 1
    @AppStorage("BloomBoxGameBoxNavigationSounds", store: LiveContainerPreferencesAdapter.defaults)
    private var navigationSounds = true
    @AppStorage("BloomBoxGameBoxNavigationHaptics", store: LiveContainerPreferencesAdapter.defaults)
    private var navigationHaptics = true
    @State private var nativeNetworkIcon: String?
    @State private var nativeScrollTarget: String?
    @State private var nativeNews = false
    @State private var nativeAlbum = false
    @State private var nativeFooterFocus: Int? = nil
    @State private var nativeHeaderFocus: Int?
    @State private var nativeAllSoftwareFocus = false
    @State private var nativeOptionFocus = 0
    @State private var nativeControllerName: String?
    @State private var nativeControllerBattery: Int?
    @State private var nativeControllerStyle = "generic"
    private let nativeAllSoftwareID = "bloombox.gamebox.switch.all-software"
    private var nativeGameRowFocused: Bool {
        nativeFooterFocus == nil && nativeHeaderFocus == nil
    }
    @Environment(\.scenePhase) private var nativeScenePhase
    private var nswHome: Bool { selectedThemeID == "nsw-home" }
    private var nativeSwitch: Bool { selectedThemeID == "switch-home" || nswHome }
    private var switchInk: Color {
        if nswHome { return BloomBoxNSWStyle.ink(light: nativeSwitchLight) }
        return nativeSwitchLight ? Color(white: 0.17) : Color(white: 0.95)
    }
    private var switchPaper: Color {
        if nswHome { return BloomBoxNSWStyle.paper(light: nativeSwitchLight) }
        return nativeSwitchLight ? Color(white: 0.92) : Color(white: 0.16)
    }
    private var switchCyan: Color {
        if nswHome { return BloomBoxNSWStyle.accent(light: nativeSwitchLight) }
        return nativeSwitchLight ? Color(red: 0, green: 0.53, blue: 0.62)
                                : Color(red: 0.35, green: 0.90, blue: 0.91)
    }
    private var isSwitchTheme: Bool {
        selectedThemeID == "switch-ish" && playniteSwitch.installed
    }
    @State private var fetchingAutoBackground: String?
    @State private var wallpaperLookupStatus: [String: String] = [:]
    private let autoBackgroundMode = "autoGameBox"
    @AppStorage("BloomBoxGameBoxArtworkIntroEnabled", store: LiveContainerPreferencesAdapter.defaults)
    private var artworkIntroEnabled = true
    @State private var artworkIntroVisible = false
    @State private var artworkIntroDidRun = false
    @State private var artworkIntroStartedAt: Date?
    @State private var artworkIntroAppKey: String?
    @State private var wallpaperCatalogReady = false
    @State private var showSafeGraphicsAlert = false
    @AppStorage("BloomBoxGameBoxV2Favorites", store: LiveContainerPreferencesAdapter.defaults)
    private var favoritesJSON = "[]"
    @AppStorage("BloomBoxGameBoxV2HiddenApps", store: LiveContainerPreferencesAdapter.defaults)
    private var hiddenAppsJSON = "[]"
    @State private var showHiddenApps = false
    @AppStorage("LiveBoardReduceMotion", store: LiveContainerPreferencesAdapter.defaults)
    private var localReduceMotion = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("BloomBoxGameBoxHybridFocusKey", store: LiveContainerPreferencesAdapter.defaults)
    private var hybridFocusKey = ""
    @State private var focusedKey: String?
    @GestureState private var isCarouselDragging = false
    @State private var previousTapKey: String?
    @State private var previousTapUptime: TimeInterval = 0
    @State private var alphabetical = false
    @State private var quickMenu = false
    @State private var showNikaidoPanel = false
    @State private var showProfileSwitcher = false
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var activeProfileID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey, store: LiveContainerPreferencesAdapter.defaults)
    private var storedProfiles = Data()
    @State private var dualSenseBatteryPercent: Int?
    @State private var showDiagnostics = false
    @State private var showExpiryReminders = false
    @State private var freeStorage: String?
    @AppStorage("BloomBoxGameBoxSafeGraphics", store: LiveContainerPreferencesAdapter.defaults)
    private var safeGraphics = false
    @State private var upcomingFeature: String?
    @State private var constrained = false
    @State private var batteryPercent: Int?
    @State private var photoPickerPresented = false
    @State private var filesPickerPresented = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var artworkTargetKey: String?
    @State private var artworkTargetKind: BloomBoxArtworkLibrary.Kind = .cover
    @State private var importingArtwork = false
    @State private var launchPending = false
    @State private var nswLaunch: BloomBoxNSWLaunch?
    @State private var nswBarPress: BloomBoxNSWBarPress?
    @State private var artworkError: String?

    private var reduceMotion: Bool { systemReduceMotion || localReduceMotion || constrained }
    private var gameBoxProfiles: [BloomBoxUserProfile] {
        guard let saved = try? JSONDecoder().decode([BloomBoxUserProfile].self, from: storedProfiles),
              !saved.isEmpty else { return [.initial] }
        return saved.contains(where: { $0.id == BloomBoxUserProfile.primaryID })
            ? saved : [.initial] + saved
    }
    private var currentProfile: BloomBoxUserProfile {
        gameBoxProfiles.first(where: { $0.id == activeProfileID }) ?? gameBoxProfiles[0]
    }
    private var autoBackgroundTaskID: String {
        (focusedKey ?? "") + ":" + String(autoBackgrounds) + ":" +
        String(safeGraphics) + ":" + String(constrained) + ":" +
        String(wallpaperRules.revision) + ":" + String(wallpaperCatalogReady) + ":" + String(nativeSwitch)
    }
    private var artworkIntroTimeoutID: String {
        String(artworkIntroVisible) + ":" + String(safeGraphics)
    }
    @StateObject private var favoriteSnapshot = BloomIDSnapshot()
    @StateObject private var hiddenSnapshot = BloomIDSnapshot()
    private var favorites: Set<String> { favoriteSnapshot.read(favoritesJSON) }
    private var hiddenIDs: Set<String> { hiddenSnapshot.read(hiddenAppsJSON) }
    private func setHidden(_ app: BloomBoxGameBoxEntry, hidden: Bool) {
        var values = hiddenIDs
        if hidden { values.insert(app.id) } else { values.remove(app.id) }
        guard let data = try? JSONEncoder().encode(values.sorted()),
              let json = String(data: data, encoding: .utf8) else { return }
        hiddenAppsJSON = json
        if hidden && focusedKey == app.id { focusedKey = nil }
    }
    private func key(_ app: BloomBoxGameBoxEntry) -> String { app.id }
    private func title(_ app: BloomBoxGameBoxEntry) -> String { app.name }

    private var visibleApps: [BloomBoxGameBoxEntry] {
        BloomBoxHomeAppPolicy.gameOrder(entries, hidden: showHiddenApps ? [] : hiddenIDs,
            favorites: favorites, alphabetical: alphabetical, key: key, title: title)
    }
    private var selectedApp: BloomBoxGameBoxEntry? {
        let apps = visibleApps
        return apps.first(where: { key($0) == focusedKey }) ?? apps.first
    }
    private var focusedAccent: Color {
        if isSwitchTheme {
            return playniteSwitch.style?.accent ?? Color(red: 0.24, green: 0.86, blue: 0.73)
        }
        if let theme = BloomBoxGameBoxTheme(rawValue: selectedThemeID), theme.customPalette { return theme.tint }
        guard let app = selectedApp else { return Color(red: 0.42, green: 0.79, blue: 0.98) }
        return accent(for: app)
    }
    private func accent(for app: BloomBoxGameBoxEntry) -> Color {
        let colors: [Color] = [
            Color(red: 0.44, green: 0.81, blue: 0.99),
            Color(red: 0.99, green: 0.67, blue: 0.40),
            Color(red: 0.82, green: 0.61, blue: 0.99),
            Color(red: 0.48, green: 0.91, blue: 0.78),
            Color(red: 0.99, green: 0.54, blue: 0.69)
        ]
        let seed = key(app).utf8.reduce(0) { (($0 &* 31) &+ Int($1)) & 0x7fffffff }
        return colors[seed % colors.count]
    }
    private func cover(_ app: BloomBoxGameBoxEntry) -> UIImage? {
        guard !safeGraphics else { return nil }
        return artwork.image(for: key(app), kind: .cover)
    }
    private func backdrop(_ app: BloomBoxGameBoxEntry) -> UIImage? {
        guard !safeGraphics else { return nil }
        // Explicit edits always outrank downloads; auto artwork is a separate
        // cache mode and can never replace user-selected artwork.
        return artwork.image(for: key(app), kind: .background) ??
        artwork.image(for: key(app), kind: .cover) ??
        (autoBackgrounds ? artwork.image(for: key(app), kind: .background,
                                        mode: autoBackgroundMode) : nil) ??
        app.icon
    }

    var body: some View {
        nativeSwitchPresentations(gameBoxBody)
    }

    private func nativeSwitchPresentations<Content: View>(_ content: Content) -> some View {
        content
        .task(id: (nativeSwitch || glassTheme || choosingTheme) && nativeScenePhase == .active) {
            guard (nativeSwitch || glassTheme || choosingTheme), nativeScenePhase == .active else { return }
            await nativeControllerLoop()
        }
        .task(id: nativeSwitch && nativeScenePhase == .active) {
            guard nativeSwitch, nativeScenePhase == .active else { return }
            await nativeNetworkLoop()
        }
        .sheet(isPresented: $nativeNews) {
            NavigationView {
                ScrollView {
                    BloomBoxGameBoxNewsView().padding(16)
                }
                .navigationTitle(nativeString("News", "Noticias"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(nativeString("Done", "Listo")) { nativeNews = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $nativeAlbum) {
            NavigationView {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 14)], spacing: 14) {
                        ForEach(visibleApps) { app in
                            Button {
                                nativeFooterFocus = nil
                                select(app)
                                nativeAlbum = false
                            } label: {
                                VStack(spacing: 6) {
                                    if let image = cover(app) ?? app.icon {
                                        Image(uiImage: image).resizable().scaledToFit().frame(height: 105)
                                    } else {
                                        Image(systemName: "photo").font(.largeTitle).frame(height: 105)
                                    }
                                    Text(app.name).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
                .navigationTitle(nativeString("Game artwork", "Álbum de juegos"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(nativeString("Done", "Listo")) { nativeAlbum = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .allowsHitTesting(!(glassMenuOpen || nativeSettings || nativeGameOptions || choosingTheme))
        .accessibilityHidden(glassMenuOpen || nativeSettings || nativeGameOptions || choosingTheme)
        .overlay {
            if choosingTheme {
                themeGallery
            } else if glassTheme && glassSettings {
                glassSettingsPanel
            } else if glassTheme, let app = entries.first(where: { $0.id == glassAppID }) {
                glassGamePanel(app)
            } else if nativeSwitch && nativeSettings {
                nativeSettingsPanel
            } else if nativeSwitch && nativeGameOptions {
                nativeOptionsPanel
            }
        }
        .onChange(of: entries.map(\.id)) { ids in
            if let id = glassAppID, !ids.contains(id) { glassAppID = nil }
        }
        .onChange(of: nativeGameOptions) { visible in
            if visible { nativeOptionFocus = 0 }
        }
        .alert(nativeString("Remove downloaded backgrounds?", "¿Quitar fondos descargados?"), isPresented: $nativeSettingsConfirmClear) {
            Button(nativeString("Cancel", "Cancelar"), role: .cancel) {}
            Button(nativeString("Remove", "Eliminar"), role: .destructive) { nativeClearDownloadedBackgrounds() }
        } message: {
            Text(nativeString("Custom covers and backgrounds are kept.", "Se conservan las carátulas y fondos personalizados."))
        }
        .alert(nativeString("Remove imported theme?", "¿Eliminar tema importado?"), isPresented: $nativeSettingsConfirmRemove) {
            Button(nativeString("Cancel", "Cancelar"), role: .cancel) {}
            Button(nativeString("Remove", "Eliminar"), role: .destructive) { nativeRemoveImportedTheme() }
        }
    }

    private var gameBoxBody: some View {
        GeometryReader { geometry in
            // Geometry may briefly be zero during LiveProcess orientation changes.
            let safeWidth = geometry.size.width.isFinite && geometry.size.width > 0 ? geometry.size.width : 844
            let safeHeight = geometry.size.height.isFinite && geometry.size.height > 0 ? geometry.size.height : 390
            // iPhone landscape can report 375-450 points after safe areas.
            // Its original noncompact sizes exceeded the available height.
            let compact = safeHeight < 520
            // Real app icons, no card shells. Size is bounded by screen height
            // and width, so icons remain whole on iPhone landscape and iPad.
            let iconSize = isSwitchTheme
                ? min(max(safeHeight * 0.37, 105), min(safeWidth * 0.17, 160))
                : min(max(safeHeight * 0.41, 110), min(safeWidth * 0.18, 174))
                    * (nativeIconSize == 0 ? 0.83 : nativeIconSize == 2 ? 1.08 : 1.0)
            ZStack {
                if nswHome {
                    nswHomeScreen(width: safeWidth, height: safeHeight)
                } else if nativeSwitch {
                    nativeSwitchHome(width: safeWidth, height: safeHeight)
                } else {
                consoleBackground
                VStack(spacing: compact ? 7 : 15) {
                    Group {
                        if isSwitchTheme {
                            switchHeader(compact: compact)
                        } else {
                            header(compact: compact)
                        }
                    }
                        .frame(height: compact ? 42 : 55)
                        .padding(.horizontal, compact ? 12 : 25)
                    if isSwitchTheme {
                        Rectangle()
                            .fill(.white.opacity(0.55))
                            .frame(height: 1)
                            .padding(.horizontal, compact ? 12 : 25)
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: 0)
                    if visibleApps.isEmpty {
                        emptyLibrary
                            .frame(height: iconSize + 28)
                    } else {
                        carousel(iconSize: iconSize)
                            .frame(height: iconSize + 28)
                    }
                    if isSwitchTheme {
                        Rectangle()
                            .fill(.white.opacity(0.55))
                            .frame(height: 1)
                            .padding(.horizontal, compact ? 12 : 25)
                            .accessibilityHidden(true)
                    }
                    if isSwitchTheme {
                        switchFooter(compact: compact)
                            .frame(height: compact ? 76 : 92)
                            .padding(.horizontal, compact ? 12 : 25)
                    } else {
                        detailPanel(compact: compact)
                            // Original Liquid Glass layout is unaffected.
                            .frame(height: compact ? 100 : 120)
                            .padding(.horizontal, compact ? 12 : 25)
                    }
                }
                .padding(.vertical, compact ? 3 : 12)
                }
                if showProfileSwitcher {
                    gameBoxProfilePicker(width: safeWidth, height: safeHeight)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        .zIndex(30)
                }
                if artworkIntroVisible {
                    BloomBoxGameBoxArtworkIntro(
                        icons: Array(visibleApps.prefix(5).compactMap(\.icon)),
                        reduceMotion: reduceMotion,
                        safeMode: safeGraphics,
                        onSkip: { dismissArtworkIntro() },
                        onEnableGraphics: { resumeSafeGraphicsAndLoadArt() }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(10)
                }
            }
            .frame(width: safeWidth, height: safeHeight)
        }
        .background((nativeSwitch ? switchPaper : Color.black).ignoresSafeArea())
        .background(BloomBoxOrientationLock(mask: .landscape).frame(width: 0, height: 0))
        .navigationBarHidden(true)
        .preferredColorScheme(nativeSwitch && nativeSwitchLight ? .light : .dark)
        .photosPicker(isPresented: $photoPickerPresented, selection: $selectedPhoto, matching: .images)
        .fileImporter(isPresented: $importingPlayniteFile, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                installPlayniteFromFiles(url)
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    playniteNotice = error.localizedDescription
                }
            }
        }
        .fileImporter(isPresented: $filesPickerPresented, allowedContentTypes: [.image]) { result in
            guard let target = artworkTargetKey else { return }
            let kind = artworkTargetKind
            artworkTargetKey = nil
            do {
                try importArtworkFile(result.get(), for: target, kind: kind)
            } catch {
                artworkError = error.localizedDescription
                BloomBoxCrashJournal.shared.record("gamebox.artwork.files.failed")
            }
        }
        .onChange(of: selectedPhoto) { photo in
            guard let photo, let target = artworkTargetKey else { return }
            let kind = artworkTargetKind
            importingArtwork = true
            Task { @MainActor in
                defer {
                    importingArtwork = false
                    selectedPhoto = nil
                    artworkTargetKey = nil
                }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try artwork.save(try decodeArtwork(data), for: target, kind: kind)
                    BloomBoxCrashJournal.shared.record("gamebox.artwork.import.success")
                } catch {
                    BloomBoxCrashJournal.shared.record("gamebox.artwork.import.failed")
                    artworkError = error.localizedDescription
                }
            }
        }
        .overlay {
            if importingArtwork || playniteInstallInProgress {
                ProgressView(playniteInstallInProgress
                    ? (BloomBoxL10n.isEnglish ? "Installing Nintendo Switch-ish…" : "Instalando Nintendo Switch-ish…")
                    : "Importando imagen…")
                    .padding(18)
                    .background(.black.opacity(0.85),
                                in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .alert("No se pudo importar la imagen", isPresented: Binding(
            get: { artworkError != nil },
            set: { if !$0 { artworkError = nil } }
        )) {
            Button("Entendido", role: .cancel) { artworkError = nil }
        } message: {
            Text(artworkError ?? "")
        }
        .onAppear {
            BloomBoxCrashJournal.shared.enterGameBox()
            refreshDualSenseBattery()
            if !hybridFocusKey.isEmpty,
               visibleApps.contains(where: { key($0) == hybridFocusKey }) {
                focusedKey = hybridFocusKey
                hybridFocusKey = ""
            } else if focusedKey == nil {
                focusedKey = visibleApps.first.map(key)
            }
            refreshSystemBudget()
            refreshStorage()
            UIDevice.current.isBatteryMonitoringEnabled = true
            refreshBattery()
            if !nativeSwitch { beginArtworkIntroIfNeeded() }
            switchFocusPulse = animateSwitchFocus
        }
        .onChange(of: animateSwitchFocus) { switchFocusPulse = $0 }
        .onDisappear {
            cancelNSWLaunch()
            nswBarPress = nil
            nswAudio.clear()
            switchFocusPulse = false
            BloomBoxCrashJournal.shared.leaveGameBox()
            artworkIntroVisible = false
            artworkIntroDidRun = false
            wallpaperCatalogReady = false
            showProfileSwitcher = false
        }
        // The catalog refresh is independent of icon swiping. Resolve the
        // selected game's wallpaper only after we have validated the rules
        // (or retained the verified offline cache).
        .task {
            await wallpaperRules.refreshIfNeeded()
            guard !Task.isCancelled else { return }
            wallpaperCatalogReady = true
        }
        .task(id: artworkPrefetchKey, priority: .utility) {
            guard let focus = artworkPrefetchKey else { return }
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, !safeGraphics, !launchPending else { return }
            let items = visibleApps
            guard let index = items.firstIndex(where: { $0.id == focus }) else { return }
            var requests: [BloomMemory.Request] = []
            for neighbor in [index + 1, index - 1] where items.indices.contains(neighbor) {
                let item = key(items[neighbor])
                let cover = artwork.request(for: item, kind: .cover)
                let background = nativeSwitch ? nil : artwork.request(for: item, kind: .background)
                let automatic = autoBackgrounds && !nativeSwitch
                    ? artwork.request(for: item, kind: .background, mode: autoBackgroundMode) : nil
                if let request = background ?? cover ?? automatic {
                    requests.append(request)
                }
            }
            await BloomArtworkPrefetch.shared.warm(requests)
        }
        .task(id: autoBackgroundTaskID) {
            guard wallpaperCatalogReady else { return }
            guard !nativeSwitch else { return }
            await resolveAutomaticBackground()
            if let selectedApp, key(selectedApp) == artworkIntroAppKey {
                await finishArtworkIntroAfterLookup()
            }
        }
        .task(id: artworkIntroTimeoutID) {
            guard artworkIntroVisible else { return }
            // The internet can be down; never keep the GameBox UI covered
            // indefinitely. The normal lookup continues behind this view.
            do { try await Task.sleep(nanoseconds: 6_000_000_000) }
            catch { return }
            guard !Task.isCancelled else { return }
            dismissArtworkIntro()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            BloomBoxCrashJournal.shared.returnedToForeground(gameBoxVisible: true)
            refreshBattery()
            refreshStorage()
        }
        .sheet(isPresented: $showExpiryReminders) {
            NavigationView {
                if #available(iOS 16.2, *) {
                    BloomBoxExpiryReminderSettings()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Listo") { showExpiryReminders = false }
                            }
                        }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "bell.slash").font(.largeTitle)
                        Text("Los avisos de caducidad requieren iOS 16.2 o posterior.")
                            .multilineTextAlignment(.center)
                        Button("Cerrar") { showExpiryReminders = false }
                    }
                    .padding()
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $showDiagnostics) {
            NavigationView {
                BloomBoxDiagnosticsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { showDiagnostics = false }
                        }
                    }
            }
            .navigationViewStyle(.stack)
        }
        .onChange(of: nativeScenePhase) { phase in
            if phase != .active {
                cancelNSWLaunch()
                nswBarPress = nil
                nswAudio.clear()
            }
        }
        .task(id: nswBarPress?.id) {
            guard let press = nswBarPress else { return }
            do { try await Task.sleep(nanoseconds: 333_333_333) } catch { return }
            guard !Task.isCancelled, nswHome, nativeScenePhase == .active,
                  nswBarPress?.id == press.id else { return }
            nswBarPress = nil
            nativeFooterAction(press.index)
        }
        .task(id: nswLaunch?.id) {
            guard let pending = nswLaunch else { return }
            do { try await Task.sleep(nanoseconds: 483_333_333) } catch { return }
            guard !Task.isCancelled, nswHome, nativeScenePhase == .active,
                  nswLaunch?.id == pending.id else { return }
            guard entries.contains(where: { key($0) == pending.appKey }) else {
                cancelNSWLaunch()
                playNSW(.error)
                return
            }
            nswLaunch = nil
            performGameLaunch(key: pending.appKey, forceJIT: pending.forceJIT)
        }
        .onChange(of: navigationSounds) { enabled in
            if !enabled { nswAudio.clear() }
        }
        .onChange(of: selectedThemeID) { _ in
            if nswHome { playNSW(.home) }
            else {
                cancelNSWLaunch()
                nswBarPress = nil
                nswAudio.clear()
            }
            nativeFooterFocus = nil
            nativeHeaderFocus = nil
            if nativeSwitch { dismissArtworkIntro() }
            else { nativeSettings = false }
        }
        .onChange(of: entries.map(key)) { keys in
            if let focusedKey, !keys.contains(focusedKey) {
                self.focusedKey = visibleApps.first.map(key)
            } else if self.focusedKey == nil {
                self.focusedKey = visibleApps.first.map(key)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            BloomBoxCrashJournal.shared.record("gamebox.memory_warning.graphics_safed")
            safeGraphics = true
            dismissArtworkIntro()
            // BloomMemory handles the global warning without invalidating visible images.
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            refreshSystemBudget()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            refreshSystemBudget()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            refreshBattery()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            refreshDualSenseBattery()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            refreshDualSenseBattery()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            refreshDualSenseBattery()
        }
        .onChange(of: tourCollect) { collecting in
            if collecting { dismissArtworkIntro() }
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.explore)) { note in
            if note.object as? String == "controller" { showNikaidoPanel = true }
        }
        .sheet(isPresented: $showNikaidoPanel, onDismiss: {
            NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "controller")
        }) {
            BloomBoxNikaidoControllerView(
                gameID: selectedApp?.bundleID ?? selectedApp?.id ?? "gamebox",
                gameName: selectedApp?.name ?? "GameBox"
            )
        }
        .confirmationDialog("GameBox", isPresented: $quickMenu) {
            if !hiddenIDs.isEmpty {
                Button(BloomBoxL10n.isEnglish
                       ? (showHiddenApps ? "Hide hidden apps" : "Show hidden apps")
                       : (showHiddenApps ? "Ocultar apps escondidas" : "Mostrar apps escondidas"),
                       systemImage: showHiddenApps ? "eye.slash" : "eye") {
                    showHiddenApps.toggle()
                }
            }
            if safeGraphics {
                Button("Reactivar fondos de GameBox", systemImage: "photo") {
                    showSafeGraphicsAlert = true
                }
            }
            Button(BloomBoxGameBoxL10n.t(artworkIntroEnabled ? "Desactivar animación de carga" : "Activar animación de carga"),
                   systemImage: "waveform") {
                artworkIntroEnabled.toggle()
            }
            Button("Actualizar catálogo de fondos", systemImage: "arrow.clockwise") {
                Task {
                    await wallpaperRules.refreshIfNeeded(force: true)
                    await resolveAutomaticBackground(force: true)
                }
            }
            Button(BloomBoxL10n.isEnglish ? "GameBox theme" : "Tema de GameBox",
                   systemImage: "paintpalette.fill") { openThemeGallery() }
            Button(BloomBoxL10n.isEnglish ? "Switch theme credits · David Griggs (MIT)" : "Créditos tema Switch · David Griggs (MIT)",
                   systemImage: "link") {
                if let url = URL(string: "https://github.com/davidkgriggs/Nintendo-Switch-ish") {
                    UIApplication.shared.open(url)
                }
            }
            if playniteSwitch.installed {
                Button(BloomBoxL10n.isEnglish ? "Remove imported Switch theme" : "Eliminar tema Switch importado",
                       systemImage: "trash") {
                    do {
                        try playniteSwitch.uninstall()
                        if isSwitchTheme || selectedThemeID == "switch-ish" { selectedThemeID = "glass" }
                        playniteNotice = BloomBoxL10n.isEnglish ? "Theme removed." : "Tema eliminado."
                    } catch {
                        playniteNotice = error.localizedDescription
                    }
                }
            } else {
                Button(BloomBoxL10n.isEnglish ? "Download original Switch theme (.pthm)" : "Descargar tema Switch original (.pthm)",
                       systemImage: "arrow.down.circle") {
                    downloadOriginalPlayniteSwitch()
                }
                .disabled(playniteInstallInProgress)
                Button(BloomBoxL10n.isEnglish ? "Import Nintendo Switch-ish (.pthm)" : "Importar Nintendo Switch-ish (.pthm)",
                       systemImage: "doc") {
                    importingPlayniteFile = true
                }
                .disabled(playniteInstallInProgress)
            }
            Button("Diagnósticos y recuperación") { showDiagnostics = true }
            Button("Administrar aplicaciones", action: openManagement)
            Button("Instalar IPA", action: openInstall)
            Button(BloomBoxL10n.isEnglish ? "Modules" : "Módulos") { openTools("modules") }
            Button("JIT") { openTools("jit") }
            Button(BloomBoxL10n.isEnglish ? "BloomBox settings" : "Ajustes de BloomBox") { openTools("settings") }
            Button("Cambiar interfaz", action: openInterface)
            Button("Volver al escritorio", action: backToHome)
        }
        .alert(BloomBoxL10n.isEnglish ? "Playnite theme" : "Tema de Playnite",
               isPresented: Binding(
                   get: { playniteNotice != nil },
                   set: { if !$0 { playniteNotice = nil } }
               )) {
            Button(BloomBoxL10n.isEnglish ? "OK" : "Entendido", role: .cancel) {
                playniteNotice = nil
            }
        } message: {
            Text(playniteNotice ?? "")
        }
        .alert("Fondos desactivados por seguridad", isPresented: $showSafeGraphicsAlert) {
            Button("Activar fondos") { resumeSafeGraphicsAndLoadArt() }
            Button("Mantener modo seguro", role: .cancel) {}
        } message: {
            Text("GameBox activó SAFE tras una sesión interrumpida o una alerta de memoria. Puedes reactivar los fondos; si vuelve a cerrarse, revisa Diagnósticos.")
        }
        .alert("Función futura", isPresented: Binding(
            get: { upcomingFeature != nil },
            set: { if !$0 { upcomingFeature = nil } }
        )) {
            Button("Entendido", role: .cancel) { upcomingFeature = nil }
        } message: {
            Text(BloomBoxGameBoxL10n.t(upcomingFeature ?? ""))
        }
        .accessibilityIdentifier("bloombox.gamebox.v2")
    }


    // Native HOME presentation. No third-party packages, assets or guest changes.
    private func nativeString(_ english: String, _ spanish: String) -> String {
        BloomBoxL10n.isEnglish ? english : spanish
    }

    // NSW-Home DrawHome uses a 1280 x 720 logical screen, with a wider
    // horizontal viewport on wide displays. Preserve its vertical landmarks.
    private func nswHomeScreen(width: CGFloat, height: CGFloat) -> some View {
        let scale = min(height / 720, width / 960)
        let factor: CGFloat = nativeIconSize == 0 ? 0.80 : nativeIconSize == 2 ? 1.13 : 1
        let tile = 256 * scale * factor
        let rowInset = 106 * scale
        let rowHeight = tile + 20 * scale
        return ZStack(alignment: .topLeading) {
            switchPaper
            Group {
                if tourCollect { nativeSwitchHeader(short: height < 420) }
                else { nswHomeHeader(scale: scale) }
            }
                .padding(.horizontal, 48 * scale)
                .frame(width: width, height: 68 * scale)
                .offset(y: 42 * scale)
            nativeSwitchCarousel(tile: tile, inset: rowInset)
                .frame(width: width, height: rowHeight)
                .offset(y: 200 * scale - (rowHeight - tile) / 2)
            nativeSwitchToolbar(diameter: 80.2 * scale)
                .frame(width: width, height: 94 * scale)
                .offset(y: 513.3 * scale)
            if let footer = nativeFooterFocus {
                Text(nativeFooterName(footer))
                    .font(.system(size: 23.4 * scale, weight: .medium))
                    .foregroundStyle(switchCyan)
                    .lineLimit(1)
                    .frame(width: min(width, 310 * scale))
                    .position(x: width / 2 + BloomBoxNSWStyle.barOffset(footer) * scale,
                              y: 625 * scale)
            }
            nativeSwitchHints(short: height < 420)
                .padding(.horizontal, 48 * scale)
                .frame(width: width, height: 54 * scale)
                .offset(y: max(0, height - 66 * scale))
        }
        .overlayPreferenceValue(BloomBoxNSWTileAnchor.self) { anchor in
            GeometryReader { geo in
                if let pending = nswLaunch {
                    let rect: CGRect? = anchor.map { geo[$0] }
                    BloomBoxNSWLaunchEffect(launch: pending, tileRect: rect,
                                            light: nativeSwitchLight)
                } else if nativeGameRowFocused && !launchPending {
                    if let anchor {
                        let rect = geo[anchor]
                        let name = nativeFocusTitle
                        let font = 22.7 * scale
                        let titleWidth = min(geo.size.width - 32 * scale,
                                             min(700 * scale, (name as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: font, weight: .medium)]).width) + 31 * scale)
                        let center = max(24.7 * scale + titleWidth / 2,
                                         min(geo.size.width - 16.7 * scale - titleWidth / 2, rect.midX))
                        if rect.maxX > 0 && rect.minX < geo.size.width {
                            HStack(spacing: 5 * scale) {
                                if !nativeAllSoftwareFocus {
                                    Image(systemName: "arrow.down.square.fill")
                                        .font(.system(size: 20 * scale))
                                }
                                Text(name).lineLimit(1)
                            }
                            .font(.system(size: font, weight: .medium))
                            .foregroundStyle(switchCyan)
                            .frame(width: titleWidth, height: 42 * scale)
                            .position(x: center, y: 170.5 * scale)
                        }
                    } else if visibleApps.isEmpty {
                        Text(nativeString("Install games to get started", "Instala juegos para empezar"))
                            .font(.system(size: 24 * scale))
                            .foregroundStyle(BloomBoxNSWStyle.sub(light: nativeSwitchLight))
                            .frame(width: geo.size.width, height: 40 * scale)
                            .position(x: geo.size.width / 2, y: 150 * scale)
                    }
                } else if let header = nativeHeaderFocus {
                    Text(nativeHeaderName(header))
                        .font(.system(size: 22.7 * scale, weight: .medium))
                        .foregroundStyle(switchCyan)
                        .position(x: 120 * scale, y: 131 * scale)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .foregroundStyle(switchInk)
        .frame(width: width, height: height)
        .clipped()
        .allowsHitTesting(!launchPending && nswBarPress == nil)
        .accessibilityIdentifier("bloombox.gamebox.nswHome")
    }

    private func nswHomeHeader(scale: CGFloat) -> some View {
        HStack(spacing: 13.3 * scale) {
            // One real profile picker; the additional portraits are real
            // BloomBox profiles, not fictitious console users.
            ForEach(Array(gameBoxProfiles.prefix(5)), id: \.id) { profile in
                Button {
                    nativeHeaderFocus = 0
                    nativeFooterFocus = nil
                    selectionHaptic(.confirm)
                    showProfileSwitcher = true
                } label: {
                    BloomBoxProfileAvatar(profile: profile, size: 53.33 * scale)
                        .padding(4 * scale)
                        .background(BloomBoxNSWStyle.button(light: nativeSwitchLight), in: Circle())
                        .overlay {
                            BloomBoxNSWFocusRing(radius: 40 * scale,
                                selected: nativeHeaderFocus == 0 && profile.id == currentProfile.id,
                                paused: !carouselVisible || reduceMotion || safeGraphics,
                                lineWidth: 4.2 * scale)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(profile.name)
            }
            Spacer(minLength: 2)
            if safeGraphics {
                Button("SAFE") { showSafeGraphicsAlert = true }
                    .foregroundStyle(.orange)
            }
            TimelineView(.periodic(from: .now, by: 60)) { time in
                Text(time.date, format: .dateTime.hour().minute()).monospacedDigit()
            }
            if let symbol = nativeNetworkIcon { Image(systemName: symbol) }
            if let percent = batteryPercent {
                Text("\(percent)%").monospacedDigit()
                Image(systemName: percent >= 80 ? "battery.100" : percent >= 50 ? "battery.75" :
                      percent >= 25 ? "battery.50" : percent >= 10 ? "battery.25" : "battery.0")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 26 * scale, weight: .regular))
        .accessibilityIdentifier("bloombox.gamebox.profiles.open")
    }

    private func nativeSwitchHome(width: CGFloat, height: CGFloat) -> some View {
        let short = height < 420
        let inset = nswHome ? min(76, max(16, width * 0.079)) : min(38, max(14, width * 0.045))
        let sizeFactor: CGFloat = nativeIconSize == 0 ? 0.80 : nativeIconSize == 2 ? 1.13 : 1
        let tile = max(58, min(height * (nswHome ? 0.37 : 0.41) * sizeFactor, min(width * 0.205 * sizeFactor, 236)))
        let circle = min(short ? 46.0 : 60.0, max(30, height * 0.13))
        return VStack(spacing: 0) {
            nativeSwitchHeader(short: short)
                .padding(.horizontal, inset)
                .frame(height: short ? 43 : 62)
            Spacer(minLength: 2)
            Text(nativeFocusTitle)
                .font(.system(size: short ? 17 : 23, weight: .medium))
                .foregroundStyle(switchCyan)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, inset + 5)
                .frame(height: short ? 24 : 32)
            nativeSwitchCarousel(tile: tile, inset: inset)
                .frame(height: tile + 14)
            Spacer(minLength: 4)
            nativeSwitchToolbar(diameter: circle)
            Spacer(minLength: 4)
            if !nswHome {
                Rectangle().fill(switchInk.opacity(0.52)).frame(height: 1)
                    .padding(.horizontal, inset)
            }
            nativeSwitchHints(short: short)
                .padding(.horizontal, inset)
                .frame(height: short ? 32 : 42)
        }
        .padding(.vertical, short ? 2 : 8)
        .foregroundStyle(switchInk)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(switchPaper)
        .accessibilityIdentifier("bloombox.gamebox.nativeSwitch")
    }

    private var nativeFocusTitle: String {
        if let i = nativeHeaderFocus { return nativeHeaderName(i) }
        if let i = nativeFooterFocus { return nativeFooterName(i) }
        if nativeAllSoftwareFocus { return nativeString("All software", "Todos los programas") }
        return selectedApp?.name ?? nativeString("No games installed", "No hay juegos instalados")
    }

    private func nativeHeaderName(_ index: Int) -> String {
        switch index {
        case 0: return nativeString("Profile", "Perfil")
        case 1: return nativeString("Library", "Biblioteca")
        default: return nativeString("Install", "Instalar")
        }
    }

    private func nativeHeaderAction(_ index: Int) {
        switch index {
        case 0: showProfileSwitcher = true
        case 1: openManagement()
        default: openInstall()
        }
    }

    private func nativeSwitchHeader(short: Bool) -> some View {
        HStack(spacing: 9) {
            Button {
                nativeFooterFocus = nil
                showProfileSwitcher = true
                selectionHaptic()
            } label: {
                BloomBoxProfileAvatar(profile: currentProfile, size: short ? 34 : 46)
                    .overlay(Circle().strokeBorder(nativeHeaderFocus == 0 ? switchCyan : switchInk.opacity(0.24),
                                                  lineWidth: nativeHeaderFocus == 0 ? 3 : 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nativeString("Change profile", "Cambiar perfil") + ": " + currentProfile.name)
            .accessibilityIdentifier("bloombox.gamebox.profiles.open")
            Spacer()
            Button(action: openManagement) {
                Image(systemName: "square.grid.3x3.fill").frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(nativeHeaderFocus == 1 ? switchCyan : .clear, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nativeString("Library", "Biblioteca"))
            .bloomBoxTourAnchor("gamebox:library")
            Button(action: openInstall) {
                Image(systemName: "plus").frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(nativeHeaderFocus == 2 ? switchCyan : .clear, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nativeString("Install", "Instalar"))
            .bloomBoxTourAnchor("gamebox:install")
            if safeGraphics {
                Button("SAFE") { showSafeGraphicsAlert = true }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.orange)
            }
            TimelineView(.periodic(from: .now, by: 60)) { time in
                Text(time.date, format: .dateTime.hour().minute())
                    .monospacedDigit()
            }
            if let symbol = nativeNetworkIcon {
                Image(systemName: symbol)
                    .accessibilityLabel(nativeString("Network status", "Estado de red"))
            }
            if let percent = batteryPercent {
                Text("\(percent)%").monospacedDigit()
                Image(systemName: percent >= 80 ? "battery.100" :
                      percent >= 50 ? "battery.75" :
                      percent >= 25 ? "battery.50" :
                      percent >= 10 ? "battery.25" : "battery.0")
            }
        }
        .font(.system(size: short ? 15 : 19, weight: .medium))
    }

    private func nativeSwitchCarousel(tile: CGFloat, inset: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: nswHome ? tile * (22.0 / 384.0 - 12.0 / 256.0) : 6) {
                    if nswHome && visibleApps.isEmpty {
                        ForEach(0..<5, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: tile * 0.047)
                                .strokeBorder(BloomBoxNSWStyle.rule(light: nativeSwitchLight), lineWidth: tile * 2 / 256)
                                .frame(width: tile, height: tile)
                                .padding(tile * 6 / 256)
                                .accessibilityHidden(true)
                        }
                    }
                    ForEach(visibleApps, id: \.id) { app in
                        nativeSwitchTile(app, size: tile)
                            .id(app.id)
                    }
                    Button {
                        openManagement()
                    } label: {
                        if nswHome {
                            Image(systemName: "square.grid.3x3.fill")
                                .font(.system(size: tile * 0.23, weight: .medium))
                                .frame(width: tile * 0.613, height: tile * 0.613)
                                .background(BloomBoxNSWStyle.button(light: nativeSwitchLight), in: Circle())
                                .padding(tile * 6.5 / 256)
                                .overlay {
                                    BloomBoxNSWFocusRing(radius: tile,
                                                        selected: nativeGameRowFocused && nativeAllSoftwareFocus && !launchPending,
                                                        paused: !carouselVisible || reduceMotion || safeGraphics,
                                                        lineWidth: tile * 4.2 / 256)
                                }
                                .frame(width: tile + tile * 12 / 256, height: tile + tile * 12 / 256)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "square.grid.3x3.fill").font(.system(size: tile * 0.31))
                                Text(nativeString("All software", "Todos los programas"))
                                    .font(.system(size: 12, weight: .medium))
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: tile, height: tile)
                            .background(switchInk.opacity(0.07))
                            .overlay(Rectangle().strokeBorder(switchInk.opacity(0.24), lineWidth: 1))
                            .padding(5)
                            .overlay(Rectangle().strokeBorder(nativeGameRowFocused && nativeAllSoftwareFocus ? switchCyan : .clear, lineWidth: 3))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(nativeString("All software", "Todos los programas"))
                    .bloomBoxTourAnchor("gamebox:library")
                    .anchorPreference(key: BloomBoxNSWTileAnchor.self, value: .bounds) {
                        nswHome && nativeAllSoftwareFocus ? $0 : nil
                    }
                    .id(nativeAllSoftwareID)
                }
                .padding(.horizontal, nswHome ? max(0, inset - tile * 6 / 256) : inset)
                .padding(.vertical, nswHome ? 0 : 5)
            }
            .onChange(of: nativeScrollTarget) { next in
                guard let next, nativeGameRowFocused else { return }
                withAnimation(reduceMotion ? nil : (nswHome ? .timingCurve(0.17, 0.67, 0.30, 1, duration: 0.20) : .easeOut(duration: 0.18))) {
                    proxy.scrollTo(next)
                }
            }
        }
    }

    private func nativeSwitchTile(_ app: BloomBoxGameBoxEntry, size: CGFloat) -> some View {
        let selected = selectedApp?.id == app.id && nativeGameRowFocused && !nativeAllSoftwareFocus
        return ZStack(alignment: .topTrailing) {
            Group {
                if let image = cover(app) ?? app.icon {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        switchInk.opacity(0.09)
                        Image(systemName: "gamecontroller").font(.system(size: size * 0.37))
                    }
                }
            }
            .frame(width: size, height: size)
            .clipped()
            if app.requiresJIT {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(.black.opacity(0.75))
            }
            if favorites.contains(key(app)) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(.black.opacity(0.75))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: nswHome ? size * 0.047 : 0))
        .padding(nswHome ? size * 6 / 256 : 4)
        .background {
            if nswHome && selected && !launchPending {
                RoundedRectangle(cornerRadius: size * 0.047 + size * 4 / 256)
                    .fill(BloomBoxNSWStyle.tileFrame(light: nativeSwitchLight))
                    .padding(size * 2 / 256)
            }
        }
        .overlay {
            if nswHome {
                BloomBoxNSWFocusRing(radius: size * 0.047 + size * 6 / 256,
                                     selected: selected && !launchPending,
                                     paused: !carouselVisible || reduceMotion || safeGraphics,
                                     lineWidth: size * 4 / 256)
            } else {
                Rectangle().strokeBorder(selected ? switchCyan : .clear, lineWidth: 3)
            }
        }
        .anchorPreference(key: BloomBoxNSWTileAnchor.self, value: .bounds) {
            nswHome && selected ? $0 : nil
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let wasSelected = selected
            nativeFooterFocus = nil
            nativeHeaderFocus = nil
            nativeAllSoftwareFocus = false
            if wasSelected || nswHome {
                select(app)
                requestLaunch(app, forceJIT: false)
            } else { select(app) }
        }
        .contextMenu {
            Button(nativeString("Game options", "Opciones del juego")) {
                nativeFooterFocus = nil
                nativeHeaderFocus = nil
                nativeAllSoftwareFocus = false
                select(app)
                nativeGameOptions = true
            }
            Button(nativeString("Game settings", "Ajustes del juego")) { manage(key(app)) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(nativeString("Select, then tap again to start", "Selecciona y vuelve a tocar para iniciar"))
        .accessibilityAction(named: Text(nativeString("Options", "Opciones"))) {
            select(app)
            nativeGameOptions = true
        }
    }

    private func nativeFooterName(_ index: Int) -> String {
        if nswHome {
            let names = [
                nativeString("Library", "Biblioteca"), nativeString("Profiles", "Perfiles"),
                nativeString("News", "Noticias"), nativeString("Store", "Tienda"),
                nativeString("Album", "Álbum"), nativeString("Install", "Instalar"),
                nativeString("Controllers", "Mandos"), "JIT",
                nativeString("Settings", "Ajustes"), nativeString("Desktop", "Escritorio")
            ]
            return names.indices.contains(index) ? names[index] : ""
        }
        switch index {
        case 0: return nativeString("News", "Noticias")
        case 1: return nativeString("Store", "Tienda")
        case 2: return nativeString("Album", "Álbum")
        case 3: return nativeString("Controllers", "Controles")
        case 4: return nativeString("Settings", "Ajustes")
        default: return nativeString("Desktop", "Escritorio")
        }
    }

    private func nativeFooterAction(_ index: Int) {
        if nswHome {
            switch index {
            case 0: openManagement()
            case 1: showProfileSwitcher = true
            case 2: nativeNews = true
            case 3: openTools("store")
            case 4: nativeAlbum = true
            case 5: openInstall()
            case 6: showNikaidoPanel = true
            case 7: openTools("jit")
            case 8: openNativeSettings()
            case 9: backToHome()
            default: break
            }
            return
        }
        switch index {
        case 0: nativeNews = true
        case 1: openTools("store")
        case 2: nativeAlbum = true
        case 3: showNikaidoPanel = true
        case 4: openNativeSettings()
        default: backToHome()
        }
    }

    private func requestNativeFooterAction(_ index: Int) {
        guard nswBarPress == nil, !launchPending else { return }
        if nswHome && !reduceMotion && !safeGraphics && !tourCollect {
            nswBarPress = BloomBoxNSWBarPress(index: index)
        } else {
            nativeFooterAction(index)
        }
    }

    private func nswHomeToolbar(diameter: CGFloat) -> some View {
        let scale = diameter / 80.2
        let icons = ["square.grid.2x2.fill", "person.crop.square", "newspaper", "bag",
                     "photo.on.rectangle", "tray.and.arrow.down", "gamecontroller", "bolt.rectangle", "gearshape", "power"]
        let anchors = ["gamebox:library", "gamebox:profiles", "gamebox:news", "gamebox:store",
                       "gamebox:album", "gamebox:install", "gamebox:controller", "gamebox:jit",
                       "gamebox:menu", "gamebox:desktop"]
        let colors = BloomBoxNSWStyle.toolbarColors(light: nativeSwitchLight)
        return ZStack {
            Capsule().fill(BloomBoxNSWStyle.panel(light: nativeSwitchLight))
                .frame(width: 836 * scale, height: (140.0 / 1.5) * scale)
            ForEach(icons.indices, id: \.self) { i in
                Button {
                    guard nswBarPress == nil else { return }
                    nativeHeaderFocus = nil
                    nativeFooterFocus = i
                    selectionHaptic(.confirm)
                    requestNativeFooterAction(i)
                } label: {
                    ZStack {
                        if nativeFooterFocus == i {
                            Circle().fill(BloomBoxNSWStyle.focusGround(light: nativeSwitchLight))
                            BloomBoxNSWFocusRing(radius: diameter / 2,
                                selected: nswBarPress == nil && !launchPending,
                                paused: !carouselVisible || reduceMotion || safeGraphics,
                                lineWidth: 4.2 * scale)
                        }
                        BloomBoxNSWBarGlyph(symbol: icons[i], color: colors[i], diameter: diameter,
                                           first: i == 0, gear: i == 8, quick: i == 9,
                                           light: nativeSwitchLight,
                                           press: nswBarPress?.index == i ? nswBarPress : nil)
                    }
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(nativeFooterName(i))
                .bloomBoxTourAnchor(anchors[i])
                .offset(x: BloomBoxNSWStyle.barOffset(i) * scale)
            }
        }
        .frame(width: 836 * scale, height: (140.0 / 1.5) * scale)
    }

    @ViewBuilder
    private func nativeSwitchToolbar(diameter: CGFloat) -> some View {
        if nswHome {
            nswHomeToolbar(diameter: diameter)
        } else {
            classicSwitchToolbar(diameter: diameter)
        }
    }

    private func classicSwitchToolbar(diameter: CGFloat) -> some View {
        let icons = ["newspaper.fill", "bag.fill", "photo.on.rectangle.angled", "gamecontroller.fill", "gearshape.fill", "house.fill"]
        let accents: [Color] = [.red, .orange, .blue, switchInk, switchInk, switchInk]
        let anchors = ["gamebox:news", "gamebox:store", "gamebox:album",
                       "gamebox:controller", "gamebox:menu", "gamebox:desktop"]
        return HStack(spacing: diameter * (nswHome ? (122.0 / 1.5 / 80.2 - 1) : 0.35)) {
            ForEach(0..<icons.count, id: \.self) { i in
                Button {
                    nativeHeaderFocus = nil
                    nativeFooterFocus = i
                    selectionHaptic(.confirm)
                    nativeFooterAction(i)
                } label: {
                    Image(systemName: icons[i])
                        .font(.system(size: diameter * (nswHome ? 0.47 : 0.43), weight: .medium))
                        .foregroundStyle(accents[i])
                        .frame(width: diameter, height: diameter)
                        .background(nswHome ? (nativeFooterFocus == i ? BloomBoxNSWStyle.focusGround(light: nativeSwitchLight) : .clear) : switchInk.opacity(nativeSwitchLight ? 0.10 : 0.12), in: Circle())
                        .overlay {
                            if nswHome {
                                BloomBoxNSWFocusRing(radius: diameter / 2,
                                    selected: nativeFooterFocus == i && !launchPending,
                                    paused: !carouselVisible || reduceMotion || safeGraphics,
                                    lineWidth: diameter * 4.2 / 80.2)
                            } else {
                                Circle().strokeBorder(nativeFooterFocus == i ? switchCyan : switchInk.opacity(0.12),
                                                      lineWidth: nativeFooterFocus == i ? 3 : 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(nativeFooterName(i))
                .bloomBoxTourAnchor(anchors[i])
            }
        }
        .padding(.horizontal, nswHome ? diameter * (70.0 / 1.5 / 80.2 - 0.5) : 0)
        .padding(.vertical, nswHome ? diameter * (140.0 / 1.5 / 80.2 - 1) / 2 : 0)
        .background(nswHome ? BloomBoxNSWStyle.panel(light: nativeSwitchLight) : .clear, in: Capsule())
    }

    private func nativeSwitchHints(short: Bool) -> some View {
        HStack(spacing: short ? 12 : 20) {
            Image(systemName: nativeControllerName == nil ? "gamecontroller" : "gamecontroller.fill")
            if let name = nativeControllerName {
                Text(name).lineLimit(1).truncationMode(.tail)
            }
            if let battery = nativeControllerBattery {
                Text("\(battery)%").monospacedDigit()
            }
            Spacer(minLength: 0)
            if selectedApp != nil && nativeGameRowFocused && !nativeAllSoftwareFocus {
                Button { nativeGameOptions = true } label: {
                    nativeHint(nswHome ? "+" : (nativeControllerStyle == "playstation" ? "□" : "X"), nativeString("Options", "Opciones"))
                }
            }
            if !nswHome {
                Button { nativeBack() } label: {
                    nativeHint(nativeControllerStyle == "playstation" ? "○" : "B", nativeString("Back", "Atrás"))
                }
            }
            Button { nativeConfirm() } label: {
                nativeHint(nativeControllerStyle == "playstation" ? "×" : "A",
                           nswHome ? nativeString("Confirm", "Confirmar") :
                           (nativeGameRowFocused && !nativeAllSoftwareFocus ? nativeString("Start", "Iniciar") : nativeString("Select", "Elegir")))
            }
            .disabled(launchPending || (nativeGameRowFocused && !nativeAllSoftwareFocus && selectedApp == nil))
        }
        .buttonStyle(.plain)
        .font(.system(size: short ? 13 : 16, weight: .medium))
    }

    // Settings is an opaque console surface, not a UIKit sheet. Keep the
    // existing HOME input loop and preserve the legacy themes' quick menu.
    private struct NativeSettingRow {
        let title: String
        var value: String? = nil
        var action: (() -> Void)? = nil
    }

    private var nativeSettingsCategories: [String] {
        [nativeString("Appearance", "Apariencia"), nativeString("Desktop", "Escritorio"),
         nativeString("Controllers", "Controles"), nativeString("Behavior", "Comportamiento"),
         nativeString("Storage", "Almacenamiento"), nativeString("Advanced", "Avanzado"),
         nativeString("Credits", "Créditos")]
    }

    private func nativeOnOff(_ value: Bool) -> String {
        value ? nativeString("On", "Activado") : nativeString("Off", "Desactivado")
    }

    private func nativeSettingsLeave(_ action: () -> Void) {
        nativeSettings = false
        glassSettings = false
        action()
    }

    private func nativeSettingsRows(_ category: Int) -> [NativeSettingRow] {
        switch category {
        case 0:
            return [
                .init(title: nativeString("Themes", "Temas"), value: activeGameBoxTheme.title, action: { nativeSettingsLeave { openThemeGallery() } }),
                .init(title: nativeString("Color mode", "Modo de color"), value: nativeSwitchLight ? nativeString("Light", "Claro") : nativeString("Dark", "Oscuro"), action: { nativeSwitchLight.toggle() }),
                .init(title: nativeString("Icon size", "Tamaño de iconos"), value: nativeIconSize == 0 ? nativeString("Small", "Pequeño") : nativeIconSize == 2 ? nativeString("Large", "Grande") : nativeString("Normal", "Normal"), action: { nativeIconSize = (min(2, max(0, nativeIconSize)) + 1) % 3 }),
                .init(title: nativeString("Automatic backgrounds (other themes)", "Fondos automáticos (otros temas)"), value: nativeOnOff(autoBackgrounds), action: { autoBackgrounds.toggle() }),
                .init(title: "GameBox · Liquid Glass", action: { nativeSettingsLeave { selectedThemeID = "glass" } }),
                .init(title: nativeString("Refresh wallpaper catalog", "Actualizar catálogo de fondos"), action: { Task { await wallpaperRules.refreshIfNeeded(force: true) } })
            ] + (playniteSwitch.installed ? [
                .init(title: "Nintendo Switch-ish · Beta", action: { nativeSettingsLeave { selectedThemeID = "switch-ish" } })
            ] : [
                .init(title: nativeString("Download original Switch-ish", "Descargar Switch-ish original"), action: { nativeSettingsLeave { downloadOriginalPlayniteSwitch() } }),
                .init(title: nativeString("Import theme (.pthm)", "Importar tema (.pthm)"), action: { nativeSettingsLeave { importingPlayniteFile = true } })
            ])
        case 1:
            return [
                .init(title: nativeString("Show hidden apps", "Mostrar apps escondidas"), value: nativeOnOff(showHiddenApps), action: { showHiddenApps.toggle() }),
                .init(title: nativeString("Sort alphabetically", "Orden alfabético"), value: nativeOnOff(alphabetical), action: { alphabetical.toggle() }),
                .init(title: nativeString("Favorites", "Favoritos"), value: String(favorites.count)),
                .init(title: nativeString("Hidden apps", "Apps escondidas"), value: String(hiddenIDs.count)),
                .init(title: nativeString("Manage apps", "Administrar aplicaciones"), action: { nativeSettingsLeave(openManagement) }),
                .init(title: nativeString("Install IPA", "Instalar IPA"), action: { nativeSettingsLeave(openInstall) })
            ]
        case 2:
            return [
                .init(title: nativeString("Connected controller", "Mando conectado"), value: nativeControllerName ?? nativeString("None", "Ninguno")),
                .init(title: nativeString("Controller battery", "Batería del mando"), value: nativeControllerBattery.map { "\($0)%" } ?? "—"),
                .init(title: nativeString("Navigation haptics", "Vibración de navegación"), value: nativeOnOff(navigationHaptics), action: { navigationHaptics.toggle() }),
                .init(title: "Nikaido", action: { nativeSettingsLeave { showNikaidoPanel = true } }),
                .init(title: nativeString("Navigation", "Navegación"), value: nativeString("D-pad / stick", "Cruceta / joystick")),
                .init(title: nativeString("Confirm / back", "Confirmar / volver"), value: nativeControllerStyle == "playstation" ? "× / ○" : "A / B")
            ]
        case 3:
            return [
                .init(title: nativeString("Loading animation (other themes)", "Animación de carga (otros temas)"), value: nativeOnOff(artworkIntroEnabled), action: { artworkIntroEnabled.toggle() }),
                .init(title: nativeString("Navigation sounds", "Sonidos de navegación"), value: nativeOnOff(navigationSounds), action: { navigationSounds.toggle() }),
                .init(title: nativeString("Reduce motion", "Reducir movimiento"), value: nativeOnOff(reduceMotion), action: { localReduceMotion.toggle() }),
                .init(title: "Safe Graphics", value: nativeOnOff(safeGraphics), action: {
                    if safeGraphics {
                        BloomBoxCrashJournal.shared.record("gamebox.safe_graphics.user_resumed")
                        safeGraphics = false
                        dismissArtworkIntro()
                    } else {
                        safeGraphics = true
                        artwork.clearDecodedCache()
                    }
                })
            ]
        case 4:
            return [
                .init(title: nativeString("Free device storage", "Espacio libre del dispositivo"), value: freeStorage?.replacingOccurrences(of: " libres", with: "") ?? "—"),
                .init(title: nativeString("Clear decoded image cache", "Limpiar caché de imágenes"), action: { artwork.clearDecodedCache(); refreshStorage() }),
                .init(title: nativeString("Remove downloaded backgrounds", "Quitar fondos descargados"), action: { nativeSettingsConfirmClear = true })
            ]
        case 5:
            return [
                .init(title: nativeString("Diagnostics and recovery", "Diagnósticos y recuperación"), action: { nativeSettingsLeave { showDiagnostics = true } }),
                .init(title: nativeString("Expiry reminders", "Avisos de caducidad"), action: { nativeSettingsLeave { showExpiryReminders = true } }),
                .init(title: nativeString("Modules", "Módulos"), action: { nativeSettingsLeave { openTools("modules") } }),
                .init(title: "JIT", action: { nativeSettingsLeave { openTools("jit") } }),
                .init(title: nativeString("BloomBox settings", "Ajustes de BloomBox"), action: { nativeSettingsLeave { openTools("settings") } }),
                .init(title: nativeString("Change interface", "Cambiar interfaz"), action: { nativeSettingsLeave(openInterface) }),
                .init(title: nativeString("Return to desktop", "Volver al escritorio"), action: { nativeSettingsLeave(backToHome) })
            ]
        default:
            return [
                .init(title: "BloomBox / GameBox", value: "AdriFOG"),
                .init(title: "Nintendo Switch-ish", value: "David Griggs · MIT", action: {
                    if let url = URL(string: "https://github.com/davidkgriggs/Nintendo-Switch-ish") { UIApplication.shared.open(url) }
                }),
                .init(title: nativeString("Project and contributors", "Proyecto y colaboradores"), action: {
                    if let url = URL(string: "https://github.com/AdriFOG/Bloombox-iOS") { UIApplication.shared.open(url) }
                })
            ] + (playniteSwitch.installed ? [
                .init(title: nativeString("Remove imported Switch theme", "Eliminar tema Switch importado"), action: { nativeSettingsConfirmRemove = true })
            ] : [])
        }
    }

    private func openNativeSettings() {
        nativeSettingsCategory = 0
        nativeSettingsRow = 0
        nativeSettingsDetailFocus = false
        nativeSettings = true
        refreshStorage()
    }

    private func nativeSettingsBack() {
        if nativeSettingsDetailFocus { nativeSettingsDetailFocus = false }
        else { nativeSettings = false }
        selectionHaptic(.back)
    }

    private func nativeSettingsActivate() {
        if !nativeSettingsDetailFocus {
            nativeSettingsDetailFocus = true
            nativeSettingsRow = 0
        } else {
            let rows = nativeSettingsRows(nativeSettingsCategory)
            if rows.indices.contains(nativeSettingsRow) { rows[nativeSettingsRow].action?() }
        }
        selectionHaptic(.confirm)
    }

    private func nativeSettingsNavigate(_ direction: Int) {
        if direction == 0 { nativeSettingsDetailFocus = false }
        else if direction == 1 { nativeSettingsDetailFocus = true }
        else {
            let delta = direction == 2 ? -1 : 1
            if nativeSettingsDetailFocus {
                nativeSettingsRow = max(0, min(nativeSettingsRows(nativeSettingsCategory).count - 1, nativeSettingsRow + delta))
            } else {
                nativeSettingsCategory = max(0, min(nativeSettingsCategories.count - 1, nativeSettingsCategory + delta))
                nativeSettingsRow = 0
            }
        }
        selectionHaptic()
    }

    private func nativeClearDownloadedBackgrounds() {
        guard fetchingAutoBackground == nil else { return }
        for app in entries {
            let id = key(app)
            artwork.remove(for: id, kind: .background, mode: autoBackgroundMode)
            LiveContainerPreferencesAdapter.defaults.removeObject(forKey: "BloomBoxGameBoxArtworkSource:" + id)
            LiveContainerPreferencesAdapter.defaults.removeObject(forKey: "BloomBoxGameBoxArtworkLastAttempt:" + id)
            LiveContainerPreferencesAdapter.defaults.removeObject(forKey: "BloomBoxGameBoxArtworkLastAttemptRule-v3:" + id)
            LiveContainerPreferencesAdapter.defaults.removeObject(forKey: "BloomBoxGameBoxArtworkAppliedRule:" + id)
            wallpaperLookupStatus[id] = nil
        }
        artwork.clearDecodedCache()
        refreshStorage()
    }

    private func nativeRemoveImportedTheme() {
        do {
            try playniteSwitch.uninstall()
            playniteNotice = nativeString("Theme removed.", "Tema eliminado.")
        } catch { playniteNotice = error.localizedDescription }
    }

    private var nativeSettingsPanel: some View {
        GeometryReader { geometry in
            let short = geometry.size.height < 420
            let inset: CGFloat = short ? 18 : 28
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "gearshape.fill")
                    Text(nativeString("GameBox settings", "Ajustes de GameBox"))
                    Spacer()
                    Button { nativeSettings = false } label: { Image(systemName: "xmark").padding(8) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(nativeString("Close", "Cerrar"))
                }
                .font(.system(size: short ? 21 : 28, weight: .medium))
                .padding(.horizontal, inset)
                .frame(height: short ? 49 : 66)
                Rectangle().fill(switchInk.opacity(0.5)).frame(height: 1)
                HStack(spacing: 0) {
                    nativeSettingsSidebar(short: short)
                        .frame(width: min(255, max(140, geometry.size.width * 0.31)))
                    Rectangle().fill(switchInk.opacity(0.20)).frame(width: 1)
                    nativeSettingsDetails(short: short)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Rectangle().fill(switchInk.opacity(0.5)).frame(height: 1)
                HStack {
                    Image(systemName: "gamecontroller")
                    if let name = nativeControllerName { Text(name).lineLimit(1) }
                    Spacer(minLength: 8)
                    Button { nativeSettingsBack() } label: {
                        nativeHint(nativeControllerStyle == "playstation" ? "○" : "B", nativeString("Back", "Atrás"))
                    }
                    Button { nativeSettingsActivate() } label: {
                        nativeHint(nativeControllerStyle == "playstation" ? "×" : "A", nativeString("Select", "Elegir"))
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: short ? 13 : 16, weight: .medium))
                .padding(.horizontal, inset)
                .frame(height: short ? 35 : 46)
            }
            .foregroundStyle(switchInk)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(switchPaper.ignoresSafeArea())
        }
        .accessibilityIdentifier("bloombox.gamebox.switch.settings")
    }

    private func nativeSettingsSidebar(short: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(nativeSettingsCategories.indices, id: \.self) { i in
                        Button {
                            nativeSettingsCategory = i
                            nativeSettingsRow = 0
                            nativeSettingsDetailFocus = false
                            selectionHaptic()
                        } label: {
                            HStack {
                                Text(nativeSettingsCategories[i]).lineLimit(1)
                                Spacer(minLength: 4)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: short ? 33 : 46)
                            .background(nativeSettingsCategory == i ? switchInk.opacity(0.08) : .clear)
                            .foregroundStyle(nativeSettingsCategory == i ? switchCyan : switchInk)
                            .overlay(Rectangle().strokeBorder(nativeSettingsCategory == i && !nativeSettingsDetailFocus ? switchCyan : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .id(i)
                    }
                }
                .font(.system(size: short ? 15 : 19, weight: .medium))
                .padding(10)
            }
            .onChange(of: nativeSettingsCategory) { i in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.13)) { proxy.scrollTo(i) }
            }
        }
    }

    private func nativeSettingsDetails(short: Bool) -> some View {
        let rows = nativeSettingsRows(nativeSettingsCategory)
        return VStack(alignment: .leading, spacing: 6) {
            Text(nativeSettingsCategories[nativeSettingsCategory])
                .font(.system(size: short ? 18 : 23, weight: .medium))
                .foregroundStyle(switchCyan)
                .padding(.top, 10)
                .padding(.horizontal, 15)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { i in
                            let row = rows[i]
                            Button {
                                nativeSettingsDetailFocus = true
                                nativeSettingsRow = i
                                row.action?()
                                selectionHaptic()
                            } label: {
                                HStack(spacing: 8) {
                                    Text(row.title).lineLimit(2)
                                    Spacer(minLength: 8)
                                    if let value = row.value {
                                        Text(value).foregroundStyle(switchCyan).lineLimit(1)
                                    } else if row.action != nil {
                                        Image(systemName: "chevron.right").font(.system(size: 12))
                                    }
                                }
                                .font(.system(size: short ? 13 : 17, weight: .medium))
                                .padding(.horizontal, 10)
                                .frame(minHeight: short ? 39 : 51)
                                .background(nativeSettingsDetailFocus && nativeSettingsRow == i ? switchCyan.opacity(0.10) : .clear)
                                .overlay(Rectangle().strokeBorder(nativeSettingsDetailFocus && nativeSettingsRow == i ? switchCyan : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .id(i)
                            Rectangle().fill(switchInk.opacity(0.12)).frame(height: 1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .onChange(of: nativeSettingsRow) { i in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.13)) { proxy.scrollTo(i) }
                }
                .onChange(of: nativeSettingsCategory) { _ in proxy.scrollTo(0, anchor: .top) }
            }
        }
    }

    // The normal launcher shares real settings actions with Switch HOME.
    // Only the presentation is different; no guest launch or storage engine is duplicated.
    private var glassCategories: [(String, String)] {
        [("paintpalette", nativeString("Appearance", "Apariencia")),
         ("square.grid.2x2", nativeString("Library", "Biblioteca")),
         ("gamecontroller", nativeString("Controllers", "Controles")),
         ("speedometer", nativeString("Performance", "Rendimiento")),
         ("wrench.and.screwdriver", nativeString("Tools", "Herramientas")),
         ("info.circle", nativeString("Information", "Información"))]
    }

    private func openGlassSettings() {
        glassAppID = nil
        glassSettingsCategory = nil
        glassFocus = 0
        glassSettings = true
        refreshStorage()
        selectionHaptic()
    }

    private func openGlassGame(_ app: BloomBoxGameBoxEntry) {
        glassSettings = false
        select(app)
        glassAppPage = 0
        glassFocus = 0
        glassAppID = app.id
        selectionHaptic()
    }

    private func glassSettingsRows(_ category: Int) -> [NativeSettingRow] {
        switch category {
        case 0:
            return [
                .init(title: nativeString("Themes", "Temas"), value: activeGameBoxTheme.title, action: { nativeSettingsLeave { openThemeGallery() } }),
                .init(title: nativeString("Icon size", "Tamaño de iconos"), value: nativeIconSize == 0 ? nativeString("Small", "Pequeño") : nativeIconSize == 2 ? nativeString("Large", "Grande") : nativeString("Normal", "Normal"), action: { nativeIconSize = (min(2, max(0, nativeIconSize)) + 1) % 3 }),
                .init(title: nativeString("Automatic backgrounds", "Fondos automáticos"), value: nativeOnOff(autoBackgrounds), action: { autoBackgrounds.toggle() }),
                .init(title: nativeString("Loading animation", "Animación de carga"), value: nativeOnOff(artworkIntroEnabled), action: { artworkIntroEnabled.toggle() }),
                .init(title: nativeString("Refresh wallpaper catalog", "Actualizar catálogo de fondos"), action: { Task { await wallpaperRules.refreshIfNeeded(force: true) } })
            ]
        case 1: return nativeSettingsRows(1)
        case 2:
            return nativeSettingsRows(2) + [
                .init(title: nativeString("Navigation sounds", "Sonidos de navegación"), value: nativeOnOff(navigationSounds), action: { navigationSounds.toggle() })
            ]
        case 3: return Array(nativeSettingsRows(3).dropFirst(2)) + nativeSettingsRows(4)
        case 4: return nativeSettingsRows(5)
        default:
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
            return [.init(title: nativeString("Version", "Versión"), value: version)] + nativeSettingsRows(6)
        }
    }

    private func glassGameRows(_ app: BloomBoxGameBoxEntry) -> [NativeSettingRow] {
        let id = key(app)
        let close: (() -> Void) -> Void = { action in glassAppID = nil; action() }
        if glassAppPage == 0 {
            return [
                .init(title: nativeString("Start", "Iniciar"), action: { close { requestLaunch(app, forceJIT: false) } }),
                .init(title: favorites.contains(id) ? nativeString("Remove favorite", "Quitar favorito") : nativeString("Favorite", "Favorito"), action: { toggleFavorite(app) }),
                .init(title: nativeString("Customize", "Personalizar"), action: { glassAppPage = 1; glassFocus = 0 }),
                .init(title: nativeString("Configure", "Configurar"), action: { close { manage(id) } }),
                .init(title: nativeString("Advanced options", "Opciones avanzadas"), action: { glassAppPage = 2; glassFocus = 0 })
            ]
        }
        if glassAppPage == 1 {
            var rows: [NativeSettingRow] = [
                .init(title: nativeString("Cover from Photos", "Carátula desde Fotos"), action: { close { chooseArtwork(for: app, kind: .cover) } }),
                .init(title: nativeString("Cover from Files", "Carátula desde Archivos"), action: { close { chooseArtworkFromFiles(for: app, kind: .cover) } }),
                .init(title: nativeString("Background from Photos", "Fondo desde Fotos"), action: { close { chooseArtwork(for: app, kind: .background) } }),
                .init(title: nativeString("Background from Files", "Fondo desde Archivos"), action: { close { chooseArtworkFromFiles(for: app, kind: .background) } })
            ]
            if artwork.image(for: id, kind: .cover) != nil {
                rows.append(.init(title: nativeString("Remove cover", "Quitar carátula"), action: { artwork.remove(for: id, kind: .cover); glassFocus = 0 }))
            }
            if artwork.image(for: id, kind: .background) != nil {
                rows.append(.init(title: nativeString("Remove custom background", "Quitar fondo personalizado"), action: { artwork.remove(for: id, kind: .background); glassFocus = 0 }))
            }
            return rows
        }
        var rows: [NativeSettingRow] = [
            .init(title: nativeString("Start with JIT", "Abrir con JIT"), action: { close { requestLaunch(app, forceJIT: true) } }),
            .init(title: hiddenIDs.contains(id) ? nativeString("Show in GameBox", "Mostrar en GameBox") : nativeString("Hide from GameBox", "Ocultar de GameBox"), action: { close { setHidden(app, hidden: !hiddenIDs.contains(id)) } }),
            .init(title: nativeString("Automatic backgrounds", "Fondos automáticos"), value: nativeOnOff(autoBackgrounds), action: { autoBackgrounds.toggle() }),
            .init(title: BloomBoxGameBoxL10n.t(fetchingAutoBackground == id ? "Buscando fondo…" : "Buscar fondo en Internet"), action: fetchingAutoBackground == id || !autoBackgrounds ? nil : {
                close { Task { await wallpaperRules.refreshIfNeeded(force: true); await resolveAutomaticBackground(force: true) } }
            })
        ]
        if artwork.image(for: id, kind: .background, mode: autoBackgroundMode) != nil {
            if let link = LiveContainerPreferencesAdapter.defaults.string(forKey: "BloomBoxGameBoxArtworkSource:" + id),
               let sourceURL = URL(string: link), sourceURL.scheme == "https" {
                rows.append(.init(title: BloomBoxGameBoxL10n.t("Ver origen y atribución"), action: { UIApplication.shared.open(sourceURL) }))
            }
            rows.append(.init(title: BloomBoxGameBoxL10n.t("Quitar fondo descargado"), action: {
                artwork.remove(for: id, kind: .background, mode: autoBackgroundMode)
                LiveContainerPreferencesAdapter.defaults.removeObject(forKey: "BloomBoxGameBoxArtworkSource:" + id)
                LiveContainerPreferencesAdapter.defaults.removeObject(forKey: "BloomBoxGameBoxArtworkLastAttempt:" + id)
                glassFocus = 0
            }))
        }
        return rows
    }

    private func glassBack() {
        if glassSettings {
            if glassSettingsCategory != nil {
                glassFocus = glassSettingsCategory ?? 0
                glassSettingsCategory = nil
            } else { glassSettings = false }
        } else if glassAppPage != 0 {
            glassFocus = glassAppPage == 1 ? 2 : 4
            glassAppPage = 0
        } else { glassAppID = nil }
        selectionHaptic()
    }

    private func glassActivate() {
        if glassSettings {
            if let category = glassSettingsCategory {
                let rows = glassSettingsRows(category)
                if rows.indices.contains(glassFocus) { rows[glassFocus].action?() }
            } else if glassCategories.indices.contains(glassFocus) {
                glassSettingsCategory = glassFocus
                glassFocus = 0
            }
        } else if let app = entries.first(where: { $0.id == glassAppID }) {
            let rows = glassGameRows(app)
            if rows.indices.contains(glassFocus) { rows[glassFocus].action?() }
        }
        selectionHaptic()
    }

    private func glassNavigate(_ direction: Int) {
        var next = glassFocus
        if glassSettings && glassSettingsCategory == nil {
            let delta = direction == 0 ? -1 : direction == 1 ? 1 : direction == 2 ? -3 : 3
            next = min(glassCategories.count - 1, max(0, glassFocus + delta))
        } else if !glassSettings && glassAppPage == 0 {
            if direction == 2 { next = glassFocus == 4 ? 2 : 0 }
            else if direction == 3 { next = glassFocus == 0 ? 2 : 4 }
            else if (1...3).contains(glassFocus) { next = min(3, max(1, glassFocus + (direction == 0 ? -1 : 1))) }
        } else {
            let count: Int
            if let category = glassSettingsCategory, glassSettings { count = glassSettingsRows(category).count }
            else if let app = entries.first(where: { $0.id == glassAppID }) { count = glassGameRows(app).count }
            else { count = 0 }
            if direction == 2 || direction == 3 {
                next = min(max(0, count - 1), max(0, glassFocus + (direction == 2 ? -1 : 1)))
            }
        }
        if next != glassFocus { glassFocus = next; selectionHaptic() }
    }

    private func glassSurface<Content: View>(_ content: Content, focused: Bool = false, radius: CGFloat = 16) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius).fill(.black.opacity(0.64))
                RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial).opacity(safeGraphics ? 0 : 0.42)
                RoundedRectangle(cornerRadius: radius).fill(.white.opacity(focused ? 0.15 : 0.065))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(focused ? focusedAccent : .white.opacity(0.15), lineWidth: focused ? 2 : 0.8)
            }
    }

    private var glassSettingsPanel: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 420
            ZStack {
                BloomBoxGlassSettingsBackdrop(icons: Array(entries.prefix(8).compactMap(\.icon)), accent: focusedAccent, animate: !reduceMotion && !safeGraphics)
                VStack(spacing: compact ? 8 : 14) {
                    HStack {
                        if glassSettingsCategory != nil {
                            Button { glassBack() } label: { Image(systemName: "chevron.left").padding(8) }.buttonStyle(.plain)
                        }
                        Text(glassSettingsCategory.map { glassCategories[$0].1 } ?? nativeString("GameBox settings", "Ajustes de GameBox"))
                            .font(.system(size: compact ? 21 : 29, weight: .semibold, design: .rounded))
                        Spacer()
                        Button { glassSettings = false } label: { Image(systemName: "xmark").padding(8) }.buttonStyle(.plain)
                            .accessibilityLabel(nativeString("Close", "Cerrar"))
                    }
                    if let category = glassSettingsCategory {
                        glassRows(glassSettingsRows(category), compact: compact)
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                            ForEach(glassCategories.indices, id: \.self) { i in
                                Button {
                                    glassSettingsCategory = i
                                    glassFocus = 0
                                    selectionHaptic()
                                } label: {
                                    glassSurface(VStack(spacing: 7) {
                                        Image(systemName: glassCategories[i].0).font(.system(size: compact ? 24 : 31, weight: .medium))
                                        Text(glassCategories[i].1).font(.system(size: compact ? 14 : 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                    }.frame(maxWidth: .infinity).frame(height: max(54, min(120, (geo.size.height - 105) / 2))), focused: nativeControllerName != nil && glassFocus == i)
                                }.buttonStyle(.plain)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    glassMenuFooter
                }
                .padding(.horizontal, compact ? 20 : 32)
                .padding(.vertical, compact ? 7 : 16)
            }
            .foregroundStyle(.white)
        }
        .accessibilityIdentifier("bloombox.gamebox.glass.settings")
    }

    private func glassRows(_ rows: [NativeSettingRow], compact: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 7) {
                    ForEach(rows.indices, id: \.self) { i in
                        let row = rows[i]
                        Button {
                            glassFocus = i
                            row.action?()
                            selectionHaptic()
                        } label: {
                            glassSurface(HStack(spacing: 8) {
                                Text(row.title).lineLimit(2)
                                Spacer(minLength: 5)
                                if let value = row.value { Text(value).foregroundStyle(.white.opacity(0.70)).lineLimit(1) }
                                else if row.action != nil { Image(systemName: "chevron.right").font(.caption) }
                            }
                            .font(.system(size: compact ? 14 : 16, weight: .medium))
                            .padding(.horizontal, 13)
                            .frame(minHeight: compact ? 37 : 46), focused: nativeControllerName != nil && glassFocus == i, radius: 11)
                        }
                        .buttonStyle(.plain)
                        .id(i)
                    }
                }
                .padding(2)
            }
            .onChange(of: glassFocus) { i in
                guard rows.indices.contains(i) else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.13)) { proxy.scrollTo(i) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var glassMenuFooter: some View {
        HStack(spacing: 15) {
            Spacer()
            Button { glassBack() } label: {
                nativeHint(nativeControllerStyle == "playstation" ? "○" : "B", nativeString("Back", "Atrás"))
            }
            Button { glassActivate() } label: {
                nativeHint(nativeControllerStyle == "playstation" ? "×" : "A", nativeString("Select", "Elegir"))
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
    }

    private func glassGamePanel(_ app: BloomBoxGameBoxEntry) -> some View {
        GeometryReader { geo in
            let compact = geo.size.height < 420
            let rows = glassGameRows(app)
            ZStack {
                Color.black.opacity(0.66).ignoresSafeArea().onTapGesture { glassAppID = nil }
                VStack(spacing: compact ? 7 : 12) {
                    HStack(spacing: 10) {
                        gameIcon(app, size: compact ? 43 : 57)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.name).font(.system(size: compact ? 17 : 22, weight: .semibold)).lineLimit(1)
                            Text(glassAppPage == 1 ? nativeString("Customize", "Personalizar") : glassAppPage == 2 ? nativeString("Advanced options", "Opciones avanzadas") : nativeString("Installed game", "Juego instalado"))
                                .font(.caption).foregroundStyle(.white.opacity(0.68))
                        }
                        Spacer()
                        Button { glassAppID = nil } label: { Image(systemName: "xmark").padding(6) }.buttonStyle(.plain)
                    }
                    if glassAppPage == 0 {
                        Button { rows[0].action?() } label: {
                            Label(rows[0].title, systemImage: "play.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity).frame(height: compact ? 34 : 43)
                                .foregroundStyle(.black)
                                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(nativeControllerName != nil && glassFocus == 0 ? focusedAccent : .clear, lineWidth: 3))
                        }.buttonStyle(.plain).disabled(launchPending)
                        HStack(spacing: 7) {
                            ForEach(1..<4, id: \.self) { i in
                                Button { glassFocus = i; rows[i].action?() } label: {
                                    glassSurface(VStack(spacing: 4) {
                                        Image(systemName: i == 1 ? (favorites.contains(key(app)) ? "heart.fill" : "heart") : i == 2 ? "photo.on.rectangle" : "gearshape")
                                        Text(rows[i].title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65)
                                    }.frame(maxWidth: .infinity).frame(height: compact ? 46 : 58), focused: nativeControllerName != nil && glassFocus == i, radius: 11)
                                }.buttonStyle(.plain)
                            }
                        }
                        Button { glassAppPage = 2; glassFocus = 0 } label: {
                            glassSurface(HStack {
                                Text(rows[4].title)
                                Spacer()
                                Image(systemName: "chevron.down")
                            }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 32), focused: nativeControllerName != nil && glassFocus == 4, radius: 9)
                        }.buttonStyle(.plain)
                    } else {
                        glassRows(rows, compact: compact)
                            .frame(maxHeight: max(60, geo.size.height - 140))
                    }
                    glassMenuFooter
                }
                .padding(compact ? 12 : 18)
                .frame(width: min(435, max(220, geo.size.width - 32)))
                .background {
                    RoundedRectangle(cornerRadius: 23).fill(.ultraThinMaterial).opacity(safeGraphics ? 0 : 0.76)
                    RoundedRectangle(cornerRadius: 23).fill(.black.opacity(safeGraphics ? 0.90 : 0.27))
                }
                .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(.white.opacity(0.20), lineWidth: 0.8))
                .foregroundStyle(.white)
            }
        }
        .accessibilityIdentifier("bloombox.gamebox.glass.gameOptions")
    }

    private func nativeBack() {
        if nativeGameOptions {
            playNSW(.back)
            nativeGameOptions = false
        } else if !nativeGameRowFocused {
            nativeFooterFocus = nil
            nativeHeaderFocus = nil
            selectionHaptic(.back)
        } else {
            playNSW(.back)
            backToHome()
        }
    }

    private func nativeConfirm() {
        if let i = nativeHeaderFocus { playNSW(.confirm); nativeHeaderAction(i) }
        else if let i = nativeFooterFocus { playNSW(.confirm); requestNativeFooterAction(i) }
        else if nativeAllSoftwareFocus || selectedApp == nil { playNSW(.confirm); openManagement() }
        else if let app = selectedApp { requestLaunch(app, forceJIT: false) }
    }

    private func nativeOptionRows(_ app: BloomBoxGameBoxEntry) -> [(String, String, () -> Void)] {
        var rows: [(String, String, () -> Void)] = [
            ("play.fill", nativeString("Start", "Iniciar"), { requestLaunch(app, forceJIT: false) }),
            ("gearshape", nativeString("Game settings", "Ajustes del juego"), { manage(key(app)) })
        ]
        if app.requiresJIT {
            rows.append(("bolt.fill", nativeString("Start with JIT", "Iniciar con JIT"), { requestLaunch(app, forceJIT: true) }))
        }
        rows += [
            ("heart", favorites.contains(key(app)) ? nativeString("Remove favorite", "Quitar favorito") : nativeString("Favorite", "Favorito"), { toggleFavorite(app) }),
            ("photo", nativeString("Cover from Photos", "Carátula desde Fotos"), { chooseArtwork(for: app, kind: .cover) }),
            ("folder", nativeString("Cover from Files", "Carátula desde Archivos"), { chooseArtworkFromFiles(for: app, kind: .cover) }),
            ("trash", nativeString("Remove custom cover", "Quitar carátula personalizada"), { artwork.remove(for: key(app), kind: .cover) }),
            ("eye.slash", nativeString("Hide / show in GameBox", "Ocultar / mostrar en GameBox"), {
                setHidden(app, hidden: !hiddenIDs.contains(key(app)))
                focusedKey = selectedApp.map(key)
            })
        ]
        return rows
    }

    private func nativeActivateOption(_ index: Int) {
        guard let app = selectedApp else { nativeGameOptions = false; return }
        let rows = nativeOptionRows(app)
        guard rows.indices.contains(index) else { return }
        nativeGameOptions = false
        playNSW(.confirm)
        rows[index].2()
    }

    private var nativeOptionsPanel: some View {
        GeometryReader { geometry in
            if let app = selectedApp {
                let rows = nativeOptionRows(app)
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { nativeGameOptions = false }
                    HStack(spacing: 0) {
                        VStack(spacing: 12) {
                            if let image = cover(app) ?? app.icon {
                                Image(uiImage: image).resizable().scaledToFit()
                                    .frame(width: 84, height: 84)
                            }
                            Text(app.name).font(.headline).lineLimit(2)
                            Button(nativeString("Back", "Atrás")) { nativeGameOptions = false }
                                .buttonStyle(.plain)
                        }
                        .frame(width: min(150, geometry.size.width * 0.26))
                        .padding(12)
                        Divider()
                        VStack(spacing: 1) {
                            ForEach(rows.indices, id: \.self) { i in
                                Button { nativeActivateOption(i) } label: {
                                    HStack {
                                        Image(systemName: rows[i].0).frame(width: 25)
                                        Text(rows[i].1).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .frame(height: max(25, min(38, (geometry.size.height - 34) / CGFloat(rows.count))))
                                    .background(nativeOptionFocus == i ? switchCyan.opacity(0.15) : .clear)
                                    .overlay(Rectangle().strokeBorder(nativeOptionFocus == i ? switchCyan : .clear, lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                    }
                    .foregroundStyle(switchInk)
                    .frame(width: min(570, max(250, geometry.size.width - 30)))
                    .background(switchPaper)
                }
                .accessibilityIdentifier("bloombox.gamebox.switch.options")
            }
        }
    }

    private func nativeHint(_ letter: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(letter).font(.system(size: 11, weight: .bold))
                .foregroundStyle(switchPaper)
                .frame(width: 19, height: 19)
                .background(switchInk, in: Circle())
            Text(label)
        }
        .padding(.vertical, 5)
    }

    // Read gamepad state without claiming the controller's global handlers.
    // Edge detection prevents repeated launches when a button is held.
    @MainActor
    private func nativeNetworkLoop() async {
        let monitor = NWPathMonitor()
        let stream = AsyncStream<String>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            monitor.pathUpdateHandler = { path in
                let symbol = path.status != .satisfied ? "wifi.slash" :
                    path.usesInterfaceType(.wifi) ? "wifi" :
                    path.usesInterfaceType(.cellular) ? "antenna.radiowaves.left.and.right" : "network"
                continuation.yield(symbol)
            }
            continuation.onTermination = { @Sendable _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "com.bloombox.gamebox.network"))
        }
        defer { monitor.cancel() }
        for await symbol in stream {
            guard !Task.isCancelled else { break }
            nativeNetworkIcon = symbol
        }
    }

    // Poll only while the HOME screen is active. Do not replace GameController
    // handlers, and never repeat a launch or modal action from a held button.
    @MainActor
    private func nativeControllerLoop() async {
        var previous = Set<Int>()
        var previousController: ObjectIdentifier?
        var repeatDirection: Int?
        var repeatAt = 0.0
        var nextStatusRefresh = 0.0
        defer {
            nativeControllerName = nil
            nativeControllerBattery = nil
            nativeControllerStyle = "generic"
        }
        while !Task.isCancelled {
            guard let controller = GCController.controllers().first(where: { $0.extendedGamepad != nil }),
                  let pad = controller.extendedGamepad else {
                previous = []
                previousController = nil
                repeatDirection = nil
                if nativeControllerName != nil { nativeControllerName = nil; nativeControllerBattery = nil; nativeControllerStyle = "generic" }
                do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
                continue
            }
            let identity = ObjectIdentifier(controller)
            let now = ProcessInfo.processInfo.systemUptime
            let changed = previousController != identity
            if changed || now >= nextStatusRefresh {
                let name = controller.vendorName ?? nativeString("Controller", "Control")
                if nativeControllerName != name { nativeControllerName = name }
                let style = pad is GCDualSenseGamepad || pad is GCDualShockGamepad ? "playstation" : "generic"
                if nativeControllerStyle != style { nativeControllerStyle = style }
                let level = controller.battery?.batteryLevel
                let percent = level.flatMap { $0.isFinite && (0...1).contains($0) ? Int(($0 * 100).rounded()) : nil }
                if nativeControllerBattery != percent { nativeControllerBattery = percent }
                nextStatusRefresh = now + 5
            }
            var pressed = Set<Int>()
            if pad.dpad.left.isPressed || pad.leftThumbstick.xAxis.value < -0.65 { pressed.insert(0) }
            if pad.dpad.right.isPressed || pad.leftThumbstick.xAxis.value > 0.65 { pressed.insert(1) }
            if pad.dpad.up.isPressed || pad.leftThumbstick.yAxis.value > 0.65 { pressed.insert(2) }
            if pad.dpad.down.isPressed || pad.leftThumbstick.yAxis.value < -0.65 { pressed.insert(3) }
            if pad.buttonA.isPressed { pressed.insert(4) }
            if pad.buttonB.isPressed { pressed.insert(5) }
            if pad.buttonX.isPressed { pressed.insert(6) }
            if pad.buttonMenu.isPressed { pressed.insert(7) }
            if pad.leftShoulder.isPressed { pressed.insert(8) }
            if pad.rightShoulder.isPressed { pressed.insert(9) }
            let fresh = changed ? Set<Int>() : pressed.subtracting(previous)
            previousController = identity
            previous = pressed
            let modal = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .filter { $0.activationState == .foregroundActive }
                .flatMap { $0.windows }
                .first(where: { $0.isKeyWindow })?.rootViewController?.presentedViewController != nil
            let allowed = (nativeSwitch || glassTheme || choosingTheme) && nativeScenePhase == .active && !modal && !tourCollect &&
                !showProfileSwitcher && !nativeNews && !nativeAlbum && !quickMenu &&
                !showNikaidoPanel && !showDiagnostics && !showExpiryReminders &&
                !photoPickerPresented && !filesPickerPresented && !importingPlayniteFile &&
                !artworkIntroVisible && !launchPending && nswBarPress == nil && !nativeSettingsConfirmClear &&
                !nativeSettingsConfirmRemove && playniteNotice == nil && !showSafeGraphicsAlert &&
                !playniteInstallInProgress
            if allowed && !changed {
                let direction = (0...3).first(where: { pressed.contains($0) })
                var motion: Int?
                if direction != repeatDirection {
                    repeatDirection = direction
                    repeatAt = now + 0.34
                    if let direction, fresh.contains(direction) { motion = direction }
                } else if let direction, now >= repeatAt {
                    repeatAt = now + 0.11
                    motion = direction
                }
                if choosingTheme {
                    if fresh.contains(5) { if themeLargePreview { themeLargePreview = false } else { choosingTheme = false } }
                    else if fresh.contains(4) { applyGalleryTheme() }
                    else if fresh.contains(6) { toggleThemeFavorite() }
                    else if fresh.contains(7) { themeLargePreview.toggle() }
                    else if fresh.contains(8) || fresh.contains(9) {
                        changeThemeFilter((themeFilter + (fresh.contains(8) ? 2 : 1)) % 3)
                    } else if let motion, motion == 0 || motion == 1 {
                        moveThemeSelection(motion == 0 ? -1 : 1)
                    }
                } else if glassTheme {
                    if glassMenuOpen {
                        if fresh.contains(5) || fresh.contains(7) { glassBack() }
                        else if fresh.contains(4) { glassActivate() }
                        else if let motion { glassNavigate(motion) }
                    } else if fresh.contains(7) { openGlassSettings() }
                    else if fresh.contains(6), let app = selectedApp { openGlassGame(app) }
                } else if nativeSettings {
                    if fresh.contains(7) { nativeSettings = false }
                    else if fresh.contains(5) { nativeSettingsBack() }
                    else if fresh.contains(4) { nativeSettingsActivate() }
                    else if let motion { nativeSettingsNavigate(motion) }
                } else if nativeGameOptions {
                    if fresh.contains(5) || fresh.contains(6) || fresh.contains(7) { nativeGameOptions = false }
                    else if fresh.contains(4) { nativeActivateOption(nativeOptionFocus) }
                    else if let app = selectedApp, let motion, motion == 2 || motion == 3 {
                        let next = min(nativeOptionRows(app).count - 1, max(0, nativeOptionFocus + (motion == 2 ? -1 : 1)))
                        if next != nativeOptionFocus { nativeOptionFocus = next; selectionHaptic() }
                    }
                } else if fresh.contains(7) {
                    if nswHome && nativeGameRowFocused && !nativeAllSoftwareFocus && selectedApp != nil {
                        playNSW(.confirm)
                        nativeGameOptions = true
                    } else { openNativeSettings() }
                }
                else if fresh.contains(5) { nativeBack() }
                else if fresh.contains(6), nativeGameRowFocused, !nativeAllSoftwareFocus, selectedApp != nil { nativeGameOptions = true }
                else if fresh.contains(4) { nativeConfirm() }
                else if fresh.contains(8) || fresh.contains(9) {
                    nativeHeaderFocus = nil
                    nativeFooterFocus = nil
                    nativeMoveGame(by: fresh.contains(8) ? -4 : 4)
                } else if let motion { nativeNavigate(motion) }
            } else {
                // Do not carry held navigation into a newly opened/closed sheet.
                repeatDirection = nil
                repeatAt = now + 0.34
            }
            do { try await Task.sleep(nanoseconds: 33_000_000) } catch { return }
        }
    }

    private func nativeNavigate(_ direction: Int) {
        if direction == 2 || direction == 3 {
            if direction == 2 {
                if nativeFooterFocus != nil { nativeFooterFocus = nil }
                else if nativeHeaderFocus == nil { nativeHeaderFocus = 0 }
                else { return }
            } else {
                if nativeHeaderFocus != nil { nativeHeaderFocus = nil }
                else if nativeFooterFocus == nil { nativeFooterFocus = 0 }
                else { return }
            }
            selectionHaptic()
            return
        }
        let delta = direction == 0 ? -1 : 1
        if let i = nativeHeaderFocus {
            let next = min(nswHome ? 0 : 2, max(0, i + delta))
            if i != next { nativeHeaderFocus = next; selectionHaptic() }
        } else if let i = nativeFooterFocus {
            let next = min(nswHome ? 9 : 5, max(0, i + delta))
            if i != next { nativeFooterFocus = next; selectionHaptic() }
        } else { nativeMoveGame(by: delta) }
    }

    private func nativeMoveGame(by delta: Int) {
        let apps = visibleApps
        let current = nativeAllSoftwareFocus ? apps.count : (apps.firstIndex(where: { $0.id == selectedApp?.id }) ?? 0)
        let index = min(apps.count, max(0, current + delta))
        guard index != current || (apps.isEmpty && !nativeAllSoftwareFocus) else {
            playNSW(.bump)
            return
        }
        if index == apps.count {
            nativeAllSoftwareFocus = true
            nativeScrollTarget = nativeAllSoftwareID
            selectionHaptic()
        } else {
            nativeAllSoftwareFocus = false
            let next = apps[index]
            select(next)
            nativeScrollTarget = next.id
        }
    }

    private func downloadOriginalPlayniteSwitch() {
        guard !playniteInstallInProgress else { return }
        playniteInstallInProgress = true
        Task {
            defer { playniteInstallInProgress = false }
            do {
                try await playniteSwitch.downloadOriginal()
                selectedThemeID = "switch-ish"
                BloomBoxCrashJournal.shared.record("gamebox.playnite.original.download.installed")
                playniteNotice = BloomBoxL10n.isEnglish
                    ? "Original Playnite theme installed. Its colors and icons are loaded; full XAML layouts are not converted yet."
                    : "Tema original de Playnite instalado. Sus colores e iconos ya se usan; aún falta convertir el diseño XAML completo."
            } catch {
                BloomBoxCrashJournal.shared.record("gamebox.playnite.original.download.failed")
                playniteNotice = error.localizedDescription
            }
        }
    }

    private func installPlayniteFromFiles(_ file: URL) {
        guard !playniteInstallInProgress else { return }
        playniteInstallInProgress = true
        Task {
            defer { playniteInstallInProgress = false }
            do {
                try await playniteSwitch.importOriginal(file)
                selectedThemeID = "switch-ish"
                BloomBoxCrashJournal.shared.record("gamebox.playnite.original.file.installed")
                playniteNotice = BloomBoxL10n.isEnglish
                    ? "Original Nintendo Switch-ish theme imported."
                    : "Tema original Nintendo Switch-ish importado correctamente."
            } catch {
                BloomBoxCrashJournal.shared.record("gamebox.playnite.original.file.failed")
                playniteNotice = error.localizedDescription
            }
        }
    }

    private func gameBoxProfilePicker(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.49)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        showProfileSwitcher = false
                    }
                }
                .accessibilityLabel("Cerrar selector de perfiles")

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "person.2.circle.fill")
                        .foregroundStyle(BloomBoxWizardPalette.color(currentProfile.accentHex))
                    Text(BloomBoxGameBoxL10n.t("Cambiar perfil"))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            showProfileSwitcher = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(BloomBoxGameBoxL10n.t("Cerrar"))
                }
                .padding(.horizontal, 5)

                // The exact same widget as in News: switch, add, edit and
                // safely remove profiles through its management view.
                BloomBoxProfileSwitcherWidget(onProfileSelected: {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                        showProfileSwitcher = false
                    }
                })
            }
            .padding(14)
            .frame(width: min(max(240, width - 30), 420))
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 29, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 29, style: .continuous)
                .strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.33), radius: 24, y: 12)
            .frame(maxHeight: height - 8)
        }
        .frame(width: width, height: height)
        .accessibilityIdentifier("bloombox.gamebox.profiles.popup")
    }

    // All themes reuse existing persisted IDs and the original game launch path.
    private var activeGameBoxTheme: BloomBoxGameBoxTheme {
        if nswHome { return nativeSwitchLight ? .nswLight : .nswDark }
        if nativeSwitch { return nativeSwitchLight ? .switchLight : .classic }
        if isSwitchTheme { return .imported }
        return BloomBoxGameBoxTheme(rawValue: selectedThemeID) ?? .glass
    }

    private var themeFavorites: Set<String> {
        Set(favoriteThemes.split(separator: "|").map(String.init))
    }

    private var galleryThemes: [BloomBoxGameBoxTheme] {
        let official = BloomBoxGameBoxTheme.allCases.filter { $0 != .imported }
        switch themeFilter {
        case 1: return playniteSwitch.installed ? [.imported] : []
        case 2: return (official + (playniteSwitch.installed ? [.imported] : [])).filter { themeFavorites.contains($0.rawValue) }
        default: return official
        }
    }

    private func openThemeGallery() {
        themeSelection = activeGameBoxTheme
        themeFilter = themeSelection == .imported ? 1 : 0
        themeLargePreview = false
        choosingTheme = true
    }

    private func changeThemeFilter(_ filter: Int) {
        themeFilter = filter
        themeLargePreview = false
        if !galleryThemes.contains(themeSelection), let first = galleryThemes.first { themeSelection = first }
        selectionHaptic()
    }

    private func moveThemeSelection(_ delta: Int) {
        let themes = galleryThemes
        guard !themes.isEmpty else { return }
        let index = themes.firstIndex(of: themeSelection) ?? 0
        themeSelection = themes[max(0, min(themes.count - 1, index + delta))]
        selectionHaptic()
    }

    private func toggleThemeFavorite() {
        guard galleryThemes.contains(themeSelection) else { return }
        var values = themeFavorites
        if values.contains(themeSelection.rawValue) { values.remove(themeSelection.rawValue) }
        else { values.insert(themeSelection.rawValue) }
        favoriteThemes = values.sorted().joined(separator: "|")
        if themeFilter == 2, !galleryThemes.contains(themeSelection), let first = galleryThemes.first { themeSelection = first }
        selectionHaptic()
    }

    private func applyGalleryTheme() {
        guard galleryThemes.contains(themeSelection) else { return }
        switch themeSelection {
        case .classic:
            classicSwitchLight = false
            selectedThemeID = "switch-home"
        case .switchLight:
            classicSwitchLight = true
            selectedThemeID = "switch-home"
        case .nswDark, .nswLight:
            nswHomeLight = themeSelection == .nswLight
            selectedThemeID = "nsw-home"
        case .imported:
            guard playniteSwitch.installed else { return }
            selectedThemeID = "switch-ish"
        default:
            selectedThemeID = themeSelection.rawValue
        }
        choosingTheme = false
        selectionHaptic()
    }

    private func themeCard(_ theme: BloomBoxGameBoxTheme, width: CGFloat) -> some View {
        Button {
            themeSelection = theme
            selectionHaptic()
        } label: {
            VStack(spacing: 5) {
                BloomBoxGameBoxThemePreview(theme: theme, entries: Array(visibleApps.prefix(4)), profile: currentProfile)
                    .aspectRatio(1.7, contentMode: .fit)
                HStack(spacing: 4) {
                    Text(theme.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if theme == activeGameBoxTheme { Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.tint) }
                    if themeFavorites.contains(theme.rawValue) { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                }.font(.system(size: 10))
            }
            .padding(7)
            .frame(width: width)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(themeSelection == theme ? theme.tint : .white.opacity(0.14), lineWidth: themeSelection == theme ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.title)
        .accessibilityAddTraits(themeSelection == theme ? .isSelected : [])
        .id(theme.rawValue)
    }

    private var themeGallery: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 420
            let valid = galleryThemes.contains(themeSelection)
            VStack(alignment: .leading, spacing: compact ? 8 : 14) {
                HStack(spacing: 9) {
                    Image(systemName: "square.3.layers.3d").font(.title2).foregroundStyle(.purple)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nativeString("GameBox themes", "Temas de GameBox")).font(.system(size: compact ? 19 : 27, weight: .bold))
                        if !compact { Text(nativeString("Choose your console style", "Personaliza tu consola")).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 4)
                    ForEach(0..<3) { filter in
                        Button {
                            changeThemeFilter(filter)
                        } label: {
                            Text(filter == 0 ? nativeString("Official", "Oficiales") : filter == 1 ? nativeString("Custom", "Personalizados") : nativeString("Favorites", "Favoritos"))
                                .font(.system(size: compact ? 11 : 13, weight: .semibold))
                                .padding(.horizontal, 9).padding(.vertical, 7)
                                .background(themeFilter == filter ? Color.purple.opacity(0.75) : .white.opacity(0.08), in: Capsule())
                        }.buttonStyle(.plain)
                    }
                    Button { choosingTheme = false } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 40, height: 36)
                    }.buttonStyle(.plain).accessibilityLabel(nativeString("Close", "Cerrar"))
                }
                if !themeLargePreview && !galleryThemes.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(galleryThemes) { theme in themeCard(theme, width: compact ? 127 : 175) }
                            }.padding(3)
                        }
                        .onChange(of: themeSelection) { value in
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(value.rawValue, anchor: .center) }
                        }
                        .onAppear { proxy.scrollTo(themeSelection.rawValue, anchor: .center) }
                    }
                }
                if valid {
                    themeDetails(compact: compact)
                } else {
                    Spacer(minLength: 0)
                    VStack(spacing: 9) {
                        Image(systemName: themeFilter == 2 ? "heart" : "paintpalette").font(.largeTitle)
                        Text(themeFilter == 2 ? nativeString("No favorite themes yet", "Aún no hay temas favoritos") : nativeString("Import a Playnite theme", "Importa un tema de Playnite")).font(.headline)
                        if themeFilter == 1 {
                            Button(nativeString("Import .pthm", "Importar .pthm")) { choosingTheme = false; importingPlayniteFile = true }
                                .buttonStyle(.borderedProminent)
                            Button(nativeString("Download Switch-ish", "Descargar Switch-ish")) { choosingTheme = false; downloadOriginalPlayniteSwitch() }
                                .buttonStyle(.bordered)
                        }
                    }.frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                }
                if !compact || nativeControllerName != nil {
                    Text(nativeString("← → Select   A Apply   B Back   X Favorite   Menu Preview", "← → Elegir   A Aplicar   B Atrás   X Favorito   Menú Vista previa"))
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
                }
            }
            .padding(compact ? 12 : 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    Color(red: 0.055, green: 0.035, blue: 0.095)
                    RadialGradient(colors: [.purple.opacity(0.28), .clear], center: .topLeading, startRadius: 0, endRadius: 440)
                }.ignoresSafeArea()
            }
            .foregroundStyle(.white)
        }
        .accessibilityIdentifier("bloombox.gamebox.themes")
    }

    private func themeDetails(compact: Bool) -> some View {
        HStack(spacing: compact ? 12 : 20) {
            BloomBoxGameBoxThemePreview(theme: themeSelection, entries: Array(visibleApps.prefix(4)), profile: currentProfile)
                .aspectRatio(1.7, contentMode: .fit)
                .frame(maxWidth: themeLargePreview ? 540 : (compact ? 230 : 390), maxHeight: .infinity)
            VStack(alignment: .leading, spacing: compact ? 5 : 10) {
                HStack(spacing: 7) {
                    Text(themeSelection.title).font(.system(size: compact ? 19 : 26, weight: .bold))
                    if themeSelection == activeGameBoxTheme {
                        Text(nativeString("Active", "Activo")).font(.caption.bold()).padding(5)
                            .background(themeSelection.tint.opacity(0.26), in: Capsule())
                    }
                }
                Text(themeSelection.description(english: BloomBoxL10n.isEnglish)).font(.system(size: compact ? 11 : 14))
                    .foregroundStyle(.white.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 7) {
                    Button { applyGalleryTheme() } label: {
                        Label(nativeString("Apply", "Aplicar"), systemImage: "checkmark").font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 13).padding(.vertical, 9)
                            .foregroundStyle(.black).background(.white, in: Capsule())
                    }.buttonStyle(.plain)
                    Button { themeLargePreview.toggle() } label: {
                        Label(nativeString("Preview", "Vista previa"), systemImage: "eye").font(.system(size: 12, weight: .semibold))
                            .padding(8).background(.white.opacity(0.10), in: Capsule())
                    }.buttonStyle(.plain)
                    Menu {
                        Button { toggleThemeFavorite() } label: {
                            Label(themeFavorites.contains(themeSelection.rawValue) ? nativeString("Remove favorite", "Quitar favorito") : nativeString("Add favorite", "Añadir favorito"), systemImage: "heart")
                        }
                        if themeSelection == .imported {
                            Button(role: .destructive) { choosingTheme = false; nativeSettingsConfirmRemove = true } label: {
                                Label(nativeString("Remove imported theme", "Eliminar tema importado"), systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis").padding(10).background(.white.opacity(0.10), in: Circle())
                    }.accessibilityLabel(nativeString("Options", "Opciones"))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(compact ? 9 : 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.16), lineWidth: 1))
    }

    private var consoleBackground: some View {
        ZStack {
            if isSwitchTheme {
                playniteSwitch.style?.background ?? Color(red: 0.18, green: 0.18, blue: 0.18)
            } else if let theme = BloomBoxGameBoxTheme(rawValue: selectedThemeID), theme.customPalette {
                BloomBoxGameBoxThemeBackdrop(theme: theme)
            } else {
                LinearGradient(
                    colors: [.black, focusedAccent.opacity(0.42),
                             Color(red: 0.05, green: 0.07, blue: 0.15)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            }
            // Low Power Mode only softens animation. It must not hide cached
            // wallpapers or prohibit user-enabled automatic backgrounds.
            if let app = selectedApp, let image = backdrop(app) {
                GeometryReader { geo in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: constrained ? 4 : (isSwitchTheme ? 14 : 17))
                        .opacity(isSwitchTheme ? 0.18 : ((BloomBoxGameBoxTheme(rawValue: selectedThemeID)?.customPalette == true) ? 0.22 : (constrained ? 0.56 : 0.74)))
                }
                .allowsHitTesting(false)
            }
            LinearGradient(
                colors: isSwitchTheme
                    ? [.black.opacity(0.30), .black.opacity(0.08), .black.opacity(0.46)]
                    : [.black.opacity(0.45), .black.opacity(0.06), .black.opacity(0.64)],
                startPoint: .top, endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: focusedKey)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: artwork.revision)
        .accessibilityHidden(true)
    }

    // The original Nintendo Switch-ish Main.xaml places the profile/All Games
    // at the left and the clock, Wi-Fi, battery, and settings on the right.
    // Keep the existing host actions, but present them in that compact order.
    private func switchHeader(compact: Bool) -> some View {
        HStack(spacing: compact ? 9 : 13) {
            topButton("ellipsis", label: "Menú") { quickMenu = true }
                .bloomBoxTourAnchor("gamebox:menu")
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    showProfileSwitcher.toggle()
                }
                selectionHaptic()
            } label: {
                HStack(spacing: 6) {
                    BloomBoxProfileAvatar(profile: currentProfile,
                                          size: compact ? 29 : 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(currentProfile.name)
                            .font(.system(size: compact ? 10 : 13, weight: .semibold))
                            .lineLimit(1)
                        Text(BloomBoxL10n.isEnglish ? "ALL GAMES" : "TODOS LOS JUEGOS")
                            .font(.system(size: compact ? 11 : 14, weight: .bold, design: .rounded))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: compact ? 192 : 260, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(BloomBoxGameBoxL10n.t("Cambiar perfil") + ": " + currentProfile.name)
            .accessibilityIdentifier("bloombox.gamebox.profiles.open")
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 60)) { time in
                Text(time.date, format: .dateTime.hour().minute())
                    .font(.system(size: compact ? 13 : 17, weight: .medium))
                    .monospacedDigit()
            }
            if !safeGraphics, let icon = playniteSwitch.style?.wifiIcon {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: compact ? 17 : 25, height: compact ? 17 : 25)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "wifi")
                    .font(.system(size: compact ? 13 : 19))
            }
            if let batteryPercent {
                HStack(spacing: 4) {
                    Text("\(batteryPercent)%")
                        .font(.system(size: compact ? 12 : 16, weight: .medium))
                        .monospacedDigit()
                    Image(systemName: batteryPercent >= 80 ? "battery.100" :
                          batteryPercent >= 50 ? "battery.50" :
                          batteryPercent >= 20 ? "battery.25" : "battery.0")
                        .font(.system(size: compact ? 13 : 17))
                }
            }
            if safeGraphics {
                Text("SAFE")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(.orange)
            }
            topButton("gearshape.fill", label: "Menú de GameBox") {
                quickMenu = true
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func header(compact: Bool) -> some View {
        HStack(spacing: compact ? 5 : 9) {
            topButton("gearshape", label: "Menú") { openGlassSettings() }
                .bloomBoxTourAnchor("gamebox:menu")
            // Native DualSense panel; guest input remains unchanged.
            BloomBoxNikaidoControllerSlot(diameter: 39, batteryPercent: dualSenseBatteryPercent) { showNikaidoPanel = true }
            topButton("arrow.up.arrow.down", label: "Ordenar") {
                alphabetical.toggle()
                selectionHaptic()
            }
            if isSwitchTheme {
                if let logo = playniteSwitch.style?.logo, !safeGraphics {
                    Image(uiImage: logo)
                        .resizable().scaledToFit()
                        .frame(width: compact ? 24 : 29, height: compact ? 24 : 29)
                        .accessibilityHidden(true)
                }
                Text("SWITCH-ISH")
                    .font(.system(size: compact ? 10 : 12, weight: .heavy, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.90))
            }
            Spacer(minLength: 4)
            HStack(spacing: compact ? 5 : 8) {
                // The avatar, controller logo and username are one
                // discoverable profile control. The separate DualSense
                // button on the left keeps its Nikaido actions.
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
                        showProfileSwitcher.toggle()
                    }
                    selectionHaptic()
                } label: {
                    HStack(spacing: compact ? 4 : 7) {
                        BloomBoxProfileAvatar(profile: currentProfile,
                                              size: compact ? 25 : 30)
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: compact ? 12 : 16, weight: .semibold))
                        Text("GAMEBOX")
                            .font(.system(size: compact ? 12 : 15, weight: .black, design: .rounded))
                            .tracking(compact ? 0.6 : 1.2)
                        Text(currentProfile.name)
                            .font(.system(size: compact ? 11 : 13, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: compact ? 83 : 145, alignment: .leading)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .foregroundStyle(.white)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BloomBoxGameBoxL10n.t("Cambiar perfil") + ": " + currentProfile.name)
                .accessibilityIdentifier("bloombox.gamebox.profiles.open")
                Button {
                    if safeGraphics { showSafeGraphicsAlert = true }
                } label: {
                    Text(safeGraphics ? "SAFE" : "V2")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(focusedAccent.opacity(0.35), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BloomBoxGameBoxL10n.t(safeGraphics ? "Modo seguro; toca para activar fondos" : "Versión 2"))
                TimelineView(.periodic(from: .now, by: 60)) { time in
                    Text(time.date, format: .dateTime.hour().minute())
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                if isSwitchTheme, let wifiIcon = playniteSwitch.style?.wifiIcon, !safeGraphics {
                    Image(uiImage: wifiIcon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: compact ? 15 : 19, height: compact ? 15 : 19)
                        .accessibilityHidden(true)
                }
                if let batteryPercent {
                    Image(systemName: batteryPercent >= 85 ? "battery.100" :
                          batteryPercent >= 60 ? "battery.75" :
                          batteryPercent >= 35 ? "battery.50" :
                          batteryPercent >= 12 ? "battery.25" : "battery.0")
                        .font(.system(size: 12))
                    Text(String(batteryPercent) + "%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                if let freeStorage, !compact {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 10))
                    Text(freeStorage)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, compact ? 10 : 16)
            .frame(height: compact ? 36 : 46)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .opacity(0.36)
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.8))
            Spacer(minLength: 4)
            topButton("bell.fill", label: "Avisos de caducidad") {
                showExpiryReminders = true
            }
            topButton("music.note", label: "Música") {
                upcomingFeature = "El reproductor de música y ecualizador aún no están disponibles en GameBox. Se integrarán sin interferir con la apertura de juegos."
            }
            topButton("power", label: "Volver al escritorio", action: backToHome)
            topButton("gearshape.fill", label: "Ajustes", action: openInterface)
        }
    }

    private func topButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if isSwitchTheme && symbol == "gearshape.fill",
                   let imported = playniteSwitch.style?.settingsIcon, !safeGraphics {
                    Image(uiImage: imported).resizable().scaledToFit().padding(8)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                }
            }
                .foregroundStyle(.white)
                .frame(width: 39, height: 39)
                .background {
                    if isSwitchTheme {
                        Circle().fill(Color.white.opacity(0.12))
                    } else {
                        Circle().fill(.ultraThinMaterial).opacity(0.38)
                    }
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BloomBoxGameBoxL10n.t(label))
    }

    // The carousel owns only scrolling; selection belongs exclusively to
    // tapping an icon. Do not bind its offset to focusedKey, add snapping,
    // scrollTo, or change focusedKey during a drag.
    private func carousel(iconSize: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .center, spacing: isSwitchTheme ? 10 : 18) {
                ForEach(visibleApps, id: \.id) { app in
                    appIconItem(app, size: iconSize)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .updating($isCarouselDragging) { _, dragging, _ in
                    dragging = true
                }
        )
        .onChange(of: isCarouselDragging) { dragging in
            guard dragging else { return }
            // One short tactile pulse per swipe, not one per pixel.
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        }
        .accessibilityIdentifier("bloombox.gamebox.free-scroll")
    }

    private func appIconItem(_ app: BloomBoxGameBoxEntry, size: CGFloat) -> some View {
        let selected = key(app) == focusedKey
        return ZStack(alignment: .topTrailing) {
            gameIcon(app, size: size)
                .overlay {
                    RoundedRectangle(cornerRadius: isSwitchTheme ? 13 : max(10, size * 0.23),
                                     style: .continuous)
                        .strokeBorder(selected
                                      ? (isSwitchTheme
                                         ? (switchFocusPulse
                                            ? (playniteSwitch.style?.focusEndColor ?? .white)
                                            : (playniteSwitch.style?.focusStartColor ?? .white))
                                         : ((BloomBoxGameBoxTheme(rawValue: selectedThemeID)?.customPalette == true) ? focusedAccent : .white.opacity(0.98)))
                                      : .white.opacity(0.12),
                                      lineWidth: selected ? (isSwitchTheme ? 5 : 3) : 1)
                        .animation(selected && animateSwitchFocus
                            ? .easeInOut(duration: playniteSwitch.style?.focusAnimationSeconds ?? 0.55)
                                .repeatForever(autoreverses: true)
                            : nil, value: switchFocusPulse)
                }
                .shadow(color: selected ? focusedAccent.opacity(0.45) : .black.opacity(0.16),
                        radius: selected ? 14 : 4, y: 4)
                .scaleEffect(selected && !reduceMotion ? 1.045 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selected)

            if app.requiresJIT {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 25, height: 25)
                    .background(.black.opacity(0.78), in: Circle())
                    .offset(x: 5, y: -5)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            if favorites.contains(key(app)) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 25, height: 25)
                    .background(.black.opacity(0.76), in: Circle())
                    .offset(x: -5, y: -5)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size + 16, height: size + 16)
        .contentShape(Rectangle())
        .onTapGesture {
            // Select at first touch-up; do not wait for a second-tap timeout.
            handleIconTap(app)
        }
        .contextMenu {
            if glassTheme {
                Button(nativeString("Game options", "Opciones del juego"), systemImage: "ellipsis.circle") { openGlassGame(app) }
            } else {
            Button(BloomBoxL10n.isEnglish
                   ? (hiddenIDs.contains(key(app)) ? "Show in GameBox" : "Hide from GameBox")
                   : (hiddenIDs.contains(key(app)) ? "Mostrar en GameBox" : "Ocultar de GameBox"),
                   systemImage: hiddenIDs.contains(key(app)) ? "eye" : "eye.slash") {
                setHidden(app, hidden: !hiddenIDs.contains(key(app)))
            }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title(app) + (favorites.contains(key(app)) ? BloomBoxGameBoxL10n.t(", favorito") : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Toca para seleccionar, dos veces para alternar favorito. Usa Play para abrir.")
        .accessibilityAction(named: Text("Alternar favorito")) { toggleFavorite(app) }
        .accessibilityAction(named: Text(nativeString("Game options", "Opciones del juego"))) {
            if glassTheme { openGlassGame(app) }
        }
        .accessibilityIdentifier("bloombox.gamebox.icon." + key(app))
    }

    @ViewBuilder private func gameIcon(_ app: BloomBoxGameBoxEntry, size: CGFloat) -> some View {
        Group {
            if let image = app.icon {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ZStack {
                    Color.white.opacity(0.16)
                    Image(systemName: "app.dashed")
                        .resizable().scaledToFit()
                        .padding(size * 0.22)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: isSwitchTheme ? 10 : max(6, size * 0.23),
                                     style: .continuous))
    }

    // Native adaptation of Nintendo Switch-ish Main.xaml bottom action row.
    // The original WPF controls cannot run on iOS: these call GameBox's
    // existing host actions so JIT, signing and guest launches stay intact.
    private func switchFooter(compact: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                if let app = selectedApp {
                    Text(title(app))
                        .font(.system(size: compact ? 18 : 23, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if app.requiresJIT {
                        Label("JIT", systemImage: "bolt.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(playniteSwitch.style?.accent ?? .white)
                    }
                } else {
                    Text(BloomBoxL10n.isEnglish ? "No games installed" : "No hay juegos instalados")
                        .font(.system(size: 15, weight: .medium))
                }
                Spacer(minLength: 0)
                if let controller = playniteSwitch.style?.controllerIcon,
                   !safeGraphics {
                    Image(uiImage: controller).resizable().scaledToFit()
                        .frame(width: compact ? 31 : 40, height: compact ? 25 : 32)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .frame(height: compact ? 29 : 38)

            Rectangle()
                .fill(.white.opacity(0.48))
                .frame(height: 1)
                .accessibilityHidden(true)

            HStack(spacing: compact ? 4 : 9) {
                if let app = selectedApp {
                    switchAction("play.fill",
                                 title: BloomBoxL10n.isEnglish ? "Play" : "Jugar",
                                 compact: compact, emphasized: true) {
                        requestLaunch(app, forceJIT: false)
                    }
                    .disabled(launchPending)
                    .accessibilityIdentifier("bloombox.gamebox.switch.play")

                    if app.requiresJIT {
                        switchAction("bolt.fill", title: "JIT", compact: compact) {
                            requestLaunch(app, forceJIT: true)
                        }
                        .disabled(launchPending)
                    }

                    switchAction(favorites.contains(key(app)) ? "heart.fill" : "heart",
                                 title: BloomBoxL10n.isEnglish ? "Favorite" : "Favorito",
                                 compact: compact) {
                        toggleFavorite(app)
                    }

                    Menu {
                        Button(BloomBoxL10n.isEnglish ? "Game settings" : "Ajustes del juego",
                               systemImage: "slider.horizontal.3") { manage(key(app)) }
                        Button(BloomBoxL10n.isEnglish ? "Cover from Photos" : "Carátula desde Fotos",
                               systemImage: "photo") { chooseArtwork(for: app, kind: .cover) }
                        Button(BloomBoxL10n.isEnglish ? "Background from Photos" : "Fondo desde Fotos",
                               systemImage: "photo.on.rectangle") { chooseArtwork(for: app, kind: .background) }
                        Button(BloomBoxL10n.isEnglish ? "Cover from Files" : "Carátula desde Archivos",
                               systemImage: "folder") { chooseArtworkFromFiles(for: app, kind: .cover) }
                        Button(BloomBoxL10n.isEnglish ? "Background from Files" : "Fondo desde Archivos",
                               systemImage: "folder.fill") { chooseArtworkFromFiles(for: app, kind: .background) }
                    } label: {
                        switchActionLabel("ellipsis.circle",
                                          title: BloomBoxL10n.isEnglish ? "Options" : "Opciones",
                                          compact: compact)
                    }
                    .accessibilityLabel(BloomBoxL10n.isEnglish ? "Game options" : "Opciones del juego")
                }

                Spacer(minLength: 0)

                switchAction("gamecontroller.fill",
                             title: BloomBoxL10n.isEnglish ? "Controller" : "Control",
                             compact: compact) { showNikaidoPanel = true }
                    .bloomBoxTourAnchor("gamebox:controller")
                switchAction("square.grid.2x2.fill",
                             title: BloomBoxL10n.isEnglish ? "Library" : "Biblioteca",
                             compact: compact, action: openManagement)
                    .bloomBoxTourAnchor("gamebox:library")
                switchAction("plus.circle",
                             title: BloomBoxL10n.isEnglish ? "Install" : "Instalar",
                             compact: compact, action: openInstall)
                    .bloomBoxTourAnchor("gamebox:install")
                switchAction("house",
                             title: BloomBoxL10n.isEnglish ? "Desktop" : "Escritorio",
                             compact: compact, action: backToHome)
            }
            .frame(height: compact ? 45 : 53)
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("bloombox.gamebox.switch.footer")
    }

    private func switchAction(_ symbol: String, title: String,
                              compact: Bool, emphasized: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            switchActionLabel(symbol, title: title, compact: compact,
                              emphasized: emphasized)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func switchActionLabel(_ symbol: String, title: String,
                                   compact: Bool, emphasized: Bool = false) -> some View {
        VStack(spacing: compact ? 1 : 4) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 17 : 21,
                              weight: emphasized ? .bold : .medium))
            Text(title)
                .font(.system(size: compact ? 9 : 11,
                              weight: emphasized ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .foregroundStyle(emphasized
                         ? (playniteSwitch.style?.accent ?? .white)
                         : .white.opacity(0.92))
        .frame(minWidth: compact ? 52 : 66, minHeight: compact ? 40 : 49)
        .contentShape(Rectangle())
    }

    private func detailPanel(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            if let app = selectedApp {
                HStack(spacing: 10) {
                    gameIcon(app, size: compact ? 34 : 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title(app))
                            .font(.system(size: compact ? 17 : 23, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        HStack(spacing: 7) {
                            Text(BloomBoxGameBoxL10n.t(favorites.contains(key(app)) ? "★ Favorito" : "Listo para jugar"))
                            Text("•")
                            Text(BloomBoxGameBoxL10n.t(app.requiresJIT ? "JIT disponible" : "Lanzamiento normal"))
                            Text("•")
                            Text(BloomBoxGameBoxL10n.t(wallpaperStatusText(for: app)))
                        }
                        .font(.system(size: compact ? 9 : 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if isSwitchTheme, let controller = playniteSwitch.style?.controllerIcon,
                       !safeGraphics {
                        Image(uiImage: controller)
                            .resizable().scaledToFit()
                            .frame(width: compact ? 43 : 58, height: compact ? 24 : 33)
                            .accessibilityHidden(true)
                    } else {
                        Text(isSwitchTheme ? "SWITCH-ISH" : "GAMEBOX V2")
                            .font(.system(size: compact ? 9 : 11, weight: .heavy, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.57))
                    }
                }
                HStack(spacing: compact ? 9 : 12) {
                    Button {
                        requestLaunch(app, forceJIT: false)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: compact ? 14 : 17, weight: .semibold, design: .rounded))
                            .frame(width: compact ? 145 : 195, height: compact ? 34 : 43)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.black)
                    .background(isSwitchTheme
                                ? (playniteSwitch.style?.accent ?? Color(red: 0.24, green: 0.86, blue: 0.73))
                                : .white, in: Capsule())
                    .disabled(launchPending)
                    .accessibilityIdentifier("bloombox.gamebox.play")
                    Button { openGlassGame(app) } label: {
                        footerCircle("ellipsis", label: "Opciones del juego")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(nativeString("Game options", "Opciones del juego"))
                    Spacer(minLength: 0)
                    // Nikaido native controller panel for the selected game.
                    BloomBoxNikaidoControllerSlot(diameter: compact ? 34 : 40) { showNikaidoPanel = true }
                    Button { openGlassGame(app) } label: {
                        footerCircle("slider.horizontal.3", label: "Ajustes del juego")
                    }
                    .buttonStyle(.plain)
                    Button(action: openManagement) {
                        footerCircle("square.grid.2x2.fill", label: "Biblioteca")
                    }
                    .buttonStyle(.plain)
                    .bloomBoxTourAnchor("gamebox:library")
                    Button { toggleFavorite(app) } label: {
                        footerCircle(favorites.contains(key(app)) ? "star.fill" : "star",
                                     label: "Favorito")
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "square.stack.3d.up.slash").font(.title2)
                    Text("Aún no hay juegos instalados")
                        .font(.headline)
                    Spacer()
                    Button("Instalar IPA", action: openInstall)
                        .buttonStyle(.borderedProminent)
                        .bloomBoxTourAnchor("gamebox:install")
                }
            }
        }
        .padding(.horizontal, compact ? 14 : 22)
        .padding(.vertical, compact ? 6 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if isSwitchTheme {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.10, green: 0.13, blue: 0.17).opacity(0.95))
            } else {
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .opacity(0.42)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: isSwitchTheme ? 16 : 23, style: .continuous)
                .strokeBorder(.white.opacity(isSwitchTheme ? 0.10 : 0.19), lineWidth: 0.8)
        }
    }

    private func footerCircle(_ symbol: String, label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .frame(width: 38, height: 38)
            .foregroundStyle(.white)
            .background {
                if isSwitchTheme {
                    Circle().fill(Color.white.opacity(0.12))
                } else {
                    Circle().fill(.ultraThinMaterial).opacity(0.37)
                }
            }
            .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
            .accessibilityLabel(BloomBoxGameBoxL10n.t(label))
    }

    private var emptyLibrary: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 42, weight: .thin))
                .foregroundStyle(.white.opacity(0.75))
            Text("Tu biblioteca está vacía").font(.headline)
            Text("Instala una app para verla aquí con su icono.")
                .font(.caption).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
    }

    private func handleIconTap(_ app: BloomBoxGameBoxEntry) {
        let id = key(app)
        let now = ProcessInfo.processInfo.systemUptime
        let isSecondTap = previousTapKey == id &&
            now - previousTapUptime > 0 && now - previousTapUptime < 0.36
        previousTapKey = isSecondTap ? nil : id
        previousTapUptime = isSecondTap ? 0 : now
        select(app)
        if isSecondTap { toggleFavorite(app) }
    }

    private func select(_ app: BloomBoxGameBoxEntry) {
        let next = key(app)
        guard focusedKey != next else { return }
        focusedKey = next
        BloomBoxCrashJournal.shared.record("gamebox.selection.changed")
        // Short, system-managed selection click. It respects device sound
        // settings and does not install a looping audio engine.
        if !nswHome && (isSwitchTheme || navigationSounds) { AudioServicesPlaySystemSound(1104) }
        selectionHaptic()
    }

    private func wallpaperStatusText(for app: BloomBoxGameBoxEntry) -> String {
        let id = key(app)
        if safeGraphics { return "Fondo: SAFE" }
        if artwork.image(for: id, kind: .background) != nil ||
            artwork.image(for: id, kind: .cover) != nil {
            return "Fondo personalizado"
        }
        if !autoBackgrounds { return "Fondo automático apagado" }
        if artwork.image(for: id, kind: .background, mode: autoBackgroundMode) != nil {
            return "Fondo listo"
        }
        if fetchingAutoBackground == id { return "Buscando fondo…" }
        if let current = wallpaperLookupStatus[id] { return current }
        if wallpaperRules.lastError != nil &&
            wallpaperRules.rule(bundleID: app.bundleID, name: app.name) == nil {
            return "Catálogo de fondos sin conexión"
        }
        return "Fondo: pendiente"
    }

    @MainActor
    private func resolveAutomaticBackground(force: Bool = false) async {
        guard autoBackgrounds, !safeGraphics,
              let app = selectedApp else { return }
        let id = key(app)
        let rule = wallpaperRules.rule(bundleID: app.bundleID, name: app.name)
        guard rule != nil || BloomBoxGameBoxArtworkLookup.supported(title(app)) else {
            wallpaperLookupStatus[id] = "Sin fondo identificado"
            return
        }

        let prefs = LiveContainerPreferencesAdapter.defaults
        let attemptedKey = "BloomBoxGameBoxArtworkLastAttempt:" + id
        // Invalidate the old 24-hour cooldown from the previous broken lookup
        // version. New versions use their own retry marker.
        let attemptedRuleKey = "BloomBoxGameBoxArtworkLastAttemptRule-v3:" + id
        let savedRuleKey = "BloomBoxGameBoxArtworkAppliedRule:" + id
        // Rules can change without reinstalling the app. A newly published
        // mapping should be applied even when a fallback image is cached.
        let ruleToken = rule.map {
            // The URL is part of cache identity: a newly curated image
            // replaces an older guessed auto-wallpaper without a reinstall.
            "remote:" + $0.id + ":" + $0.provider + ":" + $0.query +
                ":" + ($0.imageURL ?? "")
        } ?? "built-in:" + app.name

        // Manual image/cover always wins. Remote metadata never overwrites it.
        if artwork.image(for: id, kind: .background) != nil ||
           artwork.image(for: id, kind: .cover) != nil { return }

        if !force {
            let existing = artwork.image(for: id, kind: .background,
                                         mode: autoBackgroundMode) != nil
            if existing && (prefs.string(forKey: savedRuleKey) == ruleToken ||
                            rule == nil) {
                wallpaperLookupStatus[id] = "Fondo listo"
                return
            }
            if prefs.string(forKey: attemptedRuleKey) == ruleToken &&
               Date().timeIntervalSince1970 - prefs.double(forKey: attemptedKey) <
                    24 * 60 * 60 {
                wallpaperLookupStatus[id] = "Sin resultado · reintentar"
                return
            }
            // Avoid network requests while rapidly tapping across the row.
            do { try await Task.sleep(nanoseconds: 650_000_000) }
            catch { return }
        }

        guard !Task.isCancelled, key(selectedApp ?? app) == id,
              fetchingAutoBackground != id else { return }
        // A request for another app may still be winding down after its
        // task was cancelled. Never let it block the newly selected icon.
        fetchingAutoBackground = id
        wallpaperLookupStatus[id] = "Buscando fondo…"
        defer {
            if fetchingAutoBackground == id { fetchingAutoBackground = nil }
        }
        prefs.set(Date().timeIntervalSince1970, forKey: attemptedKey)
        prefs.set(ruleToken, forKey: attemptedRuleKey)
        BloomBoxCrashJournal.shared.record("gamebox.online_wallpaper.lookup")
        guard let found = await BloomBoxGameBoxArtworkLookup.find(app.name, rule: rule),
              !Task.isCancelled, key(selectedApp ?? app) == id,
              artwork.image(for: id, kind: .background) == nil,
              artwork.image(for: id, kind: .cover) == nil else {
            if !Task.isCancelled {
                wallpaperLookupStatus[id] = "Sin resultado · reintentar"
                BloomBoxCrashJournal.shared.record("gamebox.online_wallpaper.unavailable")
            }
            return
        }
        do {
            try artwork.save(found.image, for: id, kind: .background,
                             mode: autoBackgroundMode)
            prefs.set(found.sourceURL.absoluteString,
                      forKey: "BloomBoxGameBoxArtworkSource:" + id)
            prefs.set(ruleToken, forKey: savedRuleKey)
            wallpaperLookupStatus[id] = "Fondo listo"
            BloomBoxCrashJournal.shared.record("gamebox.online_wallpaper.saved")
        } catch {
            wallpaperLookupStatus[id] = "Error al guardar fondo"
            BloomBoxCrashJournal.shared.record("gamebox.online_wallpaper.save_failed")
        }
    }

    private func beginArtworkIntroIfNeeded() {
        guard !artworkIntroDidRun else { return }
        artworkIntroDidRun = true
        guard !tourCollect, artworkIntroEnabled, autoBackgrounds, !visibleApps.isEmpty else { return }
        artworkIntroAppKey = selectedApp.map(key)
        artworkIntroStartedAt = Date()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            artworkIntroVisible = true
        }
    }

    private func resumeSafeGraphicsAndLoadArt() {
        // A user explicitly opted back into GPU-heavy artwork. Keep the
        // loader visible while the first background is prepared; switching
        // SAFE -> normal restarts the bounded six-second timeout.
        BloomBoxCrashJournal.shared.record("gamebox.safe_graphics.user_resumed")
        artworkIntroAppKey = selectedApp.map(key)
        artworkIntroStartedAt = Date()
        safeGraphics = false
        if artworkIntroEnabled && autoBackgrounds {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                artworkIntroVisible = true
            }
        } else {
            dismissArtworkIntro()
        }
    }

    private func dismissArtworkIntro() {
        guard artworkIntroVisible else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            artworkIntroVisible = false
        }
        artworkIntroStartedAt = nil
        artworkIntroAppKey = nil
    }

    @MainActor
    private func finishArtworkIntroAfterLookup() async {
        guard artworkIntroVisible, !safeGraphics,
              let started = artworkIntroStartedAt else { return }
        // Let the BloomBox Alive-style icon wave finish at least once. Cache
        // hits can return instantly; we still give a short visible transition.
        let elapsed = Date().timeIntervalSince(started)
        if elapsed < 1.15 {
            do {
                try await Task.sleep(nanoseconds: UInt64((1.15 - elapsed) * 1_000_000_000))
            } catch { return }
        }
        guard !Task.isCancelled else { return }
        dismissArtworkIntro()
    }

    private func requestLaunch(_ app: BloomBoxGameBoxEntry, forceJIT: Bool) {
        // A double-tap can otherwise launch the same guest twice and race
        // LiveProcess/JIT setup. Unlock shortly afterwards if the host refuses
        // or the guest cannot start; no second launch occurs during the delay.
        guard !launchPending else { return }
        launchPending = true
        playNSW(.launch)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        if nswHome && !reduceMotion && !safeGraphics && nativeScenePhase == .active {
            // The original DrawHome reaches black at frame 29. Keep exactly
            // one cached picture and defer the *existing* host launch callback.
            nswLaunch = BloomBoxNSWLaunch(appKey: key(app), forceJIT: forceJIT,
                                          image: cover(app) ?? app.icon)
            return
        }
        performGameLaunch(key: key(app), forceJIT: forceJIT)
    }

    private func cancelNSWLaunch() {
        guard nswLaunch != nil else { return }
        nswLaunch = nil
        launchPending = false
    }

    private func performGameLaunch(key appKey: String, forceJIT: Bool) {
        BloomBoxCrashJournal.shared.record(
            forceJIT ? "gamebox.guest.jit_launch.requested" : "gamebox.guest.launch.requested")
        BloomBoxCrashJournal.shared.leaveGameBox()
        if forceJIT { launchWithJIT(appKey) }
        else { launch(appKey) }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            launchPending = false
        }
    }

    private func toggleFavorite(_ app: BloomBoxGameBoxEntry) {
        favoritesJSON = BloomBoxHomeAppPolicy.toggledFavorite(key(app), in: favoritesJSON)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func importArtworkFile(_ url: URL, for key: String,
                                   kind: BloomBoxArtworkLibrary.Kind) throws {
        guard !importingArtwork else { return }
        importingArtwork = true
        Task { @MainActor in
            defer { importingArtwork = false }
            do {
                // Reading remote Files/iCloud documents synchronously on the
                // main thread can trigger a watchdog termination. Stream only
                // the allowed prefix off-main to avoid unbounded memory use.
                let bytes = try await Task.detached(priority: .userInitiated) { () throws -> Data in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: url)
                    defer { file.closeFile() }
                    let limit = 20 * 1024 * 1024
                    let data = try file.read(upToCount: limit + 1) ?? Data()
                    guard !data.isEmpty, data.count <= limit else {
                        throw CocoaError(.fileReadTooLarge)
                    }
                    return data
                }.value
                try artwork.save(decodeArtwork(bytes), for: key, kind: kind)
                BloomBoxCrashJournal.shared.record("gamebox.artwork.files.success")
            } catch {
                artworkError = error.localizedDescription
                BloomBoxCrashJournal.shared.record("gamebox.artwork.files.failed")
            }
        }
    }

    private func decodeArtwork(_ data: Data) throws -> UIImage {
        guard data.count <= 20 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw CocoaError(.fileReadTooLarge)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return UIImage(cgImage: bitmap)
    }

    private func chooseArtworkFromFiles(for app: BloomBoxGameBoxEntry,
                                        kind: BloomBoxArtworkLibrary.Kind) {
        BloomBoxCrashJournal.shared.record("gamebox.artwork.files.open")
        artworkTargetKey = key(app)
        artworkTargetKind = kind
        filesPickerPresented = true
    }

    private func chooseArtwork(for app: BloomBoxGameBoxEntry,
                               kind: BloomBoxArtworkLibrary.Kind) {
        BloomBoxCrashJournal.shared.record("gamebox.artwork.picker.open")
        artworkTargetKey = key(app)
        artworkTargetKind = kind
        photoPickerPresented = true
    }

    private func playNSW(_ cue: BloomBoxNSWAudio.Cue) {
        guard nswHome, navigationSounds, nativeScenePhase == .active else { return }
        nswAudio.play(cue)
    }

    private func selectionHaptic(_ cue: BloomBoxNSWAudio.Cue = .move) {
        playNSW(cue)
        guard !reduceMotion, isSwitchTheme || navigationHaptics else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func refreshStorage() {
        guard let stats = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let bytes = stats[.systemFreeSize] as? NSNumber else { return }
        let gb = bytes.doubleValue / 1_073_741_824
        if gb.isFinite, gb >= 0 {
            freeStorage = String(format: "%.1f GB libres", gb)
        }
    }

    private func refreshDualSenseBattery() {
        guard let controller = GCController.controllers().first(where: {
            $0.extendedGamepad is GCDualSenseGamepad
        }), let battery = controller.battery,
           battery.batteryLevel.isFinite,
           battery.batteryLevel >= 0, battery.batteryLevel <= 1 else {
            dualSenseBatteryPercent = nil
            return
        }
        let level = Int((battery.batteryLevel * 100).rounded())
        dualSenseBatteryPercent = (0...100).contains(level) ? level : nil
    }

    private func refreshBattery() {
        let level = UIDevice.current.batteryLevel
        batteryPercent = level >= 0 ? Int((level * 100).rounded()) : nil
    }

    private func refreshSystemBudget() {
        let info = ProcessInfo.processInfo
        constrained = info.isLowPowerModeEnabled ||
            info.thermalState == .serious || info.thermalState == .critical
    }
}


// Small bounded icon layer, active only while general settings are visible.
// No video, per-frame timer, downloads or guest-specific rendering.
@available(iOS 16.0, *)
private struct BloomBoxGlassSettingsBackdrop: View {
    let icons: [UIImage]
    let accent: Color
    let animate: Bool
    @State private var lifted = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.74)
                LinearGradient(colors: [.black.opacity(0.42), accent.opacity(0.25), Color(red: 0.06, green: 0.08, blue: 0.16).opacity(0.58)], startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach(0..<8, id: \.self) { i in
                    let side: CGFloat = i.isMultiple(of: 2) ? 58 : 82
                    Group {
                        if i < icons.count {
                            Image(uiImage: icons[i]).resizable().scaledToFit()
                        } else {
                            Image(systemName: "gamecontroller.fill").resizable().scaledToFit().padding(14)
                        }
                    }
                    .frame(width: side, height: side)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .rotationEffect(.degrees(i.isMultiple(of: 2) ? -15 : 16))
                    .position(x: geo.size.width * (CGFloat(i % 4) + 0.5) / 4,
                              y: geo.size.height * (i < 4 ? 0.22 : 0.77))
                    .offset(y: animate && lifted ? -12 : 12)
                    .animation(animate ? .easeInOut(duration: 3.4 + Double(i % 3)).repeatForever(autoreverses: true).delay(Double(i) * 0.15) : nil, value: lifted)
                }
            }
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { lifted = animate }
        .onChange(of: animate) { enabled in lifted = enabled }
        .onDisappear { lifted = false }
    }
}


// Theme previews are lightweight SwiftUI artwork using the real installed app icons.
// The same palette/backdrop is shared with the live launcher for custom styles.
private enum BloomBoxGameBoxTheme: String, CaseIterable, Identifiable {
    case classic, glass, switchColor = "switch-color", minimal, arcade, night, switchLight = "switch-light", nswDark = "nsw-home", nswLight = "nsw-home-light", imported = "switch-ish"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return BloomBoxL10n.isEnglish ? "Classic" : "Clásico"
        case .glass: return "V2 · Liquid Glass"
        case .switchColor: return "Switch Color"
        case .minimal: return "Minimal"
        case .arcade: return "Arcade"
        case .night: return BloomBoxL10n.isEnglish ? "Night" : "Noche"
        case .switchLight: return "Switch HOME · " + (BloomBoxL10n.isEnglish ? "Light" : "Claro")
        case .nswDark: return "NSW-Home · " + (BloomBoxL10n.isEnglish ? "Dark" : "Oscuro")
        case .nswLight: return "NSW-Home · " + (BloomBoxL10n.isEnglish ? "Light" : "Claro")
        case .imported: return "Switch-ish · Playnite"
        }
    }
    var customPalette: Bool { self == .switchColor || self == .minimal || self == .arcade || self == .night }
    var nsw: Bool { self == .nswDark || self == .nswLight }
    var light: Bool { self == .switchLight || self == .nswLight }
    var squareIcons: Bool { self == .classic || self == .switchLight || nsw }
    var tint: Color {
        switch self {
        case .classic, .switchLight, .imported: return .cyan
        case .nswDark, .nswLight: return BloomBoxNSWStyle.accent(light: light)
        case .glass: return Color(red: 0.77, green: 0.49, blue: 0.98)
        case .switchColor: return Color(red: 0.12, green: 0.76, blue: 0.98)
        case .minimal: return Color(red: 0.73, green: 0.80, blue: 0.89)
        case .arcade: return Color(red: 1, green: 0.30, blue: 0.81)
        case .night: return Color(red: 0.39, green: 0.66, blue: 1)
        }
    }
    var colors: [Color] {
        switch self {
        case .classic, .imported: return [Color(white: 0.16), Color(white: 0.16)]
        case .nswDark, .nswLight: return [BloomBoxNSWStyle.paper(light: light), BloomBoxNSWStyle.paper(light: light)]
        case .switchLight: return [Color(white: 0.92), Color(white: 0.85)]
        case .glass: return [.black, Color(red: 0.25, green: 0.13, blue: 0.39), .black]
        case .switchColor: return [Color(red: 0.01, green: 0.33, blue: 0.64), Color(red: 0.04, green: 0.05, blue: 0.13), Color(red: 0.65, green: 0.05, blue: 0.17)]
        case .minimal: return [Color(white: 0.10), Color(red: 0.19, green: 0.23, blue: 0.30), Color(white: 0.09)]
        case .arcade: return [Color(red: 0.09, green: 0.02, blue: 0.22), Color(red: 0.18, green: 0.03, blue: 0.31), .black]
        case .night: return [Color(red: 0.02, green: 0.06, blue: 0.17), Color(red: 0.06, green: 0.16, blue: 0.37), .black]
        }
    }
    func description(english: Bool) -> String {
        switch self {
        case .classic: return english ? "Classic console layout with square icons and a dark background." : "Escritorio de consola clásico, con iconos cuadrados y fondo oscuro."
        case .glass: return english ? "Original GameBox V2 with glass panels and dynamic game colors." : "GameBox V2 original con transparencias y colores dinámicos de cada juego."
        case .switchColor: return english ? "Blue and red console-inspired gradients." : "Degradados azules y rojos inspirados en una consola."
        case .minimal: return english ? "Clean slate tones and subtle highlights." : "Tonos neutros y detalles discretos."
        case .arcade: return english ? "Retro neon grid and pink highlights." : "Cuadrícula retro neón y detalles rosas."
        case .night: return english ? "Deep blue tones and a quiet starry sky." : "Tonos azules profundos y un cielo estrellado."
        case .switchLight: return english ? "Classic console layout in light mode." : "El escritorio clásico en modo claro."
        case .nswDark, .nswLight: return english ? "Native adaptation of Daniel Madrid’s NSW-Home, with second-generation console styling and synthesized menu sounds." : "Adaptación nativa de NSW-Home de Daniel Madrid, con diseño de consola de segunda generación y sonidos sintetizados."
        case .imported: return english ? "Installed Playnite theme. Original artwork by David Griggs." : "Tema de Playnite instalado. Arte original de David Griggs."
        }
    }
}

private struct BloomBoxGameBoxThemeBackdrop: View {
    let theme: BloomBoxGameBoxTheme
    var body: some View {
        ZStack {
            LinearGradient(colors: theme.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if theme == .arcade || theme == .night {
                Canvas { context, size in
                    if theme == .arcade {
                        var grid = Path()
                        let horizon = size.height * 0.56
                        for i in 0...12 {
                            let x = CGFloat(i) / 12 * size.width
                            grid.move(to: CGPoint(x: size.width / 2, y: horizon))
                            grid.addLine(to: CGPoint(x: (x - size.width / 2) * 2 + size.width / 2, y: size.height))
                        }
                        for i in 0...7 {
                            let t = CGFloat(i) / 7
                            let y = horizon + t * t * (size.height - horizon)
                            grid.move(to: CGPoint(x: 0, y: y))
                            grid.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        context.stroke(grid, with: .color(theme.tint.opacity(0.45)), lineWidth: 0.8)
                    } else {
                        for i in 0..<42 {
                            let x = CGFloat((i * 73 + 19) % 101) / 101 * size.width
                            let y = CGFloat((i * 31 + 7) % 97) / 97 * size.height * 0.68
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)), with: .color(.white.opacity(0.6)))
                        }
                    }
                }.accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct BloomBoxGameBoxThemePreview: View {
    let theme: BloomBoxGameBoxTheme
    let entries: [BloomBoxGameBoxEntry]
    let profile: BloomBoxUserProfile
    private var ink: Color { theme.light ? .black : .white }
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let side = min(w * 0.19, h * 0.45)
            VStack(alignment: .leading, spacing: h * 0.04) {
                HStack(spacing: 4) {
                    Image(systemName: "person.crop.circle.fill").foregroundStyle(theme.tint)
                    if !theme.squareIcons { Text("GAMEBOX").fontWeight(.heavy) }
                    Spacer()
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75")
                }.font(.system(size: max(6, h * 0.08))).foregroundStyle(ink)
                if theme.squareIcons {
                    Text(entries.first?.name ?? "GameBox").font(.system(size: max(6, h * 0.09), weight: .semibold)).foregroundStyle(theme.light && !theme.nsw ? .black : theme.tint).lineLimit(1)
                }
                Spacer(minLength: 0)
                HStack(spacing: w * 0.025) {
                    ForEach(0..<4) { index in
                        ZStack {
                            RoundedRectangle(cornerRadius: theme.nsw ? side * 0.047 : (theme.squareIcons ? 1 : side * 0.2))
                                .fill(theme.tint.opacity(0.20 + Double(index) * 0.12))
                            if entries.indices.contains(index), let image = entries[index].icon {
                                Image(uiImage: image).resizable().scaledToFit()
                            } else {
                                Image(systemName: ["gamecontroller.fill", "sparkles", "bolt.fill", "gamecontroller"][index])
                                    .font(.system(size: side * 0.45)).foregroundStyle(ink)
                            }
                        }
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: theme.nsw ? side * 0.047 : (theme.squareIcons ? 1 : side * 0.2)))
                        .overlay(RoundedRectangle(cornerRadius: theme.nsw ? side * 0.047 : (theme.squareIcons ? 1 : side * 0.2))
                            .strokeBorder(index == 0 ? theme.tint : ink.opacity(0.16), lineWidth: index == 0 ? 1.6 : 0.5))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                Spacer(minLength: 0)
                if theme.squareIcons {
                    HStack(spacing: w * 0.055) {
                        ForEach(["newspaper", "bag", "photo", "gamecontroller", "gearshape"], id: \.self) { icon in
                            Image(systemName: icon).font(.system(size: max(6, h * 0.09)))
                        }
                    }.foregroundStyle(ink)
                        .padding(h * (theme.nsw ? 0.045 : 0))
                        .background(theme.nsw ? BloomBoxNSWStyle.panel(light: theme.light) : .clear, in: Capsule())
                        .frame(maxWidth: .infinity)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").foregroundStyle(theme.tint)
                        Text(entries.first?.name ?? "GameBox").lineLimit(1)
                        Spacer()
                        Image(systemName: "ellipsis")
                    }
                    .font(.system(size: max(6, h * 0.08), weight: .semibold)).foregroundStyle(ink)
                    .padding(h * 0.06)
                    .background(ink.opacity(0.09), in: RoundedRectangle(cornerRadius: h * 0.07))
                }
            }
            .padding(h * 0.08)
            .frame(width: w, height: h)
            .background(BloomBoxGameBoxThemeBackdrop(theme: theme))
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .accessibilityHidden(true)
    }
}

// Owned by the mounted view. No published state, process-wide history or retained models.
// Always read the live AppStorage string so changes from other screens invalidate the value.
@MainActor final class BloomIDSnapshot: ObservableObject {
    private var source: String?
    private var ids = Set<String>()
    func read(_ json: String) -> Set<String> {
        if source != json {
            ids = Set(BloomBoxHomeAppPolicy.favorites(from: json))
            source = json
        }
        return ids
    }
}

// NSW-Home adaptation, modified 2026-12-03 for BloomBox.
// Upstream: https://github.com/daniel-madrid-07/NSW-Home (GPL-3.0).
// Palette and corner/spacing ratios: src/ui.cpp (Th, TileRadius, TileGap).
// Synthesizer and note tables: src/main.cpp (Synth, InitSounds).
// The adapted portions remain under GPLv3; combined with BloomBox under GPLv3
// section 13 / AGPLv3 section 13. No Nintendo firmware or assets are included.
// DrawHome launch ghost: original measured 60 Hz frame tables.
private struct BloomBoxNSWLaunch: Identifiable {
    let id = UUID()
    let appKey: String
    let forceJIT: Bool
    let image: UIImage?
    let start = Date()
}

private struct BloomBoxNSWLaunchEffect: View {
    let launch: BloomBoxNSWLaunch
    let tileRect: CGRect?
    let light: Bool
    private static let ghostScale: [Double] = [
        1.00, 1.21, 1.31, 1.38, 1.43, 1.45, 1.47, 1.48, 1.49, 1.50,
        1.51, 1.52, 1.52, 1.53, 1.53, 1.54, 1.55, 1.55, 1.55, 1.56,
        1.56, 1.56, 1.56, 1.56, 1.57, 1.57, 1.57, 1.57, 1.57, 1.57
    ]
    private static let ghostAlpha: [Double] = [
        0.000, 0.228, 0.236, 0.236, 0.230, 0.224, 0.218, 0.210, 0.205, 0.192,
        0.180, 0.170, 0.161, 0.146, 0.132, 0.119, 0.106, 0.098, 0.082, 0.072,
        0.061, 0.047, 0.040, 0.031, 0.022, 0.015, 0.009, 0.005, 0.000, 0.000
    ]
    private func sample(_ values: [Double], frame: Double) -> Double {
        let t = max(0, min(Double(values.count - 1), frame))
        let i = Int(t)
        let j = min(i + 1, values.count - 1)
        return values[i] + (values[j] - values[i]) * (t - Double(i))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let frame = max(0, context.date.timeIntervalSince(launch.start) * 60)
            let scale = sample(Self.ghostScale, frame: frame)
            let alpha = sample(Self.ghostAlpha, frame: frame)
            let outside = (light ? 0.30 + 1.2 * alpha : 1.6) * alpha
            let inside = (1.42 - 0.75 * alpha) * alpha
            let fade = frame > 17 ? 1 - pow(max(0, 1 - (frame - 17) / 12), 1 / 2.2) : 0
            ZStack {
                if let rect = tileRect, let image = launch.image, alpha > 0 {
                    let side = max(1, rect.width / (1 + 12.0 / 256.0))
                    let expanded = side * CGFloat(scale)
                    Image(uiImage: image)
                        .resizable().scaledToFill()
                        .frame(width: expanded, height: expanded)
                        .clipped()
                        // Feathered copy: a single GPU mask rather than six
                        // duplicate decoded textures / drawing passes.
                        .mask {
                            Rectangle().fill(.white)
                                .padding(expanded * 0.0725)
                                .blur(radius: expanded * 0.0725)
                        }
                        .opacity(outside)
                        .position(x: rect.midX, y: rect.midY)
                    if inside > outside {
                        Image(uiImage: image)
                            .resizable().scaledToFill()
                            .frame(width: expanded, height: expanded)
                            .clipped()
                            .frame(width: side, height: side)
                            .clipped()
                            .opacity((inside - outside) / max(0.001, 1 - outside))
                            .position(x: rect.midX, y: rect.midY)
                    }
                }
                Color.black.opacity(fade)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BloomBoxNSWTileAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

private enum BloomBoxNSWStyle {
    private static func rgb(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255)
    }
    static func paper(light: Bool) -> Color { rgb(light ? 0xDCD9DD : 0x1F1F1F) }
    static func ink(light: Bool) -> Color { rgb(light ? 0x161616 : 0xD2CFD3) }
    static func accent(light: Bool) -> Color { rgb(light ? 0x0C5FCA : 0x28BCEF) }
    static func panel(light: Bool) -> Color { rgb(light ? 0xE6E2E6 : 0x2E2E2E) }
    static func button(light: Bool) -> Color { rgb(light ? 0xEFECF0 : 0x424242) }
    static func sub(light: Bool) -> Color { rgb(light ? 0x646369 : 0xA4A3A4) }
    static func rule(light: Bool) -> Color { rgb(light ? 0x979598 : 0x656565) }
    static func tileFrame(light: Bool) -> Color { rgb(light ? 0xF0EDF0 : 0x000000) }
    static func focusGround(light: Bool) -> Color { rgb(light ? 0xE9E6EA : 0x3B3B3B) }
    static func toolbarColors(light: Bool) -> [Color] {
        (light ? [0xFFFFFF, 0xE68119, 0x41A400, 0xDB3B2E, 0x3368DA, 0x1AA5B2, 0x78757E, 0x78757E, 0x78757E, 0x78757E] as [UInt32] :
                 [0xFFFFFF, 0xCD6722, 0x24A25C, 0xD44639, 0x478CDE, 0x25A1A5, 0xA4A3AB, 0xA4A3AB, 0xA4A3AB, 0xA4A3AB]).map { rgb($0) }
    }
    static func barOffset(_ index: Int) -> CGFloat {
        (index == 0 ? 404.0 : 541.0 + CGFloat(index - 1) * 122.0) / 1.5 - 640
    }
    // NSW-Home src/ui.cpp: kRingDeep, kRingPale, CursorHue and StrokeCursor.
    // Build the 17 interpolated palettes once instead of allocating colors
    // for each frame. Only the focused tile receives timeline updates.
    private static let deep: [UInt32] = [
        0xE4A3BA, 0xD19AC1, 0xB28DCB, 0x867BD6, 0x2663E0, 0x1460DF, 0x1460E0, 0x1461E0,
        0x467CE8, 0x6EA0EE, 0x8BBEEE, 0xA3DAEF, 0xB6EAF0, 0xBDEDF0, 0xACE3F2, 0x97CBF1,
        0x7EA5F1, 0x6B7FF0, 0x6563ED, 0x7061EE, 0x7361EE, 0x6C61EE, 0x6964EA, 0x8C76E0,
        0xB48ACD, 0xD79ABC, 0xE7A3B7, 0xECA8B4, 0xEDAAB3, 0xEBA8B5
    ]
    private static let pale: [UInt32] = [
        0xF3C9E7, 0xF4BFF0, 0xDCB0F5, 0xA89AF6, 0x317DF3, 0x177BF3, 0x177BF3, 0x167AF2,
        0x579AF0, 0x88C5EF, 0xAAE7EF, 0xC5EFF0, 0xDDEDEF, 0xE5EDF0, 0xCFEFF0, 0xB7EFF1,
        0x9BCAF1, 0x859FF1, 0x7D7DF0, 0x8C7AEF, 0x927BF0, 0x887BF0, 0x857FEF, 0xB196F2,
        0xE2AFF4, 0xF4C3ED, 0xF2CDE4, 0xF2D2E0, 0xF2D3DF, 0xF2D0E1
    ]
    private static let ringPalettes: [Gradient] = (0...16).map { level in
        let t = Double(level) / 16
        func channel(_ a: UInt32, _ b: UInt32, _ shift: UInt32) -> Double {
            let x = Double((a >> shift) & 255)
            let y = Double((b >> shift) & 255)
            return (x + (y - x) * t) / 255
        }
        let colors = zip(pale, deep).map { pair in
            Color(red: channel(pair.0, pair.1, 16),
                  green: channel(pair.0, pair.1, 8),
                  blue: channel(pair.0, pair.1, 0))
        }
        return Gradient(colors: colors + [colors[0]])
    }
    static func focusGradient(phase: Double) -> AngularGradient {
        let depth = 0.5 - 0.5 * cos(4 * (phase - 38.4) * .pi / 180)
        let index = min(16, max(0, Int((depth * 16).rounded())))
        return AngularGradient(gradient: ringPalettes[index], center: .center,
                               startAngle: .degrees(phase), endAngle: .degrees(phase + 360))
    }
}

private struct BloomBoxNSWBarPress: Identifiable {
    let id = UUID()
    let index: Int
    let start = Date()
}

// NSW-Home PressDipAt, GearTurn and PressDiscAt, sampled in real time at 60 Hz.
private struct BloomBoxNSWBarGlyph: View {
    let symbol: String
    let color: Color
    let diameter: CGFloat
    let first: Bool
    let gear: Bool
    let quick: Bool
    let light: Bool
    let press: BloomBoxNSWBarPress?
    private static let dip: [Double] = [0.75, 0.78, 0.76, 0.79, 0.83, 0.93, 0.985, 1.015, 1.025, 1.02, 1.015, 1.02, 1.02, 1.02, 1.015, 1.015, 1.005, 1]
    private static let turn: [Double] = [3.4, 11.7, 22.5, 34.6, 44.8, 40, 30.2, 20, 19.5, 18.5, 16.9, 14.9, 12.5, 10, 7.5, 5.1, 3.1, 1.4, 0.4, 0]
    private static let grow: [Double] = [2.2, 4.8, 7.5, 9.3, 11.5, 12.8, 13.3, 14.1, 14.2, 14.2, 14.5, 14.6, 14.6, 14.6, 14.6, 15.4, 15.5, 15.5, 15.5]
    private static let strong: [Double] = [0.24, 0.42, 0.41, 0.405, 0.39, 0.38, 0.36, 0.34, 0.31, 0.285, 0.26, 0.23, 0.19, 0.165, 0.125, 0.09, 0.055, 0.02, 0]
    private static let growQuick: [Double] = [2.5, 7.3, 11.3, 13.3, 14, 14, 14, 14.6, 14.6, 14.7, 14.7, 14.7, 14.7, 14.7]
    private static let strongQuick: [Double] = [0.25, 0.43, 0.42, 0.41, 0.39, 0.345, 0.31, 0.28, 0.24, 0.18, 0.13, 0.105, 0.06, 0]
    private func sample(_ table: [Double], _ frame: Double) -> Double {
        let f = min(Double(table.count - 1), max(0, frame))
        let i = Int(f)
        return table[i] + (table[min(i + 1, table.count - 1)] - table[i]) * (f - Double(i))
    }

    private var glyph: some View {
        ZStack {
            if first {
                Circle().fill(Color(red: 213.0 / 255, green: 0, blue: 23.0 / 255))
                    .frame(width: diameter * 64 / 80.2, height: diameter * 64 / 80.2)
            }
            Image(systemName: symbol)
                .font(.system(size: diameter * (first ? 0.34 : 0.47), weight: .medium))
                .foregroundStyle(color)
        }
    }

    var body: some View {
        if let press {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let frame = max(0, context.date.timeIntervalSince(press.start) * 60)
                let opacity = sample(quick ? Self.strongQuick : Self.strong, frame) * (light ? 0.48 : 1)
                let growth = sample(quick ? Self.growQuick : Self.grow, frame)
                let size = diameter * CGFloat((41 + growth) * 2 / 80.2)
                ZStack {
                    Circle().fill(first ? Color.red : color).frame(width: size, height: size).opacity(opacity)
                    glyph.scaleEffect(CGFloat(sample(Self.dip, frame)))
                        .rotationEffect(.degrees(gear ? -sample(Self.turn, frame) : 0))
                }
                .frame(width: diameter, height: diameter)
            }
        } else {
            glyph.frame(width: diameter, height: diameter)
        }
    }
}

private struct BloomBoxNSWFocusRing: View {
    let radius: CGFloat
    let selected: Bool
    let paused: Bool
    var lineWidth: CGFloat = 2.5

    var body: some View {
        Group {
            if selected && !paused {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                    let phase = (context.date.timeIntervalSinceReferenceDate * 54)
                        .truncatingRemainder(dividingBy: 360)
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(BloomBoxNSWStyle.focusGradient(phase: phase), lineWidth: lineWidth)
                }
            } else {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(BloomBoxNSWStyle.focusGradient(phase: 138), lineWidth: lineWidth)
                    .opacity(selected ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private final class BloomBoxNSWAudio: ObservableObject {
    enum Cue: Hashable { case move, confirm, back, bump, launch, error, home }
    private typealias Note = (freq: Float, start: Float, length: Float, volume: Float)
    private var players: [Cue: AVAudioPlayer] = [:]
    private var lastCue: Cue?
    private var lastAt: TimeInterval = 0

    func play(_ cue: Cue) {
        let now = ProcessInfo.processInfo.systemUptime
        guard cue != lastCue || now - lastAt >= 0.035 else { return }
        lastCue = cue
        lastAt = now
        let player: AVAudioPlayer
        if let existing = players[cue] { player = existing }
        else {
            guard let created = try? AVAudioPlayer(data: Self.wav(Self.notes(cue))) else { return }
            players[cue] = created
            player = created
        }
        // No audio session category override or persistent audio engine.
        player.currentTime = 0
        player.play()
    }

    func clear() {
        for player in players.values { player.stop() }
        players.removeAll()
        lastCue = nil
        lastAt = 0
    }

    private static func notes(_ cue: Cue) -> [Note] {
        switch cue {
        case .move: return [(1400, 0, 0.045, 0.22)]
        case .confirm: return [(880, 0, 0.07, 0.25), (1320, 0.05, 0.12, 0.25)]
        case .back: return [(700, 0, 0.06, 0.22), (470, 0.045, 0.11, 0.22)]
        case .bump: return [(170, 0, 0.11, 0.4)]
        case .launch: return [(660, 0, 0.12, 0.2), (880, 0.07, 0.12, 0.2),
                              (1320, 0.14, 0.16, 0.22), (1760, 0.21, 0.5, 0.2)]
        case .error: return [(330, 0, 0.12, 0.3), (262, 0.11, 0.22, 0.3)]
        case .home: return [(1050, 0, 0.08, 0.22), (700, 0.06, 0.16, 0.22)]
        }
    }

    private static func wav(_ notes: [Note]) -> Data {
        let rate = 44_100
        let count = Int((notes.map { $0.start + $0.length }.max() ?? 0) * Float(rate))
        var mix = [Float](repeating: 0, count: count)
        for note in notes {
            let start = Int(note.start * Float(rate))
            let length = Int(note.length * Float(rate))
            for i in 0..<max(0, min(length, count - start)) {
                let t = Float(i) / Float(rate)
                let env = min(1, t / 0.004) * expf(-t * 5 / note.length)
                mix[start + i] += sinf(6.2831853 * note.freq * t) * env * note.volume
            }
        }
        var bytes = Data()
        bytes.reserveCapacity(44 + count * 2)
        func ascii(_ s: String) { bytes.append(contentsOf: s.utf8) }
        func append16(_ v: UInt16) {
            bytes.append(UInt8(truncatingIfNeeded: v))
            bytes.append(UInt8(truncatingIfNeeded: v >> 8))
        }
        func append32(_ v: UInt32) {
            append16(UInt16(truncatingIfNeeded: v))
            append16(UInt16(truncatingIfNeeded: v >> 16))
        }
        ascii("RIFF"); append32(UInt32(36 + count * 2))
        ascii("WAVEfmt "); append32(16); append16(1); append16(1)
        append32(UInt32(rate)); append32(UInt32(rate * 2)); append16(2); append16(16)
        ascii("data"); append32(UInt32(count * 2))
        for sample in mix {
            append16(UInt16(bitPattern: Int16(max(-1, min(1, sample)) * 32000)))
        }
        return bytes
    }
}

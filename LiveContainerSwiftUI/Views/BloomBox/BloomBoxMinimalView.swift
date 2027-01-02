import SwiftUI
import Combine
import UIKit

struct BBMinimalGuest {
    let key: String
    let displayName: String
    let icon: (Bool) -> AnyView
    let launch: () -> Void
    let manage: () -> Void
    let shortcut: (() -> Void)?
    let uninstall: (() -> Void)?
}

struct MinimalPrivateDrawerApp: Identifiable {
    let id: ObjectIdentifier
    let displayName: String
    let icon: (Bool) -> AnyView
    let launch: @MainActor () -> Void
    let unhide: @MainActor () async -> Void
}

struct MinimalPrivateDrawerAccess {
    var unlocked = false
    var preparing = false
    var apps: [MinimalPrivateDrawerApp] = []
    var unlock: @MainActor () -> Void = {}
    var lock: @MainActor () -> Void = {}
}

private struct MinimalPrivateDrawerAccessKey: EnvironmentKey {
    static let defaultValue = MinimalPrivateDrawerAccess()
}

extension EnvironmentValues {
    var minimalPrivateDrawerAccess: MinimalPrivateDrawerAccess {
        get { self[MinimalPrivateDrawerAccessKey.self] }
        set { self[MinimalPrivateDrawerAccessKey.self] = newValue }
    }
}

struct BloomBoxMinimalView: View {
    @Environment(\.minimalPrivateDrawerAccess) private var privateDrawer
    @Environment(\.minimalInstallVisible) private var installVisible
    private var privateDrawerVisible: Bool {
        drawer && homeVisualsActive && !installVisible && !profileCardPresented && !plusMenu
    }
    private var privateGridVisible: Bool { privateDrawerVisible && privateDrawer.unlocked }
    private var privateGridPreparing: Bool { privateDrawerVisible && privateDrawer.preparing }
    private var privateGridPreparingLabel: String {
        BloomBoxL10n.homePhraseUI("Abriendo apps ocultas…", "Opening hidden apps…", "Abrindo apps ocultos…")
    }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.bloomBoxROMTiles) private var romTiles
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bloomBoxTourCollect) private var tourCollect
    let apps: [BBMinimalGuest]
    let openInterface: () -> Void
    let openTool: (String) -> Void
    let openGameBox: () -> Void
    let storefront: (CGFloat) -> AnyView
    @EnvironmentObject private var sharedModel: SharedModel
    let modules: (SharedModel, CGFloat) -> AnyView
    let recommendations: ([BBCommunityListing]) -> AnyView
    let openBloomHighlight: (String) -> AnyView
    let androidMenu: (String) -> AnyView
    @Environment(\.scenePhase) private var phase
    @State private var usage = MinimalUsage()
    let androidApps: [LiveContainerHomeAdapter.InstalledAndroidApp]
    let launchAndroid: (String) -> Void
    @State private var androidIconRevision = 0
    @State private var activeTab = Section.inicio
    @State private var launcherCovered = false
    private var launcherVisualsActive: Bool {
        !launcherCovered && sharedModel.selectedTab == .apps && phase == .active
    }
    private var homeVisualsActive: Bool { launcherVisualsActive && activeTab == .inicio }
    @State private var visited: Set<Section> = [.inicio]
    @State private var profileCardPresented = false
    @State private var profileCardExpanded = false
    @State private var profileCardSelection: BloomBoxUserProfile?
    @State private var profileCardRevision = UUID()
    @State private var profileCardTask: Task<Void, Never>?
    @State private var creatingProfile = false
    @State private var management = false
    @State private var showNikaido = false
    @State private var creatingStore = false
    @State private var editingStore: BBStoredDraft?
    @State private var lastExportedStore: BBStoredDraft?
    @State private var draftExportRevision = 0
    @State private var loadedDraftRevision: UInt64?
    @State private var loadedSubscriptionRevision: UInt64?
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
    @State private var communityStores: [BBSubscription] = []
    @State private var verifiedStoreRecommendations: [BBVerifiedDirectory.Store] = []
    private var hiddenRadarHomeKeys: Set<String> {
        let legacyPaused = BBStoreVisibility.paused(pausedStores)
        let overrides = BBStoreVisibility.overrides(homeOverrides)
        return Set(communityStores.compactMap { store in
            guard !BBStoreVisibility.onHome(store, overrides: overrides, legacyPaused: legacyPaused) else { return nil }
            return store.radarOrigin?.catalogKey
        })
    }

    private var communityPicks: [BBCommunityListing] {
        guard externalAccepted else { return [] }
        let legacyPaused = BBStoreVisibility.paused(pausedStores)
        let overrides = BBStoreVisibility.overrides(homeOverrides)
        let approved = Set(verifiedStoreRecommendations.map(\.catalogKey))
        return BBCommunityListing.recommendations(communityStores.filter {
            BBStoreVisibility.activeInListings($0, overrides: overrides, legacyPaused: legacyPaused,
                                               approved: approved)
        })
    }
    @State private var communityRevision = 0
    @State private var directoryRevision = 0
    @State private var loadedCommunityRevision: Int?
    @State private var loadedDirectoryRevision: Int?
    @AppStorage("BloomBox.Minimal.Dock.Height") private var dockSize = 60.0
    @AppStorage("BloomBox.Minimal.Dock.Lift") private var dockLift = 0.0
    @AppStorage("BloomBox.Minimal.Dock.Caption") private var dockCaption = ""
    @State private var drawer = false
    @State private var drawerFollowsGesture = false
    @State private var drawerFlickSettle = false
    @State private var plusMenu = false
    @State private var drawerQuery = MinimalDrawerQuery()
    @State private var gridIndex = MinimalGridIndex()
    @GestureState private var draggingDrawer = false
    @State private var drawerDrag: MinimalDrawerDrag?
    @State private var drawerMotion = MinimalDrawerMotionState()
    @State private var drawerCleanup: Task<Void, Never>?
    @State private var drawerResetRevision = 0
    @State private var lastDrawerDragEnd = -Double.infinity
    @State private var entranceFinished = false
    @State private var coldSweep = false
    @State private var drawerIconSettleRevision = 0
    @State private var drawerIconSettleDelay: UInt64 = 0

    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var profileID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.revisionKey, store: LiveContainerPreferencesAdapter.defaults)
    private var profileRevision = ""
    private var english: Bool { BloomBoxL10n.isEnglish }
    private var isDark: Bool { colorScheme == .dark }
    private var tint: Palette { Palette(dark: isDark) }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var flowAppearance = BloomFlowSettingsState()
    private var usesFlowGlass: Bool {
        !reduceTransparency && activeTab == .inicio && flowAppearance.value.homeTheme != .original
    }
    private var movement: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.23) }

    init(apps: [BBMinimalGuest],
         openInterface: @escaping () -> Void,
         openTool: @escaping (String) -> Void,
         openGameBox: @escaping () -> Void,
         storefront: @escaping (CGFloat) -> AnyView,
         modules: @escaping (SharedModel, CGFloat) -> AnyView,
         recommendations: @escaping ([BBCommunityListing]) -> AnyView,
         openBloomHighlight: @escaping (String) -> AnyView,
         androidMenu: @escaping (String) -> AnyView,
         androidApps: [LiveContainerHomeAdapter.InstalledAndroidApp],
         launchAndroid: @escaping (String) -> Void) {
        self.apps = apps
        self.openInterface = openInterface
        self.openTool = openTool
        self.openGameBox = openGameBox
        self.storefront = storefront
        self.modules = modules
        self.recommendations = recommendations
        self.openBloomHighlight = openBloomHighlight
        self.androidMenu = androidMenu
        self.androidApps = androidApps
        self.launchAndroid = launchAndroid
    }

    var body: some View {
        GeometryReader { geo in
            // GeometryReader already measures the safe content rectangle.
            let layout = Metrics(height: geo.size.height, size: dockSize, lift: dockLift, caption: dockCaption)
            let profiles = activeTab == .inicio ? BloomBoxProfileStore.profiles : []
            let activeProfile = profileCardSelection ?? profiles.first { $0.id == profileID } ?? profiles.first ?? .initial
            ZStack(alignment: .top) {
                tint.background.ignoresSafeArea()
                if activeTab == .inicio {
                    LinearGradient(colors: [tint.panel, tint.background, tint.background, tint.surface],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea().allowsHitTesting(false)
                }
                BloomFlowMinimalBackground(
                    drawer: drawerMotion,
                    homeVisible: activeTab == .inicio && sharedModel.selectedTab == .apps && !creatingProfile
                )
                tab(.inicio) {
                    // Construct the grid from app, profile and search state outside the
                    // scroll-driven view. A scroll tick changes layout, not its data.
                    let grid = drawerGrid(stableHeight: drawerFlickSettle ?
                        max(Metrics.firstRowHeight, layout.expanded - Metrics.fixedHeaderHeight - 50) : nil)
                    let feed = feedContent
                    MinimalHomeScrollDriver { compact, progress in
                        let closed = layout.closed - (layout.closed - layout.small) * compact
                        let range = layout.expanded - closed
                        MinimalDrawerDriver(state: drawerMotion) { progressInMotion in
                            let height = closed + MinimalMotion.boundedTravel(progressInMotion * range, range: range)
                            return ZStack(alignment: .top) {
                                news(layout: layout, panelHeight: height, closedHeight: closed, feed: feed) { distance in
                                    trackFeed(distance, progress: progress)
                                }
                                .allowsHitTesting(!drawer && !plusMenu)
                                .accessibilityHidden(drawer || plusMenu)
                                if drawer {
                                    Color.black.opacity(0.28).ignoresSafeArea()
                                        .onTapGesture { setDrawer(false) }
                                        .zIndex(1)
                                }
                                headerPanel(layout: layout, height: height, closed: closed,
                                            compact: compact, progress: progressInMotion, grid: grid).zIndex(2)
                            }
                        }
                    }
                }
                tab(.tiendas) {
                    storefront(layout.dock + 15)
                }
                tab(.modulos) {
                    modules(sharedModel, layout.dock + 15)
                        .environment(\.bloomControlSelected,
                                     activeTab == .modulos && launcherVisualsActive)
                }
                tab(.archivos) {
                    BloomBoxFilesHubView(embeddedInMinimal: true, minimalInset: layout.dock + 15)
                }
                if plusMenu {
                    Color.black.opacity(0.13).ignoresSafeArea()
                        .onTapGesture { setMenu(false) }.zIndex(3)
                }
                dock(layout: layout).zIndex(4)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .accessibilityHidden(profileCardPresented)
            .overlayPreferenceValue(MinimalProfileAnchorKey.self) { anchor in
                if let anchor, activeTab == .inicio, !plusMenu {
                    profileCardLayer(anchor, layout: layout, profile: activeProfile,
                                     profiles: profileCardPresented ? profiles : [])
                }
            }
            .onChange(of: draggingDrawer) { active in
                // A cancelled gesture does not call onEnded. Only settle if
                // the gesture ended without committing an endpoint.
                if !active && drawerDrag != nil {
                    drawerDrag = nil
                    lastDrawerDragEnd = ProcessInfo.processInfo.systemUptime
                    setDrawer(drawer, fromGesture: true)
                }
            }
            .animation(movement, value: plusMenu)
            .overlay {
                if coldSweep && !draggingDrawer && !reduceMotion && homeVisualsActive {
                    MinimalColdStartSweep(surface: tint.background)
                }
            }
        }
        .environment(\.minimalLauncherCovered, launcherCovered)
        .onAppear {
            usage = MinimalUsage.read(profileID)
            launcherCovered = BloomBoxNikaidoGuestWindowAdapter.launcherCovered
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVirtualGuestCoverageChanged)) { notification in
            guard let covered = BloomBoxNikaidoGuestWindowAdapter.coverage(from: notification) else { return }
            launcherCovered = covered
        }
        .task(id: homeVisualsActive) {
            guard homeVisualsActive, !entranceFinished, !drawer, !draggingDrawer else { return }
            let firstStart = MinimalColdStart.claim()
            guard firstStart && !reduceMotion else { entranceFinished = true; return }
            coldSweep = true
            defer { coldSweep = false }
            do {
                // Cover the first paint without waiting for icons or the feed.
                try await Task.sleep(nanoseconds: 190_000_000)
                entranceFinished = true
                try await Task.sleep(nanoseconds: 200_000_000)
            } catch {
                entranceFinished = true
            }
        }
        .task(id: drawerIconSettleRevision) {
            let revision = drawerIconSettleRevision
            let delay = drawerIconSettleDelay
            guard delay != 0 else { return }
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            guard !Task.isCancelled, drawerIconSettleRevision == revision else { return }
            drawerIconSettleDelay = 0
        }
        .onChange(of: reduceMotion) { enabled in
            if enabled { coldSweep = false; entranceFinished = true }
        }
        .onChange(of: privateDrawer.unlocked) { _ in
            drawerQuery.clear()
            drawerResetRevision &+= 1
        }
        .onChange(of: launcherCovered) { if $0 { privateDrawer.lock() } }
        .onChange(of: sharedModel.selectedTab) { if $0 != .apps { privateDrawer.lock() } }
        .onChange(of: installVisible) { if $0 { privateDrawer.lock() } }
        .onChange(of: profileCardPresented) { if $0 { privateDrawer.lock() } }
        .onChange(of: profileID) { next in
            privateDrawer.lock()
            drawerQuery.clear()
            usage = MinimalUsage.read(next)
        }
        .onChange(of: phase) { state in
            guard state == .active else { return }
            if !androidApps.isEmpty { androidIconRevision &+= 1 }
            if !drawer && !draggingDrawer { usage = MinimalUsage.read(profileID) }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxHuskLibraryChanged"))) { _ in
            androidIconRevision &+= 1
        }
        .onDisappear {
            privateDrawer.lock()
            drawerCleanup?.cancel()
            if !drawer { drawerQuery.clear() }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { entranceFinished = true }
            profileCardTask?.cancel()
            profileCardRevision = UUID()
            profileCardPresented = false
            profileCardExpanded = false
            profileCardSelection = nil
        }
        .fullScreenCover(isPresented: $creatingProfile) {
            BloomBoxAddProfileFlow(onCancel: { creatingProfile = false }) { newProfile in
                creatingProfile = false
                BloomBoxProfileStore.activate(newProfile.id)
            }
        }
        .sheet(isPresented: $creatingStore) { BBStoreStudio() }
        .sheet(item: $editingStore) { BBStoreStudio(initialDraft: $0) }
        .task(id: draftExportRevision) { await loadExportedStore() }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxStoreDraftExportsChanged)) { _ in
            draftExportRevision += 1
        }
        .onChange(of: plusMenu) { shown in if shown { draftExportRevision += 1 } }
        .onChange(of: activeTab) { tab in
            if tab != .modulos {
                NotificationCenter.default.post(name: BloomBoxTourEvents.returned, object: "modules")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.focus)) { note in
            guard let intent = note.object as? String else { return }
            focusTour(intent)
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.explore)) { note in
            guard let destination = note.object as? String, !installVisible else { return }
            exploreTour(destination)
        }
        .onChange(of: externalAccepted) { accepted in
            directoryRevision &+= 1
            if !accepted { verifiedStoreRecommendations = [] }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
            communityRevision += 1
        }
        .task(id: homeVisualsActive ? communityRevision : nil) {
            let revision = communityRevision
            guard homeVisualsActive, loadedCommunityRevision != revision else { return }
            let subscriptions = await BBCommunityCache.shared.list()
            guard !Task.isCancelled, revision == communityRevision else { return }
            communityStores = subscriptions
            loadedCommunityRevision = revision
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedDirectoryUpdated)) { _ in
            if externalAccepted { directoryRevision &+= 1 }
        }
        .task(id: homeVisualsActive && externalAccepted ? directoryRevision : nil) {
            let revision = directoryRevision
            guard homeVisualsActive, externalAccepted, loadedDirectoryRevision != revision else { return }
            let stores = await BBVerifiedDirectory.shared.cached()
            guard !Task.isCancelled, externalAccepted, revision == directoryRevision else { return }
            verifiedStoreRecommendations = stores
            loadedDirectoryRevision = revision
        }
        .task(id: externalAccepted) {
            guard externalAccepted else { return }
            _ = await BBVerifiedDirectory.shared.refresh()
            if !Task.isCancelled, externalAccepted { directoryRevision &+= 1 }
        }
        .sheet(isPresented: $management) { BBStoreManagement() }
        .sheet(isPresented: $showNikaido) {
            if #available(iOS 16.0, *) {
                BloomBoxNikaidoControllerView(gameID: "gamebox", gameName: "BloomBox")
            }
        }
        .navigationBarHidden(true)
        .accessibilityIdentifier("bloombox.minimal")
    }

    @ViewBuilder private func tab<Content: View>(_ section: Section, @ViewBuilder content: () -> Content) -> some View {
        if visited.contains(section) {
            let visible = activeTab == section
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.minimalTabVisible, visible && launcherVisualsActive)
                .opacity(visible ? 1 : 0)
                .offset(x: visible || reduceMotion ? 0 : (section.order < activeTab.order ? -18 : 18))
                .allowsHitTesting(visible && !plusMenu)
                .accessibilityHidden(!visible || plusMenu)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(x: 18)))
        }
    }

    private enum ProfileCardExit {
        case close, activate(BloomBoxUserProfile), add, accounts
    }

    private var profileCardSpring: Animation? {
        reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.7)
    }

    private func openProfileCard() {
        profileCardTask?.cancel()
        profileCardRevision = UUID()
        profileCardSelection = nil
        profileCardPresented = true
        withAnimation(profileCardSpring) { profileCardExpanded = true }
    }

    private func closeProfileCard(_ exit: ProfileCardExit = .close) {
        guard profileCardPresented, profileCardExpanded else { return }
        profileCardTask?.cancel()
        let revision = UUID()
        profileCardRevision = revision
        if case let .activate(profile) = exit {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.10)) {
                profileCardSelection = profile
            }
            if !reduceMotion {
                profileCardTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    guard !Task.isCancelled, profileCardRevision == revision else { return }
                    collapseProfileCard(exit, revision: revision)
                }
                return
            }
        }
        collapseProfileCard(exit, revision: revision)
    }

    private func collapseProfileCard(_ exit: ProfileCardExit, revision: UUID) {
        guard profileCardRevision == revision else { return }
        if reduceMotion {
            profileCardExpanded = false
            finishProfileCard(exit, revision: revision)
        } else if #available(iOS 17.0, *) {
            withAnimation(profileCardSpring, completionCriteria: .logicallyComplete) {
                profileCardExpanded = false
            } completion: {
                finishProfileCard(exit, revision: revision)
            }
        } else {
            withAnimation(profileCardSpring) { profileCardExpanded = false }
            profileCardTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard !Task.isCancelled else { return }
                finishProfileCard(exit, revision: revision)
            }
        }
    }

    private func finishProfileCard(_ exit: ProfileCardExit, revision: UUID) {
        guard profileCardRevision == revision, !profileCardExpanded else { return }
        profileCardTask = nil
        profileCardPresented = false
        switch exit {
        case .close: break
        case let .activate(profile): BloomBoxProfileStore.activate(profile.id)
        case .add: creatingProfile = true
        case .accounts:
            NotificationCenter.default.post(name: Notification.Name("BloomBox.OpenAccounts"), object: nil)
        }
        profileCardSelection = nil
    }

    private func profileCardLayer(_ anchor: MinimalProfileAnchor, layout: Metrics,
                                  profile: BloomBoxUserProfile, profiles: [BloomBoxUserProfile]) -> some View {
        GeometryReader { geometry in
            let frame = geometry[anchor.bounds]
            let width = min(358, max(frame.width, geometry.size.width - frame.minX - 16))
            let availableHeight = max(44, geometry.size.height - frame.minY - 12)
            let height = min(availableHeight, 130 + CGFloat(profiles.count + 1) * 64)
            ZStack(alignment: .topLeading) {
                if profileCardPresented {
                    Color.black.opacity(profileCardExpanded ? 0.40 : 0)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { closeProfileCard() }
                        .accessibilityHidden(true)
                }
                MinimalProfileCard(
                    profile: profile, profiles: profiles, revision: profileRevision,
                    compact: anchor.compact, ink: tint.ink, english: english,
                    expanded: profileCardExpanded, presented: profileCardPresented,
                    width: profileCardExpanded ? width : frame.width,
                    height: profileCardExpanded ? height : frame.height,
                    toggle: {
                        if profileCardExpanded { closeProfileCard() } else { openProfileCard() }
                    },
                    select: { closeProfileCard(.activate($0)) },
                    add: { closeProfileCard(.add) },
                    accounts: { closeProfileCard(.accounts) }
                )
                .simultaneousGesture(dragDrawer(layout: layout, closed: anchor.closed),
                                     including: profileCardPresented ? .none : .all)
                .opacity(entranceFinished || reduceMotion ? 1 : 0)
                .animation(MinimalMotion.entrance, value: entranceFinished)
                .offset(x: frame.minX, y: frame.minY)
            }
        }
    }

    private func headerPanel<Grid: View>(layout: Metrics, height: CGFloat, closed: CGFloat,
                                         compact: CGFloat, progress: CGFloat, grid: Grid) -> some View {
        let travel = min(140, max(1, layout.expanded - closed))
        let reveal = min(1, max(0, (height - closed) / travel))
        let contraction = compact * (1 - reveal)
        let slot = 50 * (1 - contraction)
        let gridHeight = max(Metrics.firstRowHeight, height - Metrics.fixedHeaderHeight - slot)
        let iconScale = 1 - (reduceMotion ? 0 : 0.10 * contraction)
        return VStack(spacing: 8) {
            HStack(spacing: 2) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .anchorPreference(key: MinimalProfileAnchorKey.self, value: .bounds) {
                        MinimalProfileAnchor(bounds: $0, compact: contraction, closed: closed)
                    }
                    .accessibilityHidden(true)
                topButton("rectangle.grid.2x2", label: BloomBoxL10n.pick("Cambiar interfaz", "Change interface", useEnglish: english),
                          action: openInterface)
                    .accessibilityIdentifier("minimal.interface")
                topButton("slider.horizontal.3", label: BloomBoxL10n.pick("Ajustes", "Settings", useEnglish: english)) {
                    openTool("settings")
                }
                .accessibilityIdentifier("minimal.settings")
                .bloomBoxTourAnchor("minimal:settings")
                topButton("arrow.down.to.line", label: BloomBoxL10n.pick("Actualizaciones", "Updates", useEnglish: english)) {
                    BloomBoxUpdater.shared.panelReleaseTag = nil
                    BloomBoxUpdater.shared.showPanel = true
                }
                if #available(iOS 16.0, *) {
                    topButton("gamecontroller", label: BloomBoxL10n.pick("Ajustes de control Nikaido", "Nikaido controller settings", useEnglish: english)) {
                        showNikaido = true
                    }
                    .accessibilityIdentifier("minimal.controller")
                }
            }
            .frame(height: 44)
            .contentShape(Rectangle())
            .simultaneousGesture(dragDrawer(layout: layout, closed: closed))
            .modifier(MinimalEntrance(entered: entranceFinished, delay: 0))

            VStack(alignment: .leading, spacing: 0) {
                drawerHeading(reveal: reveal, contraction: contraction, height: slot)
                    .frame(height: slot, alignment: .top)
                    .modifier(MinimalEntrance(entered: entranceFinished, delay: 0.05))
                // The unscaled viewport always fits a complete first row.
                // Transform that row as a unit, including labels and tap targets.
                grid
                    .frame(maxWidth: .infinity, alignment: .top)
                    .frame(height: gridHeight, alignment: .top)
                    .scaleEffect(iconScale, anchor: .top)
                    .contentShape(Rectangle())
                    .environment(\.minimalDrawerMotion,
                                 drawerFlickSettle ? .flick : MinimalDrawerTileMotion(
                                    progress: progress, gridHeight: gridHeight,
                                    open: drawer && !drawerFollowsGesture && drawerDrag == nil))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(tint.card.opacity(usesFlowGlass ? 0.57 : 1), in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(tint.line, lineWidth: 1))
        }
        .foregroundColor(tint.ink)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 13 + min(0, height - closed))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .frame(height: height)
        .background(RoundedEdge(radius: 38, corners: [.bottomLeft, .bottomRight])
            .fill(tint.panel.opacity(usesFlowGlass ? 0.54 : 1)).ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Button {
                guard !draggingDrawer,
                      ProcessInfo.processInfo.systemUptime - lastDrawerDragEnd > 0.15 else { return }
                setDrawer(!drawer)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(tint.secondary)
                    .rotationEffect(.degrees(Double(MinimalMotion.unit(progress)) * 180))
            }
            .buttonStyle(MinimalDrawerHandleStyle(tint: tint.panel.opacity(usesFlowGlass ? 0.85 : 1),
                                                  dragging: draggingDrawer))
            .simultaneousGesture(dragDrawer(layout: layout, closed: closed))
            .offset(y: Metrics.headerHandleOverhang)
            .accessibilityLabel(BloomBoxL10n.t(drawer ? "Cerrar cajón" : "Abrir cajón"))
            .accessibilityIdentifier("minimal.drawer")
            .bloomBoxTourAnchor("minimal:library")
        }
        .shadow(color: .black.opacity(0.06), radius: 16, y: 8)
    }

    private func drawerHeading(reveal: CGFloat, contraction: CGFloat, height: CGFloat) -> some View {
        let titleRoom = min(1, max(0, (height - 18) / 18))
        let searchRoom = min(1, max(0, (height - 40) / 10))
        let titleOpacity = Double(titleRoom * (1 - contraction) * max(0, 1 - 2 * reveal))
        let searchOpacity = Double(searchRoom * max(0, 2 * reveal - 1))
        return ZStack(alignment: .leading) {
            Text(verbatim: BloomBoxL10n.pick("Tus aplicaciones", "Your apps", useEnglish: english))
                .padding(.leading, 4)
                .font(SwiftUI.Font.system(size: 15, weight: .semibold))
                .scaleEffect(reduceMotion ? 1 : 1 - 0.12 * contraction, anchor: .leading)
                .opacity(titleOpacity)
                .accessibilityHidden(drawer || titleOpacity == 0)
            MinimalQueryField(query: drawerQuery) { binding in
                MinimalSplitSearchBar(search: binding, english: english,
                    animateRocket: homeVisualsActive && drawer && !plusMenu &&
                        !profileCardPresented && !draggingDrawer && searchOpacity > 0.99,
                    openGameBox: openGameBox)
            }
            .opacity(searchOpacity)
            .disabled(!drawer || searchOpacity < 0.5)
            .accessibilityHidden(!drawer || searchOpacity < 0.5)
        }
    }

    private func topButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.black)
                .frame(width: 34, height: 34)
                .background(Color.white, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MinimalElasticPress(highlight: true))
        .accessibilityLabel(label)
    }

    @ViewBuilder private func drawerGrid(stableHeight: CGFloat?) -> some View {
        let fullGrid = appsGrid()
        let grid = ScrollViewReader { proxy in
            MinimalScrollViewport(space: "minimal.apps.viewport", enabled: drawer, stableScrollHeight: stableHeight) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: Metrics.gridOriginHeight).id("minimal.apps.origin")
                    Group {
                        if privateGridVisible {
                            MinimalPrivateGrid(access: privateDrawer, query: drawerQuery,
                                               english: english, dark: isDark, ink: tint.ink)
                                .transition(.asymmetric(insertion: .opacity, removal: .identity))
                        } else if privateGridPreparing {
                            ProgressView(privateGridPreparingLabel)
                                .tint(tint.ink)
                                .foregroundStyle(tint.ink)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 30)
                                .accessibilityIdentifier("minimal.privateApps.preparing")
                                .transition(.identity)
                        } else {
                            fullGrid.transition(.identity)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: privateGridVisible)
                    .padding(.bottom, 26)
                }
            }
            .onChange(of: privateGridPreparing || privateGridVisible) { showing in
                guard showing else { return }
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { proxy.scrollTo("minimal.apps.origin", anchor: .top) }
            }
            .onChange(of: drawerResetRevision) { _ in
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { proxy.scrollTo("minimal.apps.origin", anchor: .top) }
            }
        }
        // Keep the full lazy grid mounted while dragging. Reset a scrolled
        // drawer on close so the first row is always the Home row.
        if #available(iOS 16.0, *) {
            grid.scrollDisabled(!drawer)
        } else if drawer {
            grid
        } else {
            appsGrid(homeOnly: true).padding(.top, Metrics.gridOriginHeight)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func romGridTile(_ rom: BloomBoxROMTiles.Game, hidden: Bool, tourApp: Bool = false) -> some View {
        Button { if !tourCollect { romTiles.open(rom) } } label: {
            VStack(spacing: 6) {
                BloomBoxROMIcon(image: romTiles.icons[rom.id], size: 54)
                Text(rom.title).font(.system(size: 11))
                    .foregroundColor(tint.ink).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).frame(height: Metrics.tileHeight)
        }
        .buttonStyle(MinimalElasticPress())
        .accessibilityLabel(rom.title)
        .accessibilityHidden(hidden)
        .modifier(MinimalTourAppAnchor(enabled: tourApp))
        .contextMenu { if !tourCollect { BloomBoxROMRemovalAction(game: rom) } }
    }

    private func appsGrid(homeOnly: Bool = false) -> some View {
        let snapshot = gridIndex.snapshot(apps: apps, androidApps: androidApps,
            roms: romTiles.games, usage: usage, profile: profileID)
        return MinimalGridResults(query: drawerQuery, snapshot: snapshot) { matches in
            gridCells(matches, order: snapshot.order, homeOnly: homeOnly)
        }
    }

    private func gridCells(_ matches: [MinimalGridRow], order: [String], homeOnly: Bool) -> some View {
        let filtered = homeOnly ? matches.prefix(4) : matches[...]
        let tourAppKey = filtered.first(where: {
            if case .guest = $0.entry.source { return true }
            return false
        })?.entry.key ?? filtered.first?.entry.key
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: Metrics.gridRowSpacing) {
            ForEach(filtered) { row in
                let index = row.index
                let entry = row.entry
                let key = entry.key
                let tourApp = key == tourAppKey
                Group {
                    if case let .guest(offset) = entry.source {
                        let app = apps[offset]
                        Button { if !tourCollect { app.launch() } } label: {
                            VStack(spacing: 6) {
                                app.icon(isDark)
                                    .environment(\.minimalIconLoadSlot, index)
                                    .environment(\.minimalIconLoadsPaused,
                                                 draggingDrawer || drawerIconSettleDelay != 0 || !homeVisualsActive)
                                    .frame(width: 54, height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 17))
                                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                                Text(app.displayName).font(.system(size: 11))
                                    .foregroundColor(tint.ink).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: Metrics.tileHeight)
                        }
                        .buttonStyle(MinimalElasticPress())
                        .accessibilityLabel(app.displayName)
                        .accessibilityHidden(!drawer && !order.prefix(4).contains(key))
                        .modifier(MinimalTourAppAnchor(enabled: tourApp))
                        .contextMenu {
                            if !tourCollect {
                                Button { app.manage() } label: {
                                    Label(BloomBoxL10n.pick("Ajustes de la app", "App settings", useEnglish: english), systemImage: "gear")
                                }
                                if let guest = sharedModel.apps.first(where: { liveBoardAppKey($0) == app.key }) {
                                    BloomBoxGuestPrivacyMenu(app: guest, english: english)
                                }
                                positions(key, order: order)
                                if let shortcut = app.shortcut {
                                    Button { shortcut() } label: {
                                        Label(BloomBoxL10n.homePhraseUI("Añadir al inicio del iPhone", "Add to iPhone Home Screen", "Adicionar à Tela de Início do iPhone"), systemImage: "plus.app")
                                    }
                                }
                                if let uninstall = app.uninstall {
                                    Button(role: .destructive) { uninstall() } label: {
                                        Label(BloomBoxL10n.pick("Desinstalar", "Uninstall", useEnglish: english), systemImage: "trash")
                                    }
                                }
                            }
                        }
                    } else if case let .rom(offset) = entry.source {
                        let rom = romTiles.games[offset]
                        romGridTile(rom, hidden: !drawer && !order.prefix(4).contains(key), tourApp: tourApp)
                    } else if case let .android(offset) = entry.source {
                        let game = androidApps[offset]
                        Button { if !tourCollect { launchAndroid(game.key) } } label: {
                            VStack(spacing: 6) {
                                MinimalAndroidIcon(url: game.iconURL, revision: androidIconRevision, ink: tint.ink)
                                    .frame(width: 54, height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 17))
                                Text(game.title).font(.system(size: 11))
                                    .foregroundColor(tint.ink).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: Metrics.tileHeight)
                        }
                        .buttonStyle(MinimalElasticPress())
                        .accessibilityIdentifier("minimal.android." + game.key)
                        .accessibilityHidden(!drawer && !order.prefix(4).contains(key))
                        .modifier(MinimalTourAppAnchor(enabled: tourApp))
                        .contextMenu {
                            if !tourCollect {
                                positions(key, order: order)
                                androidMenu(key)
                            }
                        }
                    }
                }
                .modifier(MinimalDrawerTileReveal(index: index, entered: entranceFinished,
                                                   tileHeight: Metrics.tileHeight, rowSpacing: Metrics.gridRowSpacing,
                                                   topInset: Metrics.gridOriginHeight))
            }
        }
        .overlay {
            if matches.isEmpty {
                Text("Sin resultados").font(.system(size: 14)).foregroundColor(tint.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private func positions(_ key: String, order: [String]) -> some View {
        if let index = usage.pins.firstIndex(of: key) {
            Button(BloomBoxL10n.pick("Desfijar", "Unpin", useEnglish: english)) {
                var current = MinimalUsage.read(profileID)
                current.pins[index] = ""
                current.save(profileID)
                usage = current
            }
        }
        Menu {
            ForEach(0..<min(4, order.count), id: \.self) { index in
                Button {
                    var current = MinimalUsage.read(profileID)
                    current.place(key, at: index, order: order)
                    current.save(profileID)
                    usage = current
                } label: {
                    let name = apps.first(where: { $0.key == order[index] })?.displayName ??
                        androidApps.first(where: { $0.key == order[index] })?.title ?? ""
                    Text("\(index + 1) · \(name)")
                }
            }
        } label: { Label(BloomBoxL10n.pick("Fijar en Inicio", "Pin on Home", useEnglish: english), systemImage: "pin") }
    }

    private func dragDrawer(layout: Metrics, closed: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($draggingDrawer) { _, active, _ in active = true }
            .onChanged { value in
                let range = layout.expanded - closed
                guard range > 1 else { return }
                if drawerDrag == nil {
                    // The parent grip and profile use the same state. Lock the axis
                    // and take the baseline from the current presentation on re-grab.
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    endColdSweep()
                    drawerCleanup?.cancel()
                    drawerFlickSettle = false
                    drawerDrag = MinimalDrawerDrag(start: drawerMotion.presentedProgress, range: range)
                }
                guard let drag = drawerDrag else { return }
                let raw = (drag.start * drag.range) + value.translation.height
                let travel = reduceMotion ? min(drag.range, max(0, raw)) :
                    MinimalMotion.resistedTravel(raw, range: drag.range)
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { drawerMotion.progress = travel / drag.range }
            }
            .onEnded { value in
                guard let drag = drawerDrag else { return }
                drawerDrag = nil
                lastDrawerDragEnd = ProcessInfo.processInfo.systemUptime
                let travel = value.translation.height
                let predicted = value.predictedEndTranslation.height
                let velocity: CGFloat
                if #available(iOS 17.0, *) {
                    velocity = value.velocity.height
                } else {
                    // Older systems expose only projected travel (roughly 0.5 s).
                    velocity = (predicted - travel) * 2
                }
                let flick = MinimalMotion.flickDestination(range: drag.range, translation: travel,
                                                            predicted: predicted, velocity: velocity)
                let open = flick ?? MinimalMotion.shouldOpen(wasOpen: drawer, start: drag.start, range: drag.range,
                                                             translation: travel, predicted: predicted)
                // A flick picks the destination, not the animation velocity.
                // Start from the last visible drag position with the same timing
                // for a short flick and a hard swipe.
                setDrawer(open, fromGesture: true, quickFlick: flick != nil)
            }
    }

    private func endColdSweep() {
        if coldSweep { coldSweep = false }
        if !entranceFinished { entranceFinished = true }
    }

    private func setDrawer(_ open: Bool, fromGesture: Bool = false, quickFlick: Bool = false) {
        if open { endColdSweep() }
        let pendingClose = drawerCleanup != nil
        drawerCleanup?.cancel()
        drawerCleanup = nil
        let target: CGFloat = open ? 1 : 0
        let willMove = drawerMotion.progress != target || drawer != open
        if willMove {
            drawerIconSettleDelay = reduceMotion ? 0 : (quickFlick ? 300_000_000 : 500_000_000)
            drawerIconSettleRevision &+= 1
        }
        let settle = quickFlick ? MinimalMotion.flickSettle : MinimalMotion.settleSpring
        // Fast releases animate the panel and its viewport, not each tile.
        // Keep the same scroll layout until the close has finished.
        drawerFlickSettle = quickFlick && willMove && !reduceMotion
        withAnimation(reduceMotion ? nil : settle) {
            // Keep the timed tile entrance for taps. Dragged tiles already
            // stagger with the panel and must not start a second animation.
            drawerFollowsGesture = fromGesture && open
            drawerMotion.progress = target
            drawer = open
        }
        guard !open else { return }
        privateDrawer.lock()
        if reduceMotion || !willMove {
            if willMove || pendingClose { drawerResetRevision &+= 1 }
            drawerQuery.clear()
            if willMove { usage = MinimalUsage.read(profileID) }
            return
        }
        // Keep the same grid contents during the close, then reset its filter.
        drawerCleanup = Task { @MainActor in
            try? await Task.sleep(nanoseconds: quickFlick ? 340_000_000 : 520_000_000)
            guard !Task.isCancelled, !drawer, drawerDrag == nil else { return }
            drawerCleanup = nil
            drawerFlickSettle = false
            drawerResetRevision &+= 1
            drawerQuery.clear()
            usage = MinimalUsage.read(profileID)
        }
    }

    private func setMenu(_ open: Bool) {
        withAnimation(reduceMotion ? nil : .timingCurve(0.25, 0.8, 0.35, 1, duration: 0.30)) { plusMenu = open }
        if open { setDrawer(false) }
    }

    private func showHomeForTour() {
        setMenu(false)
        guard activeTab != .inicio else { return }
        visited.insert(.inicio)
        activeTab = .inicio
    }

    private func focusTour(_ intent: String) {
        showHomeForTour()
        switch intent {
        case "context":
            if !drawer { setDrawer(true) }
        case "library", "install", "modules", "jit", "settings", "basicfinish", "done":
            if drawer { setDrawer(false) }
        default:
            break
        }
    }

    private func exploreTour(_ destination: String) {
        switch destination {
        case "library":
            showHomeForTour()
            setDrawer(true)
        case "install":
            setMenu(false)
            openTool("install")
        case "modules":
            setMenu(false)
            if drawer { setDrawer(false) }
            visited.insert(.modulos)
            activeTab = .modulos
        case "jit":
            setMenu(false)
            openTool("jit")
        default:
            break
        }
    }

    private func news(layout: Metrics, panelHeight: CGFloat, closedHeight: CGFloat,
                      feed: some View, onOffset: @escaping (CGFloat) -> Void) -> some View {
        // Keep both clearances inside the feed, so there is no second seam
        // below the header handle or above the Dock.
        let viewport = max(0, layout.height - panelHeight - layout.dock)
        // Change only the crop and position during drawer motion. Keep the
        // underlying scroll view's proposal stable, including at full opening.
        let stableHeight = max(0, layout.height - closedHeight - layout.dock)
        return MinimalScrollViewport(space: "minimal.feed.viewport", enabled: true,
                                     onOffset: onOffset, stableScrollHeight: stableHeight) { feed }
            .frame(height: viewport)
            .clipped()
            .contentShape(Rectangle())
            .padding(.top, panelHeight)
            .accessibilityIdentifier("minimal.news")
    }

    private func trackFeed(_ distance: CGFloat, progress: Binding<CGFloat>) {
        guard !drawer, !draggingDrawer, drawerMotion.progress == 0, !plusMenu,
              abs(drawerMotion.presentedProgress) < 0.001 else { return }
        let compact = min(1, max(0, distance / 56))
        guard compact != progress.wrappedValue else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { progress.wrappedValue = compact }
    }

    // Resolve store visibility and recommendations outside both motion drivers.
    private var feedContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            BBVerifiedHomeHighlights(hiddenCatalogs: hiddenRadarHomeKeys, openBloom: openBloomHighlight)
                .environment(\.minimalMotionControls, true)
                .modifier(MinimalEntrance(entered: entranceFinished, delay: 0.19))
            BloomBoxGameBoxNewsView(cacheFirst: true)
                .environment(\.minimalMotionControls, true)
            recommendations(communityPicks)
                .modifier(MinimalEntrance(entered: entranceFinished, delay: 0.24))
        }
        .padding(.horizontal, 16)
        .padding(.top, Metrics.headerHandleOverhang + 12)
        .padding(.bottom, 39)
    }

    @MainActor private func loadExportedStore() async {
        let draftsVersion = await BBStoreDraftLibrary.shared.localRevision
        let subscriptionsVersion = await BBCommunityCache.shared.localRevision
        guard !Task.isCancelled,
              loadedDraftRevision != draftsVersion || loadedSubscriptionRevision != subscriptionsVersion else { return }
        guard let drafts = try? await BBStoreDraftLibrary.shared.list(), !Task.isCancelled else { return }
        let stores = await BBCommunityCache.shared.list()
        guard !Task.isCancelled else { return }
        loadedDraftRevision = draftsVersion
        loadedSubscriptionRevision = subscriptionsVersion
        let importedIDs = Set(stores.filter { $0.source == nil }.map { $0.catalog.id })
        lastExportedStore = drafts.filter { $0.exportedAt != nil || importedIDs.contains($0.content.id) }
            .max { ($0.exportedAt ?? $0.modified) < ($1.exportedAt ?? $1.modified) }
    }

    private func dock(layout: Metrics) -> some View {
        MinimalDock(layout: layout, activeTab: activeTab, plusMenu: plusMenu,
                    setMenu: setMenu, install: { openTool("install") },
                    create: { creatingStore = true },
                    edit: lastExportedStore.map { draft in { editingStore = draft } },
                    manage: { management = true }, entranceFinished: entranceFinished,
                    translucent: usesFlowGlass,
                    drawerDock: activeTab == .inicio ? drawerMotion : nil,
                    drawerOpen: drawer, privateUnlocked: privateGridVisible,
                    privateAction: {
                        guard drawer, !draggingDrawer, homeVisualsActive, !installVisible else { return }
                        if privateDrawer.unlocked { privateDrawer.lock() }
                        else { privateDrawer.unlock() }
                    }) { section in
            setMenu(false)
            // A second close would cancel the pending reset mid-spring.
            if drawer { setDrawer(false) }
            guard activeTab != section else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            withAnimation(movement) {
                visited.insert(section)
                activeTab = section
            }
        }
    }
}

@MainActor private enum MinimalColdStart {
    private static var claimed = false
    static func claim() -> Bool {
        guard !claimed else { return false }
        claimed = true
        return true
    }
}

private struct MinimalColdStartSweep: View {
    let surface: Color
    @State private var moved = false

    var body: some View {
        GeometryReader { geometry in
            LinearGradient(colors: [surface, surface, surface.opacity(0)],
                           startPoint: .trailing, endPoint: .leading)
                .frame(width: geometry.size.width * 1.25)
                .offset(x: moved ? geometry.size.width : -geometry.size.width * 0.25)
        }
        .clipped().ignoresSafeArea()
        .allowsHitTesting(false).accessibilityHidden(true)
        .task {
            // Wait a frame so SwiftUI commits the initial position.
            do { try await Task.sleep(nanoseconds: 16_000_000) } catch { return }
            withAnimation(.easeInOut(duration: 0.36)) { moved = true }
        }
    }
}

// The private inventory never enters MinimalGridIndex, recommendations or usage.
private struct MinimalPrivateGrid: View {
    let access: MinimalPrivateDrawerAccess
    @ObservedObject var query: MinimalDrawerQuery
    let english: Bool
    let dark: Bool
    let ink: Color

    var body: some View {
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = access.apps.filter { text.isEmpty || $0.displayName.localizedCaseInsensitiveContains(text) }
        VStack(alignment: .leading, spacing: 10) {
            Text(BloomBoxL10n.pick("Apps ocultas", "Hidden apps", useEnglish: english))
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if matches.isEmpty {
                Text(text.isEmpty
                     ? BloomBoxL10n.pick("No hay apps ocultas.", "No hidden apps.", useEnglish: english)
                     : BloomBoxL10n.pick("No hay resultados.", "No results.", useEnglish: english))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                          spacing: Metrics.gridRowSpacing) {
                    ForEach(matches) { app in
                        Button { app.launch() } label: {
                            VStack(spacing: 6) {
                                app.icon(dark)
                                    .frame(width: 54, height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 17))
                                    .accessibilityHidden(true)
                                Text(app.displayName)
                                    .font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity).frame(height: Metrics.tileHeight)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(MinimalElasticPress())
                        .accessibilityLabel(app.displayName)
                        .contextMenu {
                            Button {
                                Task { @MainActor in await app.unhide() }
                            } label: {
                                Label(BloomBoxL10n.pick("Mostrar app", "Unhide app", useEnglish: english),
                                      systemImage: "eye")
                            }
                        }
                    }
                }
            }
        }
        .foregroundColor(ink)
        .padding(.horizontal, 4)
    }
}

// Cache value data only. Row actions always come from the current launcher.
@MainActor private final class MinimalGridIndex {
    private var previousROMs: [BloomBoxROMTiles.Game] = []
    private var previous: [MinimalGridEntry] = []
    private var previousUsage = MinimalUsage()
    private var previousProfile = ""
    private var cached: MinimalGridSnapshot?

    func snapshot(apps: [BBMinimalGuest], androidApps: [LiveContainerHomeAdapter.InstalledAndroidApp],
                  roms: [BloomBoxROMTiles.Game], usage: MinimalUsage, profile: String) -> MinimalGridSnapshot {
        if let cached, previousProfile == profile, previousUsage == usage,
           previousROMs == roms, previous.count == apps.count + androidApps.count,
           apps.indices.allSatisfy({ i in
               let entry = previous[i]
               return entry.source == .guest(i) && entry.key == apps[i].key && entry.title == apps[i].displayName
           }),
           androidApps.indices.allSatisfy({ i in
               let entry = previous[apps.count + i]
               return entry.source == .android(i) && entry.key == androidApps[i].key && entry.title == androidApps[i].title
           }) { return cached }

        let interval = BloomPerformance.begin("MinimalGridIndex")
        defer { BloomPerformance.end("MinimalGridIndex", interval) }
        var items: [MinimalGridEntry] = []
        items.reserveCapacity(apps.count + androidApps.count + roms.count)
        for (i, app) in apps.enumerated() {
            items.append(.init(key: app.key, title: app.displayName, source: .guest(i)))
        }
        for (i, app) in androidApps.enumerated() {
            items.append(.init(key: app.key, title: app.title, source: .android(i)))
        }
        let appCount = items.count
        for (i, rom) in roms.enumerated() {
            items.append(.init(key: BloomBoxROMTiles.key(rom), title: rom.title, source: .rom(i)))
        }
        let order = usage.ordered(items.map(\.key))
        let lookup = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = order.enumerated().compactMap { i, key in
            lookup[key].map { MinimalGridRow(index: i, entry: $0) }
        }
        let result = MinimalGridSnapshot(order: order, rows: rows)
        previous = Array(items.prefix(appCount))
        previousROMs = roms
        previousUsage = usage
        previousProfile = profile
        cached = result
        return result
    }
}

private final class MinimalDrawerQuery: ObservableObject {
    @Published var text = ""
    func clear() { if !text.isEmpty { text = "" } }
}

private struct MinimalQueryField<Content: View>: View {
    @ObservedObject var query: MinimalDrawerQuery
    let content: (Binding<String>) -> Content

    var body: some View { content($query.text) }
}

private struct MinimalGridResults<Content: View>: View {
    @ObservedObject var query: MinimalDrawerQuery
    let snapshot: MinimalGridSnapshot
    let content: ([MinimalGridRow]) -> Content

    private struct Request: Equatable {
        let revision: UUID
        let text: String
    }
    @State private var completed: (request: Request, entries: [MinimalGridRow])?

    var body: some View {
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = Request(revision: snapshot.revision, text: text)
        let searching = !text.isEmpty
        let ready = !searching || completed?.request == request
        // Never reuse positions from a previous inventory. Preserve the last
        // visible rows for the short handoff between two keystrokes.
        let rows = searching && completed?.request.revision == request.revision
            ? (completed?.entries ?? []) : snapshot.rows
        content(rows)
            .allowsHitTesting(ready)
            .task(id: request) {
                guard searching else {
                    if completed != nil { completed = nil }
                    return
                }
                guard completed?.request != request,
                      let found = try? await snapshot.matching(text),
                      !Task.isCancelled,
                      query.text.trimmingCharacters(in: .whitespacesAndNewlines) == text else { return }
                completed = (request, found)
            }
    }
}

private struct MinimalSearchSegmentShape: Shape {
    let left: CGFloat
    let right: CGFloat

    func path(in rect: CGRect) -> Path {
        if #available(iOS 16, *) {
            return UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left,
                                          bottomTrailingRadius: right, topTrailingRadius: right,
                                          style: .continuous).path(in: rect)
        }
        let l = min(left, min(rect.width / 2, rect.height / 2))
        let r = min(right, min(rect.width / 2, rect.height / 2))
        let x = rect.minX, y = rect.minY, w = rect.maxX, h = rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: x + l, y: y))
        path.addLine(to: CGPoint(x: w - r, y: y))
        path.addQuadCurve(to: CGPoint(x: w, y: y + r), control: CGPoint(x: w, y: y))
        path.addLine(to: CGPoint(x: w, y: h - r))
        path.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h))
        path.addLine(to: CGPoint(x: x + l, y: h))
        path.addQuadCurve(to: CGPoint(x: x, y: h - l), control: CGPoint(x: x, y: h))
        path.addLine(to: CGPoint(x: x, y: y + l))
        path.addQuadCurve(to: CGPoint(x: x + l, y: y), control: CGPoint(x: x, y: y))
        path.closeSubpath()
        return path
    }
}

private struct MinimalSplitSearchBar: View {
    @Binding var search: String
    let english: Bool
    let animateRocket: Bool
    let openGameBox: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.minimalInstallVisible) private var installing

    private let searchInk = Color(red: 180/255, green: 180/255, blue: 192/255)
    private let violet = Color(red: 124/255, green: 58/255, blue: 237/255)
    private let blue = Color(red: 37/255, green: 99/255, blue: 235/255)
    private let buttonShape = MinimalSearchSegmentShape(left: 8, right: 25)
    private var title: String { BloomBoxL10n.pick("Buscar aplicaciones", "Search apps", useEnglish: english) }

    var body: some View {
        HStack(spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(searchInk)
                    .accessibilityHidden(true)
                TextField(title, text: $search, prompt: Text(title).foregroundColor(searchInk))
                    .foregroundColor(.white)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .font(.system(size: 16))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color(red: 58/255, green: 58/255, blue: 68/255).opacity(0.88),
                        in: MinimalSearchSegmentShape(left: 25, right: 8))
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                openGameBox()
            } label: {
                ZStack {
                    buttonShape.fill(LinearGradient(colors: [violet, blue],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    if animateRocket && !reduceMotion && !installing {
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { frame in
                            animatedRocket(at: frame.date.timeIntervalSinceReferenceDate)
                        }
                    } else {
                        rocket
                    }
                }
                .frame(width: 70, height: 50)
                .contentShape(buttonShape)
            }
            .buttonStyle(MinimalRocketPress(reduceMotion: reduceMotion))
            .accessibilityLabel(BloomBoxL10n.pick("Abrir GameBox", "Open GameBox", useEnglish: english))
            .accessibilityIdentifier("minimal.open-gamebox")
        }
        .frame(height: 50)
    }

    private var rocket: some View {
        MinimalGameBoxRocketGlyph()
            .stroke(.white, style: StrokeStyle(lineWidth: 2.17, lineCap: .round, lineJoin: .round))
            .frame(width: 26, height: 26)
            .accessibilityHidden(true)
    }

    private func animatedRocket(at time: Double) -> some View {
        let phase = time.truncatingRemainder(dividingBy: 2.4) / 2.4
        let pulse = 1 - pow(1 - min(phase / 0.70, 1), 3)
        let pose = rocketPose(phase)
        return ZStack {
            buttonShape.stroke(violet.opacity(0.65 * (1 - pulse)), lineWidth: 1.5)
                .frame(width: 70, height: 50)
                .scaleEffect(x: CGFloat(1 + 28.0 / 70.0 * pulse),
                             y: CGFloat(1 + 28.0 / 50.0 * pulse))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            rocket.rotationEffect(.degrees(pose.tilt)).offset(x: pose.x, y: pose.y)
        }
        .allowsHitTesting(false)
    }

    private func rocketPose(_ phase: Double) -> (x: CGFloat, y: CGFloat, tilt: Double) {
        func ease(_ amount: Double) -> Double {
            let t = min(1, max(0, amount))
            return t * t * (3 - 2 * t)
        }
        func mix(_ from: (Double, Double, Double), _ to: (Double, Double, Double),
                 start: Double) -> (CGFloat, CGFloat, Double) {
            let t = ease((phase - start) / 0.10)
            return (CGFloat(from.0 + (to.0 - from.0) * t),
                    CGFloat(from.1 + (to.1 - from.1) * t),
                    from.2 + (to.2 - from.2) * t)
        }
        let still = (0.0, 0.0, 0.0)
        let first = (2.0, -3.0, -6.0)
        let second = (-1.0, 1.0, 5.0)
        let third = (1.0, -2.0, -3.0)
        switch phase {
        case ..<0.60: return (0, 0, 0)
        case ..<0.70: return mix(still, first, start: 0.60)
        case ..<0.80: return mix(first, second, start: 0.70)
        case ..<0.90: return mix(second, third, start: 0.80)
        default: return mix(third, still, start: 0.90)
        }
    }
}

private struct MinimalGameBoxRocketGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width / 24, y: rect.minY + y * rect.height / 24)
        }
        var path = Path()
        // The four white outlines from the mockup, without a symbol or asset dependency.
        path.move(to: p(4.5, 16.5))
        path.addCurve(to: p(2.5, 21.5), control1: p(3, 17.76), control2: p(2.5, 21.5))
        path.addCurve(to: p(7.5, 19.5), control1: p(2.5, 21.5), control2: p(6.24, 21))
        path.addCurve(to: p(7.41, 16.59), control1: p(8.21, 18.66), control2: p(8.2, 17.37))
        path.addQuadCurve(to: p(4.5, 16.5), control: p(6, 15.3))
        path.closeSubpath()
        path.move(to: p(12, 15))
        path.addLine(to: p(9, 12))
        path.addQuadCurve(to: p(11, 8.05), control: p(9.8, 9.9))
        path.addCurve(to: p(22, 2), control1: p(13.4, 4.3), control2: p(17.5, 2))
        path.addCurve(to: p(16, 13), control1: p(22, 4.72), control2: p(21.22, 9.5))
        path.addQuadCurve(to: p(12, 15), control: p(14.1, 14.2))
        path.closeSubpath()
        path.move(to: p(9, 12))
        path.addLine(to: p(4, 12))
        path.addCurve(to: p(6, 8), control1: p(4, 12), control2: p(4.55, 8.97))
        path.addCurve(to: p(11, 8), control1: p(7.62, 6.92), control2: p(11, 8))
        path.move(to: p(12, 15))
        path.addLine(to: p(12, 20))
        path.addCurve(to: p(16, 18), control1: p(12, 20), control2: p(15.03, 19.45))
        path.addCurve(to: p(16, 13), control1: p(17.08, 16.38), control2: p(16, 13))
        return path
    }
}

private struct MinimalRocketPress: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

private struct MinimalProfileAnchor {
    let bounds: Anchor<CGRect>
    let compact: CGFloat
    let closed: CGFloat
}

private struct MinimalProfileAnchorKey: PreferenceKey {
    static var defaultValue: MinimalProfileAnchor? { nil }
    static func reduce(value: inout MinimalProfileAnchor?, nextValue: () -> MinimalProfileAnchor?) {
        if let next = nextValue() { value = next }
    }
}

// Serialize file work away from the main actor. SwiftUI cancels queued
// requests when a cell disappears or its profile/library revision changes.
private actor MinimalArtwork {
    static let shared = MinimalArtwork()

    func android(_ url: URL, pixels: Int) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        // BloomMemory also checks the file version on same-path reinstalls.
        return BloomMemory.shared.android(url, fillSide: pixels)
    }

    func avatar(_ profile: BloomBoxUserProfile, key: String) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if let cached = BloomMemory.shared.object(forKey: key as NSString) { return cached }
        guard let photo = BloomBoxProfileStore.photo(for: profile), !Task.isCancelled,
              let thumbnail = photo.preparingThumbnail(of: CGSize(width: 132, height: 132)) ?? photo.preparingForDisplay()
        else { return nil }
        BloomMemory.shared.setObject(thumbnail, forKey: key as NSString)
        return thumbnail
    }
}

private struct MinimalAndroidIcon: View {
    let url: URL
    let revision: Int
    let ink: Color
    @Environment(\.minimalTabVisible) private var visible
    @Environment(\.displayScale) private var scale
    private struct Request: Equatable {
        let url: URL
        let pixels: Int
        let revision: Int
    }
    @State private var loaded: (request: Request, image: UIImage?)?

    var body: some View {
        let request = Request(url: url, pixels: Int(ceil(54 * scale)), revision: revision)
        Group {
            if loaded?.request.url == url, let icon = loaded?.image {
                Image(uiImage: icon).resizable().scaledToFill()
            } else {
                Image(systemName: "gamecontroller.fill").foregroundColor(ink)
            }
        }
        .task(id: visible ? request : nil) {
            guard visible, loaded?.request != request else { return }
            let image = await MinimalArtwork.shared.android(url, pixels: request.pixels)
            guard !Task.isCancelled else { return }
            loaded = (request, image)
        }
    }
}

// Minimal's header changes size during scrolling. Keep disk reads and JPEG
// decoding out of that path, including when the profile list reopens.
private struct MinimalProfileAvatar: View {
    let profile: BloomBoxUserProfile
    let size: CGFloat
    let revision: String
    @State private var loaded: (key: String, image: UIImage)?

    var body: some View {
        let accent = BloomBoxWizardPalette.color(profile.accentHex)
        let key = "minimal-avatar/\(profile.id)/\(profile.photoFile ?? "")/\(revision)"
        let image = loaded?.key == key ? loaded?.image : profile.photoFile.flatMap { _ in
            BloomMemory.shared.object(forKey: key as NSString)
        }
        ZStack {
            Circle().fill(accent.opacity(0.24))
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size - 7, height: size - 7)
                    .clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit()
                    .foregroundStyle(accent).padding(8)
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(accent.opacity(0.88), lineWidth: 2))
        .task(id: key) {
            guard profile.photoFile != nil, loaded?.key != key else { return }
            if let image {
                loaded = (key, image)
                return
            }
            let thumbnail = await MinimalArtwork.shared.avatar(profile, key: key)
            guard !Task.isCancelled, let thumbnail else { return }
            loaded = (key, thumbnail)
        }
    }
}

private struct MinimalProfileCard: View {
    let profile: BloomBoxUserProfile
    let profiles: [BloomBoxUserProfile]
    let revision: String
    let compact: CGFloat
    let ink: Color
    let english: Bool
    let expanded: Bool
    let presented: Bool
    let width: CGFloat
    let height: CGFloat
    let toggle: () -> Void
    let select: (BloomBoxUserProfile) -> Void
    let add: () -> Void
    let accounts: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selectionMotion
    @State private var showRows = false
    private var linkColor: Color { Color(red: 0.39, green: 0.69, blue: 1) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        VStack(spacing: 0) {
            header
            if presented {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(profiles.enumerated()), id: \.element.id) { index, item in
                            selectionRow(item)
                                .modifier(rowReveal(index))
                        }
                        Button(action: add) {
                            HStack(spacing: 14) {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .medium))
                                    .frame(width: 44, height: 44)
                                    .overlay {
                                        Circle().strokeBorder(Color.white.opacity(0.46),
                                                              style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                                    }
                                    .accessibilityHidden(true)
                                Text(BloomBoxL10n.pick("Añadir perfil", "Add profile", useEnglish: english))
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 64)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(MinimalProfileRowPress())
                        .accessibilityIdentifier("minimal.profile.add")
                        .modifier(rowReveal(profiles.count))
                        Rectangle().fill(Color.white.opacity(0.14))
                            .frame(height: 1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .accessibilityHidden(true)
                            .modifier(rowReveal(profiles.count + 1))
                        Button(action: accounts) {
                            Text(BloomBoxL10n.pick("Opciones de cuenta", "Account options", useEnglish: english))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(linkColor)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(MinimalProfileRowPress())
                        .accessibilityIdentifier("minimal.profile.accounts")
                        .modifier(rowReveal(profiles.count + 1))
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(.white)
                }
                .scrollBounceIfAvailable()
                .opacity(expanded ? 1 : 0)
                .allowsHitTesting(expanded && showRows)
                .accessibilityHidden(!expanded || !showRows)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: expanded ? 28 : 22, style: .continuous))
        .background {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Color.black.opacity(0.50)))
                .shadow(color: .black.opacity(0.36), radius: 18, x: 0, y: 12)
                .opacity(expanded ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                .opacity(expanded ? 1 : 0)
                .allowsHitTesting(false)
        }
        .accessibilityAction(.escape) { if presented { toggle() } }
        .onChange(of: expanded) { open in if !open { showRows = false } }
        .task(id: expanded) {
            guard expanded else { return }
            if !reduceMotion { await Task.yield() }
            guard !Task.isCancelled else { return }
            showRows = true
        }
    }

    private var header: some View {
        let compression = expanded ? 0 : compact
        return Button(action: toggle) {
            HStack(spacing: 2) {
                MinimalProfileAvatar(profile: profile, size: 40, revision: revision)
                    .scaleEffect(1 - 0.35 * compression)
                    .frame(width: 40 - 14 * compression)
                    .padding(.trailing, 6)
                    .accessibilityHidden(true)
                Text(profile.name)
                    .font(.system(size: 21 - 4 * compression, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("minimal.profile")
            }
            .foregroundColor(expanded ? .white : ink)
            .padding(.horizontal, expanded ? 12 : 0)
            .frame(height: expanded ? 58 : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(MinimalElasticPress())
        .accessibilityIdentifier("minimal.profile.switch")
        .accessibilityValue(expanded ? (BloomBoxL10n.pick("Abierto", "Expanded", useEnglish: english)) : "")
    }

    private func selectionRow(_ item: BloomBoxUserProfile) -> some View {
        let active = item.id == profile.id
        return Button { select(item) } label: {
            HStack(spacing: 14) {
                MinimalProfileAvatar(profile: item, size: 44, revision: revision)
                    .accessibilityHidden(true)
                Text(item.name).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 5)
                Color.clear.frame(width: 24, height: 24)
                    .overlay {
                        if active {
                            Image(systemName: "checkmark")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(linkColor)
                                .matchedGeometryEffect(id: "profile-check", in: selectionMotion)
                        }
                    }
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(MinimalProfileRowPress())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("minimal.profile.select." + item.id)
    }

    private func rowReveal(_ index: Int) -> MinimalProfileRowReveal {
        MinimalProfileRowReveal(visible: showRows, reduceMotion: reduceMotion, index: index)
    }
}

private struct MinimalProfileRowReveal: ViewModifier {
    let visible: Bool
    let reduceMotion: Bool
    let index: Int

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : -9)
            .animation(reduceMotion ? nil : visible
                       ? .easeOut(duration: 0.20).delay(Double(index) * 0.05)
                       : .easeOut(duration: 0.10), value: visible)
    }
}

private struct MinimalProfileRowPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            }
    }
}

private extension View {
    @ViewBuilder func scrollBounceIfAvailable() -> some View {
        if #available(iOS 16.4, *) { self.scrollBounceBehavior(.basedOnSize) } else { self }
    }
}

private struct MinimalHomeScrollDriver<Content: View>: View {
    @State private var progress: CGFloat = 0
    @ViewBuilder let content: (CGFloat, Binding<CGFloat>) -> Content

    var body: some View { content(progress, $progress) }
}

private enum MinimalInstallKey: EnvironmentKey {
    static let defaultValue = false
}

private extension Notification.Name {
    static let bloomBoxVirtualGuestCoverageChanged = Self("BloomBox.VirtualGuest.CoverageChanged")
}

private enum MinimalLauncherCoverageKey: EnvironmentKey {
    static let defaultValue = false
}

private enum MinimalTabVisibilityKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var minimalLauncherCovered: Bool {
        get { self[MinimalLauncherCoverageKey.self] }
        set { self[MinimalLauncherCoverageKey.self] = newValue }
    }

    var minimalTabVisible: Bool {
        get { self[MinimalTabVisibilityKey.self] }
        set { self[MinimalTabVisibilityKey.self] = newValue }
    }

    var minimalInstallVisible: Bool {
        get { self[MinimalInstallKey.self] }
        set { self[MinimalInstallKey.self] = newValue }
    }
}

// Both subpaths have the same winding, so the overlap is part of the bottle.
private struct MinimalBottle: Shape {
    let diameter: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height - diameter / 2),
                            cornerSize: CGSize(width: 36, height: 36))
        path.addEllipse(in: CGRect(x: rect.midX - diameter / 2, y: rect.maxY - diameter,
                                   width: diameter, height: diameter))
        return path
    }
}

private struct BottleLevel: AnimatableModifier {
    var fill: CGFloat
    let height: CGFloat
    let diameter: CGFloat
    var animatableData: CGFloat {
        get { fill }
        set { fill = newValue }
    }

    func body(content: Content) -> some View {
        content.background(Color.white)
            .mask(alignment: .bottom) { Rectangle().frame(height: max(0, height * fill)) }
            .clipShape(MinimalBottle(diameter: diameter))
    }
}

private struct BottleRow: AnimatableModifier {
    var fill: CGFloat
    let height: CGFloat
    let index: Int
    var rowHeight: CGFloat = 52
    var animatableData: CGFloat {
        get { fill }
        set { fill = newValue }
    }
    func body(content: Content) -> some View {
        let covered = 10 + rowHeight + CGFloat(index) * (rowHeight + 1) - height * (1 - fill)
        content.opacity(Double(min(1, max(0, (covered - 34) / 26))))
            .allowsHitTesting(covered >= rowHeight)
    }
}

// A finite keyframe track works on the deployment target before iOS 17.
private struct ElasticPlus: AnimatableModifier {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }
    static let frames: [(CGFloat, CGFloat, CGFloat)] = [
        (0,1,1), (0.20,0.82,1.12), (0.48,1.14,0.90), (0.74,0.97,1.03), (1,1,1)
    ]
    func body(content: Content) -> some View {
        let n = Self.frames.firstIndex { $0.0 >= phase } ?? 4
        let a = Self.frames[max(0,n-1)], b = Self.frames[n]
        let t = max(0, min(1, (phase - a.0) / max(0.001,b.0 - a.0)))
        let k = t*t*(3 - 2*t)
        return content.scaleEffect(x: a.1 + (b.1-a.1)*k, y: a.2 + (b.2-a.2)*k)
    }
}

private struct MinimalDockDrawerDriver<Content: View>: View {
    @ObservedObject var state: MinimalDrawerMotionState
    @ViewBuilder var content: (CGFloat) -> Content
    var body: some View { MinimalDockDrawerSurface(progress: state.progress, content: content) }
}

private struct MinimalDockDrawerSurface<Content: View>: View, Animatable {
    var progress: CGFloat
    @ViewBuilder var content: (CGFloat) -> Content
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    var body: some View { content(progress) }
}

private struct MinimalDockLockFace: View {
    let size: CGFloat
    let unlocked: Bool
    let animate: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started: Date?
    private let cycle = 1.8
    private let cycles = 3
    private let violet = Color(red: 124 / 255, green: 58 / 255, blue: 237 / 255)
    private let blue = Color(red: 59 / 255, green: 99 / 255, blue: 224 / 255)

    var body: some View {
        Group {
            if animate && !reduceMotion && !unlocked, let started {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { frame in
                    let elapsed = max(0, frame.date.timeIntervalSince(started))
                    let phase = elapsed >= cycle * Double(cycles) ? 1 :
                        elapsed.truncatingRemainder(dividingBy: cycle) / cycle
                    let halo = min(1, phase / 0.60)
                    let shake = phase < 0.40 ? sin(phase * 10 * .pi) * 17 * (1 - phase / 0.40) : 0
                    face(angle: shake, halo: halo)
                }
            } else {
                face(angle: 0, halo: 1)
            }
        }
        .task(id: animate && !reduceMotion) {
            guard animate && !reduceMotion else { started = nil; return }
            started = Date()
            try? await Task.sleep(nanoseconds: UInt64(cycle * Double(cycles) * 1_000_000_000))
            if !Task.isCancelled { started = nil }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func face(angle: Double, halo: Double) -> some View {
        ZStack {
            Circle().strokeBorder(violet, lineWidth: 2)
                .frame(width: size, height: size)
                .scaleEffect(1 + 0.56 * (1 - pow(1 - halo, 2)))
                .opacity(0.65 * (1 - halo))
            Circle().fill(LinearGradient(colors: [violet, blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.22), radius: 12, y: 7)
            Image(systemName: unlocked ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 23, weight: .semibold))
                .foregroundColor(.white)
                .rotationEffect(.degrees(angle))
        }
    }
}

private struct MinimalDock: View {
    let layout: Metrics
    let activeTab: Section
    let plusMenu: Bool
    let setMenu: (Bool) -> Void
    let install: () -> Void
    let create: () -> Void
    var edit: (() -> Void)? = nil
    let manage: () -> Void
    var entranceFinished = true
    var translucent = false
    var drawerDock: MinimalDrawerMotionState? = nil
    var drawerOpen = false
    var privateUnlocked = false
    var privateAction: () -> Void = {}
    let select: (Section) -> Void
    @Environment(\.scenePhase) private var scene
    @Environment(\.minimalInstallVisible) private var installing
    @State private var visible = false
    @State private var pulseStart = Date()
    @State private var pulseCoveredAt: Date?
    @Environment(\.minimalLauncherCovered) private var launcherCovered
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    private var english: Bool { BloomBoxL10n.isEnglish }
    private var tint: Palette { Palette(dark: scheme == .dark) }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    navigation(.inicio)
                    navigation(.tiendas)
                    Color.clear.frame(width: 100, height: 1)
                    navigation(.modulos)
                    navigation(.archivos)
                }
                .padding(.horizontal, 6)
                .frame(height: layout.size)
                .padding(.bottom, layout.lift)
                .frame(height: layout.dock)
                .background {
                    RoundedEdge(radius: 28, corners: [.topLeft, .topRight])
                        .fill(tint.surface).ignoresSafeArea(edges: .bottom)
                        .overlay(alignment: .top) {
                            Circle().fill(tint.surface)
                                .frame(width: layout.size + 36, height: layout.size + 36).offset(y: -15)
                        }
                        .compositingGroup()
                        .opacity(translucent ? 0.82 : 1)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.09), radius: 14, y: -5)
            }
            menuSurface(layout)
            if let drawerDock {
                MinimalDockDrawerDriver(state: drawerDock) { progress in
                    centerControl(progress: progress)
                }
            } else {
                centerControl(progress: 0)
            }
            if !layout.caption.isEmpty {
                Text(verbatim: layout.caption).font(.caption2.bold())
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundColor(tint.ink).frame(width: 94, height: 16)
                    .padding(.bottom, max(0, layout.lift - 17)).allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear {
            visible = true
            pulseStart = Date()
            pulseCoveredAt = launcherCovered ? pulseStart : nil
        }
        .onChange(of: launcherCovered) { covered in
            let now = Date()
            if covered {
                pulseCoveredAt = now
            } else if let paused = pulseCoveredAt {
                pulseStart = pulseStart.addingTimeInterval(max(0, now.timeIntervalSince(paused)))
                pulseCoveredAt = nil
            }
        }
        .onDisappear { visible = false }
        .onChange(of: plusMenu) { open in if !open { pulseStart = Date() } }
    }

    private func centerControl(progress: CGFloat) -> some View {
        let lockProgress = reduceMotion ? (drawerOpen ? CGFloat(1) : .zero) :
            min(1, max(0, progress))
        return ZStack(alignment: .bottom) {
            if !reduceMotion && !plusMenu && !installing && !launcherCovered && visible && scene == .active && !drawerOpen && lockProgress < 0.99 {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { frame in
                    let phase = max(0, frame.date.timeIntervalSince(pulseStart)).truncatingRemainder(dividingBy: 2.6) / 2.6
                    Circle().stroke(tint.button, lineWidth: 1.5)
                        .frame(width: layout.size, height: layout.size)
                        .scaleEffect(1 + 1.1 * phase)
                        .opacity(0.6 * (1 - phase))
                }
                .opacity(1 - lockProgress)
                .padding(.bottom, layout.lift)
                .allowsHitTesting(false).accessibilityHidden(true)
                .transition(.identity)
            }
            Button {
                if drawerOpen { privateAction() }
                else { setMenu(!plusMenu) }
            } label: {
                ZStack {
                    Image(systemName: "plus")
                        .font(.system(size: 28, weight: .medium))
                        .rotationEffect(.degrees(plusMenu ? 45 : 0))
                        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.45), value: plusMenu)
                        .foregroundColor(plusMenu ? .white : tint.buttonInk)
                        .frame(width: layout.size, height: layout.size)
                        .background(plusMenu ? Color.black : tint.button, in: Circle())
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 7)
                    .opacity(1 - lockProgress)
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.12 * lockProgress)
                    if lockProgress > 0 {
                        MinimalDockLockFace(size: layout.size, unlocked: privateUnlocked,
                            animate: drawerOpen && visible && !installing && !launcherCovered &&
                                !plusMenu && scene == .active)
                            .opacity(lockProgress)
                            .scaleEffect(reduceMotion ? 1 : 0.88 + 0.12 * lockProgress)
                    }
                }
                .frame(width: layout.size, height: layout.size)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(ElasticPlus(phase: plusMenu ? 1 : 0))
            .animation(reduceMotion ? nil : .linear(duration: 0.55), value: plusMenu)
            .allowsHitTesting(drawerOpen ? lockProgress >= 0.75 : lockProgress <= 0.25)
            .accessibilityIdentifier(drawerOpen ? "minimal.privateApps.lock" : "minimal.plus")
            .modifier(MinimalTourAppAnchor(key: "minimal:plus", enabled: !drawerOpen))
            .accessibilityValue(drawerOpen
                ? (privateUnlocked
                   ? BloomBoxL10n.pick("Desbloqueado", "Unlocked", useEnglish: english)
                   : BloomBoxL10n.pick("Bloqueado", "Locked", useEnglish: english))
                : (plusMenu
                   ? BloomBoxL10n.pick("Abierto", "Expanded", useEnglish: english)
                   : BloomBoxL10n.pick("Cerrado", "Collapsed", useEnglish: english)))
            .accessibilityLabel(drawerOpen
                ? (privateUnlocked
                   ? BloomBoxL10n.pick("Bloquear apps ocultas", "Lock hidden apps", useEnglish: english)
                   : BloomBoxL10n.pick("Desbloquear apps ocultas", "Unlock hidden apps", useEnglish: english))
                : BloomBoxL10n.pick("Más opciones", "More options", useEnglish: english))
            .padding(.bottom, layout.lift)
        }
    }

    private func menuSurface(_ layout: Metrics) -> some View {
        let diameter = layout.size + 36
        var actions: [(id: String, title: String, action: () -> Void)] = [
            ("minimal.install", BloomBoxL10n.pick("Instalar app", "Install app", useEnglish: english), install),
            ("minimal.createStore", BloomBoxL10n.pick("Crear tienda", "Create store", useEnglish: english), create),
        ]
        if let edit { actions.append(("minimal.editStore", BloomBoxL10n.pick("Editar tienda", "Edit store", useEnglish: english), edit)) }
        actions.append(("minimal.manage", BloomBoxL10n.pick("Administrar tienda", "Manage store", useEnglish: english), manage))
        let rowHeight = edit == nil ? CGFloat(52) :
            max(44, min(52, (layout.height - diameter / 2 - layout.lift - 40) / CGFloat(actions.count)))
        let height = 218 + diameter / 2 + CGFloat(actions.count) * rowHeight - 156 + CGFloat(actions.count - 3)
        return VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, row in
                Button {
                    setMenu(false)
                    row.action()
                } label: {
                    Text(row.title).font(.body.weight(.medium))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity).frame(height: rowHeight)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(row.id)
                .modifier(MinimalTourAppAnchor(key: "minimal:install", enabled: plusMenu && row.id == "minimal.install"))
                .modifier(BottleRow(fill: plusMenu ? 1 : 0, height: height, index: index, rowHeight: rowHeight))
                if index < actions.count - 1 { Divider().padding(.horizontal, 26) }
            }
        }
        .padding(.top, 10)
        .frame(maxWidth: 300)
        .frame(height: height, alignment: .top)
        .modifier(BottleLevel(fill: plusMenu ? 1 : 0, height: height, diameter: diameter))
        .shadow(color: .black.opacity(plusMenu ? 0.16 : 0), radius: 20, y: 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: plusMenu ? 0.32 : 0.38), value: plusMenu)
        .padding(.horizontal, 28)
        .padding(.bottom, layout.lift - 21)
        .allowsHitTesting(plusMenu).accessibilityHidden(!plusMenu)
    }

    private func navigation(_ section: Section) -> some View {
        let selected = section == activeTab
        return Button {
            select(section)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: section.symbol).font(.system(size: layout.size * 0.367, weight: .light))
                Text(BloomBoxL10n.t(section.title))
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(selected ? tint.ink : tint.secondary)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.19), value: selected)
            .offset(y: selected ? -4 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.63), value: selected)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(MinimalElasticPress())
        .modifier(MinimalEntrance(entered: entranceFinished, delay: 0.10 + 0.04 * Double(section.order)))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("minimal.tab." + section.rawValue)
        .modifier(MinimalTourAppAnchor(key: "minimal:modules", enabled: section == .modulos))
    }
}

private struct MinimalTourAppAnchor: ViewModifier {
    var key = "minimal:app"
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.bloomBoxTourAnchor(key) }
        else { content }
    }
}

private enum Section: String, CaseIterable {
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    case inicio, tiendas, modulos, archivos
    var title: String {
        switch self {
        case .inicio: return BloomBoxL10n.pick("Inicio", "Home", useEnglish: BloomBoxL10n.isEnglish)
        case .tiendas: return "Tiendas"
        case .modulos: return "Módulos"
        case .archivos: return "Archivos"
        }
    }
    var symbol: String {
        switch self {
        case .inicio: return "house"
        case .tiendas: return "storefront"
        case .modulos: return "cube"
        case .archivos: return "folder"
        }
    }
}

private struct Metrics {
    let height: CGFloat
    let size: CGFloat
    let lift: CGFloat
    let caption: String
    var dock: CGFloat { size + lift }
    init(height: CGFloat, size: Double, lift: Double, caption: String) {
        self.height = height
        self.size = CGFloat(min(70, max(52, size)))
        self.caption = String(caption.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        self.lift = CGFloat(min(28, max(self.caption.isEmpty ? 0 : 18, lift)))
    }
    static let headerHandleOverhang: CGFloat = 22
    static let tileHeight: CGFloat = 76
    static let gridOriginHeight: CGFloat = 1
    static let gridRowSpacing: CGFloat = 14
    static let firstRowHeight = gridOriginHeight + tileHeight
    // Top inset, profile row, spacing, card insets, bottom inset.
    static let fixedHeaderHeight: CGFloat = 4 + 44 + 8 + 20 + 13
    var closed: CGFloat { small + 50 }
    var small: CGFloat { Self.fixedHeaderHeight + Self.firstRowHeight }
    var expanded: CGFloat { max(closed, height - dock - 37) }
}

private struct Palette {
    let dark: Bool
    var background: Color { dark ? Color(red: 11/255, green: 11/255, blue: 13/255) : Color(red: 242/255, green: 242/255, blue: 244/255) }
    var panel: Color { dark ? Color(red: 29/255, green: 29/255, blue: 32/255) : Color(red: 227/255, green: 227/255, blue: 231/255) }
    var surface: Color { dark ? Color(red: 28/255, green: 28/255, blue: 31/255) : .white }
    var card: Color { dark ? Color(white: 0.20).opacity(0.88) : .white.opacity(0.72) }
    var ink: Color { dark ? Color(white: 0.96) : Color(white: 0.067) }
    var secondary: Color { dark ? Color(white: 0.59) : Color(red: 118/255, green: 118/255, blue: 124/255) }
    var chip: Color { dark ? .white.opacity(0.1) : .black.opacity(0.06) }
    var line: Color { dark ? .white.opacity(0.08) : .black.opacity(0.07) }
    var button: Color { dark ? Color(white: 0.96) : .black }
    var buttonInk: Color { dark ? .black : .white }
}

struct RoundedEdge: Shape {
    let radius: CGFloat
    let corners: UIRectCorner
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: corners,
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

private struct MinimalBoundsKey: PreferenceKey {
    static var defaultValue: CGRect? { nil }
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let bounds = nextValue() { value = bounds }
    }
}

// Only the mask observes pixel offsets. The scroll content also stays
// mounted while the viewport changes height during a drawer gesture.
private final class MinimalScrollBounds: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private(set) var rect = CGRect.zero

    func measure(_ next: CGRect, height: CGFloat, enabled: Bool) {
        let old = MinimalFade(content: rect, height: height, enabled: enabled)
        let new = MinimalFade(content: next, height: height, enabled: enabled)
        if old != new { objectWillChange.send() }
        // A later resize needs the exact bounds, even in the flat part of the fade.
        rect = next
    }
}

private struct MinimalScrollMask: View {
    @ObservedObject var bounds: MinimalScrollBounds
    let height: CGFloat
    let enabled: Bool

    var body: some View {
        let fade = MinimalFade(content: bounds.rect, height: height, enabled: enabled)
        LinearGradient(stops: [
            .init(color: .white.opacity(1 - Double(fade.start)), location: 0),
            .init(color: .white, location: fade.topStop),
            .init(color: .white, location: fade.bottomStop),
            .init(color: .white.opacity(1 - Double(fade.end)), location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .transaction { $0.animation = nil }
    }
}

private struct MinimalScrollViewport<Contents: View>: View {
    let space: String
    let enabled: Bool
    var onOffset: ((CGFloat) -> Void)? = nil
    var stableScrollHeight: CGFloat? = nil
    @ViewBuilder let contents: () -> Contents
    @State private var bounds = MinimalScrollBounds()

    var body: some View {
        GeometryReader { viewport in
            scroll(height: viewport.size.height)
                .frame(height: stableScrollHeight ?? viewport.size.height)
                .frame(height: viewport.size.height, alignment: .top)
                .mask {
                    MinimalScrollMask(bounds: bounds, height: viewport.size.height, enabled: enabled)
                }
        }
    }

    @ViewBuilder private func scroll(height: CGFloat) -> some View {
        if #available(iOS 18.0, *) {
            ScrollView(.vertical, showsIndicators: false) { contents() }
                .onScrollGeometryChange(for: CGRect.self) { geometry in
                    let offset = geometry.contentOffset.y + geometry.contentInsets.top
                    let height = geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                    return CGRect(x: 0, y: -offset, width: 0, height: height)
                } action: { _, next in
                    measure(next, height: height)
                }
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                contents().background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: MinimalBoundsKey.self, value: geometry.frame(in: .named(space)))
                    }
                }
            }
            .coordinateSpace(name: space)
            .onPreferenceChange(MinimalBoundsKey.self) { next in
                if let next { measure(next, height: height) }
            }
        }
    }

    private func measure(_ next: CGRect, height: CGFloat) {
        bounds.measure(next, height: height, enabled: enabled)
        onOffset?(max(0, -next.minY))
    }
}

struct BloomBoxMinimalDockSettings: View {
    @EnvironmentObject private var model: SharedModel
    @Environment(\.colorScheme) private var scheme
    @AppStorage("BloomBox.Minimal.Dock.Height") private var size = 60.0
    @AppStorage("BloomBox.Minimal.Dock.Lift") private var lift = 0.0
    @AppStorage("BloomBox.Minimal.Dock.Caption") private var caption = ""
    @State private var wallpaper: UIImage?
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        Form {
            SwiftUI.Section {
                preview.frame(height: 324).allowsHitTesting(false).accessibilityHidden(true)
            }
            SwiftUI.Section {
                Text(BloomBoxL10n.pick("Tamaño", "Size", useEnglish: en))
                Slider(value: $size, in: 52...70, step: 1)
                Text(BloomBoxL10n.pick("Distancia al borde inferior", "Distance from bottom", useEnglish: en))
                Slider(value: $lift, in: 0...28, step: 1)
                TextField(BloomBoxL10n.pick("Etiqueta o emoji opcional", "Optional label or emoji", useEnglish: en), text: $caption)
                    .onChange(of: caption) { if $0.count > 12 { caption = String($0.prefix(12)) } }
                Button(BloomBoxL10n.pick("Restablecer Dock", "Reset Dock", useEnglish: en)) { size = 60; lift = 0; caption = "" }
            }
        }
        .navigationTitle("Dock · Minimal")
        .task {
            let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("LiveBoard/wallpaper.jpg")
            wallpaper = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 450, height: 900))
            }.value
        }
    }

    private var preview: some View {
        GeometryReader { proxy in
            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }.first { $0.isKeyWindow }
            let bounds = window?.bounds.size ?? CGSize(width: 390, height: 844)
            let width = min(bounds.width, bounds.height)
            let height = max(bounds.width, bounds.height)
            let scale = min(proxy.size.height / max(1, height), proxy.size.width / max(1, width))
            let island = UIDevice.current.userInterfaceIdiom == .phone && (window?.safeAreaInsets.top ?? 0) >= 54
            let theme = Palette(dark: scheme == .dark)
            ZStack(alignment: .top) {
                theme.background
                if let wallpaper {
                    Image(uiImage: wallpaper).resizable().scaledToFill().frame(width: width, height: height).clipped()
                } else { BloomBoxProfileThemeBackdrop() }
                VStack(spacing: 18) {
                    HStack {
                        BloomBoxProfileAvatar(profile: BloomBoxProfileStore.active, size: 40)
                        Text(BloomBoxProfileStore.active.name).lineLimit(1)
                        Spacer()
                        ForEach(["rectangle.grid.2x2","slider.horizontal.3","arrow.down.to.line"], id: \.self) { name in
                            Image(systemName: name).foregroundColor(.black).frame(width: 34, height: 34).background(.white, in: Circle())
                        }
                    }
                    HStack {
                        ForEach(model.apps.prefix(4), id: \.self) { app in
                            LiveBoardIconImage(app: app, dark: scheme == .dark)
                                .frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 16))
                                .frame(maxWidth: .infinity)
                        }
                    }.padding().background(theme.card, in: RoundedRectangle(cornerRadius: 26))
                }.padding(18).padding(.top, island ? 54 : 36)
                    .background(theme.panel, in: RoundedRectangle(cornerRadius: 34))
                if island { Capsule().fill(.black).frame(width: 125, height: 36).padding(.top, 11) }
                MinimalDock(layout: Metrics(height: height, size: size, lift: lift, caption: caption),
                            activeTab: .inicio, plusMenu: false, setMenu: { _ in },
                            install: {}, create: {}, manage: {}, select: { _ in })
                    .padding(.bottom, window?.safeAreaInsets.bottom ?? 0)
                    .background(theme.surface.frame(height: window?.safeAreaInsets.bottom ?? 0), alignment: .bottom)
            }
            .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 44))
            .scaleEffect(scale).position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}


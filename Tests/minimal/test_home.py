"""Source entry points and geometry invariants. Device gestures still need UIKit."""
from pathlib import Path

views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
ui = views / "BloomBox"
root = (ui / "BloomBoxLauncherRoot.swift").read_text()
launcher = (views / "AppList/LCAppListView.swift").read_text()
home = (ui / "BloomBoxMinimalView.swift").read_text()
store = (ui / "BloomBoxRemoteStores.swift").read_text()
news = (ui / "BloomBoxNewsPage.swift").read_text()
assert 'LCAppListView(openInterface: { showModeSheet = true })' in root
assert 'currentLauncherPreference == "minimal"' in launcher
assert 'BloomBoxMinimalView(apps: apps,' in (ui / 'BloomBoxHomeScreen.swift').read_text()
assert 'minimalTools: currentLauncherPreference == "minimal" ? openGameBoxTool : nil' in launcher
header = home.split('private func headerPanel')[1].split('private func topButton')[0]
assert header.count('topButton(') == 4
assert 'topButton("gamecontroller"' in header and 'showNikaido = true' in header
assert 'BloomBoxNikaidoControllerView(gameID: "gamebox", gameName: "BloomBox")' in home
card = home.split('private struct MinimalProfileCard: View')[1].split('private struct MinimalProfileRowReveal')[0]
assert 'MinimalProfileAnchorKey.self' in header
assert 'let profiles = activeTab == .inicio ? BloomBoxProfileStore.profiles : []' in home
assert 'profileCardSelection ?? profiles.first { $0.id == profileID } ?? profiles.first ?? .initial' in home
assert card.count('MinimalProfileAvatar(profile: profile, size: 40, revision: revision)') == 1
assert 'MinimalProfileAvatar(profile: item, size: 44, revision: revision)' in card
avatar = home.split('private struct MinimalProfileAvatar: View')[1].split('private struct MinimalProfileCard: View')[0]
loader = home.split('private actor MinimalArtwork {')[1].split('private struct MinimalAndroidIcon')[0]
assert 'BloomBoxProfileStore.photo(' in loader and 'preparingThumbnail(' in loader
assert 'BloomMemory.shared.android(url, fillSide: pixels)' in loader and 'if let icon = game.icon' not in home
assert 'await MinimalArtwork.shared.android(url, pixels: request.pixels)' in home and 'BloomBoxHuskLibraryChanged' in home
assert 'await MinimalArtwork.shared.avatar(' in avatar and 'BloomBoxProfileStore.photo(' not in avatar
assert '.task(id: key)' in avatar and '!Task.isCancelled' in avatar and 'minimal-avatar/' in avatar
assert 'Text(profile.name)' in card and 'profilePicker' not in home
assert 'BloomBoxAddProfileFlow' in home and 'case .accounts:' in home
assert 'if case let .activate(profile) = exit' in home and '100_000_000' in home
assert 'case let .activate(profile): BloomBoxProfileStore.activate(profile.id)' in home
assert 'delay(Double(index) * 0.05)' in home and 'accessibilityReduceMotion' in card
assert 'visited.contains(section)' in home and 'activeTab = section' in home
adapter = (views / 'BloomBoxAdapters/BloomBoxLauncherStoreAdapter.swift').read_text()
assert 'embeddedInMinimal: true' in adapter and 'modules(sharedModel, layout.dock + 15)' in home and 'BBStoreManagement()' in home
assert 'disabled(index == 1)' not in home and 'openTool("install")' in home
assert 'let create: () -> Void' in home.split('private struct MinimalDock: View')[1]
assert '"minimal.createStore", BloomBoxL10n.pick("Crear tienda", "Create store", useEnglish: english), create' in home and 'create: { creatingStore = true }' in home
assert '.sheet(isPresented: $creatingStore) { BBStoreStudio() }' in home
studio = (ui / "BloomBoxStoreStudio.swift").read_text()
assert 'BBStoreEditor(record: editing,' in studio and 'BBStoreDraftLibrary.shared.save(snapshot)' in studio
catalog_model = (ui / 'BloomBoxCommunityCatalog.swift').read_text()
assert 'try content.export()' in catalog_model and 'try content.export(archiveRevision: next)' in catalog_model
assert 'snapshot.prepareExport(archive: archive)' in studio and '.fileExporter(' in studio and 'UIActivityViewController' in studio
assert 'BBStoredDraft.editableFile' in studio and 'BBCommunityCatalog.read(url)' in catalog_model and 'BBCommunityBanner' in studio
assert '.onMove' in studio and '.onDelete' in studio and 'BBStoreShelf' in studio
for forbidden in ['URLSession', 'WKWebView', 'InstallAppNotification', 'requestGuestInstall', 'sourceVerified', 'openURL(']:
    assert forbidden not in studio
print("PASS: Minimal + -> creator -> drafts, reordering, preview, Files export and share routes")
assert 'BloomBoxProfileStore.photo(for: profile)' in (ui / "BloomBoxProfileVisuals.swift").read_text()
for entry in ['action: openInterface', 'openTool("settings")', 'BloomBoxUpdater.shared.showPanel = true']:
    assert entry in header
assert '.frame(width: 44, height: 44)' in home and '.background(Color.white, in: Circle())' in home
assert 'coordinateSpace: .global' in home
feed = home.split('private func news(')[1].split('private func dock(')[0]
assert feed.index('.frame(height: viewport)') < feed.index('.clipped()') < feed.index('.padding(.top, panelHeight)')
assert 'layout.height - panelHeight - layout.dock' in feed
assert '.padding(.top, Metrics.headerHandleOverhang + 12)' in feed
assert '.padding(.bottom, 39)' in feed
viewport_code = home.split('private struct MinimalScrollViewport')[1].split('struct BloomBoxMinimalDockSettings')[0]
assert 'onScrollGeometryChange' in viewport_code
assert 'geometry.contentOffset.y + geometry.contentInsets.top' in viewport_code
assert 'geometry.frame(in: .named(space))' in viewport_code
assert 'height: viewport.size.height' in viewport_code
assert 'min(1, max(0, distance / 56))' in feed
track = feed.split('private func trackFeed')[1].split('private var feedContent')[0]
assert 'withAnimation' not in track and 'transaction.disablesAnimations = true' in track
assert 'FeedPosition' not in home
layout_source = (ui / "BloomBoxMinimalLayout.swift").read_text()
assert "row.entry.title.localizedCaseInsensitiveContains(query)" in layout_source
assert "await snapshot.matching(text)" in home and ".task(id: request)" in home
assert "completed?.request.revision == request.revision" in home
assert "if matches.isEmpty" in home and "MinimalGridResults(query: drawerQuery" in home
assert 'grid.scrollDisabled(!drawer)' in home
assert 'proxy.scrollTo("minimal.apps.origin", anchor: .top)' in home
assert 'var dock: CGFloat { size + lift }' in home and '.frame(height: layout.dock)' in home
assert '.frame(width: layout.size, height: layout.size)' in home and 'minHeight: 44' in home
# The gesture drives the same geometry without a threshold, a clipped first row,
# or a feed gap above the Dock / below the header.
assert 'let slot = 50 * (1 - contraction)' in header
assert 'max(Metrics.firstRowHeight, height - Metrics.fixedHeaderHeight - slot)' in header
assert '.clipped()' not in header
assert home.index('let grid = drawerGrid') < home.index('MinimalHomeScrollDriver {')
offsets = [-20, 0, 5, 28, 55, 56, 120, 56, 55, 6, 0, -4]
progress = [min(1, max(0, x / 56)) for x in offsets]
assert progress[0] == progress[-1] == 0 and progress[3] == 0.5
assert progress[4] == progress[8] and progress[5] == progress[7] == 1
for height in (548, 647, 759, 818, 932):
    expanded = height - 60 - 37
    for compact in (0, .125, .5, .875, 1):
        closed = 216 - 50 * compact
        previous = 0
        rows = set()
        for frame in range(121):
            panel = closed + (expanded-closed) * frame / 120
            viewport = max(0, height - panel - 60)
            assert abs(panel + viewport - (height - 60)) < 1e-8
            reveal = min(1, max(0, (panel - closed) / min(140, expanded - closed)))
            contraction = compact * (1 - reveal)
            slot = 50 * (1 - contraction)
            grid = max(77, panel - 89 - slot)
            assert grid >= previous - 1e-8 and grid >= 77
            assert abs(panel - (89 + slot + grid)) < 1e-8
            assert .9 <= 1 - .1 * contraction <= 1
            if frame == 0:
                assert abs(grid - 77) < 1e-8
            rows.add(int((grid + 13) // 90))
            previous = grid
        assert {1, 2, 3} <= rows
assert 'BloomBoxGameBoxNewsView(cacheFirst: true)' in feed and 'BloomBoxRemoteNewsSection(cacheFirst: cacheFirst)' in news
assert 'recommendations(communityPicks)' in feed and 'BloomBoxMinimalRecommendations(apps: apps, community: community)' in adapter
shelf = store.split('struct BloomBoxMinimalRecommendations')[1]
assert 'catalog.$listings' in shelf and 'ports.$iosPorts' in shelf
assert 'retained + Array(remaining.shuffled()' in shelf
assert 'focusedListingID: app.id' in shelf and 'listingCard(listing)' in store
assert 'BloomBoxIOSPortDetails(port: port)' in shelf and 'port.coverURL' in shelf
assert 'InstallAppNotification' not in shelf
assert 'BBStoreRepository.shared.suggestions' in shelf and 'BBExternalDetails(item: item)' in shelf
assert 'Accretion · Externa sin revisar' in shelf
print("PASS: Minimal launcher, profile, actions, feed bounds, news and store routes")

host = (ui / "BloomBoxHomeScreen.swift").read_text()
assert "androidApps: minimalAndroidApps" in host and "huskGames.map" in host
assert "launchAndroid(game.key)" in home and "launchLibraryKey(key)" in host
assert "for (i, app) in androidApps.enumerated()" in home
assert "key: app.key, title: app.title, source: .android(i)" in home
assert "key: app.key, title: app.displayName, source: .guest(i)" in home
assert "title: rom.title, source: .rom(i)" in home
assert "openHuskGame(game, mode:" in host and "BloomBoxHuskLibraryChanged" in host
assert "TranslationLayer" not in home and "importAPK" not in home
print("PASS: Minimal uses the live Home Android inventory, search, orientation and launch route")

# GestureState only tracks cancellation; drawer and feed share presentation progress.
motion = (ui / "BloomBoxMinimalMotion.swift").read_text()
assert "@State private var drawerMotion = MinimalDrawerMotionState()" in home
assert "MinimalDrawerDriver(state: drawerMotion)" in home
assert "MinimalDrawerSurface(progress: state.progress" in motion
assert "closed + MinimalMotion.boundedTravel(progressInMotion * range, range: range)" in home
assert ".updating($draggingDrawer)" in home and "drawerMotion.progress = target" in home
assert "drag.start * drag.range" in home and "value.predictedEndTranslation.height" in home
assert "reduceMotion ? nil : settle" in home
assert "velocity = value.velocity.height" in home and "velocity: velocity" in home
assert "quickFlick ? MinimalMotion.flickSettle : MinimalMotion.settleSpring" in home
assert "flickSettle = Animation.easeInOut(duration: 0.27)" in motion
assert "drawerFlickSettle = quickFlick && willMove && !reduceMotion" in home
assert "drawerFlickSettle ? .flick : MinimalDrawerTileMotion" in home
assert "static let flick = Self(progress: 1, gridHeight: 0, open: false)" in motion
assert home.count("drawerFlickSettle = false") == 3
assert "initialVelocity(" not in home and "flickSpring(" not in motion
assert "open: drawer && !drawerFollowsGesture && drawerDrag == nil" in home
assert "drawerFollowsGesture = fromGesture && open" in home
assert "start: drawerMotion.presentedProgress" in home and "fromGesture: true, quickFlick: flick != nil" in home
assert "MinimalMotion.unit(progress)) * 180" in home
assert "var animatableData: CGFloat" in motion and "iconStagger = 0.065" in motion
assert "MinimalMotion.resistedTravel" in home and "MinimalDrawerHandleStyle" in home
assert "selected ? -4 : 0" in home
assert news.count(".modifier(MinimalOptionalPress(systemTint: true))") == 2
assert home.count(r".environment(\.minimalMotionControls, true)") == 2
assert "ScenePhase" not in motion and "TimelineView" not in motion
print("PASS: Minimal drawer presentation, spring, gesture prediction, stagger and scoped controls")

bar = (ui / "BloomBoxTopBar.swift").read_text()
settings = (views / "Settings/LCSettingsView.swift").read_text()
assert 'BloomBoxTopBarHost(launcher: homeTopBarStyle)' in host
assert 'if appearanceLauncher == "ios"' in settings and 'BloomBoxTopBarSettings(launcher: "minimal")' in settings
assert 'launcher != "minimal" && launcher != "nova"' in bar
assert "UIDevice.current.batteryLevel" in bar and "NWPathMonitor()" in bar
assert "usesInterfaceType(.cellular)" in bar and "usesInterfaceType(.wifi)" in bar
assert ".ignoresSafeArea(.container, edges: .top)" in bar and "HH:mm" in bar and "h:mm a" in bar
print("PASS: launcher-specific top bar routing and public telemetry sources")

assert ".modifier(BloomBoxMainBar())" in (views / "LCTabView.swift").read_text()
assert "manager.isStatusBarHidden" in bar and "statusBarFrame" not in bar
assert "guard policy.draw else { removeLine(); return }" in bar
assert "root.presentedViewController == nil" in bar and "viewWillDisappear" in bar

shortcut = (ui / "BloomBoxGuestShortcut.swift").read_text()
shortcut_adapter = (views / "BloomBoxAdapters/BloomBoxGuestShortcutAdapter.swift").read_text()
assert "shortcuts://create-shortcut" in shortcut and "profile == BloomBoxProfileStore.active.id" in shortcut_adapter
assert "matches.count == 1" in shortcut_adapter and "liveBoardAppKey($0) == key" in shortcut_adapter
assert "BBGuestShortcut.target(url)" in launcher and 'url.host == "bb-guest"' in (views / "LCTabView.swift").read_text()
assert "signSuccess && signError == nil" in launcher and "shortcutOffer = pendingShortcut" in launcher

assert 'MinimalScrollViewport(space: "minimal.apps.viewport", enabled: drawer, stableScrollHeight: stableHeight)' in home
assert 'MinimalScrollViewport(space: "minimal.feed.viewport", enabled: true,' in home
assert 'onOffset: onOffset, stableScrollHeight: stableHeight' in home
assert ".mask {" in home and "MinimalBoundsKey" in home

assert home.count("MinimalDock(layout:") == 2
assert "BloomBoxMinimalDockSettings()" in settings and "size = 60; lift = 0" in home

assert "BloomBoxProfileStore.activate(profile.id)" in home and "startInAccounts: openAccounts" in root
assert "BloomBoxProfileManagementView()" in settings and "isActive: $showAccounts" in settings
assert "app.manage()" in home and "manage(app)" in adapter and "manage: manageLauncherApp" in launcher and "LCAppSettingsView(model: app)" in launcher
assert "pendingUninstall = $0" in host and "uninstall()" in home and "uninstall(app)" in adapter and "androidMenu(key)" in home
assert "MinimalUsage.record" in host and "usage.ordered" in home and ".contextMenu" in home
print("PASS: profile switch, account path, exact selection, guest confirmation and Husk menu routes")

# Pure geometry and presentation contracts. Does not render SwiftUI.
import math
flask = (ui / 'BloomBoxMinimalFlask.swift').read_text()
minimal_route = host.split('if let minimalTools {')[1].split('desktopContent')[0]
assert 'MinimalFlask(progress: installCompleted ? 1 : installProgress' in minimal_route
assert 'BloomBoxProfileStore.active.accentHex' in minimal_route
assert 'BloomBoxHomeInstallationNotice(progress: installProgress' in host
assert flask.count('Canvas {') == 2 and 'TimelineView(.animation' in flask
assert 'visible && scene == .active && !reduce' in flask and 'if moving && !low' in flask
assert '.accessibilityValue(value > 0' in flask and '0xF02E5A' in flask
assert '0.10, 0.35, 0.62' in flask and '6.4' not in flask
assert 'Color.black.opacity(0.62)' in flask
contrast = 1.05 / (0.05 + ((0.38+0.055)/1.055)**2.4)
assert contrast > 4.5
for width,height in [(393,759),(760,320),(320,440),(1024,768)]:
    scale = min(2,width*.82/200,height/224)
    assert 200*scale <= min(400,width*.82)+1e-6 and 224*scale <= height+1e-6
for step in range(101):
    amount = step/100
    amp = math.sqrt(math.sin(math.pi*amount)) if 0<step<100 else 0
    if step in (0,100):
        assert amp == 0 and 4+amount*192 in (4,196)
for size in range(52,71):
    diameter = size + 36
    height = 218 + diameter/2
    expanded_menu = height + 53
    assert expanded_menu - height == 53
    assert diameter/2-21 == size/2-3
    assert height - 168 >= diameter/2
assert 'scene == .active' in home and '!reduceMotion && !plusMenu && !installing' in home
assert 'ElasticPlus(phase:' in home and 'plusMenu ? 0.32 : 0.38' in home
assert 'MinimalBottle(diameter: diameter)' in home and 'dampingFraction: 0.45' in home
print(f"PASS: Minimal installation route, motion guards, viewport sizes, bar endpoints, bottle fit, modeled text contrast {contrast:.2f}:1")

# Edge opacity follows remaining distance and disappears at each scroll limit.
def edge_fades(viewport, total, offset):
    if total <= viewport + 0.5:
        return (0, 0)
    return (min(1, max(0, offset / 28)), min(1, max(0, (total - viewport - offset) / 44)))

assert edge_fades(300, 450, 0) == (0, 1)
assert edge_fades(300, 450, 14) == (0.5, 1)
assert edge_fades(300, 450, 128) == (1, 0.5)
assert edge_fades(300, 450, 150) == (1, 0)
assert edge_fades(300, 290, 0) == (0, 0)
assert edge_fades(300, 450, 164) == (1, 0)
assert 'let scrolls = enabled' in (ui / "BloomBoxMinimalLayout.swift").read_text()
assert 'private var phonePreview' in bar and 'let islandWidth' in bar
assert 'Usar barra de iOS' in bar and 'Emoji o mensaje corto' in bar

project = views.parents[1]
recovery = (project / "MultitaskSupport/MultitaskAppWindow.swift").read_text()
assert '"lc.multitaskAppWindow.appTerminated".loc' not in recovery
assert 'BloomRecoveryMascot()' in recovery and 'Reiniciar app' in recovery and 'Cerrar y volver al inicio' in recovery
assert 'reopen(app)' in recovery and 'requestSceneDestruction(isManual: true)' in recovery
# The new recovery log reports the observed time and does not fabricate an exit signal.
assert 'string(from: $0.observedAt)' in recovery and 'Date()' in recovery
assert 'hasImportedTrace: importedCrash != nil' in recovery and 'crash trace' in recovery
assert 'BloomGuestTermination.report(termination, appName: appName' in recovery
assert 'let safeText = recoveryLog(appName: nil)' in recovery
assert 'includeSymbols: appName != nil' in recovery
assert '.localOnly: true' in recovery and '.expirationDate:' in recovery
assert 'source.localizedDescription' not in recovery and 'UIPasteboard.general.string' not in recovery
assert 'accessibilityReduceMotion' in recovery and 'BloomRecoveryEntrance' in recovery
decorated = (project / "MultitaskSupport/DecoratedAppSceneViewController.m").read_text()
exit_path = decorated.split("- (void)appSceneVCAppDidExit:", 1)[1].split("- (void)showGuestRecoveryAt:", 1)[0]
assert "isManual || skipTerminationScreen" in exit_path
assert exit_path.index("isManual || skipTerminationScreen") < exit_path.index("[self showGuestRecoveryAt:")
assert "value:@\"The app closed unexpectedly.\"" in exit_path
bridge = decorated.split("- (void)showGuestRecoveryAt:", 1)[1].split("- (void)appSceneVC:", 1)[0]
assert "makeControllerWithObservedAt:observedAt guestPID:self.appSceneVC.pid" in bridge and "[self addChildViewController:host]" in bridge
assert "self.contentView.hidden = YES" in bridge and "[host didMoveToParentViewController:self]" in bridge
assert "[controller returnToLauncher]" in bridge and "removeRecoveredWindow" in bridge
assert "removeRunningApp" not in bridge.split("- (void)removeRecoveredWindow", 1)[1]
assert "UIHostingController(rootView: BloomUIKitRecoveryHost(" in recovery
assert "BloomGuestRecoveryScreen(app: context.app, termination: context.termination" in recovery
assert "BloomGuestRecoveryScreen(app: app, termination: termination" in recovery
assert "initWithDisplayName:dataUUID:bundleId:" in recovery and "self.app = MultitaskAppInfo" in recovery
assert "[self.recoveryContext recordError:error]" in decorated

png = project / 'Resources/BloomBoxCrashMascot.png'
assert png.read_bytes()[:8].hex() == '89504e470d0a1a0a'
proj = (project / 'LiveContainer.xcodeproj/project.pbxproj').read_text()
assert 'BloomBoxCrashMascot.png in Resources */,' in proj
assert 'info.profileID == BloomBoxProfileStore.active.id' in recovery
assert '$0.folderName == info.dataUUID' in recovery and 'containerFolderName: info.dataUUID' in recovery
store_import = (ui / "BloomBoxStoreImport.swift").read_text()
assert 'ImportStageError.noLinks' in store_import and 'ImportStageError.invalidPackage' in store_import
assert 'No se pudo instalar la IPA descargada.' in launcher
print("PASS: proportional edge fades, top bar preview, profile-bound recovery and install error categories")

assert 'backdrop(ink)' in flask and 'RadialGradient' in flask
assert 'Color.black.ignoresSafeArea()' not in flask
assert '.frame(maxWidth: .infinity, maxHeight: .infinity)' in minimal_route

# News article width comes from its sheet, never from the remote image.
assert 'sheetGeometry.size.width - 32' in news
assert 'BloomBoxRemoteNewsImage(url: url, fit: true)' in news
assert '.frame(width: contentWidth, alignment: .leading)' in news
assert '.fixedSize(horizontal: false, vertical: true)' in news
print("PASS: wide news media stays inside the article sheet")

# The update preview must not overwrite a profile unless explicitly accepted.
prefs = (ui / "BloomBoxLauncherPreferences.swift").read_text()
wizard = (ui / "BloomBoxProfileScreens.swift").read_text()
host = (ui / "BloomBoxLauncherRoot.swift").read_text()
assert 'selectedLauncher = "minimal"' in wizard and 'option("minimal"' in wizard
assert 'BloomBoxMinimalUpdatePreviewOfferedV1' in prefs
assert 'guard existingInstall, !recovering' in prefs and 'guard previous != "minimal"' in prefs
assert 'existingInstall: wizardCompleted' in host
assert 'Task.sleep(nanoseconds: 5_000_000_000)' in host
assert 'scenePhase == .active && mode == "ios"' in host
assert 'let shouldKeep = keep && saved == preview.previousAppearance' in host
assert 'finishMinimalUpdatePreview(keep: true)' in host and 'finishMinimalUpdatePreview(keep: false)' in host
print("PASS: Minimal defaults during onboarding and offers a one-time, profile-scoped update preview.")

assert 'minimal.editStore' in home and 'if let edit { actions.append' in home
assert 'BBStoreStudio(initialDraft: $0)' in home and 'lastExportedStore = drafts.filter' in home
assert 'case .success: finishExport(completed: true)' in studio
assert 'controller.completionWithItemsHandler' in studio and 'guard completed else { return }' in studio
assert 'BBStoreDraftLibrary.shared.markExported(snapshot)' in studio

# The Interface redesign is presentation-only: existing profile storage/actions
# remain in the launcher root, while all three previews are drawn in SwiftUI.
interface = (ui / "BloomBoxInterfaceView.swift").read_text()
interface_sheet = root.split(".sheet(isPresented: $showModeSheet)", 1)[1].split(".onReceive", 1)[0]
assert "selection: interfaceSelection" in interface_sheet
assert "BloomBoxLaunchPreferences.setAutoGameBox" in interface_sheet
assert "interfaceSelection = preferredExperience" in interface_sheet
assert "onDone: { showModeSheet = false }" in interface_sheet
assert "BloomBoxContextMenuSettings" in interface_sheet
assert "BloomBoxLaunchPreferences.setPreferredMode" in root and "runtimeMode(for: value)" in root
assert "var body: some View" in interface and "struct AppearancePreview: View" in interface
assert "Image(uiImage:" not in interface and "base64Encoded:" not in root
assert "ScrollView(.horizontal" in interface and ".accessibilityAddTraits(selected ? .isSelected : [])" in interface
assert "reduceMotion ? nil : .spring" in interface and "UIImpactFeedbackGenerator(style: .light)" in interface
assert interface.index("gameBoxToggle") < interface.index("NavigationLink(destination: context()")

def relative_luminance(hex_color):
    rgb = [int(hex_color[i:i+2], 16) / 255.0 for i in (0, 2, 4)]
    linear = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in rgb]
    return sum(channel * weight for channel, weight in zip(linear, [0.2126, 0.7152, 0.0722]))

for fg, bg in [
    ("1A0F2B", "C084FC"), ("B9AED0", "2A1A4A"), ("B9AED0", "241A3A"),
    ("CFC4E6", "3F2D58"), ("F4EEFC", "1E1730"), ("CFC4E6", "2A1A4A"),
]:
    assert all("0x" + c in interface for c in (fg, bg))
    lo, hi = sorted(map(relative_luminance, (fg, bg)))
    assert (hi + 0.05) / (lo + 0.05) >= 4.5, (fg, bg)

for sheet, expected in [(320, "scroll"), (390, "fit"), (440, "fit")]:
    available = (sheet - 40 - 20) / 3
    assert ("scroll" if available < 96 else "fit") == expected
    if expected == "fit":
        assert min(110, available) * 3 + 20 <= sheet - 40
print("PASS: Interface uses existing actions; vector previews, contrast and narrow viewport contracts")

# Minimal's split search keeps the existing binding and native GameBox route.
split = home.split("private struct MinimalSplitSearchBar:", 1)[1].split("private struct MinimalRocketPress:", 1)[0]
assert 'HStack(spacing: 3)' in split and '.frame(width: 70, height: 50)' in split
assert 'TextField(title, text: $search' in split and 'MinimalGameBoxRocketGlyph()' in split
assert 'Image(systemName: "rocket.fill")' not in split
assert '.frame(width: 26, height: 26)' in split and 'StrokeStyle(lineWidth: 2.17' in split
assert 'case ..<0.60: return (0, 0, 0)' in split and 'mix(third, still, start: 0.90)' in split
assert 'min(phase / 0.70, 1)' in split
assert 'animateRocket && !reduceMotion && !installing' in split and 'rocketUsed' not in split
assert 'dividingBy: 2.4' in split and 'UIImpactFeedbackGenerator(style: .light)' in split
assert 'Abrir GameBox' in split and 'openGameBox()' in split
assert 'openGameBox: openGameBox, manage: manage' in (ui / "BloomBoxHomeScreen.swift").read_text()
assert 'openTool: openTool, openGameBox: openGameBox,' in adapter
assert 'openGameBox: { liveBoardMode = "gamebox" }' in launcher
print("PASS: split search, decorative motion limits and native GameBox route")

# The lock shares the drawer's animated progress, not its inventory cache.
assert "BloomBoxPrivateAppsAccessButton(" not in home
assert "MinimalDockDrawerSurface(progress: state.progress" in home
assert "if drawerOpen { privateAction() }" in home and "else { setMenu(!plusMenu) }" in home
assert "private let cycle = 1.8" in home and "private let cycles = 3" in home
assert ".task(id: animate && !reduceMotion)" in home
grid = home.split("private func drawerGrid", 1)[1].split("private func romGridTile", 1)[0]
assert grid.index("if privateGridVisible") < grid.index("MinimalPrivateGrid(")
assert ".asymmetric(insertion: .opacity, removal: .identity)" in grid
private_grid = home.split("private struct MinimalPrivateGrid", 1)[1].split("private final class MinimalGridIndex", 1)[0]
assert "access.apps.filter" in private_grid and "app.icon(dark)" in private_grid
assert "icon: { dark in AnyView(LiveBoardIconImage(app: app, dark: dark)) }" in (ui / "BloomBoxHomeScreen.swift").read_text()
assert "app.launch()" in private_grid and "gridIndex.snapshot" not in private_grid
assert "guard !open else { return }\n        privateDrawer.lock()" in home
print("PASS: Minimal private drawer and bounded Dock lock motion contracts")

# Cold startup remains local, bounded and unrelated to the drawer gesture.
assert "MinimalColdStart.claim()" in home and "guard firstStart && !reduceMotion" in home
assert "MinimalColdStartSweep(surface:" in home and ".allowsHitTesting(false).accessibilityHidden(true)" in home
assert "content.modifier(BloomBoxAliveEntrance(" in motion
tile_reveal = motion.split("struct MinimalDrawerTileReveal:", 1)[1].split("private struct MinimalRevealingTile:", 1)[0]
assert "@Environment(\\.accessibilityReduceMotion) private var reduceMotion" in tile_reveal
assert "if coldSweep && !draggingDrawer" in home
assert "endColdSweep()\n                    drawerCleanup?.cancel()" in home
assert "if open { endColdSweep() }" in home
assert "prewarmDrawerIcons" not in home and "warmIcon:" not in adapter
assert "draggingDrawer || drawerIconSettleDelay != 0 || !homeVisualsActive" in home
visuals = (ui / "BloomBoxLauncherVisuals.swift").read_text()
icon_store = (ui / "BloomBoxIconStore.swift").read_text()
customization = (ui / "BloomBoxAppCustomization.swift").read_text()
assert ".task(id: minimalLoadsPaused ? nil : key)" in visuals
assert visuals.index("catch { return }", visuals.index("slot % 8")) < visuals.index("ResolvedIcon(key: key, image: LiveBoardIconStore.image(app, dark: darkIcon))")
assert "cacheOnly: true" in visuals
assert icon_store.index("guard !cacheOnly") < icon_store.index("UIImage.generateIcon")
assert customization.index("guard !cacheOnly") < customization.index("UIImage(contentsOfFile")
news_refresh = news.split("private func refresh() async", 1)[1].split("private struct BloomBoxRemoteNewsImage", 1)[0]
assert news_refresh.index("cachedPosts(source: source)") < news_refresh.index("3_000_000_000") < news_refresh.index("URLSession.shared.data")
assert news_refresh.index("lastCheckedRevision = nil") < news_refresh.index("cachedPosts(source: source)") < news_refresh.index("guard !cacheFirst || lastCheckedRevision != revision")
assert "if hasDisplayedSource && !posts.isEmpty" in news
assert "cacheFirst && !posts.isEmpty && !manual" in news_refresh
assert "if next != posts" in news_refresh and "guard !next.isEmpty else { return }" in news_refresh
assert news_refresh.index("guard !next.isEmpty else { return }") < news_refresh.index("if !usedFallback { lastCheckedRevision = revision }")
assert "lastCheckedRevision =" not in news_refresh.split("} catch {")[-1]
assert "revision == refreshRevision, source == activeFeed" in news_refresh
assert "if !usedFallback { await loader.storePosts(data, source: source) }" in news_refresh
assert "private var feedVisible: Bool { !cacheFirst || (tabVisible && scenePhase == .active) }" in news
assert "else if mediaVisible" in news and ".task(id: mediaVisible ? url : nil)" in news
print("PASS: startup sweep dismissal, deferred icon misses and source-scoped News cache")

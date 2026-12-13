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
assert header.count('topButton(') == 3
assert 'let profile = BloomBoxProfileStore.active' in header
assert 'BloomBoxProfileAvatar(profile: profile, size: minimized && !drawer ? 26 : 40)' in header
assert 'Text(profile.name)' in header
assert 'visited.contains(section)' in home and 'activeTab = section' in home
adapter = (views / 'BloomBoxAdapters/BloomBoxLauncherStoreAdapter.swift').read_text()
assert 'embeddedInMinimal: true' in adapter and 'modules(sharedModel, layout.dock + 15)' in home and 'BBStoreManagement()' in home
assert 'disabled(index == 1)' in home and 'openTool("install")' in home
assert 'BloomBoxProfileStore.photo(for: profile)' in (ui / "BloomBoxProfileVisuals.swift").read_text()
for entry in ['action: openInterface', 'openTool("settings")', 'BloomBoxUpdater.shared.showPanel = true']:
    assert entry in header
assert '.frame(width: 44, height: 44)' in home and '.background(Color.white, in: Circle())' in home
assert 'coordinateSpace: .global' in home
feed = home.split('private func news(')[1].split('private func dock(')[0]
assert feed.index('.frame(height: viewport)') < feed.index('.clipped()') < feed.index('.padding(.top, top)')
assert 'let top = panelHeight + 22' in feed and 'layout.height - top - layout.dock - 15' in feed
assert '.padding(.bottom, 24)' in feed
viewport_code = home.split('private struct MinimalScrollViewport')[1].split('struct BloomBoxMinimalDockSettings')[0]
assert 'onScrollGeometryChange' in viewport_code
assert 'geometry.contentOffset.y + geometry.contentInsets.top' in viewport_code
assert 'geometry.frame(in: .named(space))' in viewport_code
assert 'height: viewport.size.height' in viewport_code
assert 'minimized ? distance > 3 : distance >= 56' in feed
assert 'FeedPosition' not in home
assert 'let visible = q.isEmpty ? apps : apps.filter' in home
assert 'grid.scrollDisabled(!drawer)' in home
assert 'proxy.scrollTo("minimal.apps.origin", anchor: .top)' in home
assert 'var dock: CGFloat { size + lift }' in home and '.frame(height: layout.dock)' in home
assert '.frame(width: layout.size, height: layout.size)' in home and 'minHeight: 44' in home
# Mirror a scroll, viewport expansion by 50pt, deceleration and top bounce.
compact = False
changes = []
for offset in [-20, 0, 5, 55, 56, 6, 55, 60, 180, 8, 4, 3, 7, -12, 0]:
    new = offset > 3 if compact else offset >= 56
    if compact != new:
        changes.append(offset)
    compact = new
assert changes == [56, 3]
# A full row fits when closed. Further rows appear while the gesture is active.
assert 'let slot = minimized ? 50 * reveal : 50' in header
for height in (548, 647, 759, 818, 932):
    expanded = height - 60 - 37
    for compact in (False, True):
        closed = 166 if compact else 216
        previous = 0
        rows = set()
        for panel in range(closed, expanded + 1):
            top = panel + 22
            viewport = max(0, height - top - 60 - 15)
            assert top + viewport == height - 75
            reveal = min(1, (panel - closed) / min(140, expanded - closed))
            slot = 50 * reveal if compact else 50
            grid = panel - (4 + 44 + 8 + 20 + 1 + 13) - slot
            assert grid >= previous
            if panel == closed:
                assert grid == 76
            if panel < expanded:
                rows.add(int((grid + 14) // 90))
            previous = grid
        assert {1, 2, 3} <= rows
assert 'BloomBoxGameBoxNewsView()' in feed and 'BloomBoxRemoteNewsSection()' in news
assert 'recommendations()' in feed and 'BloomBoxMinimalRecommendations(apps: apps)' in adapter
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
assert "androidApps.filter" in home and "visible.isEmpty && android.isEmpty" in home
assert "openHuskGame(game, mode:" in host and "BloomBoxHuskLibraryChanged" in host
assert "TranslationLayer" not in home and "importAPK" not in home
print("PASS: Minimal uses the live Home Android inventory, search, orientation and launch route")

# GestureState only tracks cancellation. Resetting it must not change height.
assert "@State private var drawerProgress" in home
assert "closed + drawerProgress * (layout.expanded - closed)" in home
assert ".updating($drag)" not in home and "drawerProgress = target" in home
assert ".easeOut(duration: duration)" in home
for start, target in [(0, 1), (1, 0)]:
    for fraction in [0.26, 0.5, 0.9, 1.0]:
        release = start + (target - start) * fraction
        for closed in [166, 216]:
            samples = [closed + (release + (target - release) * (1 - (1 - frame / 30) ** 3)) * (696 - closed)
                       for frame in range(31)]
            assert samples == sorted(samples, reverse=start > target)
            assert samples[0] == closed + release * (696 - closed)
print("PASS: monotonic drawer settlement model in both directions")

bar = (ui / "BloomBoxTopBar.swift").read_text()
settings = (views / "Settings/LCSettingsView.swift").read_text()
assert "BloomBoxTopBarHost(launcher: launcherPreference)" in host
assert 'barMode != "gamebox"' in settings and 'BloomBoxTopBarSettings(launcher: barLauncher)' in settings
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

assert 'MinimalScrollViewport(space: "minimal.apps.viewport", enabled: drawer)' in home
assert 'MinimalScrollViewport(space: "minimal.feed.viewport", enabled: true, onOffset: trackFeed)' in home
assert ".mask {" in home and "MinimalBoundsKey" in home

assert home.count("MinimalDock(layout:") == 2
assert "BloomBoxMinimalDockSettings()" in settings and "size = 60; lift = 0" in home

assert "BloomBoxProfileStore.activate(item.id)" in home and "startInAccounts: openAccounts" in root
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
assert 'BloomRecoveryMascot()' in recovery and 'Reabrir app' in recovery and 'Volver al menú' in recovery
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

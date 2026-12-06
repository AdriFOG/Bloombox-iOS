#!/usr/bin/env python3
"""Source contract tests for BloomBox 3.3 stability improvements."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
ui = root / "LiveContainerSwiftUI" / "Views"
home = (ui / "BloomBox/BloomBoxHomeScreen.swift").read_text()
news = (ui / "BloomBox/BloomBoxNewsPage.swift").read_text()
gamebox = (ui / "BloomBox/BloomBoxGameBoxV2Screen.swift").read_text()
host = (ui / "AppList/LCAppListView.swift").read_text()
visuals = (ui / "BloomBox/BloomBoxLauncherVisuals.swift").read_text()
files = (ui / "BloomBox/BloomBoxFilesView.swift").read_text()
folder = (ui / "BloomBox/BloomBoxFolderPanel.swift").read_text()
tabs = (ui / "LCTabView.swift").read_text()

assert "var openInstall: () -> Void" in news and "bloombox.news.install" in news
assert "openInstall: openInstall" in home
assert "UTType(importedAs: \"com.android.package-archive\")" in host
assert "types: [.ipa, .tipa," in host

assert 'BloomBoxGameBoxV2HiddenApps' in gamebox
assert 'showHiddenApps.toggle()' in gamebox
assert 'setHidden(app, hidden: !hiddenIDs.contains(key(app)))' in gamebox
assert 'hidden: showHiddenApps ? [] : hiddenIDs' in gamebox
assert 'gameBoxInstalledAPKs' in host
inventory = (ui / "BloomBoxAdapters/LiveContainerHomeAdapter.swift").read_text()
assert 'LiveContainerHomeAdapter.installedAndroidApps(host:' in host
assert 'Documents/TranslationLayer' in inventory
assert 'names.contains(where: { $0.lowercased().hasSuffix(".apk") })' in inventory
assert 'BloomBoxPendingHuskLaunchKey' in host and 'BloomBoxPendingHuskLaunchKey' in home
assert 'launchLibraryKey(pendingKey)' in home, "Android GameBox launch must pass through Home/Husk"

assert 'BloomBoxProfileThemeBackdrop().ignoresSafeArea()' in files
assert 'if #available(iOS 16.0, *)' in files
assert 'scrollContentBackground(.hidden)' in files
assert 'blur(radius: openFolder != nil ? 24' in home
assert '.sheet(item: $expandedLibraryCategory)' in home
assert 'wallpaperBackground(paused: true)' in home
assert '.blur(radius: 28)' in home
assert 'Color.black.opacity(0.045)' in folder
assert '.glassEffect(.clear.interactive(false), in: shape)' in visuals

assert 'BloomBoxTemporaryStorage.cleanupIfNeeded()' in tabs
assert 'Timer.publish(every: 600' in tabs
print("PASS BloomBox 3.3 presentation, installation routing and storage contracts")

# GameBox theme gallery changes only presentation and reuses the saved theme.
assert 'BloomBoxGameBoxFavoriteThemesV1' in gamebox
assert 'BloomBoxGameBoxThemePreview' in gamebox
assert 'BloomBoxGameBoxThemeBackdrop(theme: theme)' in gamebox
assert 'nativeSettingsLeave { openThemeGallery() }' in gamebox
assert 'selectedThemeID = themeSelection.rawValue' in gamebox
assert 'selectedThemeID = "switch-home"' in gamebox
assert 'if choosingTheme {' in gamebox and 'applyGalleryTheme()' in gamebox
assert 'guard galleryThemes.contains(themeSelection) else { return }' in gamebox
assert 'guard playniteSwitch.installed else { return }' in gamebox
print("PASS: GameBox visual themes, existing theme IDs, favorites and guarded apply")

# Nikaido must not stop hardware effects just because the Studio sheet closes.
nikaido = (ui / "BloomBox/BloomBoxNikaidoController.swift").read_text()
scene = (root / "MultitaskSupport/AppSceneViewController.m").read_text()
dock = (root / "MultitaskSupport/MultitaskDockView.swift").read_text()
assert "static let shared = NikaidoGameControllerHost()" in nikaido
assert ".onDisappear { host.endStudio() }" in nikaido
assert ".onDisappear { host.deactivate() }" not in nikaido
assert "guard studioVisible, !suspended else { return }" in nikaido
assert "guard activeGuest?.session == session else { return }" in nikaido
assert "[BloomBoxNikaidoRuntime activateWithKey:" in scene
assert "[BloomBoxNikaidoRuntime endWithSession:" in scene
assert "appSceneVC.bloomBoxActivateProfile()" in dock
print("PASS: Nikaido Studio and guest-session lifecycle contracts")

# RGB priority is scoped to a saved hosted-game profile, not global input.
bootstrap = (root / "LiveContainer/LCBootstrap.m").read_text()
assert "var preferNikaidoLights = true" in nikaido
assert "binding(\\.preferNikaidoLights)" in nikaido
assert "guard studioVisible || profile.preferNikaidoLights else" in nikaido
assert "profile.lightStyle.animated ? 0.12 : 0.5" in nikaido
assert "if (!isLiveProcess || isSideStore || !lcSharedDefaults" in bootstrap
assert 'profile[@"preferNikaidoLights"]' in bootstrap
assert 'NSSelectorFromString(@"setColor:")' in bootstrap
assert 'NSClassFromString(@"GCDualSenseGamepad")' in bootstrap
assert bootstrap.index("BBNikaidoInstallGuestLightPriority();") < bootstrap.index("// Overwrite home and tmp path", bootstrap.index("BBNikaidoInstallGuestLightPriority();"))
print("PASS: Nikaido RGB priority scope and fixed-color fallback contracts")

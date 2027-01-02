#!/usr/bin/env python3
"""Stage 1 safety contract: no LiveContainer guest model in new Home policy/menu."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
ui = root / "LiveContainerSwiftUI/Views/BloomBox"
home = (ui / "BloomBoxHomeScreen.swift").read_text()
policy = (ui / "BloomBoxHomeAppPolicy.swift").read_text()
menu = (ui / "BloomBoxHomeContextMenu.swift").read_text()
search = (ui / "BloomBoxHomeSearchPanel.swift").read_text()
dialogs = (ui / "BloomBoxHomeNameDialogs.swift").read_text()
tile = (ui / "BloomBoxHomeControlTile.swift").read_text()

for name, body in (("Home policy", policy), ("context-menu UI", menu), ("search overlay UI", search), ("Home rename dialogs", dialogs), ("Home settings tile", tile)):
    for token in ("LCAppModel", "LCUtils", "DataManager", "BuiltInSideStoreAppInfo", "runApp", "ShareExtension"):
        assert re.search(r"\b" + token + r"\b", body) is None, f"{name} imports host symbol {token}"

assert "BloomBoxHomeAppPolicy.matching(" in home
assert "BloomBoxHomeAppPolicy.favorites(from: favorites)" in home
assert "BloomBoxHomeAppPolicy.toggledFavorite(key, in: favorites)" in home
assert "BloomBoxHomeAppPolicy.assigningCategory(value, to: key, in: categories)" in home
assert "BloomBoxHomeAppPolicy.addingCategory(value, to: homeCategories)" in home
assert "BloomBoxHomeContextMenu(state: menuState, actions: actions)" in home
assert "BloomBoxHomeSearchPanel(" in home
assert ".modifier(BloomBoxHomeNameDialogs(" in home
# The old full-screen seven-card menu is retired: Home has a focused
# customization hub, while stores/JIT/apps remain available in their own areas.
assert "desktopHubTile(" in home
assert "requestDesktopAction(.edit)" in home
assert "requestDesktopAction(.interface)" in home
assert "case .widgets:" in home and "case .pages:" in home
assert "BloomBoxHomeControlTile(title: title, detail: detail" not in home
assert "onCreateFolder: { key, name in" in home
assert "onRename: { key, name in" in home
assert "searchMenu(key, app: app)" in home
assert "home.search.field" in search
assert "home.search.done" in search
assert "englishUI: englishUI" in home
assert "let englishUI: Bool" in menu
assert "let englishUI: Bool" in search
assert 'TextField("Search Apps", text: $query)' not in home
assert "private func appMenu(_ key: String, app: LCAppModel)" in home, "Existing host adapter went missing"

# Require the same user-facing capabilities, with closures implemented by the host
# adapter. Rename and cleanup may not remove user data or silently bypass signing.
required_actions = (
    "launch", "launchJIT", "editHome", "rename", "changeIcon",
    "toggleFavorite", "moveToHome", "moveToDock", "moveToPage",
    "newPage", "newFolder", "moveToFolder", "removeFromFolder",
    "setCategory", "newCategory", "toggleNetwork", "addTweak",
    "settings", "uninstall", "removeFromHome"
)
for action in required_actions:
    assert re.search(r"\blet " + action + r":", menu), f"Missing menu action contract: {action}"
    assert re.search(r"\b" + action + r":", home), f"Unwired app menu action: {action}"
for old in ('Button("Launch", systemImage:', 'Button("Rename", systemImage:',
            'Button("Change app icon", systemImage:'):
    assert old not in home, "Old Strata context-menu view is still in Home: " + old
for pref in ("LiveBoardHomeLayout", "LiveBoardFavorites", "LiveBoardCategories", "LiveBoardHomeCategories"):
    assert pref in home, "Legacy user preference was renamed: " + pref
# Profile favorite accent must stay linked to the wizard and live profile edits.
# Home, integrated stores and modules intentionally reuse one backdrop.
visuals = (ui / "BloomBoxProfileVisuals.swift").read_text()
wizard = (ui / "BloomBoxWizardWelcome.swift").read_text()
stores = (ui / "BloomBoxRemoteStores.swift").read_text()
modules = (ui / "BloomBoxModulesAndJIT.swift").read_text()
profiles = (ui / "BloomBoxProfiles.swift").read_text()
assert "struct BloomBoxProfileThemeBackdrop: View" in visuals
assert "BloomBoxWizardAmbientSymbols(isDark: dark, accentHex: hex)" in visuals
assert 'fallbackHex = "F064A7"' in visuals
assert "BloomBoxProfileStore.profilesKey" in visuals
assert "BloomBoxProfileStore.activeKey" in visuals
assert "BloomBoxWizardAmbientSymbols: View" in wizard
assert "func updateColor(_ hex: String, for id: String)" in profiles
assert "BloomBoxProfileThemeBackdrop()" in home
assert "BloomBoxProfileThemeBackdrop()" in modules
assert stores.count("BloomBoxProfileThemeBackdrop()") == 2
assert stores.count("symbolInk: BloomBoxProfileTheme.ink(for: profileAccentHex)") == 2
assert "BloomBoxProfileTheme.ink(for: profileAccentHex)" in home
assert "BloomBoxProfileTheme.color(activeID: themeActiveID" in modules
assert "accent: Color(red: 0.20, green: 0.55, blue: 0.77)" not in stores
assert "accent: Color(red: 0.48, green: 0.32, blue: 0.76)" not in stores

# Cross-screen launcher experience checks: iOS automatic GameBox keeps the existing guest
# launch pipeline, Games use the signed catalog flag, and UI links remain wired.
launcher_root = (ui / "BloomBoxLauncherRoot.swift").read_text()
launcher_prefs = (ui / "BloomBoxLauncherPreferences.swift").read_text()
wizard_flow = (ui / "BloomBoxProfileScreens.swift").read_text()
game_box = (ui / "BloomBoxGameBoxV2Screen.swift").read_text()
news = (ui / "BloomBoxNewsPage.swift").read_text()
host = (root / "LiveContainerSwiftUI/Views/AppList/LCAppListView.swift").read_text()
theme_store = (root / "LiveContainerSwiftUI/Views/BloomBoxThemeStore.swift").read_text()
assert "struct BloomBoxWizardLauncherChoiceView: View" in wizard_flow
assert "onBack: { forward(to: 4) }" in wizard_flow
assert 'selectedLauncher = "minimal"' in wizard_flow
assert 'title: "Híbrido"' not in wizard_flow
assert 'setAutoGameBox' in wizard_flow
assert "BloomBoxLaunchPreferences.setPreferredMode(" in wizard_flow
assert 'validModes: Set<String> = ["ios", "gamebox", "minimal"]' in launcher_prefs
assert 'value: "nova"' not in launcher_root
assert 'option("nova",' not in wizard_flow
assert '"experimentalNova"' not in launcher_root
assert "BloomBoxNovaV2View(" not in home
assert 'launcherPreference == "ios" && iosHomeAppearance.novaTopBar' in home
assert "if iosHomeAppearance.novaDrawer { novaStyleLibrary" in home
assert "let panelHeight = style.dockHeight(large: largeIcons)" in home
assert "profileModesKey" in launcher_prefs
assert 'value: "hybrid"' not in launcher_root
assert 'if preferredExperience != "gamebox" { liveBoardMode = "ios" }' in host
assert 'let hybridLaunch = isKnownGame && liveBoardMode == "ios" && BloomBoxLaunchPreferences.shouldAutoGameBox(' in host
assert "let isKnownGame = remoteRequiresGame(app)" in host
assert "app.launchFromLibrary(multitask: true, forceJIT: jitOverride)" in host
assert "app.launchFromLibrary(multitask: false, forceJIT: jitOverride)" in host
assert "BloomBoxGameBoxHybridFocusKey" in game_box
assert "bloombox.home.gamebox.shortcut" in home
assert "bloombox.news.gamebox" in news
assert "BloomBoxProfileThemeBackdrop()" in theme_store
assert "BloomBoxProfileTheme.color(activeID:" in theme_store

print("BloomBox Home Stage 1 boundary checks passed.")

dock_search = home.split("private var dockShortcutButton: some View")[1].split("private func pageControl")[0]
standard_home = home.split("private func standardDesktop")[1].split("private func desktopCanvas")[0]
composition = (ui / "BloomBoxHomeComposition.swift").read_text()
assert 'launcherPreference == "ios" ? iosHomeAppearance : .init()' in standard_home
assert "BloomBoxHomeComposition(" in standard_home and "dock(width:" in standard_home
assert "search: { beginSearch() }" in standard_home and "Button(action: search)" in composition
stack = composition.split("private var dockStack:", 1)[1].split("private func rows(", 1)[0]
assert stack.index("rows(.top)") < stack.index("dock()") < stack.index("rows(.bottom)")
assert composition.count("rows(.top)") == 1 and composition.count("rows(.bottom)") == 1
assert composition.count("BloomBoxHomePlayer(") == 1 and composition.count("Button(action: search)") == 1
assert "if !style.novaSearchBar" in home and "if style.showsDate(in: row)" in composition
assert "height - style.topHeight - footerHeight" in composition and "style.footerHeight(large: largeIcons)" in composition
assert "case .search:" in composition and "shortcut()" in composition
assert 'if iosHomeAppearance.novaDrawer { novaStyleLibrary' in home and 'else { appLibrary(' in home
assert "launchLibraryKey(shortcutKey)" in dock_search
assert "profileID == themeActiveID" in dock_search
assert "style.novaSearchShortcut = key" in dock_search
assert "!layout.hidden.contains($0.key)" in dock_search
assert '.sheet(item: $dockShortcutSelection)' in home

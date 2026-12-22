#!/usr/bin/env python3
"""Prevent the BloomBox Home UI from reabsorbing LiveContainer internals.

Legacy guest launch hooks are still being migrated. This test verifies the
first adapter cut without claiming all UI code is independent yet.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
VIEWS = ROOT / "LiveContainerSwiftUI/Views"
HOME = (VIEWS / "BloomBox/BloomBoxHomeScreen.swift").read_text(encoding="utf-8")
GUEST = (VIEWS / "BloomBoxAdapters/LiveContainerHomeAdapter.swift").read_text(encoding="utf-8")
PREFS = (VIEWS / "BloomBoxAdapters/LiveContainerPreferencesAdapter.swift").read_text(encoding="utf-8")
CONTRACTS = (VIEWS / "BloomBox/BloomBoxIntegrationContracts.swift").read_text(encoding="utf-8")
ACTIONS = (VIEWS / "BloomBoxAdapters/LiveContainerHomeActions.swift").read_text(encoding="utf-8")

for symbol in (
    "LCUtils.appGroupUserDefault",
    "BuiltInSideStoreAppInfo",
    "liveBoardAppKey",
    "app.uiNetworkBlocked",
    "app.uiIsShared",
    "app.isAppRunning",
    "app.isSigningInProgress",
):
    assert symbol not in HOME, f"Guest host detail leaked into Home: {symbol}"
# The legacy GameBox handoff preferences were removed with the console.
assert HOME.count("LiveContainerPreferencesAdapter.defaults") >= 29
assert "BloomBoxGameBoxOpenThemeStore" not in HOME
assert "LCUtils.appGroupUserDefault" in PREFS
assert "static var defaults: UserDefaults" in PREFS

for term in (
    "LiveContainerHomeAdapter.visibleKeys(currentGuests)",
    "LiveContainerHomeAdapter.modelsByKey(currentGuests)",
    "LiveContainerHomeAdapter.searchModelsByKey(currentGuests)",
    "LiveContainerHomeAdapter.snapshot(app, displayName: title(key))",
    "LiveContainerHomeAdapter.toggleNetwork(app)",
    "LiveContainerHomeAdapter.builtInSignerIcon(dark: darkIcons)",
    "LiveContainerHomeAdapter.isEmbeddedSigner(app)",
):
    assert term in HOME, f"Expected adapter integration absent: {term}"

assert "struct BloomBoxHomeGuestSnapshot" in CONTRACTS
for host_symbol in ("LCAppModel", "LCUtils", "BuiltInSideStoreAppInfo", "SideStoreSupport"):
    assert re.search(r"\b" + host_symbol + r"\b", CONTRACTS) is None, (
        f"Host symbol in public contracts: {host_symbol}"
    )
for interface in (
    "static func eligibleGuests(",
    "static func visibleKeys(",
    "static func modelsByKey(",
    "static func searchModelsByKey(",
    "static func snapshot(",
    "static func toggleNetwork(",
    "static func builtInSignerIcon(",
):
    assert interface in GUEST, f"Guest adapter missing method: {interface}"

# Guests are selected by their legacy key while the host preserves the exact
# selected model when duplicate installation IDs exist.
assert "enum BloomBoxHomeGuestCommand" in CONTRACTS
# Installed guest apps must come from the current shared registry; only the
# embedded SideStore shortcut is kept from the parent's cached snapshot.
assert "private var currentGuests: [LCAppModel]" in HOME
assert "sharedModel.apps + apps.filter { LiveContainerHomeAdapter.isEmbeddedSigner($0) }" in HOME
assert "private var hostActions: LiveContainerHomeActions" in HOME
assert "hostActions.perform(command, selected: selected)" in HOME
assert "selected: LCAppModel?" in HOME
assert "func perform(_ command: BloomBoxHomeGuestCommand, selected: LCAppModel?" in ACTIONS
assert "LiveContainerHomeAdapter.key(selected) == key" in ACTIONS
for case in ("case let .open(key, jit):", "case let .manage(key):", "case let .uninstall(key):"):
    assert case in ACTIONS, f"Missing host action: {case}"
for token in ("launch(app)", "launchWithJIT(app)", "manage(app)", "uninstall(app)",
              "LCParseMachO(", "LCPatchAddRPath(", "LCPath.tweakPath"):
    assert token not in HOME, f"Host action leaked back into BloomBox Home: {token}"
assert "LiveContainerHomeAdapter.moduleGuests(currentGuests, sharedModel: sharedModel)" in HOME
assert 'static func moduleGuests(' in GUEST
assert "LiveContainerHomeAdapter.installTweakFiles(" in HOME
assert "static func installTweakFiles(" in GUEST
assert "LCParseMachO(" in GUEST and "LCPatchAddRPath(" in GUEST

# Persisted preference names stay unchanged despite the backend refactor.
for key in (
    "LiveBoardHomeLayout", "LiveBoardFavorites", "LiveBoardCategories",
    "ManzanaPageWidgets", "BloomBoxPlacedWidgetsV2", "ManzanaMotionWallpaper",
):
    assert key in HOME, f"Saved preferences changed unexpectedly: {key}"

print("Home guest adapter boundary passed; persisted preferences remain compatible.")

# Keep owner authentication and exact hidden guest identity across the adapter boundary.
private = HOME.split("private func openPrivateApps()", 1)[1].split("private var launcherContent:", 1)[0]
assert "context.canEvaluatePolicy(.deviceOwnerAuthentication" in private
assert "try await context.evaluatePolicy(.deviceOwnerAuthentication" in private
assert "privateAppsAuthentication === context" in private and "privateAppsAuthentication?.invalidate()" in private
selected = private.split("private func openSelectedPrivateApp()", 1)[1]
assert "privateAppsScenePhase == .active && UIApplication.shared.applicationState == .active" in private
assert "sharedModel.hiddenApps.contains { $0 === app }" in private
assert private.index("try await context.evaluatePolicy(.deviceOwnerAuthentication") < private.index("privateAppsAwaitingForeground = PrivateAppsSession(")
resume = private.split("private func resumePrivateAppsIfActive(allowInline: Bool = false)", 1)[1]
handoff = private.split("private func finishInlinePrivateAppsUnlock", 1)[1].split("private func resumePrivateAppsIfActive", 1)[0]
assert "privateAppsScenePhase = phase" in HOME
assert "UIApplication.didEnterBackgroundNotification" in HOME
assert "privateAppsAwaitingForeground?.id == pending.id" in handoff
assert "ProcessInfo.processInfo.systemUptime <= pending.resumeBy" in handoff
assert "if wasActive && activeNow" in handoff
assert "resumePrivateAppsIfActive(allowInline: true)" in handoff
assert "guard !session.inline || allowInline else { return }" in resume
assert resume.index("guard privateAppsIsForeground") < resume.index("privateAppsSession = session")
assert "onDismiss: privateAppsDidDismiss" in HOME
assert selected.index("selection.sheetDismissed") < selected.index("pendingPrivateApp = nil")
assert selected.index("pendingPrivateApp = nil") < selected.index("performGuest(.open(")
assert selected.index("isCurrentPrivateAppsSession(selection.session)") < selected.index("performGuest(.open(")
assert selected.index("app.appInfo.isHidden, isInstalledHiddenApp(app)") < selected.index("performGuest(.open(")
assert selected.index("ProcessInfo.processInfo.systemUptime <= selection.resumeBy") < selected.index("performGuest(.open(")
close = private.split("private func closePrivateApps()", 1)[1].split("private var privateAppsIsForeground", 1)[0]
assert "privateAppsAwaitingForeground = nil" in close and "pendingPrivateApp = nil" in close
assert "if phase == .background || (phase != .active && privateAppsInlineSession != nil)" in HOME
assert "UIApplication.willResignActiveNotification" in HOME
assert "privateAppsInlineSession = nil" in close
assert "if session.inline {" in resume
assert resume.index("guard isCurrentPrivateAppsSession(session)") < resume.index("privateAppsInlineSession = session")
inline = HOME.split("private var minimalPrivateDrawerAccess:", 1)[1].split("private var launcherContent:", 1)[0]
assert "apps: permitted ? sharedModel.hiddenApps.filter { $0.appInfo.isHidden }.map" in inline
assert "} : []," in inline
assert inline.count("privateAppsInlineSession?.id == session.id") == 2
assert inline.count("app.appInfo.isHidden, isInstalledHiddenApp(app)") == 2
assert "id: ObjectIdentifier(app)" in inline
assert "let preparing = privateAppsAwaitingForeground.map" in inline
assert "$0.inline && isCurrentPrivateAppsSession($0)" in inline
minimal = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxMinimalView.swift").read_text()
assert "privateDrawerVisible && privateDrawer.preparing" in minimal
assert "else if privateGridPreparing" in minimal and "ProgressView(privateGridPreparingLabel)" in minimal
assert inline.index("privateAppsInlineSession?.id == session.id") < inline.index("performGuest(.open(")
assert inline.index("app.appInfo.isHidden, isInstalledHiddenApp(app)") < inline.index("performGuest(.open(")
assert ".onChange(of: themeActiveID) { _ in closePrivateApps() }" in HOME
sheet = HOME.split("private struct BloomBoxPrivateAppsSheet", 1)[1].split("private struct BloomBoxOpenPrivateAppsKey", 1)[0]
assert sheet.index("if scenePhase == .active") < sheet.index("LiveBoardIconImage(app: app, dark: darkIcons)")
assert "minHeight: 44" in sheet and ".contentShape(Rectangle())" in sheet and ".contextMenu" in sheet
assert 'Label(app.appInfo.displayName(), systemImage: "app")' not in sheet
assert "performGuest(.open(key: LiveContainerHomeAdapter.key(app), jit: false), selected: app)" in selected
assert "!guest.isRunning && !guest.isSigning" in HOME and "&& deviceAuthenticationAvailable" in HOME
assert "isRunning: app.isAppRunning" in GUEST and "isSigning: app.isSigningInProgress" in GUEST
print("PASS: owner authentication, hidden guest identity, no JIT and privacy editing gates")

#!/usr/bin/env python3
"""Guard the special-app module's routing and host/UI boundary.

This does not replace compiling SwiftUI or testing on an iPhone.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
VIEWS = ROOT / "LiveContainerSwiftUI/Views/BloomBox"
HOST = (VIEWS / "BloomBoxModulesAndJIT.swift").read_text(encoding="utf-8")
UI = (VIEWS / "BloomBoxSpecialAppsModule.swift").read_text(encoding="utf-8")

for forbidden in ("LCAppModel", "LCUtils", "SideStoreSupport", "SideStoreApp.framework",
                  "SideSign", "FileManager", "DataManager", "runApp"):
    assert not re.search(r"\b" + re.escape(forbidden) + r"\b", UI), forbidden

for required in (
    "struct BloomBoxSpecialAppsModule: View",
    "let sideStoreAvailable: Bool",
    "let signingToolsAvailable: Bool",
    "let huskStatus: HuskStatus",
    "case missing, locked, available",
    "BloomBoxAndroidFilesView()",
    "if signingToolsAvailable",
    "if huskStatus == .available",
    ".disabled(huskStatus == .locked)",
    "NavigationLink(destination: huskSettings())",
    'accessibilityIdentifier("bloombox.modules.special.husk.files")',
):
    assert required in UI, required

for required in (
    "case ram, jit, connectivity, specialApps",
    "LazyVStack(spacing: 0)",
    "moduleRow(module)",
    "case .specialApps:",
    "BloomBoxSpecialAppsModule(",
    "specialHuskStatus",
    "return husk.uiIsLocked ? .locked : .available",
    "UserDefaults.sideStoreExist() && sharedModel.multiLCStatus != 2",
    "LCAppSettingsView(model: husk)",
    "BloomSignNativePreferencesView(",
    "BloomSignManagementView(certificates: true)",
    "LCJITLessDiagnoseView()",
    "onSelect(.sidestore)",
):
    assert required in HOST, required

assert "private let visibleModules: [Module] = [.ram, .jit, .connectivity, .specialApps, .privacy]" in HOST
assert "ForEach(visibleModules)" in HOST
assert "if let initialModule" in HOST
SETTINGS = (ROOT / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text(encoding="utf-8")
assert 'accessibilityIdentifier("bloombox.settings.experimental.open")' in SETTINGS
assert "initialModule: .experimental" in SETTINGS
assert '"Seguridad y privacidad"' in SETTINGS
assert "LazyVGrid(columns: columns" not in HOST, "Old large module tiles returned"
assert 'case .specialApps: break' in HOST, "Switch exhaustiveness for future module detail"
assert 'func appHeading(' in UI and 'func specialRow(' in UI
assert UI.count("NavigationLink(") >= 4, "Native destinations must stay reachable"
print("Special apps UI routing, guest protection and host-boundary checks passed")

assert "case .privacy:\n            privacyDetail" in HOST
assert HOST.count("private var privacyDetail:") == 1

for required in (
    'enum RetroArchStatus',
    'case missing, locked, duplicate, available',
    'let openRetroArch: @MainActor () async throws -> Void',
    'appHeading("RetroArch"',
    'try await openRetroArch()',
    'NavigationLink(destination: retroArchSettings())',
    'accessibilityIdentifier("bloombox.modules.special.retroarch.open")',
    'accessibilityIdentifier("bloombox.modules.special.retroarch.settings")',
):
    assert required in UI, required

for required in (
    'app.bundleIdentifier.lowercased() == BloomBoxRetroArchLibrary.guestBundleID',
    '!app.appInfo.isHidden',
    'contains(BloomBoxRetroArchLibrary.guestScheme)',
    'guard matches.count == 1',
    '!guest.uiIsLocked, !guest.appInfo.isLocked',
    'try await guest.launchRetroArchInBloomBox()',
    'openRetroArch: launchSpecialRetroArch',
    'LCAppSettingsView(model: guest)',
):
    assert required in HOST, required

launch = HOST.split('private func launchSpecialRetroArch()', 1)[1].split('private let visibleModules', 1)[0]
for forbidden in ('forceJIT:', 'containerFolderName:', 'urlStr:', 'openURL(', 'hiddenApps'):
    assert forbidden not in launch, forbidden
print("RetroArch uses the normal guest launcher and existing settings; hidden, locked or ambiguous apps cannot launch.")

folders = (VIEWS.parent / 'AppList/AppSettings/CGSharedFoldersView.swift').read_text()
launch_list = (VIEWS.parent / 'AppList/LCAppListView.swift').read_text()
default = folders.split('static func retroArchInitialGrant(', 1)[1].split('var body:', 1)[0]
for required in (
    'bundleID.lowercased() == BloomBoxRetroArchLibrary.guestBundleID',
    'container.appIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame',
    'container.containerGuardEnabled, container.storageBookMark == nil',
    'getContainerUsingLCScheme(withFolderName: container.folderName) == nil',
    'object(forKey: key)', 'CGFolderBrowser.valid(root)', 'current == grant',
):
    assert required in default, required
assert 'CGSharedFoldersView.saveRetroArchInitialGrant' in launch
game_launch = launch_list.split('private func testRPGLegacyLaunch(', 1)[1].split('private func openRetroArchGuest(', 1)[0]
assert game_launch.index('BloomBoxRPGLegacyLaunch.request(') < game_launch.index('CGSharedFoldersView.saveRetroArchInitialGrant')
assert 'args' not in default and 'createSymbolicLink' not in default
assert 'UserDefaults.standard.set(next, forKey: storageKey)' in folders  # Revocation keeps the empty record.
print("RetroArch defaults are isolated to its verified launch routes and existing folder permission storage.")


# RetroArch starts in the existing native session; it cannot hand off to another host.
model = (ROOT / "LiveContainerSwiftUI/Models/LCAppModel.swift").read_text()
rpg_sheet = (VIEWS / "BloomBoxRPGGameLibrarySheet.swift").read_text()
assert "BloomBoxProfileContainerAdapter.containerForLaunch(app: host, explicitlyRequested: nil)" in game_launch
assert "let folder = resolvedFolder" in game_launch
assert "$0.folderName == folder && $0.appIdentifier == bundleID" in game_launch
assert "container.containerGuardEnabled" in game_launch
assert "try await host.launchRetroArchInBloomBox(container: folder, gameURL: request)" in game_launch
assert "host.runApp(" not in game_launch
normal = model.split("func launchRetroArchInBloomBox(", 1)[1].split("static func configureBloomBoxGuestSession()", 1)[0]
assert "runApp(multitask: true, containerFolderName: container," in normal
assert "urlStr: gameURL?.absoluteString, forceJIT: false, requiresBloomBoxSession: true" in normal
session = model.split("if requiresBloomBoxSession {", 1)[1].split("if !requiresBloomBoxSession,", 1)[0]
assert "preferredMultitask, !wantsJIT, let currentDataFolder" in session
assert "bringMultitaskViewToFront(uuid: currentDataFolder)" in session
assert "bloomBoxSendURL($0, toContainer: currentDataFolder)" in session
assert "getContainerUsingLCScheme(withFolderName: currentDataFolder) == nil" in session
assert "UIApplication.shared.open" not in session
assert "!requiresBloomBoxSession,\n            let fn" in model
assert "LCAppModel.configureBloomBoxGuestSession()" in launch_list
assert "try await onTestLaunch(game)\n            dismiss()" in rpg_sheet
print("RetroArch games use the same in-app session as Home and deliver warm URLs only to the selected container.")

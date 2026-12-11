#!/usr/bin/env python3
"""Static safety checks for the guest-app factory-reset action."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ui = (ROOT / "LiveContainerSwiftUI/Views/AppList/AppSettings/LCAppSettingsView.swift").read_text()
reset = (ROOT / "LiveContainerSwiftUI/Views/AppList/AppSettings/BloomBoxAppDataReset.swift").read_text()
container = (ROOT / "LiveContainerSwiftUI/Models/LCContainer.swift").read_text()

# The action is explicit, app-scoped, destructive, and cannot run in the
# background while a guest is running or a data backup/signing is active.
for fragment in (
    'Label(BloomBoxL10n.isEnglish ? "Erase app data and cache" : "Borrar datos y caché"',
    'Button(role: .destructive)',
    'isPresented: $resetDataConfirmation',
    'role: .destructive',
    'model.isAppRunning',
    'model.isSigningInProgress',
    'model.isDataBackupInProgress',
    'let plan = try BloomBoxAppDataReset.plan(',
    'sharedModel.apps + sharedModel.hiddenApps',
    'model.isDataBackupInProgress = true',
    'model.isDataBackupInProgress = false',
    'try await Task.detached(priority: .utility)',
    'BloomBoxAppDataReset.perform(plan)',
):
    assert fragment in ui, fragment

# Host and other app data MUST NOT be touched. No user-provided arbitrary URL
# or remote file is an accepted target. External bookmarks are refused.
for fragment in (
    'BuiltInSideStoreAppInfo',
    'container.storageBookMark == nil && container.resolvedContainerURL == nil',
    'container.isShared ? LCPath.lcGroupDataPath : LCPath.dataPath',
    'expected == actual && actual.deletingLastPathComponent() == base',
    'owner == app.bundleIdentifier',
    'for other in installedApps where other !== app',
    'LCSharedUtils.getContainerUsingLCScheme(withFolderName: folder) == nil',
    'LCContainerInfo.plist',
    'let entries = try fm.contentsOfDirectory(at: target.url,',
    'guard !entries.contains(where: { $0.lastPathComponent.hasPrefix(".BloomBoxReset-") })',
    'for item in entries {',
    'if item.lastPathComponent == "LCContainerInfo.plist" { continue }',
    'try fm.moveItem(at: item, to: stage.appendingPathComponent(item.lastPathComponent))',
    'restore(stages)',
    '"alis": target.folderName',
    'status == errSecSuccess || status == errSecItemNotFound',
):
    assert fragment in reset, fragment

# Regression: the .BloomBoxReset staging directory must never appear in
# the list of entries moved. Snapshot first, create the staging folder second.
assert reset.index("let entries = try fm.contentsOfDirectory(at: target.url,") < reset.index(
    'let stage = target.url.appendingPathComponent(".BloomBoxReset-"'
)
assert reset.index("let stage = target.url.appendingPathComponent") < reset.index(
    "for item in entries {"
)
assert "item == stage" not in reset
assert "for item in try fm.contentsOfDirectory(at: target.url" not in reset

# This is a data reset, not a reinstall or a bulk deletion of the parent
# container or an access-group-wide keychain wipe.
assert 'try fm.removeItem(at: target.url)' not in reset
assert 'fm.removeItem(at: base)' not in reset
assert 'kSecAttrAccessGroup as String' not in reset
assert 'LCContainerInfo.plist' in container
assert 'shared App Groups' in ui or 'App Groups compartidos' in ui
print("PASS: per-app data reset has confirmation, ownership checks and isolated keychain cleanup.")

# Regression: Storage > Installed apps > App details uses the same safe
# guest-data reset as per-app Settings, never a raw directory deletion.
storage_section = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageManagementSections.swift").read_text()
storage_dashboard = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageManagementView.swift").read_text()
for fragment in (
    'Label(BloomBoxL10n.isEnglish ? "Erase app data and cache" : "Borrar datos y caché"',
    'isPresented: $resetConfirmation',
    'role: .destructive',
    'appItem.appModel.appInfo is BuiltInSideStoreAppInfo',
    '!appItem.appModel.isDataBackupInProgress',
    'for: appItem.appModel,',
    'installedApps: sharedModel.apps + sharedModel.hiddenApps',
    'appItem.appModel.isDataBackupInProgress = true',
    'try await Task.detached(priority: .utility)',
    'try BloomBoxAppDataReset.perform(plan)',
    'if needsRefresh { onResetCompleted() }',
):
    assert fragment in storage_section, fragment
assert "try fm.removeItem" not in storage_section
assert "LCInstalledAppsSection(breakdown: model.breakdown, onResetCompleted:" in storage_dashboard
assert "Task { await refresh() }" in storage_dashboard
print("PASS: storage per-app reset is confirmed, isolated and refreshes when returning.")

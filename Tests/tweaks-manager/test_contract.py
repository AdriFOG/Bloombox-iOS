#!/usr/bin/env python3
"""Minimal source contract for the native installed-tweaks manager.

The XCTest/iPhone build still validates SwiftUI and the actual signer.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MANAGER = (ROOT / "LiveContainerSwiftUI/Views/BloomBoxMyTweaksView.swift").read_text()
STORE = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxRemoteStores.swift").read_text()
SETTINGS = (ROOT / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()

for needle in (
    "struct BloomBoxMyTweaksView: View",
    "struct BloomBoxInstalledTweak: Identifiable",
    "static func recordInstalled(",
    "static func setApplied(",
    "static func reapply(",
    "static func update(",
    "static func delete(",
    "BloomBoxProfileThemeBackdrop()",
    '"Aún no tienes tweaks descargados"',
    '"Ningún tweak coincide con la búsqueda"',
    '"Reaplicar en apps activas"',
    '"Eliminar tweak"',
    '"Actualizar tweak"',
    '".confirmationDialog"',
):
    if needle == '".confirmationDialog"':
        assert ".confirmationDialog(" in MANAGER
    else:
        assert needle in MANAGER, needle

assert "app.uiTweakFolder = next.name" in MANAGER
assert "isolatedFolder(for: app)" in MANAGER
assert "try await LCUtils.signTweaks" in MANAGER
assert "guard applied.isEmpty else" in MANAGER
assert "try fm.removeItem(at: master)" in MANAGER
assert "associations.removeValue(forKey: tweak.id)" in MANAGER
assert "files where" not in MANAGER
assert "BloomBoxInstalledTweaks.recordInstalled(entry, from: dest, for: app)" in STORE
assert "assigned.insert(appID(app))" in MANAGER
assert "try writeAssociations(associations)" in MANAGER
assert "Set(associations[name] ?? []).union(linked[name] ?? [])" in MANAGER
assert 'accessibilityIdentifier("bloombox.tweakstore.my-tweaks")' in STORE
assert 'accessibilityIdentifier("bloombox.settings.my-tweaks")' in SETTINGS
assert "BloomBoxMyTweaksView()" in STORE and "BloomBoxMyTweaksView()" in SETTINGS
assert "TweakStore" in MANAGER
# A guest can share a legacy tweak directory with another app. The store
# must never modify that directory or its signed files in place.
assert "BloomBoxInstalledTweaks.isolatedFolder(for: app)" in STORE
assert "app.uiTweakFolder = next.name" in STORE
assert "let folderName = previousFolder" not in STORE
assert "let backup = folder.appendingPathComponent(entry.assetName" not in STORE
assert "!app.isAppRunning, !app.uiIsLocked" in STORE
assert "!app.uiIsLocked" in MANAGER
assert "active.isSubset(of: Set(targets.map(appID)))" in MANAGER
assert "let missing = changed.subtracting(Set(affected.map(appID)))" in MANAGER
assert "static func isolatedFolder(for app: LCAppModel)" in MANAGER
print("Installed tweaks manager: native routes, isolation, guest locks and rollback checks passed")

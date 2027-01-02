#!/usr/bin/env python3
"""Offline contracts for the BloomStorage redesign."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
view = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageManagementView.swift").read_text()
model = (ROOT / "LiveContainerSwiftUI/Models/LCStorageManagementModel.swift").read_text()
sections = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageManagementSections.swift").read_text()
maintenance = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/LCStorageMaintenance.swift").read_text()
wipe = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/BloomBoxStorageFactoryWipe.swift").read_text()
legacy = (ROOT / "LiveContainerSwiftUI/Views/Settings/DataManagement/LCDataManagementView.swift").read_text()
lab = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxLab.swift").read_text()

# Design example sizes must never be copied into the app.
for invented in ("309.5", "126.9", "180.1", "2.5 MB"):
    assert invented not in view, invented
    assert invented not in model, invented

# Real measurements, including the buckets that used to collapse into Other.
for field in (
    "privateContainerSize",
    "sharedContainerSize",
    "librarySize",
    "cacheSize",
    "unidentifiedSize",
    "bloomBoxSize",
    "yourAppsSize",
    "otherFilesSize",
):
    assert field in model, field
assert "Sin identificar" in view
assert "Lo que antes salía como Otro" in view
assert "calculateCacheSize" in model
assert "Library/Caches" in model

# Cleanup reuses the existing maintenance operations and always measures again.
assert "LCStorageMaintenance.clearTemporaryFiles()" in view
assert "LCStorageMaintenance.clearCacheFiles(" in view
assert "await refresh()" in view
assert "error.localizedDescription" in view
assert "Todo limpio" not in view
assert "Clean all deletes cache" in view or "Limpiar todo borra caché y temporales" in view

# Every delete asks first and says what is lost.
assert "pendingClean" in view
assert "role: .destructive" in view
assert "confirmFactoryWipe" in view
assert "cuentas, cookies, emparejamiento y credenciales" in view

# Hidden owner wipe: six taps on the caption, not on the clean button.
assert "secretTaps >= 6" in view
assert "registerSecretTap" in view
assert "bloombox.storage.cleanCaption" in view
assert "BloomBoxStorageFactoryWipe.prepareForHostStart()" in (
    ROOT / "LiveContainerSwiftUI/App/LiveContainerSwiftUIApp.swift"
).read_text()
assert '"alis": folder' in wipe
assert "removeHostKeychain" in wipe
assert "SideStore" in wipe
assert "pairingURL" in wipe
assert "LiveContainer" in wipe
assert "sharedStoreGroup" in wipe
assert "verifyWipe" in wipe
assert "BloomBoxWizardInitialCompletedV1" in wipe
assert "Bundle.main.bundleURL" not in wipe
assert 'case .factory' in lab

# The three existing move actions stay available.
assert "moveAppGroupFolderFromPrivateToAppGroup" in view
assert "moveAppGroupFolderFromAppGroupToPrivate" in view
assert "moveDanglingFolders" in view
assert "moveAppGroupFolderFromPrivateToAppGroup" in maintenance
assert "LCStorageMaintenance.clearTemporaryFiles()" in legacy

# Scroll leaves room for the current bottom menu, and motion can be reduced.
assert "ScrollView" in view
assert view.count("padding(.bottom, 200)") >= 2
assert 'symbol: "shippingbox"' in view and 'symbol: "square.grid.2x2"' in view and 'symbol: "questionmark"' in view
assert "consumeStatus()" in view
assert "accessibilityReduceMotion" in view
assert "BloomBoxL10n.pick" in view
assert "LCInstalledAppsSection" in view
assert "LCStorageSummarySection.displayItems(for: breakdown)" in sections
print("PASS: BloomStorage uses measured sizes, confirmed cleanup, and a scoped owner wipe.")

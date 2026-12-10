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
    "husk.uiIsLocked && !sharedModel.isHiddenAppUnlocked",
    "UserDefaults.sideStoreExist() && sharedModel.multiLCStatus != 2",
    "LCAppSettingsView(model: husk)",
    "BloomSignNativePreferencesView(",
    "BloomSignManagementView(certificates: true)",
    "LCJITLessDiagnoseView()",
    "onSelect(.sidestore)",
):
    assert required in HOST, required

assert "LazyVGrid(columns: columns" not in HOST, "Old large module tiles returned"
assert 'case .specialApps: break' in HOST, "Switch exhaustiveness for future module detail"
assert 'func appHeading(' in UI and 'func specialRow(' in UI
assert UI.count("NavigationLink(") >= 4, "Native destinations must stay reachable"
print("Special apps UI routing, guest protection and host-boundary checks passed")

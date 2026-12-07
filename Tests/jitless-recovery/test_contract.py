#!/usr/bin/env python3
"""Source wiring checks for the iOS 26+ JITLess recovery hotfix.
Physical-device signing and actual certificate availability still require testing.
"""
from pathlib import Path
root = Path(__file__).resolve().parents[2]
def read(path):
    return (root / path).read_text()
util = read("LiveContainerSwiftUI/Utilities/LCUtilsExtensions.swift")
model = read("LiveContainerSwiftUI/Models/LCAppModel.swift")
settings = read("LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift")
account = read("LiveContainerSwiftUI/Views/BloomBox/BloomBoxAppleAccountView.swift")
boot = read("LiveContainer/LCBootstrap.m")
localization = read("LiveContainerSwiftUI/Utilities/Shared.swift")
assert "if !replaceExisting && bloomBoxJITLessCertificatePresent { return true }" in util
assert util.index("certificateTeam == team") < util.index('set(data, forKey: "LCCertificateData")')
assert "guard LCUtils.certificateData() == data, LCSharedUtils.certificatePassword() == password else" in util
assert "for (key, value) in zip(keys, previous)" in util
assert "passwordStatus == errSecItemNotFound" in util
assert 'kSecAttrService as String: "com.kdt.livecontainer"' in util
assert "!(appInfo is BuiltInSideStoreAppInfo)" in model
assert model.index("LCUtils.bloomBoxImportBundledJITLessCertificate()") < model.index("try await signApp(force: false)")
assert "guard ready else" in model
assert "UserDefaults.sideStoreExist() || store == .AltStore || store == .SideStore" in settings
assert "guard let confirmed = await certificateImportFromBuiltInSideStoreAlert.open(), confirmed else { return }" in settings
assert "if !isPreview, #available(iOS 26.0, *)" in account
adapter = read("LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift")
assert "enum BloomBoxGuestSigningSetupAdapter" in adapter
assert "return LCUtils.bloomBoxImportBundledJITLessCertificate()" in adapter
assert "LCUtils" not in account
assert account.count("BloomBoxGuestSigningSetupAdapter.prepareIfNeeded()") >= 3
assert "Configurar automáticamente" in settings
assert 'if url.host == "jitless-setup"' in settings
assert "settingsCategory = .security" in settings
for p in ("LiveContainerSwiftUI/Views/AppList/LCAppListView.swift", "LiveContainerSwiftUI/Views/LCTabView.swift"):
    view = read(p)
    assert "Configurar apps" in view
    assert 'URL(string: "livecontainer://jitless-setup")' in view
assert boot.count("JITLess needs a signing certificate on iOS 26 and later") == 2
assert boot.count("if (!LCSharedUtils.certificatePassword && !isSideStore)") >= 2
for key in ("lc.common.error", "lc.common.ok", "lc.common.copy"):
    assert f'case "{key}":' in localization
print("JITLess recovery source contracts passed")

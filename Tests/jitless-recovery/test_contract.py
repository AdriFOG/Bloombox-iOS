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
assert "if !ready {" in model
assert "delegate?.showJITLessRepairAlert()" in model
assert "guard confirmed else { return }" in model
assert "bloomBoxImportBundledJITLessCertificate(replaceExisting: true)" in model
assert model.index("guard recovered else") < model.index("try await signApp(force: false)")
for alert_path in ("LiveContainerSwiftUI/Views/AppList/LCAppListView.swift",
                   "LiveContainerSwiftUI/Views/LCTabView.swift"):
    alert = read(alert_path)
    assert "bloomBoxIsJITLessCertificateError(errorInfo)" in alert
    assert "Button(LCUtils.bloomBoxJITLessRepairLabel)" in alert
    assert "bloomBoxImportBundledJITLessCertificate(replaceExisting: true)" in alert
    assert "bloomBoxJITLessRepairResult(success)" in alert
assert "UserDefaults.sideStoreExist() || store == .AltStore || store == .SideStore" in settings
assert "guard let confirmed = await certificateImportFromBuiltInSideStoreAlert.open(), confirmed else { return }" in settings
adapter = read("LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift")
wizard = read("LiveContainerSwiftUI/Views/BloomBox/BloomBoxProfileScreens.swift")
# The wizard restores UI choices only. Recovery stays in the guarded host
# paths checked above, never on Continue or on a return from the provider.
assert "BBWizardAccountView(signer: signer, isPreview: isPreview" in wizard
assert "guard !isPreview else { return }" in wizard
assert "BBWizardProgress.restore(" in wizard
assert 'Button("Continuar", action: onNext)' in account.split("struct BBWizardAccountView:")[1]
assert 'SideStoreLink("Iniciar sesión en SideStore", "person.badge.key", .signin)' in account
assert 'BBPanelLink("Abrir cuenta de BariStore", "person.badge.key", "account")' in account
assert account.count(".disabled(isPreview)") >= 2
for source in (account, wizard):
    assert "GuestJITLessSetup.recoverIfMissing(" not in source
    assert "bloomBoxImportBundledJITLessCertificate(" not in source
    assert "BloomBoxAppleAccount.state(" not in source
assert "LCUtils.bloomBoxImportBundledJITLessCertificate()" in adapter
assert "replaceExisting: true" not in adapter
assert boot.count("JITLess needs a signing certificate on iOS 26 and later") == 2
assert boot.count("if (!LCSharedUtils.certificatePassword && !isSideStore && !LCSharedUtils.hasBariJITLess)") >= 2
vault = read("LiveContainerSwiftUI/Utilities/LCUtils.m").split("+ (NSMutableDictionary *)bariQuery")[1].split("+ (NSData *)certificateData")[0]
assert "kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly" in vault
assert "kSecAccessControlUserPresence" in vault
assert "LCCertificatePassword" not in vault and "LCCertificateData" not in vault
assert "NSUserDefaults.lcGuestAppId" in vault and "NSUserDefaults.isLiveProcess" in vault
assert "isEqual:LCSharedUtils.teamIdentifier" in vault
assert "LCSharedUtils.hasBariJITLess" in util
assert "Configurar JITLess con BariStore" in settings
for key in ("lc.common.error", "lc.common.ok", "lc.common.copy"):
    assert f'case "{key}":' in localization
print("JITLess recovery source contracts passed")

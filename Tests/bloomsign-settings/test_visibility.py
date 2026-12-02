from pathlib import Path

root = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
settings = (root / "Settings/LCSettingsView.swift").read_text()
lab = (root / "BloomBox/BloomBoxLab.swift").read_text()
account = (root / "BloomBox/BloomBoxAppleAccountView.swift").read_text()

def block(start, end):
    return settings.split(start, 1)[1].split(end, 1)[0]

main = block("private var applicationSettings:", "private var bloomSignLabSettings:")
advanced = block("private var bloomSignLabSettings:", "private var diagnosticSettings:")
for name in ("BloomSignSourcesView()", "BloomSignSigningAssetsView()", "BloomSignDeveloperInventoryView()", ".customizeProfile", ".disableAnisetteRotation", ".keepScreenAwake", "bloomSignRoute(.manage"):
    assert name not in main, name
    assert name in advanced, name
for name in ("BloomSignNativeAppsView()", "BloomSignManagementView(certificates: true)", "showPairing: true", "BloomSignManagementView(certificates: false)"):
    assert name in main, name
assert "showAdvancedActions: true" in advanced
assert "showAdvancedActions: Bool = false" in account
assert "item != .backup && item != .restore" in account
assert "if labTaps >= 5" in settings and "if labTaps >= 7" not in settings
assert "BloomBoxLabView(signingTools:" in settings
assert "if let signingTools" in lab and "bloombox.lab.bloomsign" in lab
print("BloomSign essentials and Lab-only advanced routes: OK")

assert "BloomSignNativeAppsView(dashboard: true" in settings
assert "LCAppSettingsView(model: app)" in settings
assert "Renovar todas las aplicaciones" in account

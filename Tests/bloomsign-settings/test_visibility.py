from pathlib import Path

root = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
settings = (root / "Settings/LCSettingsView.swift").read_text()
lab = (root / "BloomBox/BloomBoxLab.swift").read_text()
account = (root / "BloomBox/BloomBoxAppleAccountView.swift").read_text()

def block(start, end):
    return settings.split(start, 1)[1].split(end, 1)[0]

main = block("private var installedBloomBoxApps:", "private var bloomSignLabSettings:")
advanced = block("private var bloomSignLabSettings:", "private var diagnosticSettings:")
for name in ("BloomSignSourcesView()", "BloomSignSigningAssetsView()", "BloomSignDeveloperInventoryView()", ".customizeProfile", ".disableAnisetteRotation", ".keepScreenAwake", "bloomSignRoute(.manage"):
    assert name not in main, name
    assert name in advanced, name
for name in ("BloomSignManagementView(certificates: true)", "showPairing: true", "BloomSignManagementView(certificates: false)"):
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

wizard = (root / "BloomBox/BloomBoxProfileScreens.swift").read_text()
adapter = (root / "BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift").read_text()
tabs = (root / "LCTabView.swift").read_text()
assert "case 6:" in wizard and "automationPage" in wizard and "forward(to: 7)" in wizard
for key in ("renewalKey", "installKey", "alertsKey", "cleanupKey"):
    assert key in wizard
assert "app-refresh-host" in adapter and "target == Bundle.main.bundleIdentifier" in adapter
assert "BloomBoxAutomaticPolicy.cleanupKey" in tabs
assert "LCAppSettingsView(model: husk)" in settings

# Both new views must share the availability-guarded modifier; retain iOS 15 support.
assert ".modifier(BloomSignCompatibleListBackground(hide: dashboard))" in account
assert ".modifier(BloomSignCompatibleListBackground(hide: showAutomation))" in account
assert account.count(".scrollContentBackground(") == 1
background = account.split("private struct BloomSignCompatibleListBackground:", 1)[1]
assert "if #available(iOS 16.0, *)" in background
assert background.index("if #available(iOS 16.0, *)") < background.index(".scrollContentBackground(")

# Glass pass is limited to the applications dashboard, its preferences and guest rows.
assert "struct BloomSignGlassListRowBackground: View" in account
assert ".fill(.ultraThinMaterial)" in account.split("struct BloomSignGlassListRowBackground: View", 1)[1]
assert "accessibilityReduceTransparency" in account.split("struct BloomSignGlassListRowBackground: View", 1)[1]
assert account.count(".listRowBackground(dashboard ? BloomSignGlassListRowBackground(accentHex: accentHex) : nil)") == 5
assert account.count(".listRowBackground(showAutomation ? BloomSignGlassListRowBackground(accentHex: accentHex) : nil)") == 5
guest_rows = block("private var installedBloomBoxApps:", "@ViewBuilder private var updateSettings:")
assert guest_rows.count(".listRowBackground(BloomSignGlassListRowBackground(accentHex: settingsProfile.accentHex))") == 3

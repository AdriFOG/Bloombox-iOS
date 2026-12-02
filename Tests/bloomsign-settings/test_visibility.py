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

# Normal dashboards use complete cards; advanced Lab retains native lists.
assert "LazyVStack(alignment: .leading, spacing: 20) { appSections }" in account
assert "LazyVStack(alignment: .leading, spacing: 20) { preferenceSections }" in account
assert "List { appSections }" in account and "Form { preferenceSections }" in account
assert "struct BloomSignGlassCard<Content: View>" in account
assert "shape.fill(.ultraThinMaterial)" in account and "accessibilityReduceTransparency" in account
assert "BloomSignGlassListRowBackground" not in account
assert "BloomSignGlassCard(accentHex: settingsProfile.accentHex)" in settings
assert "case .updates: return AnyView(BloomBoxUpdateView(ownsBackdrop: false))" in settings
assert "private var updateSettings:" not in settings
assert "ManzanaExpiryReminderSettings()" in account and "ManzanaExpiryReminderSettings()" not in settings
assert "if #available(iOS 16.2, *)" in account.split("private var preferenceSections:", 1)[1]
updater = (root / "BloomBox/BloomBoxUpdater.swift").read_text()
assert "Button { clearNotifications() }" in updater
assert "removeAllDeliveredNotifications()" in updater and "removeAllPendingNotificationRequests()" in updater
assert "func clearNotifications()" not in settings

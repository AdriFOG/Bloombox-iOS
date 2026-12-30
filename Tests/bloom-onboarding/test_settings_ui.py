"""Trace Settings through the actual category button and destination."""
from pathlib import Path
views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
settings = (views / "Settings/LCSettingsView.swift").read_text()
main = settings.split("private var mainSettings:")[1].split("private var advancedSettings:")[0]
assert "categoryRow(.advanced," in main and "BBSignerSettings()" not in main
assert "settingsCategory = category" in settings.split("private func categoryRow")[1].split("private var settingsDivider")[0]
assert "case .advanced: return AnyView(BloomSettingsForm { advancedSettings })" in settings
assert settings.count("BBSignerSettings()") == 1
assert "BBSignerSettings()" in settings.split("private var advancedSettings:")[1].split("private var diagnosticSettings:")[0]
card = (views / "BloomBox/BBSigner.swift").read_text().split("struct BBSignerSettings:")[1].split("struct BBPanelLink:")[0]
for child in ("BBSignerChoices(", "BBSigningAccess()", "SideStoreLink(", "BBSignerTools()"):
    assert child in card
assert "BloomSettingsForm { minimalAppearanceRows }" in settings
assert ".listRowBackground(Color.primary.opacity(" in (views / "Settings/BloomSettingsForm.swift").read_text()
apps = settings.split("case .applications:")[-1].split("case .updates:")[0]
assert "SideStoreLink(" in apps and "BBSigningAccess()" in apps
assert ".frame(maxWidth: .infinity, alignment: .leading)" in apps and ".modifier(BloomBoxSettingsBackground())" in apps
assert "BloomHostRenewalCard(bari: usesBari" in apps
assert "bari && canOpen && automatic" in settings and "offered >= 86400" in settings
panel = (views.parents[1] / "Bari/Panel.swift").read_text()
assert 'route == "refreshRegistered"' in panel and 'await run("refresh")' in panel
assert 'route == "renewHost"' in panel and 'requireHost, let package = reply.package, !package.host' in panel
print("PASS Settings > Advanced > Signer and provider links")

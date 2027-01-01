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
assert "SideStoreLink(" in apps and "BloomApplicationActions()" in apps
assert ".frame(maxWidth: .infinity, alignment: .leading)" in apps and ".modifier(BloomBoxSettingsBackground())" in apps
assert "BloomHostRenewalCard(bari: usesBari" in apps
assert "refreshRegistered" not in settings and "presentRefresh()" not in settings
assert "BloomProviderPage.account.route" in settings and "if accountAvailable && usesBari" in settings
assert "BloomBoxRAMPlusView {" in settings and "BloomConnectionHelp()" in settings
nav = (views / "Settings/BloomProviderNavigation.swift").read_text()
ram = (views / "BloomBoxRAMPlusView.swift").read_text()
catalog = (views / "BloomBox/BloomBoxStorefront.swift").read_text()
launcher = (views / "BloomBox/BloomBoxLauncherRoot.swift").read_text()
import re
routes = dict(re.findall(r'case \.(\w+): return "(\w+)"', nav))
expected = dict(account="account", localIPA="picker", apps="apps", expiry="expiry",
                renewal="renewal", daily="refreshRegistered", host="renewHost", memory="ram", network="loopback", help="help")
assert routes == expected
assert "page.present { route in" in nav and "BBSigningPanel(route: target.id)" in nav
for source, actions in [(settings, ["account","localIPA","apps","expiry","renewal","host"]),
                        (ram, ["memory"]), (launcher, ["renewal","host"]), (nav, ["network","help"])]:
    for action in actions:
        assert "BloomProviderButton(." + action + "," in source
assert "let listing = approved" in catalog and "id == item.bundle" in catalog
assert "BloomProviderPage.catalog(id)" in catalog
assert "ashell://baristore%20open%20app." in nav and "installIPA" not in nav
assert "ram.refresh()" in ram and "ram.validation.profileCurrent" in ram
assert "BloomProviderStatus" in nav and ".unverified : nil" in nav
panel = (views.parents[1] / "Bari/Panel.swift").read_text()
assert 'route == "refreshRegistered"' in panel and 'await run("refresh")' in panel
assert 'route == "renewHost"' in panel and 'requireHost, let package = reply.package, !package.host' in panel
pages = (views.parents[1] / "Bari/BloomProviderPages.swift").read_text()
controls = (views.parents[1] / "Bari/Files.swift").read_text()
assert 'route == "picker"' in panel and "requestLocalIPA = true" in panel
assert ".task(id: model.requestLocalIPA)" in controls and ".fileImporter(" in controls
assert 'readOnly: model.destination == "expiry"' in panel
assert 'if !readOnly' in pages and 'Button("Renovar todas")' in pages
assert "BloomProviderPage.shouldOffer" in settings and "BloomProviderPage.daily.route" in settings
assert 'Desbloquear y renovar' in panel and "BloomPackagePage(model:" in panel
print("PASS Settings > Advanced > Signer and provider links")

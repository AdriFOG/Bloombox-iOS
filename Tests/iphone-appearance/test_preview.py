"""Source contract for the settings entry point and per-profile preview controls."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
settings_dir = root / "LiveContainerSwiftUI/Views/Settings"
settings = (settings_dir / "LCSettingsView.swift").read_text()
preview = (settings_dir / "BloomBoxIPhoneAppearanceView.swift").read_text()
main = settings.split("private var mainSettings", 1)[1].split("private var appearanceSettings", 1)[0]
personalization = settings.split("private var appearanceSettings", 1)[1].split("private var installedBloomBoxApps", 1)[0]

assert "Apariencia del iPhone" in settings or "Apariencia del iPhone" in preview
shortcut = settings.split("private func launcherAppearanceShortcut", 1)[1].split("private var minimalAppearanceRows", 1)[0]
assert "launcherAppearanceShortcut(inMain: true)" in main
assert "launcherAppearanceShortcut(inMain: false)" in personalization
assert "BloomBoxIPhoneAppearanceView()" not in personalization
assert "BloomBoxIPhoneAppearanceView()" in shortcut.split("default:", 1)[1]
assert "bloombox.settings.iphone-appearance" in shortcut.split("default:", 1)[1]
assert 'if barMode == "gamebox" { return "gamebox" }' in main
assert 'return barLauncher == "minimal" ? "minimal" : "ios"' in main
assert 'Form { minimalAppearanceRows }' in shortcut.split('case "minimal":', 1)[1].split('case "gamebox":', 1)[0]
assert 'openPersonalization("gamebox-appearance")' in shortcut.split('case "gamebox":', 1)[1].split('default:', 1)[0]
bloom = settings_dir.parent / "BloomBox"
assert 'destination == "gamebox-appearance", mode == "gamebox"' in (bloom / "BloomBoxLauncherRoot.swift").read_text()
assert 'note.object as? String == "gamebox-appearance" { openThemeGallery() }' in (bloom / "BloomBoxGameBoxV2Screen.swift").read_text()
assert "BloomBoxLaunchPreferences.homeAppearanceKey" in (preview + settings)
assert "BloomBoxProfileStore.activeKey" in (preview + settings)
for flag in ("dockStyle", "novaSearchBar", "novaDrawer", "novaTopBar", "mediaBar", "mediaPosition", "barPosition"):
    assert flag in preview, flag
    assert flag not in personalization, f"{flag} still has duplicated controls"
assert "ReduceMotion" in preview or "reduceMotion" in preview
assert "BloomBoxTopBarSettings(launcher: \"nova\")" in preview or "BloomBoxTopBarSettings(launcher: \"nova\")" in personalization
assert not re.search(r"\b(requestLaunch|launchLibraryKey|openDrawer|launchWithJIT)\s*\(", preview)
assert 'Style.read(stylesData, legacy:' in preview and 'profiles[profileID]' in preview
assert "values[profileID] = updated" in preview
assert "stylesData = encoded" in preview
assert r"\Style.novaDrawer" in preview
assert ".allowsHitTesting(false)" in preview
assert "sample icons" in preview
assert 'BloomBoxL10n.pick(spanish, english' in preview and 'en ? "' not in preview
for language in ["en", "pt_BR"]:
    strings = (root / "Resources" / (language + ".lproj") / "Localizable.strings").read_text()
    keys = set(re.findall(r'^"([^"]+)"\s*=', strings, re.M))
    for key in re.findall(r'\bt\("([^"]+)"', preview):
        assert key in keys, (language, key)
home = (bloom / "BloomBoxHomeScreen.swift").read_text()
composition = (bloom / "BloomBoxHomeComposition.swift").read_text()
for host in (preview, home):
    assert "BloomBoxHomeComposition(" in host and "BloomBoxHomeWallpaper(" in host
    assert "BloomBoxHomeDrawerGrid(" in host and "BloomBoxHomeDockSurface(" in host
for key in ("showsGreeting", "showsDate", "showsWeather", "greeting", "dockStyle"):
    assert key in preview and key in composition
assert r"position: \.barPosition" in preview and r"position: \.mediaPosition" in preview
assert r"enabled: \.novaSearchBar" in preview and r"enabled: \.mediaBar" in preview
assert r"selection: binding(\.dockStyle)" in preview
assert 'phrase("Translúcido", "Translucent", "Translúcido")' in preview
assert 'phrase("Encima del Dock", "Above Dock", "Acima do Dock")' in preview
assert 'phrase("Debajo del Dock", "Below Dock", "Abaixo do Dock")' in preview
assert "preview: true, moveGreeting:" in preview and "}, search: {})" in preview
assert "binding(\\.widgets.greetingPosition).wrappedValue = position" in preview
assert "extraPhrase(at: index)" in preview and "Widgets.rotationOptions" in preview
assert ".background {\n                if style.widgets.showsGreeting && !preview" in composition
assert ".highPriorityGesture(DragGesture" in composition and ".accessibilityAdjustableAction" in composition
assert "running: active && scene == .active && move == nil" in composition
assert 'addPlacedWidget("weather")' in home
assert 'if widget.kind == "weather"' in home and "BloomBoxHomeWeatherBadge" in home
assert "if let icon, let artwork = icon.image" in composition
assert 'style.city.isEmpty ? "location.slash" : "minus.circle"' in composition
assert "let refreshesWeather = widget.kind == \"weather\" && !editing && widget.tapActionKey == nil" in home
assert ".allowsHitTesting(refreshesWeather)" in home and "if !refreshesWeather {" in home
assert composition.count(".id(profile)") == 2
assert ".onChange(of: phrases) { _ in index = 0 }" in composition
assert "if kind == \"weather\" { widget.glass = false }" in home
assert "BloomBoxHomePlayer(" in composition and ".disabled(editing)" in composition
assert "cherryBloomOptions" not in preview and "bloombox.appearance.cherrybloom." not in preview
assert 'CLLocationManager' not in (bloom / "BloomBoxHomeWeather.swift").read_text()
assert 'BloomBoxIPhoneAppearanceView()' in home
print("PASS: Settings and Customize use the shared, inert iOS Home preview and manual city.")

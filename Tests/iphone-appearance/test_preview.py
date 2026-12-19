"""Source contract for the settings entry point and per-profile preview controls."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
settings_dir = root / "LiveContainerSwiftUI/Views/Settings"
settings = (settings_dir / "LCSettingsView.swift").read_text()
preview = (settings_dir / "BloomBoxIPhoneAppearanceView.swift").read_text()
main = settings.split("private var mainSettings", 1)[1].split("private var appearanceSettings", 1)[0]
personalization = settings.split("private var appearanceSettings", 1)[1].split("private func bloomSignRoute", 1)[0]

assert "Apariencia del iPhone" in settings or "Apariencia del iPhone" in preview
assert "BloomBoxIPhoneAppearanceView()" in main
assert "BloomBoxIPhoneAppearanceView()" in personalization
assert "bloombox.settings.iphone-appearance" in main
assert "BloomBoxLaunchPreferences.homeAppearanceKey" in (preview + settings)
assert "BloomBoxProfileStore.activeKey" in (preview + settings)
for flag in ("novaDock", "novaSearchBar", "novaDrawer", "novaTopBar"):
    assert flag in preview, flag
    assert flag not in personalization, f"{flag} still has duplicated controls"
assert "ReduceMotion" in preview or "reduceMotion" in preview
assert "BloomBoxTopBarSettings(launcher: \"nova\")" in preview or "BloomBoxTopBarSettings(launcher: \"nova\")" in personalization
assert not re.search(r"\b(requestLaunch|launchLibraryKey|openDrawer|launchWithJIT)\s*\(", preview)
assert "stylesData)[profileID]" in preview
assert "profiles[profileID] = updated" in preview
assert "stylesData = encoded" in preview
assert r'if path == \.novaDrawer { showingDrawer = true }' in preview
assert r"else if path == \.novaDock || path == \.novaSearchBar { showingDrawer = false }" in preview
assert ".allowsHitTesting(false)" in preview
assert "sample icons" in preview
print("PASS: iPhone appearance preview is connected to profile-backed controls and cannot launch apps.")

# CherryBloom controls are not wired to the launcher in 5.0. Keep stored
# preference compatibility for existing profiles/themes without exposing UI.
assert 'struct BloomBoxCherryBloomPreferences: Codable, Equatable' in preview
assert 'static let storageKey = "BloomBoxCherryBloomPreferencesV1"' in preview
for key in ("showsPlayer", "showsGreeting", "greeting", "showsWeather", "showsDate"):
    assert f"var {key} =" in preview, key
assert "cherryBloomOptions" not in preview
assert "bloombox.appearance.cherrybloom." not in preview
print("PASS: unfinished CherryBloom controls are hidden without removing saved preferences.")

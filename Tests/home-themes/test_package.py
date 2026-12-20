"""Compile the store's actual capture/read/apply code. Stub iOS-only media codecs and app-group IDs."""
from pathlib import Path
import tempfile, subprocess

root = Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
store = (views / "BloomBoxThemeStore.swift").read_text()
home = (views / "BloomBox/BloomBoxHomeScreen.swift").read_text()
appearance = (views / "Settings/BloomBoxIPhoneAppearanceView.swift").read_text()
assert "BloomBoxThemeActions()" in appearance and "BloomBoxThemeActions(onSaved: refresh)" in store
assert "BloomBoxThemeLibrary.save(data, named: title" in store and "try onApply(BloomBoxThemeLibrary.readFile(selected))" in store
assert "try applyImportedTheme(data)" in home and "try BloomBoxThemePackage.apply(" in home
assert home.count("currentThemeData(localRecovery: true)") == 1
assert "kCGImagePropertyGPSDictionary" in store and ".commonKeyLocation" in store
assert 'if recovery {' in store and 'safe.hasPrefix("Recovery")' in store
source = store[store.index("enum BloomBoxThemePackage {"):store.index("enum BloomBoxThemeLibrary {")]
with tempfile.TemporaryDirectory() as folder:
    temp = Path(folder)
    test = temp / "main.swift"
    test.write_text("import Foundation\n" + source + (root/"Tests/home-themes/fixture.swift").read_text())
    yellow = temp / "YellowBowser.bbtheme"
    yellow.write_bytes(b"".join(p.read_bytes() for p in sorted((root/"ThemeSources").glob("YellowBowser.part*"))))
    models = [views/"BloomBox"/(name + ".swift") for name in
              ("BloomBoxLauncherPreferences", "BloomBoxHomeLayout", "BloomBoxWidgetLayout")]
    subprocess.run(["swiftc", *models, test, "-o", temp/"themes"], check=True)
    subprocess.run([temp/"themes", temp, root/"Resources/StarterThemes/KirbyPink.bbtheme", yellow], check=True)

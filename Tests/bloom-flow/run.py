"""Run the actual pure-Swift motion model and verify its Minimal-only wiring."""
from pathlib import Path
import subprocess
import sys
import tempfile

tests = Path(__file__).resolve().parent
root = tests.parents[1]
views = root / "LiveContainerSwiftUI/Views"
bloom = views / "BloomBox"
model = (bloom / "BloomFlowModel.swift").read_text()
view = (bloom / "BloomFlowView.swift").read_text()
home = (bloom / "BloomBoxMinimalView.swift").read_text()
settings = (views / "Settings/LCSettingsView.swift").read_text()
assert home.count("BloomFlowMinimalBackground(") == 1
assert "homeVisible: activeTab == .inicio && sharedModel.selectedTab == .apps" in home
assert "visible: homeVisible && !installing" in view and "if visible {" in view
assert "suspended: covered" in view and "visible: visible && !suspended" in view
assert "minimumInterval: 1 / BloomFlowMath.framesPerSecond, paused: currentRate == 0" in view
assert "NSProcessInfoPowerStateDidChange" in view and "accessibilityReduceMotion" in view
assert "rendersAsynchronously: false" in view and ".drawingGroup(" not in view
assert "clock.setRate(currentRate, at:" in view.split(".onAppear {", 1)[1].split(".onChange", 1)[0]
assert "accessibilityReduceTransparency" in home and "translucent: usesFlowGlass" in home
assert ".opacity(translucent ? 0.82 : 1)" in home and "tint.panel.opacity(usesFlowGlass" in home
assert "MinimalDrawerHandleStyle(tint: tint.panel.opacity(usesFlowGlass ? 0.85 : 1)" in home
assert view.index(".frame(width: raster.width, height: raster.height)") < view.index(".scaleEffect(x: size.width")
assert "accessibilityHidden(true)" in view and ".allowsHitTesting(false)" in view
assert "BloomFlowSettingsView()" in settings.split("private var minimalAppearanceRows", 1)[1].split("private var appearanceSettings", 1)[0]
for name in ("BloomBoxMinimalMotion.swift", "BloomBoxLauncherRoot.swift", "BloomBoxGameBoxV2Screen.swift",
             "BloomBoxNewsPage.swift", "BloomDownload.swift"):
    assert "BloomFlow" not in (bloom / name).read_text(), name
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "scenarios.swift"
    path.write_text(model + "\n" + (tests / "Scenarios.swift").read_text())
    subprocess.run([sys.argv[1] if len(sys.argv) > 1 else "swift", "-module-cache-path", directory, str(path)], check=True)

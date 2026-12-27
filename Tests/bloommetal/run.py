"""Local-only validation. No Xcode project build, IPA, network or workflow."""
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
tests = root / "Tests/bloommetal"
source = root / "LiveContainerSwiftUI/BloomMetal"
views = root / "LiveContainerSwiftUI/Views"
bloom = views / "BloomBox"
policy = source / "BloomMetalPolicy.swift"
scene = source / "BloomMetalScene.swift"
renderer = source / "BloomMetalRenderer.swift"
lab = source / "BloomMetalLab.swift"
settings = source / "BloomMetalSettings.swift"
panel = bloom / "BloomBoxModulesAndJIT.swift"
dashboard = bloom / "BloomControlDashboard.swift"
app = views / "AppList/AppSettings/LCAppSettingsView.swift"


def run(*args):
    subprocess.run([str(arg) for arg in args], cwd=root, check=True)


if sys.argv[1:] not in ([], ["--apple"]):
    sys.exit("usage: python3 Tests/bloommetal/run.py [--apple]")

# Parse the SDK 26 branch even when the local Swift parser predates 6.2.
with tempfile.TemporaryDirectory() as scratch:
    enabled = Path(scratch) / "Interpolation.swift"
    enabled.write_text(renderer.read_text().replace("#if compiler(>=6.2)", "#if true"))
    run("swiftc", "-frontend", "-parse", "-swift-version", "5", enabled)

run("swiftc", "-frontend", "-parse", "-swift-version", "5",
    *sorted(source.glob("*.swift")), panel, dashboard, app, tests / "AppleSmoke.swift")
assert "BloomMetalModule()" in panel.read_text()
assert "detail(.bloomMetal)" in dashboard.read_text()
assert "BloomMetalAppSettings(model: model)" in app.read_text()
all_source = "\n".join(p.read_text() for p in source.glob("*.swift"))
for forbidden in ("CADisplayLink", "CAMetalDisplayLink", "MTKView", "Timer.", "runApp(",
                  "launchRetroArch", "method_exchangeImplementations", "dlopen(", "URLSession",
                  "FileManager", "appGroupUserDefault", "UIApplication.shared.open"):
    assert forbidden not in all_source, forbidden
assert "BloomMetal" not in (root / "LiveContainerSwiftUI/Models/LCAppModel.swift").read_text()
assert "UIApplication.didReceiveMemoryWarningNotification" in lab.read_text()
assert "Task.detached" in lab.read_text() and "onDisappear" in lab.read_text()
assert "fx.prevColorTexture" in renderer.read_text() and "fx.shouldResetHistory" in renderer.read_text()
assert "fx.motionTexture" in renderer.read_text() and "fx.depthTexture" in renderer.read_text()
assert "Task" not in policy.read_text()
print("BloomMetal syntax and integration boundaries OK", flush=True)
with tempfile.TemporaryDirectory() as tmp:
    for name, unit in [("Policy", policy), ("Scene", scene)]:
        binary = Path(tmp) / name
        run("swiftc", "-swift-version", "5", "-parse-as-library", unit, tests / (name + "Tests.swift"), "-o", binary)
        run(binary)
    if "--apple" in sys.argv:
        if platform.system() != "Darwin" or platform.machine() != "arm64":
            sys.exit("--apple needs an Apple silicon Mac with Xcode 26 or newer")
        # Type-check real Apple interfaces first. This does not build an app.
        run("xcrun", "--sdk", "iphoneos", "swiftc", "-swift-version", "5", "-typecheck",
            "-target", "arm64-apple-ios16.0", policy, scene, renderer)
        binary = Path(tmp) / "AppleSmoke"
        run("xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5", "-parse-as-library",
            "-target", "arm64-apple-macosx13.0", policy, scene, renderer, tests / "AppleSmoke.swift", "-o", binary)
        run(binary)
    else:
        print("SKIP: Apple API type-check and GPU smoke test require --apple")

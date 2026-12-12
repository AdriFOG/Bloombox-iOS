from pathlib import Path

views = Path("LiveContainerSwiftUI/Views/AppList")
settings = (views / "AppSettings/LCAppSettingsView.swift").read_text()
share = Path("ShareExtension/ShareExtensionViewModel.swift").read_text()
assert "LCAppSettingsView(model: app)" in (views / "LCAppListView.swift").read_text()
assert r"\(model.bundleIdentifier):\(path)" in settings
assert r"\(app.bundleIdentifier):\(app.relativeBundlePath)" in share
assert "let guest = uniqueIdentifier(for: app)" in share
for kind, flag in [("file", "file"), ("url", "link")]:
    key = f'"BloomBox.Share.{flag}.' + r'\(guest)"'
    assert f"AppStorage(wrappedValue: true, {key}, store: LCUtils.appGroupUserDefault)" in settings
    assert f"case .{kind}: key = {key}" in share
launch = share.split("func launch(app: ShareApp, container:", 1)[1]
assert launch.index("Self.authenticateUser()") < launch.index("defaults.bool(forKey: key)") < launch.index("try preparePayloadForLaunch()") < launch.index("payloadHandedOff = true")
assert "model.uiDontInjectTweakLoader" in settings
print("Per-guest share routes passed")

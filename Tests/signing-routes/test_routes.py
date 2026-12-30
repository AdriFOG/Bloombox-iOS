"""No third signer in user routes, resources, native bridges or packaged guest inputs."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
for folder in ("LiveContainerSwiftUI", "LiveContainer", "Resources", "SideStoreSupport", "Vendor", "Bari"):
    for path in (root / folder).rglob("*"):
        assert "bloomsign" not in path.name.lower(), path
        if path.suffix in {".swift", ".m", ".mm", ".h", ".strings", ".plist", ".py"} and path.is_file():
            assert b"bloomsign" not in path.read_bytes().lower(), path

views = root / "LiveContainerSwiftUI/Views"
tools = (views / "BloomBox/BBSigner.swift").read_text()
adapter = (views / "BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift").read_text()
policy = (views.parent / "Utilities/BloomBoxAccountPolicy.swift").read_text()
for destination in re.findall(r"case (.*)", policy.split("enum Destination:")[1].split("}")[0]):
    for route in destination.split(", "):
        assert "." + route + ")" in tools, route
assert "BBBariTools()" in tools and "BBSigningAccess()" in tools
assert "SideStoreLink" not in tools.split("struct BBBariTools:")[1].split("struct SideStoreLink:")[0]
assert "BuiltInSideStoreAppInfo.shared" in adapter and "UIApplication.shared.open" not in adapter
assert "bloomBoxImportBundledJITLessCertificate" in (views.parent / "Models/LCAppModel.swift").read_text()
assert "SideStoreGuestInstall.submit(staged)" in (views / "BloomBoxRAMPlusView.swift").read_text()
assert "BBSignerTools()" in (views / "BloomBox/BloomBoxLauncherRoot.swift").read_text()
assert "BBSignerTools()" in (views / "Settings/LCSettingsView.swift").read_text()
print("PASS: two signing providers, guest-only SideStore routes and independent JITLess")

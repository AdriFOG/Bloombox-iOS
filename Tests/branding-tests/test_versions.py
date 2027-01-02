"""Verify internal host, extension and branding input without building an IPA."""
from pathlib import Path
import plistlib
import re

root = Path(__file__).resolve().parents[2]
tag = (root / "BLOOMBOX_VERSION").read_text().strip()
version = re.fullmatch(r"v([0-9]+)\.([0-9]+)\.([0-9]+)", tag)
assert version, tag
major, minor, patch = map(int,version.groups())
host, widget = (plistlib.loads((root/path/"Info.plist").read_bytes())
                for path in ("LiveContainer", "ManzanaExpiryWidget"))
for info in [host,widget]:
    assert info["CFBundleShortVersionString"] == tag[1:]
    assert info["CFBundleVersion"] == host["CFBundleVersion"]
    assert int(info["CFBundleVersion"]) >= major * 10000 + minor * 1000 + patch * 100
    assert info.get("BloomBoxReleaseTag",tag) == tag
brand = (root/"Scripts/brand-bloombox-final-ipa.py").read_text()
assert 'pathlib.Path("BLOOMBOX_VERSION").read_text().strip()' in brand
assert 'info["BloomBoxBuildCommit"] = sha' in brand and 'info["BloomBoxBuildDate"]' in brand
settings = (root/"LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
assert "updater.installedTag" in settings and '"CFBundleShortVersionString"' in settings
print("PASS: version and build inputs, settings fallback and branding metadata",tag, host["CFBundleVersion"])

"""Inspect the unpacked IPA, including universal binaries, without parsing file(1) output."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys

MAGIC = {bytes.fromhex(x) for x in ("feedface", "feedfacf", "cafebabe", "cafebabf")}
MAGIC |= {b[::-1] for b in MAGIC}


def binaries(root):
    for file in root.rglob("*"):
        if file.is_file():
            with file.open("rb") as stream:
                if stream.read(4) in MAGIC:
                    yield file.resolve()


def check(host):
    host = host.resolve()
    ext = host / "PlugIns/BloomBari.appex"
    libs = host / "Frameworks"
    info = plistlib.loads((host / "Info.plist").read_bytes())
    spec = plistlib.loads((ext / "Info.plist").read_bytes())
    assert spec["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".BloomBari"
    assert spec["CFBundleVersion"] == info["CFBundleVersion"]
    assert spec["NSExtension"]["NSExtensionPrincipalClass"] == "BloomBariController"
    assert "audio" in info["UIBackgroundModes"] and info["NSLocalNetworkUsageDescription"]
    assert not any(ext.rglob("baristore")) and not any(ext.rglob("*.so"))
    for path in host.rglob("*"):
        assert "bloomsign" not in path.name.lower(), path
        if path.is_file():
            raw = path.read_bytes().lower()
            assert b"bloomsign" not in raw and "bloomsign".encode("utf-16le") not in raw, path
    found = set(binaries(host))
    assert ext / "BloomBari" in found and libs / "Python.framework/Python" in found
    markers = list(ext.rglob("*.fwork"))
    assert markers, "No native Python extensions"
    for marker in markers:
        binary = (ext / marker.read_text().strip()).resolve()
        assert binary in found and binary.parent.parent == libs, marker
        assert (binary.parent / "Info.plist").is_file(), binary
    assert libs / "SideStoreApp.framework/SideStore" in found
    assert libs / "SideStoreSupport.framework/SideStoreSupport" in found
    for file in sorted(found & ({ext / "BloomBari"} | set(libs.glob("BBPy.*.framework/BBPy.*")))):
        linked = subprocess.check_output(["otool", "-L", file])
        if re.search(rb"SideStore|BloomSign|ManzanaExpiry", linked, re.I):
            raise ValueError("Unexpected linked dependency: " + str(file))
    print(f"Verified {len(found)} Mach-O binaries and {len(markers)} Python modules")


if __name__ == "__main__":
    check(Path(sys.argv[1]))

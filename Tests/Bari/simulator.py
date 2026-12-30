"""iOS Simulator smoke test. No guest, Apple ID or personal data."""
import json
from pathlib import Path
import platform
import plistlib
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "Bari"))
from build import stage, HERE as SRC

sys.path.insert(0, str(SRC / "Runtime"))
from versions import PINS


def run(*args, timeout=180):
    subprocess.run(args, check=True, timeout=timeout)


def smoke(tmp):
    host = tmp / "Probe.app"
    host.mkdir()
    (host / "Info.plist").write_bytes(plistlib.dumps(dict(CFBundleIdentifier="org.bloom.smoke",
        NSLocalNetworkUsageDescription="Test", CFBundleVersion="1", CFBundleShortVersionString="1.0")))
    ios, ext = stage(host, tmp, tmp / "deps", simulator=True)
    # The downloaded archive is an input to the simulator only. It is not
    # committed, shared with the archive job, cached or published.
    run("curl", "-fLsS", "--retry", "3", "https://codeload.github.com/barismd/BariStore/zip/" +
        PINS["1.7.5"][0], "-o", tmp / "upstream.zip")
    with (ext / "bloom_bari.py").open("a") as driver:
        driver.write("\n" + (HERE / "probe.py").read_text())
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    for fw in (host / "Frameworks").glob("*.framework"):
        run("codesign", "--force", "--sign", "-", fw)
    exe = ext / "Probe"
    run("xcrun", "clang", "-target", platform.machine() + "-apple-ios17.4-simulator", "-isysroot", sdk, "-F", ios,
        "-I", SRC, "-DBARI_TEST", SRC / "Engine.c", "-x", "objective-c", HERE / "probe.c",
        "-framework", "Python", "-framework", "UIKit", "-framework", "Foundation",
        "-Wl,-rpath,@executable_path/../../Frameworks", "-o", exe)
    run("codesign", "--force", "--sign", "-", exe)
    devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
    device = next(d["udid"] for k in sorted(devices["devices"], reverse=True) if ".iOS-" in k
                  for d in devices["devices"][k] if d["name"].startswith("iPhone"))
    run("xcrun", "simctl", "bootstatus", device, "-b", timeout=600)
    try:
        run("xcrun", "simctl", "spawn", device, exe, ext, tmp, timeout=360)
    finally:
        run("xcrun", "simctl", "shutdown", device)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        smoke(Path(folder).resolve())

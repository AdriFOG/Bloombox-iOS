"""Exercise the production extractor against disposable archives on macOS."""
import subprocess
import tempfile
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
source = root / "LiveContainerSwiftUI/Utilities"
with tempfile.TemporaryDirectory() as directory:
    tmp = Path(directory)
    binary = tmp / "extract-test"
    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-I", str(source),
                    str(Path(__file__).with_name("main.m")), str(source / "unarchive.m"),
                    "-framework", "Foundation", "-larchive", "-o", str(binary)], check=True)
    archive = tmp / "fixture.ipa"
    name = "Payload/Fixture.app/data"
    data = bytes(range(256)) * 8192
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as out:
        out.writestr(name, data)
    def run(folder, mode="normal"):
        return subprocess.run([binary, archive, folder, mode]).returncode

    success = tmp / "success"
    success.mkdir()
    assert run(success) == 0 and (success / name).read_bytes() == data
    cancelled = tmp / "cancelled"
    cancelled.mkdir()
    assert run(cancelled, "cancel") != 0 and not list(cancelled.iterdir())
    blocked = tmp / "blocked"
    blocked.mkdir()
    # libarchive may legitimately replace an intermediate regular file with a directory.
    # A single component longer than the filesystem limit reliably fails at write time.
    with zipfile.ZipFile(archive, "w") as out:
        out.writestr("Payload/" + "x" * 4096, data)
    assert run(blocked) != 0
    archive.write_bytes(b"invalid IPA")
    assert run(cancelled) != 0
print("PASS: extraction, cancellation, output failure and invalid IPA")

"""Interpret production Swift with loopback transport and fixtures instead of Apple UI/Network."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Barrier, Thread
from io import BytesIO
from zipfile import ZipFile
import os
import subprocess
import sys

here = Path(__file__).resolve().parent
views = here.parents[1] / "LiveContainerSwiftUI/Views/BloomBox"
def read(name):
    return (views / (name + ".swift")).read_text()

def part(text, start, end):
    return text[text.index(start):text.index(end, text.index(start))]

# Neither successful response can finish unless both requests are in flight.
pair = Barrier(2, timeout=8)
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path in ("/Test.ipa", "/Test.zip"):
            pair.wait()
        ok = self.path != "/Fail.ipa"
        payload = b"PK-test!" if self.path.endswith(".ipa") else b"ROM-test"
        if self.path.endswith(".zip"):
            buffer = BytesIO()
            with ZipFile(buffer, "w") as archive:
                if self.path == "/Test.zip":
                    archive.writestr("Test.gba", payload)
                else:
                    archive.writestr("A.ipa", b"PK-test!")
                    archive.writestr("B.tipa", b"PK-test!")
            payload = buffer.getvalue()
        if self.path.endswith(".apk"):
            payload = b"APK-test"
        header = b"HTTP/1.1 200 OK" if ok else b"HTTP/1.1 503 Unavailable"
        header += b"\r\nContent-Type: application/octet-stream\r\n"
        if self.path.endswith(".ipa"):
            header += b"Content-Length: 8\r\n"
        self.send_response(200)
        self.end_headers()
        self.wfile.write(header + b"\r\n" + payload)

fetch = read("BloomBoxPublicFetch")
mini = read("BloomBoxMiniDownload")
community = read("BloomBoxCommunityView")
store = read("BloomBoxFileStore").split("/// Discovers Husk")[0]
store = store.replace("FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first",
                      "Optional(LCPath.docPath)")
reader = part(fetch, "    struct Reader", "    // Every mutable field")
if sys.platform == "linux":
    # Same Corelibs Foundation HTTP line-control workaround as Tests/drive-rom.
    reader = reader.replace(
        "let raw = String(data: buffer[..<end.lowerBound], encoding: .isoLatin1) else { throw Failure.response }",
        "true else { throw Failure.response }\n"
        "                let raw = String(String.UnicodeScalarView(buffer[..<end.lowerBound].map { Unicode.Scalar($0) }))")
source = "\n".join([
    (here / "Fixtures.swift").read_text(),
    part(read("DownloadUI/StoreIconView"), "enum BloomDownloadArtwork", "@MainActor"),
    "extension BBPublicFetch {",
    part(fetch, "    enum Failure", "    static func valid("),
    part(fetch, "    static func spaceFits", "    struct Reader"), reader, "}",
    "func resolveDriveURL" + read("BloomBoxStoreIndex").split("func resolveDriveURL", 1)[1],
    store, read("BloomBoxDownloadArchive"), read("BloomBoxRPGGameLibrary"), read("BloomBoxRPGLegacyLaunch"),
    read("BloomBoxMiniDownloadPolicy"), read("BloomDownload").replace("import Combine", ""),
    part(mini, "final class BBMiniDownloadFile", "private enum BBMiniImportKey"),
    part(mini, "struct BBMiniDownloadCandidate", "struct BBMiniDownloadSheet"),
    part(mini, "struct BBMiniDownloadRequest", "private struct BBMiniDownloadRoute"),
    part(mini, "private struct BBAppDownload", "// Web content").replace(
        "FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first", "Optional(LCPath.docPath)"),
    part(community, "private struct BBROMDownload", "/// The main BloomBox window"),
    (here / "Scenarios.swift").read_text(),
])
with TemporaryDirectory() as tmp, ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    script = Path(tmp) / "Scenarios.swift"
    script.write_text(source)
    bridge = views.parents[1] / "Utilities/BloomBoxDownloadArchive.h"
    libraries = ["-larchive"]
    if sys.platform == "linux":
        bridge = here.parent / "download-archives/LinuxBridge.h"
        # A versioned runtime library is sufficient on Debian without the dev package.
        listing = subprocess.check_output(["ldconfig", "-p"], text=True)
        library = next(line.split(" => ")[1] for line in listing.splitlines() if "libarchive.so." in line)
        (Path(tmp) / "libarchive.so").symlink_to(library)
        libraries = ["-L", tmp, "-larchive"]
    subprocess.run(["swift", "-import-objc-header", str(bridge), *libraries,
                    str(script), tmp, str(server.server_port)], check=True,
                   timeout=120, env={**os.environ, "TMPDIR": tmp})
    server.shutdown()

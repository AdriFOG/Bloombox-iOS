"""Portable Drive resolver and HTTP response checks; no live requests."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[2]
bloom = root / "LiveContainerSwiftUI/Views/BloomBox"
source = (bloom / "BloomBoxStoreIndex.swift").read_text().split("func resolveDriveURL", 1)[1]
fetch = (bloom / "BloomBoxPublicFetch.swift").read_text()
reader = fetch[fetch.index("    struct Reader"):fetch.index("    // Every mutable field")]
if sys.platform == "linux":
    # Corelibs Foundation's ISO-8859-1 decoder rejects HTTP line controls.
    # Use the byte-for-byte ISO-8859-1 mapping for these portable fixtures.
    reader = reader.replace(
        "let raw = String(data: buffer[..<end.lowerBound], encoding: .isoLatin1) else { throw Failure.response }",
        "true else { throw Failure.response }\n"
        "                let raw = String(String.UnicodeScalarView(buffer[..<end.lowerBound].map { Unicode.Scalar($0) }))",
    )
kinds = fetch[fetch.index("    enum Failure"):fetch.index("    static func valid(")]
with TemporaryDirectory() as tmp:
    temp = Path(tmp)
    (temp / "Sources.swift").write_text(
        "import Foundation\nfunc resolveDriveURL" + source + "\nenum BBPublicFetch {\n" + kinds + reader + "}\n"
    )
    main = Path(__file__).with_name("main.swift").read_text()
    (temp / "main.swift").write_text(main)
    subprocess.run(["swiftc", str(temp / "Sources.swift"), str(temp / "main.swift"), "-o", str(temp / "drive")], check=True)
    subprocess.run([str(temp / "drive")], check=True)

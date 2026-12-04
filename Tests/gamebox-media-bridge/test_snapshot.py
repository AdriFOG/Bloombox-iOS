#!/usr/bin/env python3
"""Compile the exact Foundation-only snapshot model; no iOS device claims."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
screen = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxGameBoxV2Screen.swift").read_text()
start = screen.index("private struct BloomBoxMediaBridgeSnapshot: Decodable, Equatable {")
end = screen.index("private struct BloomBoxGameBoxMediaBridgePanel: View {", start)
model = screen[start:end].replace("private struct", "struct", 1)
checks = r'''
let t = Date(timeIntervalSince1970: 1000)
func make(_ rate: Double?, position: Double? = 20, duration: Double? = 60,
          source: String = "com.google.ios.youtubemusic") throws -> BloomBoxMediaBridgeSnapshot {
    var fields: [String: Any] = [
        "version": 1, "source": source, "title": "Test track", "artist": "Test artist",
        "updatedAt": t, "positionAt": t.addingTimeInterval(-4)
    ]
    fields["rate"] = rate
    fields["position"] = position
    fields["duration"] = duration
    let data = try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
    return try PropertyListDecoder().decode(BloomBoxMediaBridgeSnapshot.self, from: data)
}
let playing = try make(1)
precondition(playing.valid)
precondition(playing.isFresh(at: t.addingTimeInterval(6)))
precondition(!playing.isFresh(at: t.addingTimeInterval(7)))
precondition(!playing.isFresh(at: t.addingTimeInterval(-2)))
precondition(playing.reportedPosition(at: t.addingTimeInterval(2)) == 26)
precondition(playing.reportedPosition(at: t.addingTimeInterval(7)) == 24)
let paused = try make(0)
precondition(paused.reportedPosition(at: t.addingTimeInterval(5)) == 20)
let unknownRate = try make(nil)
precondition(unknownRate.reportedPosition(at: t.addingTimeInterval(5)) == 20)
let missing = try make(1, position: nil)
precondition(missing.reportedPosition(at: t) == nil)
let end = try make(1, position: 59)
precondition(end.reportedPosition(at: t.addingTimeInterval(2)) == 60)
let unknownSource = try make(1, source: "unknown")
precondition(!unknownSource.valid)
print("PASS: binary plist decode, freshness, playing/paused/unknown, stale freeze and bounds")
'''
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / "main.swift"
    exe = Path(tmp) / "test"
    src.write_text("import Foundation\n" + model + checks)
    subprocess.run(["swiftc", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)

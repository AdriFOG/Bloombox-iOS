#!/usr/bin/env python3
"""Compile the exact Foundation-only snapshot model; no iOS device claims."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
model = (root / "LiveContainerSwiftUI/Views/BloomBox/GameBoxMusicBridge.swift").read_text()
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

let fm = FileManager.default
let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: folder, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: folder) }
let bridge = GameBoxMusicBridge(root: folder)
let ticket = UUID().uuidString
func publish(_ rate: Double, ackID: String? = nil, status: String? = nil, source: String = GameBoxMusicSource.youtube.rawValue) throws {
    var fields: [String: Any] = ["version": 1, "title": "Fixture", "artist": "Test", "source": source,
        "rate": rate, "updatedAt": t, "positionAt": t, "duration": 60, "position": 20, "ticket": ticket]
    fields["ackID"] = ackID
    fields["ackStatus"] = status
    try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
        .write(to: folder.appendingPathComponent("MediaBloomGameBoxV1.plist"), options: .atomic)
}
try bridge.setEnabled(true)
precondition(bridge.enabled && bridge.snapshot == nil && GameBoxMusicPlayback.absent.offersCompanion)
try publish(1)
precondition(bridge.snapshot?.playback(at: t) == .playing)
try bridge.send("pause", ticket: ticket, at: t)
let first = bridge.command!
precondition(first.status(bridge.snapshot, at: t) == .pending)
precondition(bridge.snapshot?.rate == 1)
try bridge.send("pause", ticket: ticket, at: t)
precondition(bridge.command?.id == first.id)
try publish(0, ackID: UUID().uuidString, status: "confirmed")
precondition(first.status(bridge.snapshot, at: t) == .pending)
try publish(0, ackID: first.id, status: "confirmed")
precondition(first.status(bridge.snapshot, at: t) == .confirmed)
precondition(bridge.snapshot?.playback(at: t) == .paused && !GameBoxMusicPlayback.paused.offersCompanion)
precondition(bridge.snapshot?.action(at: t) == "play")
try bridge.send("play", ticket: ticket, at: t)
let resume = bridge.command!
precondition(resume.id != first.id)
precondition(resume.status(nil, at: t.addingTimeInterval(8)) == .expired)
precondition(bridge.snapshot?.playback(at: t.addingTimeInterval(7)) == .stale)
precondition(GameBoxMusicPlayback.stale.offersCompanion)
try bridge.send("play", ticket: ticket, at: t.addingTimeInterval(9))
precondition(bridge.command?.id == resume.id)
try publish(0, ackID: resume.id, status: "unsupported", source: GameBoxMusicSource.spotify.rawValue)
precondition(bridge.snapshot?.action(at: t) == nil && resume.status(bridge.snapshot, at: t) == .unsupported)
try bridge.setEnabled(false)
precondition(!bridge.enabled && bridge.snapshot == nil && bridge.command == nil)
var link = GameBoxCompanionLink()
precondition(link.destination == GameBoxCompanionLink.home)
link.completed(link.destination, success: true)
precondition(!link.openFailed)
link.completed(link.destination, success: false)
precondition(link.destination == GameBoxCompanionLink.releases)
precondition(fm.fileExists(atPath: folder.path))
print("PASS: App Group mailbox, no optimistic state, receipt correlation, duplicate, expiration, unsupported, empty handoff")
'''
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / "main.swift"
    exe = Path(tmp) / "test"
    src.write_text("import Foundation\n" + model + checks)
    subprocess.run(["swiftc", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)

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
          source: String = "com.google.ios.youtubemusic", diagnostic: String? = nil) throws -> BloomBoxMediaBridgeSnapshot {
    var fields: [String: Any] = [
        "version": 1, "source": source, "title": "Test track", "artist": "Test artist",
        "updatedAt": t, "positionAt": t.addingTimeInterval(-4)
    ]
    fields["rate"] = rate
    fields["position"] = position
    fields["duration"] = duration
    fields["pauseDiagnostic"] = diagnostic
    let data = try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
    return try PropertyListDecoder().decode(BloomBoxMediaBridgeSnapshot.self, from: data)
}
let detected = try make(1, diagnostic: "timeline_mismatch")
precondition(detected.pauseDiagnostic == .timelineMismatch)
let newerDiagnostic = try make(1, diagnostic: "future")
precondition(newerDiagnostic.pauseDiagnostic == .unknown)
let playing = try make(1)
precondition(playing.pauseDiagnostic == nil)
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
var ticket = UUID().uuidString
func publish(_ rate: Double, ackID: String? = nil, status: String? = nil, source: String = GameBoxMusicSource.youtube.rawValue,
             volume: Double? = nil, volumeAck: String? = nil, actions: [String]? = nil, title: String = "Fixture") throws {
    var fields: [String: Any] = ["version": 1, "title": title, "artist": "Test", "source": source,
        "rate": rate, "updatedAt": t, "positionAt": t, "duration": 60, "position": 20, "ticket": ticket]
    fields["supportedActions"] = actions
    fields["ackID"] = ackID
    fields["ackStatus"] = status
    fields["volumeLevel"] = volume
    fields["volumeTicket"] = volume == nil ? nil : ticket
    fields["volumeAckID"] = volumeAck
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
let replay = try bridge.send("play", ticket: ticket, at: t)
precondition(!replay && bridge.command?.id == first.id)
let displayed = bridge.snapshot!
ticket = UUID().uuidString
try publish(0, ackID: first.id, status: "confirmed")
let resumed = try bridge.submit("play", displayed: displayed, at: t)
precondition(resumed)
let resume = bridge.command!
precondition(resume.id != first.id)
precondition(resume.status(nil, at: t.addingTimeInterval(8)) == .expired)
precondition(bridge.snapshot?.playback(at: t.addingTimeInterval(7)) == .stale)
precondition(GameBoxMusicPlayback.stale.offersCompanion)
try bridge.send("play", ticket: ticket, at: t.addingTimeInterval(9))
precondition(bridge.command?.id == resume.id)
try publish(0, ackID: resume.id, status: "unsupported", source: GameBoxMusicSource.spotify.rawValue)
precondition(bridge.snapshot?.action(at: t) == nil && resume.status(bridge.snapshot, at: t) == .unsupported)
try publish(1, volume: 1)
try bridge.setVolume(to: Double.nan, at: t)
precondition(bridge.volumeRequest == nil)
try bridge.setVolume(to: 0.9, at: t)
let volumeChange = bridge.volumeRequest!
precondition(volumeChange.level == 0.9)
precondition(bridge.snapshot?.controllableVolume(at: t) == 1)
precondition(volumeChange.status(bridge.snapshot, at: t) == .pending)
try bridge.setVolume(to: 0.9, at: t)
precondition(bridge.volumeRequest?.id == volumeChange.id)
try publish(1, volume: 0.90, volumeAck: UUID().uuidString)
precondition(volumeChange.status(bridge.snapshot, at: t) == .pending)
try publish(1, volume: 0.80, volumeAck: volumeChange.id)
precondition(volumeChange.status(bridge.snapshot, at: t) == .pending)
try publish(1, volume: 0.90, volumeAck: volumeChange.id)
precondition(volumeChange.status(bridge.snapshot, at: t) == .confirmed)
precondition(volumeChange.status(bridge.snapshot, at: t.addingTimeInterval(8)) == .expired)
try publish(1, source: GameBoxMusicSource.spotify.rawValue, volume: 0.9, volumeAck: volumeChange.id)
precondition(bridge.snapshot?.controllableVolume(at: t) == nil)
try bridge.setVolume(to: 0.9, at: t)
precondition(bridge.volumeRequest?.id == volumeChange.id)
ticket = UUID().uuidString
try publish(1, ackID: resume.id, status: "unsupported")
let noQueue = try bridge.submit("next", displayed: bridge.snapshot!, at: t)
precondition(!noQueue)
let spotify = GameBoxMusicSource.spotify.rawValue
try publish(1, ackID: resume.id, status: "unsupported", source: spotify, actions: ["next"])
let ready = bridge.snapshot!
precondition(ready.action(at: t) == nil && ready.supports("next", at: t))
try publish(1, ackID: resume.id, status: "unsupported", source: spotify, actions: ["next"], title: "Other")
let changed = try bridge.submit("next", displayed: ready, at: t)
precondition(!changed && bridge.command?.id == resume.id)
try publish(1, ackID: resume.id, status: "unsupported", source: spotify, actions: ["next"])
let next = try bridge.submit("next", displayed: ready, at: t)
precondition(next && bridge.command?.action == "next")
precondition(bridge.command?.status(bridge.snapshot, at: t) == .pending)
try publish(1, ackID: bridge.command?.id, status: "confirmed", source: spotify, actions: ["next"], title: "Other")
precondition(bridge.command?.status(bridge.snapshot, at: t) == .confirmed)
print("PASS: rotated ticket, replay, changed track, unavailable and advertised Next with receipt")
try bridge.setEnabled(false)
precondition(!bridge.enabled && bridge.snapshot == nil && bridge.command == nil && bridge.volumeRequest == nil)
var link = GameBoxCompanionLink()
precondition(link.destination == GameBoxCompanionLink.home)
link.completed(link.destination, success: true)
precondition(!link.openFailed)
link.completed(link.destination, success: false)
precondition(link.destination == GameBoxCompanionLink.releases)
precondition(fm.fileExists(atPath: folder.path))
let youtube = GameBoxMusicSource.youtube
let list = youtube.playlistURL("https://music.youtube.com/playlist?list=PL123_ab&si=tracking")!
precondition(list.absoluteString == "https://music.youtube.com/playlist?list=PL123_ab")
precondition(youtube.playlistURL("https://music.youtube.com@elsewhere.test/playlist?list=PL123") == nil)
precondition(youtube.playlistURL("https://music.youtube.com/watch?v=123") == nil)
precondition(youtube.playlistURL("https://music.youtube.com/playlist?list=a&list=b") == nil)
precondition(GameBoxMusicSource.spotify.playlistURL("https://open.spotify.com/playlist/abc?si=x") != nil)
precondition(GameBoxMusicSource.apple.playlistURL("https://music.apple.com/es/playlist/test/pl.u-abc") != nil)
let route = URLComponents(url: youtube.guestURL(folder: "My Music.app", link: list)!, resolvingAgainstBaseURL: false)!
precondition(route.scheme == "bloomboxmedia" && route.host == "livecontainer-launch")
let query = route.queryItems!
precondition(query[0].value == "My Music.app")
precondition(Data(base64Encoded: query[1].value!) == Data(list.absoluteString.utf8))
var panel = GameBoxMusicPresentation()
panel.isOpen = true
panel.handle(1)
panel.handle(4)
panel.handle(5)
precondition(!panel.isOpen && panel.input == 24)
panel.handle(4)
precondition(panel.input == 24)
print("PASS: saved links, guest handoff, B consumes only the panel")
print("PASS: App Group mailbox, no optimistic state, receipt correlation, duplicate, expiration, unsupported, empty handoff")
'''
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / "main.swift"
    exe = Path(tmp) / "test"
    src.write_text("import Foundation\n" + model + checks)
    subprocess.run(["swiftc", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)

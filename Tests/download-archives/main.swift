import Foundation

typealias Archive = BBDownloadArchive
let fm = FileManager.default
let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let work = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let documents = work.appendingPathComponent("Documents", isDirectory: true)
let store = try BloomBoxFileStore(root: documents)
defer { try? fm.removeItem(at: work) }

func input(_ name: String) throws -> URL {
    let file = work.appendingPathComponent(UUID().uuidString + ".part")
    try fm.copyItem(at: fixtures.appendingPathComponent(name), to: file)
    return file
}

func publish(_ name: String, title: String = "Yume Nikki Español", limits: Archive.Limits = .init()) async throws -> URL {
    let file = try input(name)
    defer { try? fm.removeItem(at: file) }
    return try await Archive.publishROM(file, filename: title + "." + (name as NSString).pathExtension,
                                  console: "RPG Legacy", store: store, limits: limits) { true }
}

func rejected(_ name: String, limits: Archive.Limits = .init(), issue: Archive.Problem? = nil) async throws {
    let contents = try Data(contentsOf: fixtures.appendingPathComponent(name))
    do {
        _ = try await publish(name, title: "Rejected", limits: limits)
        fatalError("Unexpectedly accepted \(name)")
    } catch let error as Archive.Failure {
        if let issue { precondition(error.problem == issue, "Wrong reason for \(name) \(error.problem)") }
        guard let path = error.saved?.components(separatedBy: " / ").last else { fatalError("Lost original") }
        let saved = try Data(contentsOf: documents.appendingPathComponent(path))
        precondition(saved == contents)
        let staged = try fm.contentsOfDirectory(atPath: work.path)
        precondition(staged == ["Documents"], "Leaked staging \(staged)")
        precondition(!fm.fileExists(atPath: documents.appendingPathComponent("ROMs/RPG Legacy/Rejected").path))
    }
}

for (index, name) in ["flat.zip", "nested.zip", "flat.7z", "flat.rar", "version5.rar"].enumerated() {
    let game = try await publish(name)
    let expected = "Yume Nikki Español" + (index == 0 ? "" : " (\(index+1))")
    precondition(game.lastPathComponent == expected)
    let music = try Data(contentsOf: game.appendingPathComponent("Music/intro.mid"))
    precondition(music == Data("music".utf8))
    let scan = try BloomBoxRPGGameLibrary.scan(documents: documents)
    precondition(scan.games.count == index + 1 && scan.games.contains { $0.title == expected })
    if index == 0 { try Data("save".utf8).write(to: game.appendingPathComponent("Save01.lsd")) }
    let save = try Data(contentsOf: documents.appendingPathComponent("ROMs/RPG Legacy/Yume Nikki Español/Save01.lsd"))
    precondition(save == Data("save".utf8))
    print("PASS \(name) → \(expected), detected by RPG Legacy, save intact")
}
let withEmpty = try await publish("empty-wrapper.zip", title: "Wrapper")
precondition(fm.fileExists(atPath: withEmpty.appendingPathComponent("empty").path))
let conflict = withEmpty.deletingLastPathComponent().appendingPathComponent("Existing")
try fm.createDirectory(at: conflict, withIntermediateDirectories: false)
let alternate = try await publish("flat.zip", title: "Existing")
precondition(alternate.lastPathComponent == "Existing (2)")
let originalContents = try fm.contentsOfDirectory(atPath: conflict.path)
precondition(originalContents.isEmpty)
let other = documents.appendingPathComponent("Other")
try fm.createDirectory(at: other, withIntermediateDirectories: false)
try fm.createSymbolicLink(at: documents.appendingPathComponent("ROMs/Linked"), withDestinationURL: other)
do {
    _ = try await Archive.publishROM(input("flat.zip"), filename: "Data.zip", console: "Linked", store: store) { true }
    fatalError("Console symlink accepted")
} catch let failure as Archive.Failure { precondition(failure.saved != nil) }
let untouched = try fm.contentsOfDirectory(atPath: other.path)
precondition(untouched.isEmpty)
print("PASS empty directories, exclusive rename conflict and console link rejection")
for name in ["broken.zip", "broken.rar", "broken.7z", "missing-end.rar", "encrypted.zip", "link.zip", "device.zip", "fifo.zip",
             "duplicate.zip", "bad0.zip", "bad1.zip", "bad2.zip", "bad3.zip", "bad4.zip", "bad5.zip", "bad6.zip"] {
    try await rejected(name)
}
try await rejected("flat.zip", limits: .init(entries: 1), issue: .limit)
try await rejected("flat.zip", limits: .init(item: 1), issue: .limit)
try await rejected("flat.zip", limits: .init(expanded: 1), issue: .limit)
try await rejected("flat.zip", limits: .init(reserve: Int64.max), issue: .space)
print("PASS invalid entries, encryption, truncation, size/space limits, original bytes and cleanup")
func stage(_ name: String, android: Bool) async throws -> Archive.Apps {
    try await Archive.stageApps(input(name), kind: .zip, allowsAPK: android, documents: documents, allowed: { true })
}
func choices() async throws -> URL {
    let one = try await stage("one.zip", android: false)
    precondition(one.candidates.map(\.id) == ["Test.ipa"])
    let apps = try await stage("apps.zip", android: true)
    precondition(apps.candidates.map(\.id) == ["A/Test.ipa", "B/Test.tipa", "Test.apk"])
    precondition(!fm.fileExists(atPath: apps.folder.appendingPathComponent("contents/ignored.txt").path))
    let ios = try await stage("apps.zip", android: false)
    precondition(ios.candidates.map(\.kind) == [.ipa, .tipa])
    let result = try await apps.review(apps.candidates[1], allowed: { true }) { url, kind in
        precondition(kind == .tipa)
        return try Data(contentsOf: url)
    }
    precondition(result == Data("tipa".utf8))
    do {
        try await ios.review(ios.candidates[0], allowed: { true }) { _, _ in throw Archive.Problem.invalidPackage }
        fatalError()
    } catch let error as Archive.Failure {
        precondition(error.problem == .invalidPackage && error.saved != nil)
    }
    return apps.folder
}
let cleaned = try await choices()
precondition(!fm.fileExists(atPath: cleaned.path))
for name in ["apk.zip", "nested-only.zip"] {
    do { _ = try await stage(name, android: false); fatalError("Unexpected app") }
    catch let error as Archive.Failure { precondition(error.problem == .noPackage && error.saved != nil) }
}
print("PASS package selection, no nested unpack, APK restrictions, validation failure, staging lifetime")
actor FinalGate {
    var calls = 0
    func allowed() -> Bool { calls += 1; return calls < 3 }
}
let gate = FinalGate()
let blocked = try input("flat.zip")
do {
    _ = try await Archive.publishROM(blocked, filename: "Blocked.zip", console: "RPG Legacy", store: store) {
        await gate.allowed()
    }
    fatalError("published after revocation")
} catch is CancellationError {}
precondition(!fm.fileExists(atPath: documents.appendingPathComponent("ROMs/RPG Legacy/Blocked").path))
precondition(!fm.fileExists(atPath: documents.appendingPathComponent("Blocked.zip").path))
try fm.removeItem(at: blocked)
do {
    _ = try await Archive.stageApps(input("nested-only.zip"), kind: .zip, allowsAPK: false,
                                    documents: documents, filename: "Removed.zip", allowed: { false })
    fatalError("unexpected app")
} catch let failure as Archive.Failure { precondition(failure.saved == nil) }
precondition(!fm.fileExists(atPath: documents.appendingPathComponent("Removed.zip").path))
print("PASS revocation at archive publication and failure recovery")
let cancelled = Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    try await rejected("flat.zip", issue: .cancelled)
}
try await cancelled.value
print("PASS cancellation and cleanup")

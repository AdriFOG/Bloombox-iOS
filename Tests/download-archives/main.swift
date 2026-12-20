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

func publish(_ name: String, title: String = "Yume Nikki Español", limits: Archive.Limits = .init()) throws -> URL {
    let file = try input(name)
    defer { try? fm.removeItem(at: file) }
    return try Archive.publishROM(file, filename: title + "." + (name as NSString).pathExtension,
                                  console: "RPG Legacy", store: store, limits: limits) { true }
}

func rejected(_ name: String, limits: Archive.Limits = .init(), issue: Archive.Problem? = nil) throws {
    let contents = try Data(contentsOf: fixtures.appendingPathComponent(name))
    do {
        _ = try publish(name, title: "Rejected", limits: limits)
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
    let game = try publish(name)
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
let withEmpty = try publish("empty-wrapper.zip", title: "Wrapper")
precondition(fm.fileExists(atPath: withEmpty.appendingPathComponent("empty").path))
let conflict = withEmpty.deletingLastPathComponent().appendingPathComponent("Existing")
try fm.createDirectory(at: conflict, withIntermediateDirectories: false)
let alternate = try publish("flat.zip", title: "Existing")
precondition(alternate.lastPathComponent == "Existing (2)")
let originalContents = try fm.contentsOfDirectory(atPath: conflict.path)
precondition(originalContents.isEmpty)
let other = documents.appendingPathComponent("Other")
try fm.createDirectory(at: other, withIntermediateDirectories: false)
try fm.createSymbolicLink(at: documents.appendingPathComponent("ROMs/Linked"), withDestinationURL: other)
do {
    _ = try Archive.publishROM(input("flat.zip"), filename: "Data.zip", console: "Linked", store: store) { true }
    fatalError("Console symlink accepted")
} catch let failure as Archive.Failure { precondition(failure.saved != nil) }
let untouched = try fm.contentsOfDirectory(atPath: other.path)
precondition(untouched.isEmpty)
print("PASS empty directories, exclusive rename conflict and console link rejection")
for name in ["broken.zip", "broken.rar", "broken.7z", "missing-end.rar", "encrypted.zip", "link.zip", "device.zip", "fifo.zip",
             "duplicate.zip", "bad0.zip", "bad1.zip", "bad2.zip", "bad3.zip", "bad4.zip", "bad5.zip", "bad6.zip"] {
    try rejected(name)
}
try rejected("flat.zip", limits: .init(entries: 1), issue: .limit)
try rejected("flat.zip", limits: .init(item: 1), issue: .limit)
try rejected("flat.zip", limits: .init(expanded: 1), issue: .limit)
try rejected("flat.zip", limits: .init(reserve: Int64.max), issue: .space)
print("PASS invalid entries, encryption, truncation, size/space limits, original bytes and cleanup")
func stage(_ name: String, android: Bool) throws -> Archive.Apps {
    try Archive.stageApps(input(name), kind: .zip, allowsAPK: android, documents: documents)
}
func choices() throws -> URL {
    let one = try stage("one.zip", android: false)
    precondition(one.candidates.map(\.id) == ["Test.ipa"])
    let apps = try stage("apps.zip", android: true)
    precondition(apps.candidates.map(\.id) == ["A/Test.ipa", "B/Test.tipa", "Test.apk"])
    precondition(!fm.fileExists(atPath: apps.folder.appendingPathComponent("contents/ignored.txt").path))
    let ios = try stage("apps.zip", android: false)
    precondition(ios.candidates.map(\.kind) == [.ipa, .tipa])
    let result = try apps.review(apps.candidates[1]) { url, kind in
        precondition(kind == .tipa)
        return try Data(contentsOf: url)
    }
    precondition(result == Data("tipa".utf8))
    do {
        try ios.review(ios.candidates[0]) { _, _ in throw Archive.Problem.invalidPackage }
        fatalError()
    } catch let error as Archive.Failure {
        precondition(error.problem == .invalidPackage && error.saved != nil)
    }
    return apps.folder
}
let cleaned = try choices()
precondition(!fm.fileExists(atPath: cleaned.path))
for name in ["apk.zip", "nested-only.zip"] {
    do { _ = try stage(name, android: false); fatalError("Unexpected app") }
    catch let error as Archive.Failure { precondition(error.problem == .noPackage && error.saved != nil) }
}
print("PASS package selection, no nested unpack, APK restrictions, validation failure, staging lifetime")
let cancelled = Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    try rejected("flat.zip", issue: .cancelled)
}
try await cancelled.value
print("PASS cancellation and cleanup")

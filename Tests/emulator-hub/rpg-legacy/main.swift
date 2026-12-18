import Foundation

let fm = FileManager.default
let fixture = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let documents = fixture.appendingPathComponent("Documents", isDirectory: true)
let module = documents.appendingPathComponent("ROMs/RPG Legacy", isDirectory: true)
defer { try? fm.removeItem(at: fixture) }

func put(_ parent: URL, _ name: String) throws {
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    try Data([1]).write(to: parent.appendingPathComponent(name))
}

func project(_ relative: String, upper: Bool = false) throws {
    let dir = module.appendingPathComponent(relative, isDirectory: true)
    try put(dir, upper ? "RPG_RT.LDB" : "RPG_RT.ldb")
    try put(dir, upper ? "RPG_RT.LMT" : "RPG_RT.lmt")
}

try fm.createDirectory(at: documents, withIntermediateDirectories: true)
let empty = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(empty.games.isEmpty && !empty.incomplete && empty.missingFolder == .roms)
precondition(empty.scannedFolders == 0)
precondition(!fm.fileExists(atPath: module.path), "Scanning must not create folders")
try fm.createDirectory(at: module.deletingLastPathComponent(), withIntermediateDirectories: true)
let emptyROMs = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(emptyROMs.missingFolder == nil && emptyROMs.scannedFolders == 1)
try fm.createDirectory(at: module, withIntermediateDirectories: true)
let emptyModule = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(emptyModule.missingFolder == nil && emptyModule.scannedFolders == 2 && emptyModule.games.isEmpty)
try project("Ib")
try put(module.appendingPathComponent("Ib"), "RPG_RT.ICO")
try put(module.appendingPathComponent("Ib"), "icon.ico")
try put(module.appendingPathComponent("Ib"), "misc.ico")
try project("Yume Nikki Español")
try put(module.appendingPathComponent("Yume Nikki Español"), "RPG_RT.ldb.bak")
try project("Folder with spaces/Café", upper: true)
try project("Ib/Graphics/Not Another Game")
try project(".Hidden")
let partial = module.appendingPathComponent("Incomplete", isDirectory: true)
try put(partial, "RPG_RT.ldb")
let outside = fixture.appendingPathComponent("Outside", isDirectory: true)
try put(outside, "RPG_RT.ldb")
try put(outside, "RPG_RT.lmt")
try fm.createSymbolicLink(at: module.appendingPathComponent("External"), withDestinationURL: outside)

let snapshot = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(snapshot.readFailure == nil)
precondition(!snapshot.incomplete && snapshot.missingFolder == nil && snapshot.scannedFolders >= 4)
precondition(Set(snapshot.games.map(\.relativePath)) == [
    "RPG Legacy/Ib/RPG_RT.ldb",
    "RPG Legacy/Yume Nikki Español/RPG_RT.ldb",
    "RPG Legacy/Folder with spaces/Café/RPG_RT.LDB"
])
precondition(Set(snapshot.games.map(\.id)).count == 3)
precondition(snapshot.games.first { $0.title == "Ib" }?.iconNames == ["RPG_RT.ICO", "icon.ico", "misc.ico"])
precondition(snapshot.games.first { $0.title == "Yume Nikki Español" }?.iconNames.isEmpty == true)
let bounded = try BloomBoxRPGGameLibrary.scan(documents: documents, entryLimit: 1)
precondition(bounded.incomplete && bounded.games.isEmpty)
let shallow = try BloomBoxRPGGameLibrary.scan(documents: documents, maxDepth: 2)
precondition(shallow.incomplete && !shallow.games.contains { $0.title == "Café" })
let linkedDocuments = fixture.appendingPathComponent("OtherDocuments", isDirectory: true)
try fm.createDirectory(at: linkedDocuments, withIntermediateDirectories: true)
try fm.createSymbolicLink(at: linkedDocuments.appendingPathComponent("ROMs"), withDestinationURL: outside)
do {
    _ = try BloomBoxRPGGameLibrary.scan(documents: linkedDocuments)
    preconditionFailure("A symlink must not replace the ROMs folder")
} catch let error as CocoaError {
    precondition(error.code == .fileReadNoPermission)
}
print("RPG Legacy: empty/missing, nested games, duplicate filenames, uppercase, invalid projects, symlinks and scan limits OK.")

// Mirror the layout seen in the iPhone ROM browser. The cache is not a game.
let browserDocuments = fixture.appendingPathComponent("OnDevice/Documents", isDirectory: true)
let browserModule = browserDocuments.appendingPathComponent("ROMs/RPG Legacy", isDirectory: true)
let expectedTitles = ["Yume Nikki Español", "boy ichiro's modesty (español)"]
for title in expectedTitles {
    let folder = browserModule.appendingPathComponent(title, isDirectory: true)
    try put(folder, "RPG_RT.ldb")
    try put(folder, "RPG_RT.lmt")
}
try put(browserModule.appendingPathComponent("vkpipeline", isDirectory: true), "cache.bin")
let browserScan = try BloomBoxRPGGameLibrary.scan(documents: browserDocuments)
precondition(Set(browserScan.games.map(\.title)) == Set(expectedTitles))
precondition(browserScan.scannedFolders == 5 && !browserScan.incomplete && browserScan.readFailure == nil)
print("RPG Legacy: both iPhone fixture titles listed; Vulkan cache ignored.")

// Reproduce an actual enumeration failure without touching user data.
func checkReadFailure() throws {
    let deniedDocuments = fixture.appendingPathComponent("ReadFailure/Documents", isDirectory: true)
    let deniedGame = deniedDocuments.appendingPathComponent("ROMs/RPG Legacy/Test Game", isDirectory: true)
    try put(deniedGame, "RPG_RT.ldb")
    try put(deniedGame, "RPG_RT.lmt")
    try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: deniedGame.path)
    defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: deniedGame.path) }
    // Privileged runners can bypass mode bits; do not claim this case passed there.
    guard !fm.isReadableFile(atPath: deniedGame.path) else {
        print("SKIP: read-failure fixture requires an unprivileged runner")
        return
    }
    let denied = try BloomBoxRPGGameLibrary.scan(documents: deniedDocuments)
    precondition(denied.games.isEmpty && denied.incomplete && denied.missingFolder == nil)
    precondition(denied.scannedFolders == 3, "The count includes the failed enumeration attempt")
    precondition(denied.readFailure?.relativeFolder == "ROMs/RPG Legacy/Test Game")
    precondition(denied.readFailure?.domain.isEmpty == false)
    precondition(denied.readFailure?.code != 0)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: deniedGame.path)
    let retry = try BloomBoxRPGGameLibrary.scan(documents: deniedDocuments)
    precondition(retry.games.count == 1 && !retry.incomplete && retry.readFailure == nil)
    print("RPG Legacy: real read error retains relative folder/domain/code; refreshed scan clears it OK.")
}
try checkReadFailure()

let guest = fixture.appendingPathComponent("RetroArch.app", isDirectory: true)
let bundledCore = guest.appendingPathComponent("Frameworks/easyrpg.libretro.framework", isDirectory: true)
try put(bundledCore, "easyrpg.libretro")
let grant = ["ROMs/RPG Legacy/Ib": "write", "ROMs/RPG Legacy/Yume Nikki Español": "write",
             "ROMs/RPG Legacy/Folder with spaces/Café": "write"]
let urls = try snapshot.games.map {
    try BloomBoxRPGLegacyLaunch.request(game: $0, documents: documents, guestApp: guest, grants: grant)
}
precondition(Set(urls).count == 3, "Identical filenames must have distinct launch URLs")
for (game, url) in zip(snapshot.games, urls) {
    let request = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    precondition(request.scheme == "retroarch" && request.host == "topshelf")
    precondition(request.queryItems?.first(where: { $0.name == "path" })?.value
                 == documents.resolvingSymlinksInPath().appendingPathComponent("ROMs/" + game.relativePath).path)
    precondition(request.queryItems?.first(where: { $0.name == "core_path" })?.value
                 == bundledCore.resolvingSymlinksInPath().appendingPathComponent("easyrpg.libretro").path)
}

func assertRejected(_ game: BloomBoxRPGGameLibrary.Game, grants: [String: String], expected: BloomBoxRPGLegacyLaunch.Failure) {
    do {
        _ = try BloomBoxRPGLegacyLaunch.request(game: game, documents: documents, guestApp: guest, grants: grants)
        preconditionFailure("Unauthorized or invalid launch accepted")
    } catch let actual as BloomBoxRPGLegacyLaunch.Failure {
        precondition(actual == expected)
    } catch {
        preconditionFailure("Wrong error type")
    }
}
let anotherGame = documents.appendingPathComponent("ROMs/Mis juegos/RPG/Elsewhere", isDirectory: true)
try put(anotherGame, "RPG_RT.ldb")
try put(anotherGame, "RPG_RT.lmt")
try put(documents.appendingPathComponent("ROMs"), "RPG_RT.ldb")
try put(documents.appendingPathComponent("ROMs"), "RPG_RT.lmt")
let broad = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(broad.games.count == snapshot.games.count + 2)
precondition(broad.games.contains { $0.relativePath == "Mis juegos/RPG/Elsewhere/RPG_RT.ldb" })
precondition(broad.games.contains { $0.relativePath == "RPG_RT.ldb" })
for game in broad.games {
    let result = try BloomBoxRPGLegacyLaunch.request(game: game, documents: documents, guestApp: guest, grants: ["ROMs": "write"])
    let params = URLComponents(url: result, resolvingAgainstBaseURL: false)?.queryItems
    precondition(params?.first { $0.name == "path" }?.value == documents.appendingPathComponent("ROMs/" + game.relativePath).path)
}
let ib = snapshot.games.first { $0.title == "Ib" }!
assertRejected(ib, grants: ["ROMs": "read"], expected: .noWriteGrant)
assertRejected(ib, grants: ["ROMs": "write", "ROMs/RPG Legacy/Ib": "read"], expected: .noWriteGrant)
assertRejected(ib, grants: ["Documents": "write"], expected: .noWriteGrant)
assertRejected(.init(relativePath: "RPG Legacy/External/RPG_RT.ldb", title: "Alias"),
               grants: ["ROMs": "write"], expected: .invalidProject)
assertRejected(.init(relativePath: "../Outside/RPG_RT.ldb", title: "Traversal"),
               grants: ["ROMs": "write"], expected: .invalidProject)
print("ROMs root grant: direct and nested paths, read-only and outside-ROMs rejection OK.")
assertRejected(ib, grants: ["ROMs/RPG Legacy/Ib": "read"], expected: .noWriteGrant)
assertRejected(ib, grants: ["ROMs/RPG Legacy": "write"], expected: .noWriteGrant)
assertRejected(.init(relativePath: "RPG Legacy/../Other/RPG_RT.ldb", title: "Traversal"),
               grants: grant, expected: .invalidProject)
assertRejected(.init(relativePath: "RPG Legacy/External/RPG_RT.ldb", title: "Alias"),
               grants: ["ROMs/RPG Legacy/External": "write"], expected: .invalidProject)
let coreFile = bundledCore.appendingPathComponent("easyrpg.libretro")
try fm.removeItem(at: coreFile)
try fm.createSymbolicLink(at: coreFile, withDestinationURL: outside.appendingPathComponent("RPG_RT.ldb"))
assertRejected(ib, grants: grant, expected: .coreMissing)
precondition(BloomBoxRPGLegacyLaunch.grantKey(bundleID: "abc", container: "container") == "CGFolders.v1.3.abc.container")
print("RPG Legacy launch: distinct paths and encoding, exact write grant, blocked traversal/content/core links and scoped grant key OK.")

precondition(BloomBoxRPGGameLibrary.artworkTitleKey("Boy Ichiro’s Modesty (Español)") == BloomBoxRPGGameLibrary.artworkTitleKey("Boy Ichiro's Modesty"))
precondition(BloomBoxRPGGameLibrary.artworkTitleKey("Yume Nikki: Dream Diary") != BloomBoxRPGGameLibrary.artworkTitleKey("Yume Nikki Español"))
precondition(BloomBoxRPGGameLibrary.artworkTitleKey("Ib Remake") != BloomBoxRPGGameLibrary.artworkTitleKey("Ib"))
print("Store art title matching: aliases for language tags, not remakes or similarly named games.")

// Defaults only apply to an untouched permission record.
precondition(BloomBoxRPGLegacyLaunch.initialRetroArchROMGrant(savedValue: nil) == ["ROMs": "write"])
for previous: [String: String] in [[:], ["ROMs": "read"], ["ROMs": "write"], ["ROMs/RPG Legacy/Ib": "write"], ["BIOS": "read"]] {
    precondition(BloomBoxRPGLegacyLaunch.initialRetroArchROMGrant(savedValue: previous) == nil)
}
precondition(BloomBoxRPGLegacyLaunch.initialRetroArchROMGrant(savedValue: "invalid-record") == nil)
print("RetroArch ROM default preserves revocations, read-only, and narrower permissions.")

// Additional consoles use the same ROMs index and verified bundled-core launch path.
let systems: [(String, BloomBoxRPGGameLibrary.Platform, String)] = [
    ("Homebrew.NDS", .nds, "melondsds"),
    ("Demo.sfc", .snes, "bsnes"), ("Demo.SMC", .snes, "bsnes"),
    ("Demo.nes", .nes, "fceumm"), ("Demo.gba", .gba, "mgba"),
    ("Demo.GB", .gb, "gambatte"), ("Demo.gbc", .gbc, "gambatte"),
    ("Demo.n64", .n64, "mupen64plus.next"), ("Demo.v64", .n64, "mupen64plus.next"),
    ("Demo.Z64", .n64, "mupen64plus.next")
]
for (name, platform, core) in systems {
    let parent = documents.appendingPathComponent("ROMs/Mixed & nested/" + platform.rawValue)
    try put(parent, name)
    let binary = core + ".libretro"
    try put(guest.appendingPathComponent("Frameworks/" + binary + ".framework"), binary)
}
let mixed = documents.appendingPathComponent("ROMs/Mixed & nested")
try put(mixed.appendingPathComponent("NDS"), "Homebrew.ico")
try put(mixed.appendingPathComponent("NDS"), "Unrelated.ico")
try put(mixed, "firmware.bin")
try put(mixed, "Game.gba.sav")
try put(mixed, "Unsupported.dsi")
try put(mixed, "Archive.zip")
try fm.createSymbolicLink(at: mixed.appendingPathComponent("Alias.nes"), withDestinationURL: outside.appendingPathComponent("RPG_RT.ldb"))

let combined = try BloomBoxRPGGameLibrary.scan(documents: documents)
let roms = combined.games.filter { $0.platform != .easyRPG }
precondition(roms.count == systems.count)
for (name, platform, core) in systems {
    let game = roms.first { $0.relativePath == "Mixed & nested/" + platform.rawValue + "/" + name }!
    precondition(game.platform == platform)
    let url = try BloomBoxRPGLegacyLaunch.request(game: game, documents: documents, guestApp: guest, grants: ["ROMs": "write"])
    let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
    precondition(params[0].value == documents.appendingPathComponent("ROMs/" + game.relativePath).path)
    let binary = core + ".libretro"
    precondition(params[1].value == guest.appendingPathComponent("Frameworks/" + binary + ".framework/" + binary).path)
}
let nds = roms.first { $0.platform == .nds }!
precondition(nds.iconNames == ["Homebrew.ico"])
assertRejected(nds, grants: ["ROMs": "write", "ROMs/Mixed & nested/NDS": "read"], expected: .noWriteGrant)
assertRejected(.init(relativePath: "Mixed & nested/Alias.nes", title: "Alias"),
               grants: ["ROMs": "write"], expected: .invalidProject)
let ndsBinary = guest.appendingPathComponent("Frameworks/melondsds.libretro.framework/melondsds.libretro")
try fm.removeItem(at: ndsBinary)
assertRejected(nds, grants: ["ROMs": "write"], expected: .coreMissing)
print("RetroArch consoles: 7 new systems, exact paths/cores, sibling icon, missing cores and permission restrictions OK.")

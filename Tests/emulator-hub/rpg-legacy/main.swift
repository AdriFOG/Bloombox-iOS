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
let missingModule = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(missingModule.missingFolder == .rpgLegacy && missingModule.scannedFolders == 0)
try fm.createDirectory(at: module, withIntermediateDirectories: true)
let emptyModule = try BloomBoxRPGGameLibrary.scan(documents: documents)
precondition(emptyModule.missingFolder == nil && emptyModule.scannedFolders == 1 && emptyModule.games.isEmpty)
try project("Ib")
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
precondition(!snapshot.incomplete && snapshot.missingFolder == nil && snapshot.scannedFolders >= 4)
precondition(Set(snapshot.games.map(\.relativePath)) == [
    "RPG Legacy/Ib/RPG_RT.ldb",
    "RPG Legacy/Yume Nikki Español/RPG_RT.ldb",
    "RPG Legacy/Folder with spaces/Café/RPG_RT.LDB"
])
precondition(Set(snapshot.games.map(\.id)).count == 3)
let bounded = try BloomBoxRPGGameLibrary.scan(documents: documents, entryLimit: 1)
precondition(bounded.incomplete && bounded.games.isEmpty)
let shallow = try BloomBoxRPGGameLibrary.scan(documents: documents, maxDepth: 1)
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
let ib = snapshot.games.first { $0.title == "Ib" }!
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

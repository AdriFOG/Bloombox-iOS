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
precondition(empty.games.isEmpty && !empty.incomplete)
precondition(!fm.fileExists(atPath: module.path), "Scanning must not create folders")
try project("Ib")
try project("Yume Nikki")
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
precondition(!snapshot.incomplete)
precondition(Set(snapshot.games.map(\.relativePath)) == [
    "RPG Legacy/Ib/RPG_RT.ldb",
    "RPG Legacy/Yume Nikki/RPG_RT.ldb",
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

import Foundation

let fm = FileManager.default
let docs = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
defer { try? fm.removeItem(at: docs) }

@discardableResult
func file(_ path: String) throws -> URL {
    let target = docs.appendingPathComponent(path)
    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data([1]).write(to: target)
    return target
}

func appGame(_ url: URL, _ title: String = "Store title") throws -> BloomBoxRPGGameLibrary.Game? {
    try BloomBoxRPGGameLibrary.downloadedGame(at: url, documents: docs, listingTitle: title)
}

let loose = try file("ROMs/NES/Local copy.nes")
let direct = try appGame(loose)
precondition(direct?.id == "NES/Local copy.nes")
try file("ROMs/RpgMaker legacy/Juego (2)/assets/data.bin")
try file("ROMs/RpgMaker legacy/Juego (2)/Deep/Another filename/RPG_RT.ldb")
try file("ROMs/RpgMaker legacy/Juego (2)/Deep/Another filename/RPG_RT.lmt")
let project = try appGame(docs.appendingPathComponent("ROMs/RpgMaker legacy/Juego (2)"))
precondition(project?.id == "RpgMaker legacy/Juego (2)/Deep/Another filename/RPG_RT.ldb")
try file("ROMs/NES/Collection/First.nes")
try file("ROMs/NES/Collection/Second.nes")
let collection = docs.appendingPathComponent("ROMs/NES/Collection")
let ambiguous = try appGame(collection, "No title match")
let exact = try appGame(collection, "Second")
precondition(ambiguous == nil)
precondition(exact?.id == "NES/Collection/Second.nes")
try file("ROMs/NES/Collection/copy/Second.nes")
let duplicate = try appGame(collection, "Second")
precondition(duplicate == nil)
let outside = try file("Other/not-a-game.nes")
let unrelated = try appGame(outside)
precondition(unrelated == nil)
let symlink = docs.appendingPathComponent("ROMs/NES/Link.nes")
try fm.createSymbolicLink(at: symlink, withDestinationURL: outside)
let alias = try appGame(symlink)
precondition(alias == nil)

// A known alternate Documents prefix is allowed, but links inside ROMs are not.
let docsAlias = docs.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
try fm.createSymbolicLink(at: docsAlias, withDestinationURL: docs)
defer { try? fm.removeItem(at: docsAlias) }
let alternateSpelling = try BloomBoxRPGGameLibrary.downloadedGame(
    at: docsAlias.appendingPathComponent("ROMs/NES/Local copy.nes"), documents: docsAlias, listingTitle: "Different title"
)
precondition(alternateSpelling?.id == direct?.id)
let linkedEntry = try BloomBoxRPGGameLibrary.downloadedGame(
    at: docsAlias.appendingPathComponent("ROMs/NES/Link.nes"), documents: docsAlias, listingTitle: "Different title"
)
precondition(linkedEntry == nil)

try BloomBoxLocalROMFiles.moveToTrash(direct!, documents: docs)
precondition(!fm.fileExists(atPath: loose.path))
precondition(fm.fileExists(atPath: docs.appendingPathComponent("ROMs/.Trash/Local copy.nes").path))
try BloomBoxLocalROMFiles.moveToTrash(project!, documents: docs)
precondition(fm.fileExists(atPath: docs.appendingPathComponent("ROMs/.Trash/Another filename/RPG_RT.lmt").path))
precondition(fm.fileExists(atPath: docs.appendingPathComponent("ROMs/RpgMaker legacy/Juego (2)/assets/data.bin").path))

func refuses(_ path: String) {
    do {
        try BloomBoxLocalROMFiles.moveToTrash(.init(relativePath: path, title: "Test"), documents: docs)
        preconditionFailure("Attempted to move unscoped or ambiguous content")
    } catch {}
}
refuses("../Other/not-a-game.nes")
refuses("NES/Link.nes")
try file("ROMs/RPG_RT.ldb")
try file("ROMs/RPG_RT.lmt")
refuses("RPG_RT.ldb")
try file("ROMs/Mixed/RPG_RT.ldb")
try file("ROMs/Mixed/RPG_RT.lmt")
try file("ROMs/Mixed/Subfolder/First.gba")
refuses("Mixed/RPG_RT.ldb")
precondition(fm.fileExists(atPath: outside.path))
precondition(fm.fileExists(atPath: docs.appendingPathComponent("ROMs/Mixed/Subfolder/First.gba").path))
print("PASS: artwork targets exact downloaded roots and unique games; reversible removal rejects outside, linked and ambiguous targets.")

let catalogArt = BloomBoxRPGGameLibrary.ArtworkIndex(
    ["Boy Ichiro’s modesty’s [ESP]", "Ib", "Mother 2", "Mother 3"], title: { $0 })
precondition(catalogArt.uniqueMatch(for: "Boy Ichiro’s Modesty") == "Boy Ichiro’s modesty’s [ESP]")
precondition(catalogArt.uniqueMatch(for: "Ib EspaÃ±ol 1.05") == "Ib")
precondition(catalogArt.uniqueMatch(for: "Ib [ESP] v1.05") == "Ib")
precondition(catalogArt.uniqueMatch(for: "Iblis [ESP] v1.05") == nil)
precondition(catalogArt.uniqueMatch(for: "Mother 3") == "Mother 3")
let duplicateArt = BloomBoxRPGGameLibrary.ArtworkIndex(["Ib", "Ib [ENG]"], title: { $0 })
precondition(duplicateArt.uniqueMatch(for: "Ib Español 1.05") == nil)
precondition(duplicateArt.uniqueMatch(for: "Ib") == "Ib")
print("PASS: older ROM title aliases match the catalog without guessing ambiguous entries.")

try file("ROMs/RPG Legacy/Extracted game/RPG_RT.ldb")
try file("ROMs/RPG Legacy/Extracted game/RPG_RT.lmt")
try file("ROMs/RPG Legacy/Extracted game/Extras/RPG_RT.ldb")
try file("ROMs/RPG Legacy/Extracted game/Extras/RPG_RT.lmt")
let extracted = docs.appendingPathComponent("ROMs/RPG Legacy/Extracted game")
let visible = try appGame(extracted, "A different catalog title")
precondition(visible?.relativePath == "RPG Legacy/Extracted game/RPG_RT.ldb")

try file("ROMs/RPG Legacy/Collection/Ib EspaÃ±ol 1.05/RPG_RT.ldb")
try file("ROMs/RPG Legacy/Collection/Ib EspaÃ±ol 1.05/RPG_RT.lmt")
try file("ROMs/RPG Legacy/Collection/Other/RPG_RT.ldb")
try file("ROMs/RPG Legacy/Collection/Other/RPG_RT.lmt")
let rpgCollection = docs.appendingPathComponent("ROMs/RPG Legacy/Collection")
let fromCollection = try appGame(rpgCollection, "Ib")
precondition(fromCollection?.title == "Ib EspaÃ±ol 1.05")
print("PASS: freshly extracted downloads use launcher project boundaries and unique title aliases.")


let equivalentArt = BloomBoxRPGGameLibrary.ArtworkIndex(
    [(title: "Ib", icon: 1), (title: "Ib [ENG]", icon: 1)], title: { $0.title })
precondition(equivalentArt.uniqueMatch(for: "Ib EspaÃ±ol 1.05", equivalent: { $0.icon == $1.icon })?.icon == 1)
let conflictingArt = BloomBoxRPGGameLibrary.ArtworkIndex(
    [(title: "Ib", icon: 1), (title: "Ib [ENG]", icon: 2)], title: { $0.title })
precondition(conflictingArt.uniqueMatch(for: "Ib EspaÃ±ol 1.05", equivalent: { $0.icon == $1.icon }) == nil)

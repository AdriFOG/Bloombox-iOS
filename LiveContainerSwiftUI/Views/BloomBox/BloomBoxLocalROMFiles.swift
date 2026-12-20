import Foundation

/// The UI asks before moving a scanned title. Restrict the action to the
/// actual ROM file (or the RPG Maker project that contains its two databases).
enum BloomBoxLocalROMFiles {
    static func moveToTrash(_ game: BloomBoxRPGGameLibrary.Game, documents: URL) throws {
        let parts = game.relativePath.components(separatedBy: "/")
        guard parts.allSatisfy(BloomBoxRPGGameLibrary.validPathPart), let platform = game.platform else {
            throw BloomBoxFileStore.Failure.invalidFile
        }
        let docs = documents.resolvingSymlinksInPath().standardizedFileURL
        let root = try BloomBoxHuskPathPolicy.scopedURL(in: docs, components: ["ROMs"], isDirectory: true)
        let store = try BloomBoxFileStore(root: root)
        _ = try BloomBoxHuskPathPolicy.scopedURL(in: store.root, components: [".Trash"], isDirectory: true)
        let content = try BloomBoxHuskPathPolicy.scopedURL(in: store.root, components: parts, isDirectory: false)
        guard try content.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw BloomBoxFileStore.Failure.invalidFile
        }
        if platform == .easyRPG {
            // Never move the ROMs root. For a project, the adjacent assets
            // belong together and go to the ROM browser's recoverable Trash.
            guard parts.count > 1 else { throw BloomBoxFileStore.Failure.invalidFile }
            let project = content.deletingLastPathComponent()
            let result = try BloomBoxRPGGameLibrary.scan(documents: docs, entryLimit: 8_000,
                                                       within: Array(parts.dropLast()), descendIntoProjects: true)
            guard !result.incomplete, result.games.count == 1,
                  result.games.first?.id == game.id else { throw BloomBoxFileStore.Failure.invalidFile }
            try store.moveToTrash(project)
        } else {
            try store.moveToTrash(content)
        }
    }
}

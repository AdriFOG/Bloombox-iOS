import Foundation

/// Local index only. Never changes ROMs, resolves guest paths or opens a game.
enum BloomBoxRPGGameLibrary {
    static let folder = "RPG Legacy"

    struct Game: Identifiable, Equatable, Sendable {
        let relativePath: String
        let title: String
        var id: String { relativePath }
    }

    enum MissingFolder: Equatable, Sendable { case roms, rpgLegacy }

    struct ReadFailure: Sendable {
        let relativeFolder: String
        let domain: String
        let code: Int
    }

    struct Snapshot: Sendable {
        let games: [Game]
        let incomplete: Bool
        let missingFolder: MissingFolder?
        let scannedFolders: Int
        let readFailure: ReadFailure?
    }

    static func scan(documents: URL, entryLimit: Int = 20_000, maxDepth: Int = 6) throws -> Snapshot {
        let fm = FileManager.default
        let flags: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        let root = documents.resolvingSymlinksInPath().standardizedFileURL
        let roms = root.appendingPathComponent("ROMs", isDirectory: true)
        let module = roms.appendingPathComponent(folder, isDirectory: true)
        func flagsFor(_ url: URL) throws -> URLResourceValues {
            try url.resourceValues(forKeys: flags)
        }
        for (dir, missing) in [(roms, MissingFolder.roms), (module, .rpgLegacy)] {
            do {
                let info = try flagsFor(dir)
                guard info.isDirectory == true, info.isSymbolicLink == false,
                      dir.resolvingSymlinksInPath().standardizedFileURL.path == dir.path else {
                    throw CocoaError(.fileReadNoPermission)
                }
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return Snapshot(games: [], incomplete: false, missingFolder: missing, scannedFolders: 0, readFailure: nil)
            }
        }

        var incomplete = false
        var scannedFolders = 0
        var readFailure: ReadFailure?
        func recordReadFailure(_ error: Error, in components: [String]) {
            incomplete = true
            guard readFailure == nil else { return }
            let error = error as NSError
            // Keep only a relative folder and error code, never NSError.userInfo
            // or an absolute container path. Do not change access or retry reads.
            readFailure = ReadFailure(relativeFolder: ([folder] + components).joined(separator: "/"),
                                      domain: error.domain, code: error.code)
        }
        var remaining = entryLimit
        var games: [Game] = []
        var pending: [(url: URL, components: [String])] = [(module, [])]
        while let current = pending.popLast() {
            try Task.checkCancellation()
            guard remaining > 0 else { incomplete = true; break }
            guard current.url.resolvingSymlinksInPath().standardizedFileURL.path == current.url.path,
                  try flagsFor(current.url).isSymbolicLink == false else { incomplete = true; continue }

            // Count enumeration attempts, including an enumerator that cannot be created.
            scannedFolders += 1
            // Enumerate a single level lazily so large folders cannot bypass the scan budget.
            guard let entries = fm.enumerator(at: current.url, includingPropertiesForKeys: Array(flags),
                                               options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants],
                                               errorHandler: { _, error in
                                                   recordReadFailure(error, in: current.components)
                                                   return true
                                               }) else {
                recordReadFailure(CocoaError(.fileReadUnknown), in: current.components)
                continue
            }
            var cutOff = false
            var children: [(URL, [String])] = []
            var database: String?
            var databaseCount = 0
            var mapTreeCount = 0
            while let child = entries.nextObject() as? URL {
                try Task.checkCancellation()
                guard remaining > 0 else { incomplete = true; cutOff = true; break }
                remaining -= 1
                let info: URLResourceValues
                do { info = try flagsFor(child) }
                catch { recordReadFailure(error, in: current.components); continue }
                guard info.isSymbolicLink == false else { continue }
                let name = child.lastPathComponent
                let parts = current.components + [name]
                if info.isDirectory == true {
                    children.append((child, parts))
                } else if info.isRegularFile == true {
                    switch name.lowercased() {
                    case "rpg_rt.ldb": database = name; databaseCount += 1
                    case "rpg_rt.lmt": mapTreeCount += 1
                    default: break
                    }
                }
            }

            if cutOff { break }
            if let database, databaseCount == 1, mapTreeCount == 1 {
                games.append(Game(relativePath: ([folder] + current.components + [database]).joined(separator: "/"),
                                  title: current.components.last ?? folder))
                // Asset subfolders within a detected project are not separate games.
            } else if current.components.count < maxDepth {
                pending.append(contentsOf: children)
            } else if !children.isEmpty {
                incomplete = true
            }
        }
        games.sort {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.relativePath < $1.relativePath : order == .orderedAscending
        }
        return Snapshot(games: games, incomplete: incomplete, missingFolder: nil, scannedFolders: scannedFolders, readFailure: readFailure)
    }
}

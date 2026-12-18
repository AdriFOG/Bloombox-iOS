import Foundation

/// Local index only. Never changes ROMs, resolves guest paths or opens a game.
enum BloomBoxRPGGameLibrary {
    static let folder = "ROMs"

    struct Game: Identifiable, Equatable, Sendable {
        let relativePath: String
        let title: String
        let iconNames: [String]

        init(relativePath: String, title: String, iconNames: [String] = []) {
            self.relativePath = relativePath
            self.title = title
            self.iconNames = iconNames
        }

        var id: String { relativePath }
    }

    enum MissingFolder: Equatable, Sendable { case roms }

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

    static func artworkTitleKey(_ input: String) -> String {
        let folded = input.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        let separators = CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'’"))
        var parts = folded.replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .components(separatedBy: separators).filter { !$0.isEmpty }
        let languages: Set<String> = ["espanol", "spanish", "english", "ingles", "japanese", "japones",
                                      "portuguese", "portugues", "french", "frances"]
        if parts.count > 1, let last = parts.last, languages.contains(last) { parts.removeLast() }
        return parts.joined(separator: " ")
    }

    static func scan(documents: URL, entryLimit: Int = 20_000, maxDepth: Int = 64) throws -> Snapshot {
        let fm = FileManager.default
        let flags: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        let root = documents.resolvingSymlinksInPath().standardizedFileURL
        let module = root.appendingPathComponent(folder, isDirectory: true)
        func flagsFor(_ url: URL) throws -> URLResourceValues {
            try url.resourceValues(forKeys: flags)
        }
        do {
            let info = try flagsFor(module)
            guard info.isDirectory == true, info.isSymbolicLink == false,
                  module.resolvingSymlinksInPath().standardizedFileURL.path == module.path else {
                throw CocoaError(.fileReadNoPermission)
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return Snapshot(games: [], incomplete: false, missingFolder: .roms, scannedFolders: 0, readFailure: nil)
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
        var cursor = 0
        while cursor < pending.count {
            let current = pending[cursor]
            cursor += 1
            try Task.checkCancellation()
            guard remaining > 0 else { incomplete = true; break }
            let currentPath = current.url.standardizedFileURL.path
            do {
                let info = try flagsFor(current.url)
                guard info.isDirectory == true, info.isSymbolicLink != true,
                      current.url.resolvingSymlinksInPath().standardizedFileURL.path == currentPath,
                      currentPath == module.path || currentPath.hasPrefix(module.path + "/") else {
                    incomplete = true
                    continue
                }
            } catch {
                recordReadFailure(error, in: current.components)
                continue
            }

            // Match the ROM browser's one-level listing. GameBox explicitly
            // queues child folders and keeps its own depth and processing budget.
            scannedFolders += 1
            let entries: [URL]
            do {
                entries = try fm.contentsOfDirectory(at: current.url,
                                                     includingPropertiesForKeys: Array(flags),
                                                     options: .skipsHiddenFiles)
            } catch {
                recordReadFailure(error, in: current.components)
                continue
            }
            var cutOff = false
            var children: [(URL, [String])] = []
            var database: String?
            var databaseCount = 0
            var mapTreeCount = 0
            var icons: [String] = []
            for child in entries {
                try Task.checkCancellation()
                guard remaining > 0 else { incomplete = true; cutOff = true; break }
                remaining -= 1
                let info: URLResourceValues
                do { info = try flagsFor(child) }
                catch { recordReadFailure(error, in: current.components); continue }
                guard info.isSymbolicLink != true else { continue }
                if info.isSymbolicLink == nil,
                   child.resolvingSymlinksInPath().standardizedFileURL.path != child.standardizedFileURL.path {
                    continue
                }
                let name = child.lastPathComponent
                let parts = current.components + [name]
                if info.isDirectory == true {
                    children.append((child, parts))
                } else if info.isRegularFile == true {
                    switch name.lowercased() {
                    case "rpg_rt.ldb": database = name; databaseCount += 1
                    case "rpg_rt.lmt": mapTreeCount += 1
                    default:
                        if name.lowercased().hasSuffix(".ico") { icons.append(name) }
                    }
                }
            }

            if cutOff { break }
            if let database, databaseCount == 1, mapTreeCount == 1 {
                games.append(Game(relativePath: (current.components + [database]).joined(separator: "/"),
                                  title: current.components.last ?? "RPG Legacy",
                                  iconNames: Array(icons.sorted {
                                      let rank = ["rpg_rt.ico": 0, "icon.ico": 1]
                                      let lhs = rank[$0.lowercased()] ?? 2, rhs = rank[$1.lowercased()] ?? 2
                                      return lhs == rhs ? $0 < $1 : lhs < rhs
                                  }.prefix(4))))
                // Asset subfolders within a detected project are not separate games.
                if !current.components.isEmpty { continue }
            }
            if current.components.count < maxDepth {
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

import Foundation

/// Local index only. Never changes ROMs, resolves guest paths or opens a game.
enum BloomBoxRPGGameLibrary {
    static let folder = "ROMs"

    enum Platform: String, Sendable {
        case easyRPG = "RPG Legacy", nds = "NDS", snes = "SNES", nes = "NES"
        case gba = "GBA", gb = "GB", gbc = "GBC", n64 = "N64"

        var bundledCore: String {
            switch self {
            case .easyRPG: return "easyrpg"
            case .nds: return "melondsds"
            case .snes: return "bsnes"
            case .nes: return "fceumm"
            case .gba: return "mgba"
            case .gb, .gbc: return "gambatte"
            case .n64: return "mupen64plus.next"
            }
        }

        static func fileROM(named name: String) -> Self? {
            switch (name as NSString).pathExtension.lowercased() {
            case "nds": return .nds
            case "sfc", "smc": return .snes
            case "nes": return .nes
            case "gba": return .gba
            case "gb": return .gb
            case "gbc": return .gbc
            case "n64", "z64", "v64": return .n64
            default: return nil
            }
        }

        static func content(named name: String) -> Self? {
            name.lowercased() == "rpg_rt.ldb" ? .easyRPG : fileROM(named: name)
        }
    }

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
        var platform: Platform? {
            relativePath.split(separator: "/").last.flatMap { Platform.content(named: String($0)) }
        }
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

    static func validPathPart(_ value: String) -> Bool {
        !value.isEmpty && !value.hasPrefix(".") && !value.contains("/") && !value.contains("\\") &&
            value.rangeOfCharacter(from: .controlCharacters) == nil
    }

    /// Associate store artwork only with a game in the just-published file or
    /// directory. Never guess between multiple games using the same title.
    static func downloadedGame(at published: URL, documents: URL, listingTitle: String) throws -> Game? {
        guard published.isFileURL, documents.isFileURL else { return nil }
        let documentAlias = documents.standardizedFileURL
        let docs = documentAlias.resolvingSymlinksInPath().standardizedFileURL
        let roms = docs.appendingPathComponent(folder, isDirectory: true)
        let aliasROMs = documentAlias.appendingPathComponent(folder, isDirectory: true)
        // iOS can spell the visible Documents path with or without /private.
        // Normalize only the known Documents prefix, never a link inside ROMs.
        let publishedPath = published.standardizedFileURL.path
        guard let prefix = [roms.path + "/", aliasROMs.path + "/"].first(where: { publishedPath.hasPrefix($0) }) else { return nil }
        let parts = String(publishedPath.dropFirst(prefix.count)).components(separatedBy: "/")
        guard parts.allSatisfy(validPathPart), let name = parts.last else { return nil }
        let target = parts.reduce(roms) { $0.appendingPathComponent($1) }
        guard target.resolvingSymlinksInPath().standardizedFileURL.path == target.path else { return nil }
        let info = try target.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
        if info.isRegularFile == true, Platform.fileROM(named: name) != nil {
            return Game(relativePath: parts.joined(separator: "/"), title: (name as NSString).deletingPathExtension)
        }
        guard info.isDirectory == true else { return nil }
        // Use the same project boundary as the launcher. An asset directory
        // inside an RPG Maker project must not compete for the receipt.
        let result = try scan(documents: docs, entryLimit: 8_000, within: parts)
        guard !result.incomplete else { return nil }
        if result.games.count == 1 { return result.games.first }
        return ArtworkIndex(result.games, title: { $0.title }).uniqueMatch(for: listingTitle)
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

    /// A second pass for older, manually imported ROMs. Never use a partial title:
    /// the complete normalized name must still identify one catalog entry.
    static func legacyArtworkTitleKey(_ input: String) -> String {
        var title = input
            .replacingOccurrences(of: "Ã±", with: "ñ", options: .caseInsensitive)
            .replacingOccurrences(of: "â€™", with: "’")
        let version = #"(?:[\s_\-]+[\[(]?(?:v(?:er(?:sion)?)?\.?\s*)?\d{1,3}(?:\.\d{1,4}){1,3}[\])]?)$"#
        let language = #"(?i)(?:[\s_\-]+|[\[(])(?:español|espanol|spanish|esp|english|ingles|inglés|eng|japanese|japones|japonés|jpn|portuguese|portugues|português|por|french|frances|francés|fra)[\])]?$"#
        for _ in 0..<4 {
            let previous = title
            title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            title = title.replacingOccurrences(of: version, with: "", options: .regularExpression)
            title = title.replacingOccurrences(of: language, with: "", options: .regularExpression)
            if title == previous { break }
        }
        title = title.replacingOccurrences(of: #"(?i)['’]s(?=$|[^\p{L}\p{N}])"#,
                                           with: "", options: .regularExpression)
        return artworkTitleKey(title)
    }

    /// Prefer an unambiguous full-title match. The normalized legacy alias is
    /// only a fallback and must also identify exactly one catalog entry.
    struct ArtworkIndex<Value> {
        private let exact: [String: [Value]]
        private let aliases: [String: [Value]]

        init(_ values: [Value], title: (Value) -> String) {
            exact = Dictionary(grouping: values) { BloomBoxRPGGameLibrary.artworkTitleKey(title($0)) }
            aliases = Dictionary(grouping: values) { BloomBoxRPGGameLibrary.legacyArtworkTitleKey(title($0)) }
        }

        func uniqueMatch(for title: String, equivalent: ((Value, Value) -> Bool)? = nil) -> Value? {
            func unambiguous(_ matches: [Value]) -> Value? {
                guard let first = matches.first else { return nil }
                if matches.count == 1 { return first }
                guard let equivalent, matches.dropFirst().allSatisfy({ equivalent(first, $0) }) else { return nil }
                return first
            }
            let exactKey = BloomBoxRPGGameLibrary.artworkTitleKey(title)
            if !exactKey.isEmpty, let matches = exact[exactKey] {
                return unambiguous(matches)
            }
            let alias = BloomBoxRPGGameLibrary.legacyArtworkTitleKey(title)
            guard !alias.isEmpty, let matches = aliases[alias] else { return nil }
            return unambiguous(matches)
        }
    }

    static func scan(documents: URL, entryLimit: Int = 20_000, maxDepth: Int = 64,
                     within relativeDirectory: [String] = [], descendIntoProjects: Bool = false) throws -> Snapshot {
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
        guard relativeDirectory.allSatisfy(validPathPart) else { throw CocoaError(.fileReadNoPermission) }
        let scopedRoot = relativeDirectory.reduce(module) { $0.appendingPathComponent($1, isDirectory: true) }
        var pending: [(url: URL, components: [String])] = [(scopedRoot, relativeDirectory)]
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
            var romFiles: [String] = []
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
                guard !name.hasPrefix("."), name.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
                let parts = current.components + [name]
                if info.isDirectory == true {
                    children.append((child, parts))
                } else if info.isRegularFile == true {
                    switch name.lowercased() {
                    case "rpg_rt.ldb": database = name; databaseCount += 1
                    case "rpg_rt.lmt": mapTreeCount += 1
                    default:
                        if name.lowercased().hasSuffix(".ico") { icons.append(name) }
                        else if Platform.fileROM(named: name) != nil { romFiles.append(name) }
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
                if !descendIntoProjects && !current.components.isEmpty { continue }
            }
            let iconsByStem = Dictionary(grouping: icons.sorted()) {
                ($0 as NSString).deletingPathExtension.lowercased()
            }
            for name in romFiles {
                let title = (name as NSString).deletingPathExtension
                games.append(Game(relativePath: (current.components + [name]).joined(separator: "/"),
                                  title: title, iconNames: Array((iconsByStem[title.lowercased()] ?? []).prefix(4))))
            }
            if current.components.count - relativeDirectory.count < maxDepth {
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

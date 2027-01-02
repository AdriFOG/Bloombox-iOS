import Foundation
import CryptoKit
import Combine
import ImageIO

// A draft may be incomplete. A subscription always passes the same validator as an export.
struct BBStoreDraft: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case roms }
    enum Icon: String, Codable, CaseIterable, Sendable {
        case cube = "cube.fill", star = "star.fill", game = "gamecontroller.fill", music = "music.note"
        case book = "book.fill", wand = "wand.and.stars", leaf = "leaf.fill", heart = "heart.fill"
    }
    enum Cover: String, Codable, CaseIterable, Sendable { case orbit, stripes, gradient }
    enum Ink: String, Codable, CaseIterable, Sendable { case blue, purple, pink, orange, teal, green, graphite }

    struct Category: Codable, Equatable, Identifiable, Sendable {
        var id = "c-" + UUID().uuidString.lowercased()
        var name = ""
    }
    struct App: Codable, Equatable, Identifiable, Sendable {
        var id = "a-" + UUID().uuidString.lowercased()
        var name = ""
        var version = ""
        var description = ""
        var pageURL = ""
        var category = "" // Empty means uncategorized.
        var icon: Icon = .cube
        var iconJPEG: Data?
        var romURL: String?
    }
    enum LinkKind: String, Codable, CaseIterable, Sendable {
        case youtube, github, web
    }
    struct CreatorLink: Codable, Equatable, Identifiable, Sendable {
        let kind: LinkKind
        var label: String
        var address: String
        var id: LinkKind { kind }

        func checkedURL() throws -> URL {
            let url = try BBCommunityCatalog.link(address, feed: false)
            guard BBPublicFetch.validWebPage(url) else { throw Problem.creatorLinks }
            let host = url.host?.lowercased() ?? ""
            switch kind {
            case .youtube:
                guard ["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"].contains(host) else { throw Problem.creatorLinks }
            case .github:
                guard ["github.com", "www.github.com"].contains(host) else { throw Problem.creatorLinks }
            case .web: break
            }
            return url
        }
    }

    static let descriptionLimit = 300
    static let nameLimit = 100
    static let versionLimit = 40
    static let categoryLimit = 60
    static let buttonLimit = 32

    var creatorLinks: [CreatorLink]?
    var schemaVersion = 2
    var kind: Kind?
    var isROMStore: Bool { kind == .roms }
    var id = "s-" + UUID().uuidString.lowercased()
    var name = ""
    var author = ""
    var description = ""
    var icon: Icon = .star
    var cover: Cover = .orbit
    var primary: Ink = .blue
    var secondary: Ink = .purple
    var iconJPEG: Data?
    var coverJPEG: Data?
    var categories = [Category]()
    var apps = [App]()
    static let filename = "bloombox-store.json"

    static func validManifestFilename(_ filename: String) -> Bool {
        filename == Self.filename ||
            filename.range(of: #"\Abloombox-store-[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?\.json\z"#,
                           options: .regularExpression) != nil
    }

    var additionalFilename: String {
        // Stable across store renames; two stores with the same title still export separately.
        "bloombox-store-" + id + ".json"
    }

    enum Problem: Error, Equatable {
        case name, author, description, appCount, categoryCount, category(Int), resource, creatorLinks
        case appName(Int), version(Int), summary(Int), page(Int), group(Int), romDownload(Int), size
        case archiveLink(Int)
    }

    mutating func useROMTemplate() {
        kind = .roms
        let consoles = [("nsw", "NSW"), ("nes", "NES"), ("snes", "SNES"), ("n64", "Nintendo 64"),
                        ("gb", "Game Boy"), ("gba", "Game Boy Advance"), ("nds", "Nintendo DS"),
                        ("genesis", "Mega Drive / Genesis"), ("ps1", "PlayStation"), ("psp", "PSP")]
        for (key, title) in consoles where categories.count < 24 {
            let id = "c-console-" + key
            if !categories.contains(where: { $0.id == id || $0.name.caseInsensitiveCompare(title) == .orderedSame }) {
                categories.append(.init(id: id, name: title))
            }
        }
        if apps.isEmpty { icon = .game }
    }

    mutating func removeCategory(_ id: String) {
        categories.removeAll { $0.id == id }
        for index in apps.indices where apps[index].category == id { apps[index].category = "" }
    }

    static func validImage(_ bytes: Data, cover: Bool) -> Bool {
        guard bytes.count <= (cover ? 65536 : 24576), bytes.starts(with: [0xff, 0xd8]),
              bytes.suffix(2) == Data([0xff, 0xd9]),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? Int,
              let h = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...(cover ? 960 : 256)).contains(w), (1...(cover ? 540 : 256)).contains(h),
              CGImageSourceCreateImageAtIndex(source, 0, nil) != nil,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return false }
        return true
    }

    private static func validID(_ id: String) -> Bool {
        id.utf8.count <= 80 && id.first?.isLetter == true &&
            id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || "-._".contains($0)) }
    }

    private static func valid(_ text: String, _ limit: Int, multiline: Bool = false) -> Bool {
        !text.isEmpty && text.count <= limit &&
        text == text.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !text.contains("<") && !text.contains(">") &&
        !text.unicodeScalars.contains {
            if $0.value == 0x200D || (multiline && CharacterSet.newlines.contains($0)) { return false }
            return CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format
        }
    }

    func listingDestination(_ app: App) throws -> URL {
        let text = app.pageURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let file = app.romURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty { return try BBCommunityCatalog.link(text, feed: false) }
        if isROMStore && !file.isEmpty { return try BBCommunityCatalog.link(file, feed: false) }
        throw BBPublicFetch.Failure.origin
    }

    func directROM(_ app: App, console: Category) -> URL? {
        guard isROMStore else { return nil }
        let file = app.romURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = app.pageURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return BBRomFile.link(file, console: console) ?? BBRomFile.link(text, console: console)
    }

    func romDownloadSource(_ app: App, console: Category) -> URL? {
        if let direct = directROM(app, console: console) { return direct }
        guard isROMStore else { return nil }
        for address in [app.romURL ?? "", app.pageURL] {
            if let original = try? BBCommunityCatalog.link(address, feed: false),
               BBDriveROMSource(original) != nil { return original }
        }
        return nil
    }

    fileprivate func checkedApps(exporting: Bool = false, archive: Bool = false) throws -> [BBCommunityCatalog.Entry] {
        guard schemaVersion == 2, Self.validID(id), Self.valid(name, Self.nameLimit) else { throw Problem.name }
        guard Self.valid(author, Self.nameLimit) else { throw Problem.author }
        guard Self.valid(description, exporting ? Self.descriptionLimit : 1200, multiline: true) else { throw Problem.description }
        guard categories.count <= 24 else { throw Problem.categoryCount }
        var groups = Set<String>(), titles = Set<String>()
        for (n, group) in categories.enumerated() {
            guard Self.validID(group.id), Self.valid(group.name, Self.categoryLimit),
                  groups.insert(group.id).inserted, titles.insert(group.name.lowercased()).inserted
            else { throw Problem.category(n + 1) }
        }
        guard (1...(archive ? 10000 : 100)).contains(apps.count) else { throw Problem.appCount }
        var seen = Set<String>()
        var result = [BBCommunityCatalog.Entry]()
        for (index, app) in apps.enumerated() {
            if archive { try Task.checkCancellation() }
            let n = index + 1
            guard Self.validID(app.id), seen.insert(app.id).inserted,
                  Self.valid(app.name, Self.nameLimit) else { throw Problem.appName(n) }
            guard (isROMStore && app.version.isEmpty) || Self.valid(app.version, Self.versionLimit) else { throw Problem.version(n) }
            guard Self.valid(app.description, exporting ? Self.descriptionLimit : 1200, multiline: true) else { throw Problem.summary(n) }
            guard groups.contains(app.category) || (!isROMStore && app.category.isEmpty) else { throw Problem.group(n) }
            guard let url = try? listingDestination(app) else { throw Problem.page(n) }
            if isROMStore, let address = app.romURL?.trimmingCharacters(in: .whitespacesAndNewlines),
               !address.isEmpty, (try? BBCommunityCatalog.link(address, feed: false)) == nil {
                throw Problem.romDownload(n)
            }
            if let bytes = app.iconJPEG, !Self.validImage(bytes, cover: false) { throw Problem.resource }
            result.append(.init(id: app.id, name: app.name, version: app.version,
                                description: app.description, page: url))
        }
        if let creatorLinks {
            guard creatorLinks.count <= LinkKind.allCases.count,
                  Set(creatorLinks.map(\.kind)).count == creatorLinks.count,
                  creatorLinks.allSatisfy({ Self.valid($0.label, Self.buttonLimit) && (try? $0.checkedURL()) != nil })
            else { throw Problem.creatorLinks }
        }
        if let iconJPEG, !Self.validImage(iconJPEG, cover: false) { throw Problem.resource }
        if let coverJPEG, !Self.validImage(coverJPEG, cover: true) { throw Problem.resource }
        return result
    }

    func export(archiveRevision: Int64? = nil) throws -> Data {
        var exported = self
        let trim = CharacterSet.whitespacesAndNewlines
        exported.name = name.trimmingCharacters(in: trim)
        exported.author = author.trimmingCharacters(in: trim)
        exported.description = description.trimmingCharacters(in: trim)
        for index in exported.categories.indices {
            exported.categories[index].name = categories[index].name.trimmingCharacters(in: trim)
        }
        for index in exported.apps.indices {
            exported.apps[index].name = apps[index].name.trimmingCharacters(in: trim)
            exported.apps[index].version = apps[index].version.trimmingCharacters(in: trim)
            exported.apps[index].description = apps[index].description.trimmingCharacters(in: trim)
            let page = apps[index].pageURL.trimmingCharacters(in: trim)
            let file = apps[index].romURL?.trimmingCharacters(in: trim) ?? ""
            // Keep the existing JSON shape, with a usable primary link even if
            // the author supplied a single ROM download rather than a project page.
            exported.apps[index].pageURL = isROMStore && page.isEmpty ? file : page
            exported.apps[index].romURL = isROMStore && !file.isEmpty ? file : nil
        }
        if let links = creatorLinks {
            exported.creatorLinks = links.map {
                .init(kind: $0.kind, label: $0.label.trimmingCharacters(in: trim),
                      address: $0.address.trimmingCharacters(in: trim))
            }
        }
        _ = try exported.checkedApps(exporting: true, archive: archiveRevision != nil)
        if let revision = archiveRevision { return try BBStoreArchive.encode(exported, revision: revision) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(exported)
        guard data.count <= BBCommunityCatalog.maxBytes else { throw Problem.size }
        return data
    }

    // Reject undeclared fields at every level, including any assertion of trust.
    fileprivate static func parse(_ data: Data, root: [String: Any]) throws -> Self {
        let keys: Set<String> = ["schemaVersion", "id", "name", "author", "description", "icon",
                                 "cover", "primary", "secondary", "categories", "apps"]
        if let rawLinks = root["creatorLinks"] {
            guard let links = rawLinks as? [[String: Any]], links.count <= LinkKind.allCases.count,
                  links.allSatisfy({ Set($0.keys) == ["kind", "label", "address"] })
            else { throw BBPublicFetch.Failure.format }
        }
        guard Set(root.keys).subtracting(["iconJPEG", "coverJPEG", "creatorLinks", "kind"]) == keys,
              root["kind"] == nil || (root["kind"] as? String) == Kind.roms.rawValue,
              ["iconJPEG", "coverJPEG"].allSatisfy({ root[$0] == nil || root[$0] is String }),
              let groups = root["categories"] as? [[String: Any]], groups.count <= 24,
              groups.allSatisfy({ Set($0.keys) == ["id", "name"] }),
              let apps = root["apps"] as? [[String: Any]], (1...100).contains(apps.count),
              apps.allSatisfy({ row in
                  Set(row.keys).subtracting(["iconJPEG", "romURL"]) == ["id", "name", "version", "description", "pageURL", "category", "icon"] &&
                      (row["iconJPEG"] == nil || row["iconJPEG"] is String) &&
                      (row["romURL"] == nil || (root["kind"] as? String) == Kind.roms.rawValue && row["romURL"] is String)
              })
        else { throw BBPublicFetch.Failure.format }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}


/// ROMs are file downloads, never app installations. A catalog cannot supply local paths.
enum BBRomFile {
    private static let rules: [String: (folder: String, extensions: Set<String>)] = [
        "nsw": ("NSW", ["nsp", "xci", "nsz", "xcz"]), "nes": ("NES", ["nes", "fds", "unf", "unif"]),
        "snes": ("SNES", ["sfc", "smc"]), "n64": ("N64", ["z64", "v64", "n64"]),
        "gb": ("GB", ["gb", "gbc"]), "gba": ("GBA", ["gba"]), "nds": ("NDS", ["nds", "dsi", "srl"]),
        "genesis": ("Mega Drive", ["md", "smd", "gen", "bin"]), "ps1": ("PS1", ["chd", "iso", "bin", "pbp"]),
        "psp": ("PSP", ["iso", "cso", "chd", "pbp"])
    ]
    private static let archives: Set<String> = ["zip", "7z", "rar"]
    private static let extras: Set<String> = ["3ds", "cia", "gcm", "rvz", "wbfs", "a26", "a78", "pce", "cue", "ccd"]

    private static func key(_ group: BBStoreDraft.Category) -> String {
        let prefix = "c-console-"
        if group.id.hasPrefix(prefix) { return String(group.id.dropFirst(prefix.count)) }
        switch group.name.lowercased().trimmingCharacters(in: .whitespaces) {
        case "nintendo ds", "ds": return "nds"
        case "nintendo switch", "switch": return "nsw"
        case "super nintendo", "super famicom": return "snes"
        case "nintendo 64": return "n64"
        case "game boy": return "gb"
        case "game boy advance": return "gba"
        case "mega drive", "genesis", "mega drive / genesis": return "genesis"
        case "playstation": return "ps1"
        default: return group.name.lowercased().trimmingCharacters(in: .whitespaces)
        }
    }

    static func folder(_ group: BBStoreDraft.Category) -> String {
        if let known = rules[key(group)] { return known.folder }
        let clean = group.name.split { !$0.isASCII || (!$0.isLetter && !$0.isNumber && $0 != "-") }
            .joined(separator: " ")
        return clean.isEmpty ? group.id.uppercased() : String(clean.prefix(60))
    }

    static func permitsFilename(_ name: String, console: BBStoreDraft.Category) -> Bool {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "drive.google.com"
        parts.path = "/" + name
        guard let url = parts.url, let checked = link(url.absoluteString, console: console) else { return false }
        return checked.lastPathComponent == name
    }

    static func link(_ address: String, console: BBStoreDraft.Category? = nil) -> URL? {
        guard let url = BBExternalCatalog.link(address), BBPublicFetch.valid(url),
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath,
              let decoded = path.removingPercentEncoding,
              !path.lowercased().contains("%2f"), !path.lowercased().contains("%5c"),
              !decoded.utf8.contains(92), !decoded.contains("%"),
              !decoded.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              !decoded.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format }),
              let name = decoded.split(separator: "/").last, !decoded.hasSuffix("/"),
              !name.hasPrefix("."), name.utf8.count <= 220,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let all = rules.values.reduce(into: extras) { $0.formUnion($1.extensions) }
        let allowed = (console.flatMap { rules[key($0)]?.extensions } ?? all).union(archives)
        return allowed.contains(url.pathExtension.lowercased()) ? url : nil
    }
}

struct BBCommunityCatalog: Sendable {
    struct Entry: Identifiable, Sendable {
        let id: String
        let name: String
        let version: String
        let description: String
        let page: URL
    }
    let id: String
    let name: String
    let author: String
    let apps: [Entry]
    var design: BBStoreDraft? = nil
    var archive: BBStoreArchive? = nil

    func metadata(_ id: String) -> BBStoreDraft.App? {
        if let index = archive?.positions[id] { return design?.apps[index] }
        return design?.apps.first { $0.id == id }
    }

    func listing(_ id: String) -> BBStoreDraft.App? {
        guard var app = metadata(id) else { return nil }
        if let archive { app.iconJPEG = archive.image(id) }
        return app
    }

    func page(offset: Int, category: String?) throws -> [Entry] {
        guard let archive else { throw BBPublicFetch.Failure.format }
        return try archive.page(offset: offset, category: category).map { id in
            guard let position = archive.positions[id] else { throw BBPublicFetch.Failure.format }
            return apps[position]
        }
    }

    static let maxBytes = 262144
    var isROMStore: Bool { design?.isROMStore == true }

    func entries(in category: BBStoreDraft.Category) -> [Entry] {
        guard let design else { return [] }
        let ids = Set(design.apps.filter { $0.category == category.id }.map(\.id))
        return apps.filter { ids.contains($0.id) }
    }

    var editableCopy: BBStoreDraft {
        if var design {
            if let archive {
                for i in design.apps.indices { design.apps[i].iconJPEG = archive.image(design.apps[i].id) }
            }
            return design
        }
        var draft = BBStoreDraft()
        draft.id = id
        draft.name = name
        draft.author = author
        draft.apps = apps.map {
            BBStoreDraft.App(id: $0.id, name: $0.name, version: $0.version,
                             description: $0.description, pageURL: $0.page.absoluteString)
        }
        return draft
    }

    static func link(_ raw: String, feed: Bool) throws -> URL {
        if !feed {
            guard let url = BBExternalCatalog.listingLink(raw) else { throw BBPublicFetch.Failure.origin }
            return url
        }
        guard let url = BBExternalCatalog.link(raw), BBPublicFetch.valid(url),
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath,
              let decoded = path.removingPercentEncoding,
              !decoded.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              !path.lowercased().contains("%2f"), !path.lowercased().contains("%5c"),
              url.query == nil, !url.path.contains("\\"), !url.path.contains("%"),
              !url.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !url.pathComponents.contains(".."), !url.pathComponents.contains(".") else { throw BBPublicFetch.Failure.origin }
        guard url.pathExtension.lowercased() == "json" || url.pathExtension.lowercased() == "bstore" else {
            throw BBPublicFetch.Failure.format
        }
        return url
    }

    static func decode(_ data: Data) throws -> Self {
        if data.starts(with: [80, 75, 3, 4]) { return try BBStoreArchive.open(data) }
        typealias Object = [String: Any]
        guard data.count <= maxBytes, let raw = String(data: data, encoding: .utf8),
              raw.trimmingCharacters(in: .whitespacesAndNewlines).first == "{",
              let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let version = root["schemaVersion"] as? NSNumber, CFGetTypeID(version) != CFBooleanGetTypeID()
        else { throw BBPublicFetch.Failure.format }
        if version == 2 {
            let design = try BBStoreDraft.parse(data, root: root)
            return try Self(id: design.id, name: design.name, author: design.author,
                            apps: design.checkedApps(), design: design)
        }
        guard version == 1, Set(root.keys) == ["schemaVersion", "id", "name", "author", "apps"],
              let rows = root["apps"] as? [Object], (1...100).contains(rows.count)
        else { throw BBPublicFetch.Failure.format }
        func field(_ object: Object, _ key: String, _ length: Int) throws -> String {
            guard let value = object[key] as? String, !value.isEmpty, value.utf8.count <= length,
                  value == value.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.contains("<"), !value.contains(">"),
                  !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) ||
                      $0.properties.generalCategory == .format }) else { throw BBPublicFetch.Failure.format }
            if key == "id" {
                guard value.first?.isLetter == true, value.allSatisfy({ $0.isASCII &&
                    ($0.isLowercase || $0.isNumber || "-._".contains($0)) }) else { throw BBPublicFetch.Failure.format }
            }
            return value
        }
        var seen = Set<String>()
        var apps = [Entry]()
        for row in rows {
            let id = try field(row, "id", 80)
            guard Set(row.keys) == ["id","name","version","description","pageURL"], seen.insert(id).inserted else {
                throw BBPublicFetch.Failure.format
            }
            guard let address = row["pageURL"] as? String else { throw BBPublicFetch.Failure.format }
            apps.append(try Entry(id: id, name: field(row, "name", 100), version: field(row, "version", 40),
                                  description: field(row, "description", 1200),
                                  page: link(address, feed: false)))
        }
        return try Self(id: field(root, "id", 80), name: field(root, "name", 100),
                        author: field(root, "author", 100), apps: apps)
    }

    static func read(_ file: URL, mapped: Bool = false) throws -> Data {
        let archive = file.pathExtension.lowercased() == "bstore"
        let maxBytes = archive ? BBStoreArchive.limit : Self.maxBytes
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false, let size = info.fileSize,
              size > 0, size <= maxBytes else { throw BBPublicFetch.Failure.size }
        if mapped && archive {
            let data = try Data(contentsOf: file, options: .alwaysMapped)
            guard data.count == size, data.starts(with: [80, 75, 3, 4]) else { throw BBPublicFetch.Failure.format }
            return data
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: maxBytes + 1), data.count == size,
              archive == data.starts(with: [80, 75, 3, 4]) else { throw BBPublicFetch.Failure.format }
        return data
    }
}

// Limit all live search windows together, including overlapping views during transitions.
// The directory has its own 32 MiB cache. Search retains at most six maximum-sized ZIPs.
final class BBPreviewLease: Sendable {
    private final class Pool: @unchecked Sendable {
        let lock = NSLock()
        var used = 0
        func reserve(_ bytes: Int) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard used + bytes <= 96 * 1024 * 1024 else { return false }
            used += bytes
            return true
        }
    }
    private static let pool = Pool()
    let item: BBSubscription
    init?(_ item: BBSubscription) {
        guard Self.pool.reserve(item.data.count) else { return nil }
        self.item = item
    }
    deinit { _ = Self.pool.reserve(-item.data.count) }
}

// A worst-first heap keeps only the requested prefix. Results carry offsets
// into immutable inputs until the last step, never a package per match.
struct BBSearchPrefix {
    struct Hit {
        let id: String
        let title: String
        let source: UUID?
        let offset: Int
    }
    let limit: Int
    let reverse: Bool
    private(set) var total = 0
    private var heap = [Hit]()

    init(limit: Int, reverse: Bool) {
        self.limit = max(1, limit)
        self.reverse = reverse
    }

    private func before(_ a: Hit, _ b: Hit) -> Bool {
        let order = a.title.localizedStandardCompare(b.title)
        if order == .orderedSame { return a.id < b.id }
        return reverse ? order == .orderedDescending : order == .orderedAscending
    }

    mutating func add(_ next: Hit) {
        total += 1
        if heap.count < limit {
            heap.append(next)
            var i = heap.count - 1
            while i > 0 {
                let parent = (i - 1) / 2
                guard before(heap[parent], heap[i]) else { break }
                heap.swapAt(i, parent)
                i = parent
            }
        } else if before(next, heap[0]) {
            heap[0] = next
            var i = 0
            while i * 2 + 1 < heap.count {
                var child = i * 2 + 1
                if child + 1 < heap.count && before(heap[child], heap[child + 1]) { child += 1 }
                guard before(heap[i], heap[child]) else { break }
                heap.swapAt(i, child)
                i = child
            }
        }
    }

    func ordered() throws -> [Hit] {
        try heap.sorted { a, b in
            try Task.checkCancellation()
            return before(a, b)
        }
    }
}

enum BBStoreWork {
    static func run<Value: Sendable>(priority: TaskPriority,
                                     _ body: @escaping @Sendable () throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let worker = Task.detached(priority: priority) {
            try Task.checkCancellation()
            return try body()
        }
        let result = await withTaskCancellationHandler(operation: { await worker.result },
                                                       onCancel: { worker.cancel() })
        try Task.checkCancellation()
        return try result.get()
    }
}

struct BBSubscription: Identifiable, Sendable {
    let id: UUID
    let source: URL?
    let data: Data
    let catalog: BBCommunityCatalog
    let saved: Date
    let defaultVisibleOnHome: Bool
    let radarOrigin: BBVerifiedDirectory.Store?

    // Shared revocation check for queued work, retries, and the final handoff.
    func permitsTransfer(preview: BBVerifiedDirectory.Store?) async -> Bool {
        guard !Task.isCancelled,
              BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)) else { return false }
        if let store = preview ?? radarOrigin {
            guard radarOrigin == nil || radarOrigin?.catalogKey == store.catalogKey,
                  source == store.catalogURL, store.valid,
                  store.catalogSHA256 == catalog.archive?.digest,
                  store.catalogRevision == catalog.archive?.revision else { return false }
            let approved = await BBVerifiedDirectory.shared.refresh()
            guard approved.contains(where: { $0.catalogKey == store.catalogKey }) else { return false }
        }
        // Check the local record after any network suspension, including saved signed stores.
        if preview == nil {
            guard let current = await BBCommunityCache.shared.savedSubscription(id),
                  current.source == source, current.data == data,
                  current.radarOrigin?.catalogKey == radarOrigin?.catalogKey,
                  BBStoreVisibility.onHome(current,
                    overrides: BBStoreVisibility.overrides(UserDefaults.standard.data(forKey: BBStoreVisibility.homeOverridesKey) ?? Data()),
                    legacyPaused: BBStoreVisibility.paused(UserDefaults.standard.data(forKey: BBStoreVisibility.pausedKey) ?? Data()))
            else { return false }
        }
        return !Task.isCancelled && BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
    }

    // Carry the reviewed prior digest only in memory. A stale review cannot replace a newer record.
    private(set) var migrationDigest: String?

    static func localCopy(_ file: URL, existing: [BBSubscription]) throws -> Self {
        let item = try Self(source: nil, data: BBCommunityCatalog.read(file))
        if let incoming = item.catalog.archive, let prior = existing.first(where: {
            $0.source == nil && $0.catalog.id == item.catalog.id
        }) {
            var replacement = Self(replacing: prior, with: item)
            if let previous = prior.catalog.archive {
                try requireStore(incoming.revision > previous.revision)
            } else {
                try requireStore(item.isConversion(of: prior))
                replacement.migrationDigest = BBStoreArchive.sha(prior.data)
            }
            return replacement
        }
        return item
    }

    fileprivate func isConversion(of prior: Self) -> Bool {
        guard prior.source == nil, source == nil, prior.radarOrigin == nil, radarOrigin == nil,
              prior.catalog.archive == nil, catalog.archive != nil, prior.catalog.id == catalog.id,
              prior.catalog.author == catalog.author, prior.catalog.isROMStore == catalog.isROMStore,
              prior.catalog.apps.count == catalog.apps.count,
              prior.catalog.design?.creatorLinks ?? [] == catalog.design?.creatorLinks ?? [] else { return false }
        let old = Dictionary(uniqueKeysWithValues: prior.catalog.apps.map { ($0.id, $0.page) })
        return catalog.apps.allSatisfy {
            old[$0.id] == $0.page && prior.catalog.metadata($0.id)?.romURL == catalog.metadata($0.id)?.romURL
        }
    }

    private init(replacing prior: Self, with item: Self) {
        id = prior.id
        source = prior.source
        saved = item.saved
        data = item.data
        catalog = item.catalog
        defaultVisibleOnHome = prior.defaultVisibleOnHome
        radarOrigin = nil
    }

    init(id: UUID = UUID(), source: URL?, data: Data, saved: Date = Date(),
         defaultVisibleOnHome: Bool = false, radarOrigin: BBVerifiedDirectory.Store? = nil) throws {
        if let source { _ = try BBCommunityCatalog.link(source.absoluteString, feed: true) }
        if let radarOrigin {
            guard radarOrigin.valid, source == radarOrigin.catalogURL else { throw BBPublicFetch.Failure.origin }
        }
        self.radarOrigin = radarOrigin
        self.id = id
        self.source = source
        self.data = data
        self.catalog = try BBCommunityCatalog.decode(data)
        if let source {
            try requireStore((source.pathExtension.lowercased() == "bstore") == (catalog.archive != nil))
        }
        if let radarOrigin {
            try requireStore(radarOrigin.catalogSHA256 == catalog.archive?.digest &&
                             radarOrigin.catalogRevision == catalog.archive?.revision)
        }
        self.saved = saved
        self.defaultVisibleOnHome = defaultVisibleOnHome
    }
}

enum BBStoreVisibility {
    static let bloomKey = "BloomBox.Store.CuratedEnabled.v1"
    // Reuse the original Accretion Home preference, not the removed storefront switch.
    static let accretionHomeKey = "BloomBox.Store.ExternalSuggestions"
    static let homeOverridesKey = "BloomBox.Store.HomeSubscriptionOverrides.v1"
    static let pausedKey = "BloomBox.Store.PausedSubscriptions.v1"

    static func paused(_ data: Data) -> Set<UUID> {
        Set((try? JSONDecoder().decode([UUID].self, from: data)) ?? [])
    }

    static func onHome(_ item: BBSubscription, overrides: [String: Bool], legacyPaused: Set<UUID>) -> Bool {
        overrides[item.id.uuidString] ?? (item.defaultVisibleOnHome && !legacyPaused.contains(item.id))
    }

    static func activeInListings(_ item: BBSubscription, overrides: [String: Bool],
                                 legacyPaused: Set<UUID>, approved: Set<String>) -> Bool {
        guard item.radarOrigin.map({ approved.contains($0.catalogKey) }) ?? true else { return false }
        return onHome(item, overrides: overrides, legacyPaused: legacyPaused)
    }

    static func overrides(_ data: Data) -> [String: Bool] {
        (try? JSONDecoder().decode([String: Bool].self, from: data)) ?? [:]
    }

    static func settingHome(_ id: UUID, enabled: Bool?, in data: Data) -> Data {
        var values = overrides(data)
        values[id.uuidString] = enabled
        return (try? JSONEncoder().encode(values)) ?? data
    }

    static func setting(_ id: UUID, enabled: Bool, in data: Data) -> Data {
        var ids = paused(data)
        if enabled { ids.remove(id) } else { ids.insert(id) }
        return (try? JSONEncoder().encode(ids.sorted { $0.uuidString < $1.uuidString })) ?? data
    }
}

/// One local acknowledgement for external catalogs, independent of visibility.
enum BBExternalStoreConsent {
    static let key = "BloomBox.Store.ExternalConsentVersion"
    static let currentVersion = 1

    static func accepted(_ version: Int) -> Bool { version == currentVersion }

    static func permits(_ enabled: Bool, version: Int) -> Bool {
        enabled && accepted(version)
    }

    static func finishWizard(bloom: Bool, accretion: Bool, acknowledged: Bool,
                             preview: Bool, defaults: UserDefaults = .standard) {
        guard !preview else { return }
        defaults.set(bloom, forKey: BBStoreVisibility.bloomKey)
        defaults.set(accretion, forKey: BBStoreVisibility.accretionHomeKey)
        if acknowledged { defaults.set(currentVersion, forKey: key) }
    }
}

struct BBCommunityListing: Identifiable, Sendable {
    let store: BBSubscription
    let entry: BBCommunityCatalog.Entry
    var id: String { store.id.uuidString + ":" + entry.id }
    var designApp: BBStoreDraft.App? { store.catalog.listing(entry.id) }

    var sourceLine: String {
        [store.catalog.name, store.catalog.author].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var summary: String? {
        entry.description.isEmpty ? nil : entry.description
    }

    // Both manifest versions validate the HTTPS link. The native installer only receives a reviewed file.
    var downloadPage: URL? {
        try? BBCommunityCatalog.link(entry.page.absoluteString, feed: false)
    }

    static func matching(_ stores: [BBSubscription], query: String, reverse: Bool = false) -> [Self] {
        var rows = [Self]()
        matching(stores, query: query) { store, offset in
            rows.append(Self(store: store, entry: store.catalog.apps[offset]))
        }
        return rows.sorted { a, b in
            let order = a.entry.name.localizedStandardCompare(b.entry.name)
            if order == .orderedSame { return a.id < b.id }
            return reverse ? order == .orderedDescending : order == .orderedAscending
        }
    }

    static func matching(_ stores: [BBSubscription], query: String, visit: (BBSubscription, Int) -> Void) {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        for store in stores where !store.catalog.isROMStore {
            for (offset, entry) in store.catalog.apps.enumerated() {
                guard !Task.isCancelled else { return }
                let fields = [entry.name, entry.description, store.catalog.name, store.catalog.author]
                if terms.allSatisfy({ term in fields.contains { $0.range(of: term, options: options) != nil } }) {
                    visit(store, offset)
                }
            }
        }
    }

    static func recommendations(_ stores: [BBSubscription]) -> [Self] {
        // Rotate through subscribed stores in saved order instead of filling the row from one source.
        let appStores = stores.filter { !$0.catalog.isROMStore }
        let levelCount = appStores.map { $0.catalog.apps.count }.max() ?? 0
        var rows: [Self] = []
        for index in 0..<levelCount {
            for store in appStores where store.catalog.apps.indices.contains(index) {
                rows.append(Self(store: store, entry: store.catalog.apps[index]))
                if rows.count == 6 { return rows }
            }
        }
        return rows
    }
}

extension Notification.Name {
    static let bloomBoxCommunitySubscriptionsChanged = Self("BloomBox.CommunitySubscriptionsChanged")
    static let bloomBoxStoreDraftExportsChanged = Self("BloomBox.StoreDraftExportsChanged")
}

actor BBCommunityCache {
    private(set) var localRevision: UInt64 = 0
    static let shared = BBCommunityCache(folder: FileManager.default.urls(for: .applicationSupportDirectory,
        in: .userDomainMask)[0].appendingPathComponent("BloomBoxCommunity-v1", isDirectory: true))
    private var folder: URL
    private var attempts: [URL: Date] = [:]
    init(folder: URL) { self.folder = folder }

    private struct Record: Codable {
        let source: URL?
        let data: Data
        let saved: Date
        let defaultVisibleOnHome: Bool?
        let radarOrigin: BBVerifiedDirectory.Store?
        var archiveHash: String? = nil
        var catalogID: String? = nil
    }

    private struct Stamp: Equatable {
        let inode: UInt64
        let size: Int
        let modified: Date

        init?(_ url: URL) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let number = attributes[.systemFileNumber] as? NSNumber,
                  let bytes = attributes[.size] as? NSNumber,
                  let date = attributes[.modificationDate] as? Date else { return nil }
            inode = number.uint64Value
            size = bytes.intValue
            modified = date
        }
    }
    private var decoded = [UUID: (record: Data, stamp: Stamp, item: BBSubscription)]()
    private func blob(_ id: UUID, _ digest: String) -> URL {
        folder.appendingPathComponent("Packages", isDirectory: true)
            .appendingPathComponent(id.uuidString + "-" + digest + ".bstore")
    }

    private func path(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".plist") }

    // A record remains manageable even if its body cannot be opened. Never treat an
    // unreadable directory as free capacity when committing a subscription.
    private func inventory() throws -> [UUID] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return [] }
        guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
        else { throw BBPublicFetch.Failure.origin }
        return try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).compactMap { url in
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  url.lastPathComponent == path(id).lastPathComponent else { return nil }
            return id
        }
    }

    func snapshot() throws -> (items: [BBSubscription], unavailable: [UUID]) {
        let ids = try inventory().sorted { $0.uuidString < $1.uuidString }
        try Task.checkCancellation()
        let items = load(Array(ids.prefix(12)))
        try Task.checkCancellation()
        let loaded = Set(items.map(\.id))
        return (items, ids.filter { !loaded.contains($0) })
    }

    func list() -> [BBSubscription] { (try? snapshot().items) ?? [] }

    func savedSubscription(_ id: UUID) -> BBSubscription? {
        guard (try? inventory().contains(id)) == true else { return nil }
        return load([id]).first
    }

    private func metadata(_ id: UUID) -> (Data, Record)? {
        let url = path(id)
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? Int.max) < 300000,
              let bytes = try? Data(contentsOf: url), bytes.count < 300000,
              let record = try? PropertyListDecoder().decode(Record.self, from: bytes) else { return nil }
        return (bytes, record)
    }

    private func load(_ ids: [UUID]) -> [BBSubscription] {
        ids.compactMap { id -> BBSubscription? in
            guard !Task.isCancelled, let (bytes, record) = metadata(id) else { return nil }
            var data = record.data
            var stamp: Stamp?
            if let digest = record.archiveHash {
                guard data.isEmpty, digest.range(of: #"\A[0-9a-f]{64}\z"#, options: .regularExpression) != nil else { return nil }
                let url = blob(id, digest)
                guard (try? url.deletingLastPathComponent().resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                      (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile) == true,
                      (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return nil }
                stamp = Stamp(url)
                if let hit = decoded[id], hit.record == bytes, hit.stamp == stamp { return hit.item }
                decoded[id] = nil
                guard let package = try? BBCommunityCatalog.read(url, mapped: true) else { return nil }
                data = package
            }
            let item = try? BBSubscription(id: id, source: record.source, data: data, saved: record.saved,
                                       defaultVisibleOnHome: record.defaultVisibleOnHome ?? true,
                                       radarOrigin: record.radarOrigin)
            guard item?.catalog.archive?.digest == record.archiveHash,
                  record.catalogID == nil || record.catalogID == item?.catalog.id else { return nil }
            if let item, let stamp { decoded[id] = (bytes, stamp, item) }
            return item
        }.sorted { $0.saved > $1.saved }
    }

    // Only an explicitly reviewed addition may start enabled. Updates retain their saved visibility.
    func save(_ subscription: BBSubscription, activateNew: Bool = false, reviewedMigration: Bool = false) throws {
        if activateNew {
            try Task.checkCancellation()
            guard BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)) else {
                throw BBPublicFetch.Failure.origin
            }
        }
        let records = try snapshot()
        let current = records.items
        try Task.checkCancellation()
        let prior = current.first(where: { $0.id == subscription.id })
        if let prior {
            guard prior.source == subscription.source, prior.catalog.id == subscription.catalog.id,
                  prior.radarOrigin?.identityKey == subscription.radarOrigin?.identityKey else {
                throw BBPublicFetch.Failure.origin
            }
            if prior.catalog.archive == nil && subscription.catalog.archive != nil {
                guard reviewedMigration, subscription.isConversion(of: prior),
                      subscription.migrationDigest == BBStoreArchive.sha(prior.data),
                      BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
                else { throw BBPublicFetch.Failure.origin }
            }
            if let old = prior.catalog.archive {
                guard let new = subscription.catalog.archive, new.revision > old.revision ||
                        (new.revision == old.revision && new.digest == old.digest) else { throw BBPublicFetch.Failure.origin }
            }
        } else {
            // Count every record. A missing body still owns its identity. An unreadable
            // record with unknown identity must be repaired or explicitly removed.
            guard current.count + records.unavailable.count < 12, subscription.migrationDigest == nil,
                  !FileManager.default.fileExists(atPath: path(subscription.id).path),
                  records.unavailable.allSatisfy({ id in
                      guard let (_, record) = metadata(id) else { return false }
                      if let source = record.source { return subscription.source != source }
                      if subscription.source != nil { return true }
                      guard let catalogID = record.catalogID else { return false }
                      return catalogID != subscription.catalog.id
                  }), !current.contains(where: { $0.source == subscription.source &&
                ($0.source != nil || $0.catalog.id == subscription.catalog.id) }) else { throw BBPublicFetch.Failure.size }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw BBPublicFetch.Failure.origin }
        #if os(iOS)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
        #endif
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let digest = subscription.catalog.archive?.digest
        let bytes = try encoder.encode(Record(source: subscription.source, data: digest == nil ? subscription.data : Data(), saved: subscription.saved,
                                              defaultVisibleOnHome: prior?.defaultVisibleOnHome ?? activateNew,
                                              radarOrigin: subscription.radarOrigin, archiveHash: digest,
                                              catalogID: subscription.catalog.id))
        let old = prior?.catalog.archive?.digest
        var staged: URL?
        do {
            if let digest, digest != old {
                let url = blob(subscription.id, digest)
                let parent = url.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try requireStore(try parent.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false)
                try BBPublicFetch.checkDisk(parent, stored: 0, target: subscription.data.count)
                try subscription.data.write(to: url, options: .atomic)
                staged = url
            }
            try Task.checkCancellation()
            if activateNew || reviewedMigration || subscription.radarOrigin != nil {
                guard BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
                else { throw BBPublicFetch.Failure.origin }
            }
            try bytes.write(to: path(subscription.id), options: .atomic)
        } catch {
            if let staged { try? FileManager.default.removeItem(at: staged) }
            throw error
        }
        decoded[subscription.id] = nil
        if let old, old != digest { try? FileManager.default.removeItem(at: blob(subscription.id, old)) }
        localRevision &+= 1
    }

    func addReviewedRadar(_ item: BBSubscription, store: BBVerifiedDirectory.Store) throws {
        try Task.checkCancellation()
        guard BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)),
              item.source == store.catalogURL else { throw BBPublicFetch.Failure.origin }
        if let saved = list().first(where: { $0.source == store.catalogURL }) {
            if store.catalogFormat != nil, saved.radarOrigin?.identityKey == store.identityKey,
               saved.radarOrigin?.catalogKey != store.catalogKey {
                try save(BBSubscription(id: saved.id, source: item.source, data: item.data,
                                        saved: item.saved, radarOrigin: store))
                return
            }
            guard saved.radarOrigin?.catalogKey == store.catalogKey else { throw BBPublicFetch.Failure.origin }
            return
        }
        try save(BBSubscription(source: item.source, data: item.data, saved: item.saved, radarOrigin: store),
                 activateNew: true)
    }

    func remove(_ id: UUID) throws {
        let fm = FileManager.default
        guard try inventory().contains(id),
              try path(id).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
              try path(id).resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
        else { throw BBPublicFetch.Failure.format }
        try Task.checkCancellation()
        try fm.removeItem(at: path(id))
        decoded[id] = nil
        let parent = folder.appendingPathComponent("Packages", isDirectory: true)
        if (try? parent.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
           let files = try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil) {
            for file in files where file.lastPathComponent.hasPrefix(id.uuidString + "-") {
                let hash = String(file.deletingPathExtension().lastPathComponent.dropFirst(37))
                guard hash.range(of: #"\A[0-9a-f]{64}\z"#, options: .regularExpression) != nil,
                      file.lastPathComponent == blob(id, hash).lastPathComponent, Stamp(file) != nil else { continue }
                try? fm.removeItem(at: file)
            }
        }
        localRevision &+= 1
    }

    // Refresh only an existing link and keep the last valid copy on errors.
    func refreshLinked(ids: Set<UUID>? = nil) async -> Bool {
        func allowed() -> Bool {
            BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
        }
        var changed = false
        for prior in list() where ids?.contains(prior.id) ?? true {
            guard allowed(), !Task.isCancelled else { break }
            guard let source = prior.source, let updated = try? await fetch(source, previous: prior),
                  allowed(), !Task.isCancelled,
                  updated.data != prior.data || updated.radarOrigin?.catalogKey != prior.radarOrigin?.catalogKey,
                  let current = list().first(where: { $0.id == prior.id }),
                  current.source == source, current.saved == prior.saved, current.data == prior.data,
                  current.radarOrigin?.catalogKey == prior.radarOrigin?.catalogKey else { continue }
            do {
                try save(updated)
                changed = true
            } catch { /* Keep the last saved catalog. */ }
        }
        return changed
    }

    func fetch(_ source: URL, previous: BBSubscription?) async throws -> BBSubscription {
        _ = try BBCommunityCatalog.link(source.absoluteString, feed: true)
        attempts = attempts.filter { Date().timeIntervalSince($0.value) < 60 }
        guard attempts.count < 12, attempts[source] == nil else { throw BBPublicFetch.Failure.busy }
        attempts[source] = Date()
        if let previous, let savedOrigin = previous.radarOrigin {
            let approved = await BBVerifiedDirectory.shared.refresh()
            guard let origin = approved.first(where: { $0.identityKey == savedOrigin.identityKey }) else {
                throw BBPublicFetch.Failure.origin
            }
            let item = try await BBVerifiedDirectory.shared.catalog(origin, preview: false)
            guard source == item.source, previous.catalog.id == item.catalog.id else { throw BBPublicFetch.Failure.origin }
            return try BBSubscription(id: previous.id, source: source, data: item.data, saved: item.saved,
                                      radarOrigin: origin)
        }
        return try await BBPublicFetch.staged(source, kind: source.pathExtension.lowercased() == "bstore" ? .bstore : .catalog) { file, destination in
            _ = try BBCommunityCatalog.link(destination.absoluteString, feed: true)
            let item = try BBSubscription(id: previous?.id ?? UUID(), source: source, data: BBCommunityCatalog.read(file))
            if let previous {
                guard previous.catalog.id == item.catalog.id, previous.source == source else {
                    throw BBPublicFetch.Failure.origin
                }
            }
            return item
        }
    }
}

// Local identifiers are independent from any IDs read from a manifest.
struct BBStoredDraft: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var content = BBStoreDraft()
    var modified = Date()
    var exportedAt: Date?
    var importedRevision: Int64?

    static func editableFile(_ url: URL) throws -> Self {
        let catalog = try BBCommunityCatalog.decode(BBCommunityCatalog.read(url))
        guard catalog.apps.count <= 100 else { throw BBPublicFetch.Failure.size }
        return Self(content: catalog.editableCopy, importedRevision: catalog.archive?.revision)
    }

    func prepareExport(archive: Bool, now: Date = Date()) throws -> (bytes: Data, receipt: Self) {
        guard archive else { return (try content.export(), self) }
        let next = max(Int64(now.timeIntervalSince1970 * 1000),
                       min(importedRevision ?? 0, BBStoreArchive.highestRevision) + 1)
        var receipt = self
        receipt.importedRevision = next
        return (try content.export(archiveRevision: next), receipt)
    }
}

actor BBStoreDraftLibrary {
    private(set) var localRevision: UInt64 = 0
    static let shared = BBStoreDraftLibrary(folder: FileManager.default.urls(for: .applicationSupportDirectory,
        in: .userDomainMask)[0].appendingPathComponent("BloomBoxStoreDrafts-v1", isDirectory: true))
    static let limit = 24
    private let folder: URL
    init(folder: URL) { self.folder = folder }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".plist") }

    private func files() throws -> [URL] {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw BBPublicFetch.Failure.origin
        }
        #if os(iOS)
        var directory = folder
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        #endif
        return try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "plist" }
    }

    func list() throws -> [BBStoredDraft] {
        try files().compactMap { url -> BBStoredDraft? in
            guard let uuid = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  url.lastPathComponent == file(uuid).lastPathComponent,
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? Int.max) <= 1_048_576,
                  let bytes = try? Data(contentsOf: url), bytes.count <= 1_048_576,
                  let record = try? PropertyListDecoder().decode(BBStoredDraft.self, from: bytes),
                  record.id == uuid, record.content.schemaVersion == 2,
                  record.content.apps.count <= 100, record.content.categories.count <= 24,
                  Set(record.content.apps.map(\.id)).count == record.content.apps.count,
                  Set(record.content.categories.map(\.id)).count == record.content.categories.count,
                  record.content.iconJPEG.map({ BBStoreDraft.validImage($0, cover: false) }) ?? true,
                  record.content.coverJPEG.map({ BBStoreDraft.validImage($0, cover: true) }) ?? true,
                  record.content.apps.allSatisfy({ $0.iconJPEG.map { BBStoreDraft.validImage($0, cover: false) } ?? true })
            else { return nil }
            return record
        }.sorted { $0.modified > $1.modified }
    }

    private func savedRecord(_ id: UUID) -> BBStoredDraft? {
        let url = file(id)
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? Int.max) <= 1_048_576,
              let data = try? Data(contentsOf: url), data.count <= 1_048_576,
              let record = try? PropertyListDecoder().decode(BBStoredDraft.self, from: data),
              record.id == id else { return nil }
        return record
    }

    func markExported(_ record: BBStoredDraft, at date: Date = Date()) throws {
        var latest = savedRecord(record.id) ?? record
        latest.exportedAt = max(latest.exportedAt ?? date, date)
        if let revision = record.importedRevision { latest.importedRevision = max(latest.importedRevision ?? 0, revision) }
        try save(latest)
    }

    func save(_ record: BBStoredDraft) throws {
        try Task.checkCancellation()
        let urls = try files()
        let target = file(record.id)
        guard urls.count < Self.limit || urls.contains(where: { $0.lastPathComponent == target.lastPathComponent }),
              record.content.apps.count <= 100, record.content.categories.count <= 24 else {
            throw BBPublicFetch.Failure.size
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var persisted = record
        if let previous = savedRecord(record.id) {
            if let date = previous.exportedAt { persisted.exportedAt = max(persisted.exportedAt ?? date, date) }
            if let revision = previous.importedRevision {
                persisted.importedRevision = max(persisted.importedRevision ?? 0, revision)
            }
        }
        let data = try encoder.encode(persisted)
        guard data.count <= 1_048_576 else { throw BBPublicFetch.Failure.size }
        try Task.checkCancellation()
        try data.write(to: target, options: .atomic)
        localRevision &+= 1
    }

    func remove(_ id: UUID) throws {
        guard try files().contains(where: { $0.lastPathComponent == file(id).lastPathComponent }) else {
            throw BBPublicFetch.Failure.format
        }
        try FileManager.default.removeItem(at: file(id))
        localRevision &+= 1
    }
}

extension Notification.Name {
    static let bloomBoxVerifiedDirectoryUpdated = Self("BloomBox.VerifiedCommunityDirectoryUpdated")
    static let bloomBoxVerifiedArtworkUpdated = Self("BloomBox.VerifiedCommunityArtworkUpdated")
}

actor BBVerifiedDirectory {
    static let shared = BBVerifiedDirectory()
    static let pinnedKey = "BLZDNJVkB0PyMxiuMSkhG9ZAyOU+w7YC3V+5KWJq+HTVU/slmjaB0yKfozzyD3JWpi5E1uXAwhqDqHfvSbqfOKc="
    private static let endpoint = URL(string: "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/community-stores.signed.json")!
    private static let limit = 512 * 1024

    // A unique URL prevents a raw.githubusercontent.com CDN response from
    // reusing a retired store list after the operator publishes a higher revision.
    private static func freshEndpoint() -> URL {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "_bb_refresh",
            value: String(Int64(Date().timeIntervalSince1970 * 1_000)))]
        return components.url!
    }

    struct Store: Codable, Identifiable, Sendable {
        let repoID: Int64
        let ownerID: Int64
        let repository: String
        let name: String
        let featured: Bool
        var manifestPath: String? = nil
        var verified: Bool? = nil
        // Only packagesV1 may supply this all-or-nothing extension.
        var catalogFormat: String? = nil
        var catalogRevision: Int64? = nil
        var catalogSHA256: String? = nil
        var catalogOrigin: String? = nil
        var filename: String { manifestPath ?? BBStoreDraft.filename }
        var validTransport: Bool {
            if catalogFormat == nil && catalogRevision == nil && catalogSHA256 == nil && catalogOrigin == nil {
                return BBStoreDraft.validManifestFilename(filename)
            }
            guard catalogFormat == "bstore-v1", let revision = catalogRevision,
                  (1...9_007_199_254_740_991).contains(revision), let hash = catalogSHA256,
                  hash.range(of: #"\A[0-9a-f]{64}\z"#, options: .regularExpression) != nil,
                  filename.hasSuffix(".bstore"),
                  BBStoreDraft.validManifestFilename(String(filename.dropLast(7)) + ".json"),
                  let origin = catalogOrigin, let commit = origin.split(separator: "/").dropLast().last,
                  commit.range(of: #"\A[0-9a-f]{40}\z"#, options: .regularExpression) != nil,
                  origin == "https://raw.githubusercontent.com/\(repository)/\(commit)/\(filename)" else { return false }
            return true
        }
        var id: String { String(repoID) + ":" + filename }
        var catalogKey: String {
            guard let hash = catalogSHA256, let revision = catalogRevision, let origin = catalogOrigin else { return identityKey }
            return identityKey + ":" + String(revision) + ":" + hash + ":" + origin
        }
        var identityKey: String {
            let legacy = String(repoID) + ":" + String(ownerID) + ":" + repository
            return filename == BBStoreDraft.filename ? legacy : legacy + ":" + filename
        }
        var repoURL: URL { URL(string: "https://github.com/" + repository)! }
        var catalogURL: URL {
            URL(string: "https://api.github.com/repositories/\(repoID)/contents/\(filename)")!
        }

        var valid: Bool {
            guard repoID > 0, ownerID > 0, validTransport, (1...120).contains(name.utf8.count),
                  name == name.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format
                  }),
                  repository.utf8.count <= 140,
                  repository.range(of: #"\A[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?/[A-Za-z0-9_.-]{1,100}\z"#,
                                   options: .regularExpression) != nil
            else { return false }
            let repo = repository.split(separator: "/")[1]
            return repo != "." && repo != ".." && !repo.lowercased().hasSuffix(".git")
        }
    }

    struct HomePick: Decodable, Identifiable, Sendable {
        enum Kind: String, Decodable, Sendable { case app, rom, store }
        let kind: Kind
        let repoID: Int64?
        let manifestPath: String?
        var filename: String { manifestPath ?? BBStoreDraft.filename }
        let entryID: String?
        let catalog: BBBuiltInStoreID?
        // Legacy payloads may omit label. V2 requires it, but never uses it as app metadata.
        let label: String?

        var id: String {
            let source: String
            if let catalog {
                source = "builtin:\(catalog.rawValue)"
            } else if let repoID {
                let suffix = manifestPath == nil ? "" : ":\(filename)"
                source = "repo:\(repoID)\(suffix)"
            } else {
                source = "invalid"
            }
            return kind.rawValue + ":" + source + ":" + (entryID ?? "")
        }

        var valid: Bool {
            if let catalog {
                guard repoID == nil, manifestPath == nil, kind == .app, let entryID else { return false }
                let rule = catalog == .bloomBox ? #"\A[A-Za-z0-9._-]{1,99}\z"# : #"\A[a-z0-9._-]{1,255}\z"#
                return entryID.range(of: rule, options: .regularExpression) != nil
            }
            guard let repoID, repoID > 0, BBStoreDraft.validManifestFilename(filename) else { return false }
            if kind == .store { return entryID == nil }
            guard let entryID else { return false }
            return entryID.range(of: #"\A[a-z][a-z0-9._-]{0,79}\z"#, options: .regularExpression) != nil
        }

        var validLabel: Bool {
            guard let label, (1...120).contains(label.utf8.count) else { return false }
            return !label.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format
            })
        }

        // A signed pick is a reference, not authority to show a disabled or missing listing.
        func builtInListing<Listing>(_ rows: [Listing], source: BBBuiltInStoreID,
                                     enabled: Bool, id: (Listing) -> String) -> Listing? {
            guard enabled, catalog == source, kind == .app, let entryID else { return nil }
            return rows.first { id($0) == entryID }
        }
    }

    // Watermarks survive absence, blocks and repository renames. Never grant
    // authorization from this local history. Only a verified envelope can do that.
    struct PackageHistory: Codable, Sendable {
        struct Version: Codable, Sendable {
            let revision: Int64
            let hash: String
        }
        private var versions = [String: Version]()
        mutating func accept(_ approved: [Store]) -> [Store] {
            var accepted = [Store]()
            for store in approved {
                if let revision = store.catalogRevision, let hash = store.catalogSHA256 {
                    let id = String(store.ownerID) + ":" + store.id
                    if let old = versions[id] {
                        guard revision > old.revision || (revision == old.revision && hash == old.hash) else { continue }
                    } else if versions.count >= 10_000 { continue }
                    versions[id] = Version(revision: revision, hash: hash)
                }
                accepted.append(store)
            }
            return accepted
        }
    }

    struct HomeTarget: Identifiable, Sendable {
        let pick: HomePick
        let store: Store
        var id: String { pick.id }
    }

    func homePicks() -> [HomePick] {
        _ = cached()
        return last?.homePicks ?? []
    }

    func homeTargets() -> [HomeTarget] {
        let stores = Dictionary(uniqueKeysWithValues: cached().map { ($0.id, $0) })
        return homePicks().compactMap { pick in
            guard let repoID = pick.repoID, let store = stores[String(repoID) + ":" + pick.filename] else { return nil }
            return HomeTarget(pick: pick, store: store)
        }
    }

    func catalogForHomeTarget(_ target: HomeTarget) async throws -> BBSubscription {
        guard homeTargets().contains(where: { $0.id == target.id && $0.store.catalogKey == target.store.catalogKey })
        else { throw Invalid.directory }
        if let cached = catalogCache[target.store.id], cached.ownerID == target.store.ownerID,
           cached.repository == target.store.repository, Date().timeIntervalSince(cached.item.saved) < 300 {
            return cached.item
        }
        let item = try await catalog(target.store, preview: false)
        guard homeTargets().contains(where: { $0.id == target.id && $0.store.catalogKey == target.store.catalogKey })
        else { throw Invalid.directory }
        return item
    }

    private struct Envelope: Decodable {
        let payload: Data
        let signature: Data
    }

    private struct Directory: Decodable {
        let schemaVersion: Int
        let revision: Int64
        let stores: [Store]
        let storesV2: [Store]?
        let packagesV1: [Store]?
        let blockedRepoIDs: [Int64]
        let blockedOwnerIDs: [Int64]
        let blockedRepoIDsV2: [Int64]?
        let homePicks: [HomePick]?
        let homePicksV2: [HomePick]?
        let homePicksV3: [HomePick]?

        private enum CodingKeys: String, CodingKey {
            case schemaVersion, revision, stores, storesV2, packagesV1, blockedRepoIDs, blockedRepoIDsV2, blockedOwnerIDs, homePicks, homePicksV2, homePicksV3
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
            revision = try values.decode(Int64.self, forKey: .revision)
            stores = try values.decode([Store].self, forKey: .stores)
            packagesV1 = values.contains(.packagesV1) ? try values.decode([Store].self, forKey: .packagesV1) : nil
            storesV2 = values.contains(.storesV2) ? try values.decode([Store].self, forKey: .storesV2) : nil
            blockedRepoIDs = try values.decode([Int64].self, forKey: .blockedRepoIDs)
            blockedRepoIDsV2 = values.contains(.blockedRepoIDsV2) ? try values.decode([Int64].self, forKey: .blockedRepoIDsV2) : nil
            blockedOwnerIDs = try values.decode([Int64].self, forKey: .blockedOwnerIDs)
            homePicks = try values.decodeIfPresent([HomePick].self, forKey: .homePicks)
            homePicksV2 = values.contains(.homePicksV2) ? try values.decode([HomePick].self, forKey: .homePicksV2) : nil
            homePicksV3 = values.contains(.homePicksV3) ? try values.decode([HomePick].self, forKey: .homePicksV3) : nil
        }

        func highlights(approved stores: [Store]) throws -> [HomePick] {
            let legacy = homePicks ?? []
            let current = homePicksV3 ?? homePicksV2 ?? legacy
            guard legacy.count <= 8, legacy.allSatisfy({ $0.valid && $0.catalog == nil && $0.manifestPath == nil }),
                  Set(legacy.map(\.id)).count == legacy.count,
                  current.count <= 8, current.allSatisfy(\.valid),
                  Set(current.map(\.id)).count == current.count,
                  homePicksV3 == nil && homePicksV2 == nil || current.allSatisfy(\.validLabel)
            else { throw Invalid.directory }
            let approvedIDs = Set(stores.map(\.id))
            return current.filter { pick in
                if let repoID = pick.repoID { return approvedIDs.contains(String(repoID) + ":" + pick.filename) }
                return pick.catalog != nil
            }
        }

        func approved() throws -> [Store] {
            let currentBlocks = blockedRepoIDsV2 ?? blockedRepoIDs
            let repoBlocks = Set(currentBlocks)
            let ownerBlocks = Set(blockedOwnerIDs)
            guard schemaVersion == 1, revision > 0, stores.count <= 1_000,
                  currentBlocks.count <= 5_000, blockedRepoIDs.count <= 5_000, blockedOwnerIDs.count <= 5_000,
                  repoBlocks.count == currentBlocks.count, ownerBlocks.count == blockedOwnerIDs.count,
                  repoBlocks.allSatisfy({ $0 > 0 }), ownerBlocks.allSatisfy({ $0 > 0 }),
                  stores.allSatisfy({ $0.valid && $0.manifestPath == nil }),
                  Set(stores.map(\.repoID)).count == stores.count,
                  Set(stores.map { $0.repository.lowercased() }).count == stores.count
            else { throw Invalid.directory }
            let legacy = storesV2 ?? stores
            let packages = packagesV1 ?? []
            guard legacy.allSatisfy({ $0.catalogFormat == nil }),
                  packages.allSatisfy({ $0.catalogFormat == "bstore-v1" }) else { throw Invalid.directory }
            let catalogs = legacy + packages
            let groups = Dictionary(grouping: catalogs, by: \.repoID)
            let repoNames = Dictionary(grouping: catalogs, by: { $0.repository.lowercased() })
            guard catalogs.count <= 1_000, catalogs.allSatisfy(\.valid),
                  Set(catalogs.map(\.id)).count == catalogs.count,
                  groups.values.allSatisfy({ group in
                      group.count <= 6 && Set(group.map(\.ownerID)).count == 1 &&
                          Set(group.map { $0.repository.lowercased() }).count == 1
                  }),
                  repoNames.values.allSatisfy({ Set($0.map(\.repoID)).count == 1 })
            else { throw Invalid.directory }
            let available = catalogs.filter { !repoBlocks.contains($0.repoID) && !ownerBlocks.contains($0.ownerID) }
            let featured = Set(available.lazy.filter(\.featured).prefix(3).map(\.id))
            return available.map { store in
                guard store.featured && !featured.contains(store.id) else { return store }
                // Retain the exact filename and operator decision when clamping recommendations.
                return Store(repoID: store.repoID, ownerID: store.ownerID, repository: store.repository,
                             name: store.name, featured: false, manifestPath: store.manifestPath, verified: store.verified,
                             catalogFormat: store.catalogFormat, catalogRevision: store.catalogRevision,
                             catalogSHA256: store.catalogSHA256, catalogOrigin: store.catalogOrigin)
            }
        }
    }

    private struct GitHubIdentity: Decodable {
        struct Owner: Decodable { let id: Int64 }
        let id: Int64
        let owner: Owner
        let full_name: String
        let `private`: Bool
    }

    private struct GitHubCatalogFile: Decodable {
        let path: String
        let type: String
        let size: Int
        let encoding: String
        let content: String
    }

    private struct LoadedCatalog {
        let ownerID: Int64
        let repository: String
        let item: BBSubscription
    }
    private var catalogCache: [String: LoadedCatalog] = [:]
    private struct PendingCatalog {
        let token: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<BBSubscription, Error>]
    }
    private var catalogRequests: [String: PendingCatalog] = [:]

    private func detach(_ key: String, waiter: UUID) {
        guard let continuation = catalogRequests[key]?.waiters.removeValue(forKey: waiter) else { return }
        if catalogRequests[key]?.waiters.isEmpty == true {
            catalogRequests.removeValue(forKey: key)?.task.cancel()
        }
        continuation.resume(throwing: CancellationError())
    }

    private func complete(_ key: String, token: UUID, result: Result<BBSubscription, Error>) {
        guard catalogRequests[key]?.token == token,
              let pending = catalogRequests.removeValue(forKey: key) else { return }
        for waiter in pending.waiters.values { waiter.resume(with: result) }
    }

    private func sharedCatalog(_ store: Store) async throws -> BBSubscription {
        let requestKey = store.catalogKey
        let waiter = UUID()
        return try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                if catalogRequests[requestKey] != nil {
                    catalogRequests[requestKey]?.waiters[waiter] = continuation
                    return
                }
                let token = UUID()
                let task = Task {
                    do {
                        try Task.checkCancellation()
                        let item = try await fetchCatalog(store)
                        complete(requestKey, token: token, result: .success(item))
                    } catch { complete(requestKey, token: token, result: .failure(error)) }
                }
                catalogRequests[requestKey] = PendingCatalog(token: token, task: task, waiters: [waiter: continuation])
            }
        }, onCancel: { Task { await self.detach(requestKey, waiter: waiter) } })
    }
    private var previewAttempts: [Date] = []

    func isOperatorVerified(_ store: Store) -> Bool {
        cached().contains { $0.catalogKey == store.catalogKey && $0.verified == true }
    }

    private func stillApproved(_ store: Store) -> Bool {
        cached().contains {
            $0.id == store.id && $0.ownerID == store.ownerID && $0.repository == store.repository &&
                $0.catalogKey == store.catalogKey
        }
    }

    func catalog(_ store: Store, preview: Bool, reloadPreview: Bool = false) async throws -> BBSubscription {
        guard store.valid, stillApproved(store) else { throw Invalid.directory }
        try Task.checkCancellation()
        if catalogRequests[store.catalogKey] != nil {
            let item = try await sharedCatalog(store)
            try Task.checkCancellation()
            guard stillApproved(store) else { throw Invalid.directory }
            return item
        }
        if preview {
            if !reloadPreview, let entry = catalogCache[store.id], entry.ownerID == store.ownerID,
               entry.item.radarOrigin?.catalogKey == (store.catalogFormat == nil ? nil : store.catalogKey),
               entry.repository == store.repository, Date().timeIntervalSince(entry.item.saved) < 300 {
                return entry.item
            }
            previewAttempts = previewAttempts.filter { Date().timeIntervalSince($0) < 60 }
            guard previewAttempts.count < 8 else { throw Invalid.directory }
            previewAttempts.append(Date())
        }
        let item = try await sharedCatalog(store)
        try Task.checkCancellation()
        guard stillApproved(store) else { throw Invalid.directory }
        let previous = catalogCache.removeValue(forKey: store.id)?.item
        while catalogCache.count >= 12 || catalogCache.values.reduce(item.data.count, { $0 + $1.item.data.count }) > 32 * 1024 * 1024 {
            guard let oldest = catalogCache.min(by: { $0.value.item.saved < $1.value.item.saved }) else { break }
            catalogCache.removeValue(forKey: oldest.key)
        }
        catalogCache[store.id] = LoadedCatalog(ownerID: store.ownerID, repository: store.repository, item: item)
        if let previous, previous.data != item.data {
            await MainActor.run {
                NotificationCenter.default.post(name: .bloomBoxVerifiedArtworkUpdated, object: store.id)
            }
        }
        return item
    }

    private func fetchCatalog(_ store: Store) async throws -> BBSubscription {
        _ = try await checkedRepository(store)
        // Address the repository by its signed numeric ID, not a redirectable name.
        let url = store.catalogURL
        try Task.checkCancellation()
        if let origin = store.catalogOrigin, let raw = URL(string: origin) {
            let result = try await BBPublicFetch.staged(raw, kind: .bstore) { file, destination in
                guard destination == raw else { throw Invalid.directory }
                let data = try BBCommunityCatalog.read(file)
                guard BBStoreArchive.sha(data) == store.catalogSHA256 else { throw Invalid.directory }
                return try BBSubscription(source: url, data: data, radarOrigin: store)
            }
            try Task.checkCancellation()
            _ = try await checkedRepository(store)
            return result
        }
        let bytes = try await read(url, limit: 400 * 1024)
        try Task.checkCancellation()
        let file = try JSONDecoder().decode(GitHubCatalogFile.self, from: bytes)
        guard file.path == store.filename, file.type == "file", file.encoding == "base64",
              (1...BBCommunityCatalog.maxBytes).contains(file.size),
              let data = Data(base64Encoded: file.content.filter { !$0.isNewline }),
              data.count == file.size else { throw Invalid.directory }
        return try BBSubscription(source: url, data: data)
    }

    // Revalidate the association between the signed directory and GitHub.
    func checkedRepository(_ store: Store) async throws -> URL {
        let endpoint = URL(string: "https://api.github.com/repos/" + store.repository)!
        let metadata = try await read(endpoint, limit: 128 * 1024)
        let identity = try JSONDecoder().decode(GitHubIdentity.self, from: metadata)
        guard stillApproved(store), identity.id == store.repoID, identity.owner.id == store.ownerID,
              !identity.`private`, identity.full_name.lowercased() == store.repository.lowercased()
        else { throw Invalid.directory }
        return store.repoURL
    }

    private enum Invalid: Error { case directory }
    private struct Snapshot {
        let revision: Int64
        let stores: [Store]
        let homePicks: [HomePick]
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private struct SavedDirectory: Codable {
        let envelope: Data
        let history: PackageHistory
    }
    private var history = PackageHistory()
    private var last: Snapshot?
    private var initialized = false
    private var refreshing = false
    private var refreshWaiters = [UUID: CheckedContinuation<[Store], Never>]()
    private var lastAttempt: Date?
    private let revisionKey = "BloomBox.VerifiedCommunityDirectory.Revision.v1"
    private let legacyURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("VerifiedCommunityDirectory-v1.json")
    private var cacheURL: URL {
        legacyURL.deletingLastPathComponent().appendingPathComponent("VerifiedCommunityDirectory-v2.plist")
    }
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }()

    private func verify(_ data: Data, key: P256.Signing.PublicKey, history: inout PackageHistory) throws -> Snapshot {
        guard data.count <= Self.limit else { throw Invalid.directory }
        let decoder = JSONDecoder()
        let envelope = try decoder.decode(Envelope.self, from: data)
        guard envelope.payload.count <= Self.limit / 2, (8...80).contains(envelope.signature.count),
              key.isValidSignature(try P256.Signing.ECDSASignature(derRepresentation: envelope.signature),
                                   for: envelope.payload)
        else { throw Invalid.directory }
        let directory = try decoder.decode(Directory.self, from: envelope.payload)
        let stores = history.accept(try directory.approved())
        return Snapshot(revision: directory.revision, stores: stores,
                        homePicks: try directory.highlights(approved: stores))
    }

    private func loadedKey() -> P256.Signing.PublicKey? {
        guard let keyData = Data(base64Encoded: Self.pinnedKey), keyData.count == 65
        else { return nil }
        return try? P256.Signing.PublicKey(x963Representation: keyData)
    }

    private var revisionFloor: Int64 {
        Int64(UserDefaults.standard.string(forKey: revisionKey) ?? "") ?? 0
    }

    func cached() -> [Store] {
        guard let key = loadedKey() else { return [] }
        if !initialized {
            initialized = true
            let url = FileManager.default.fileExists(atPath: cacheURL.path) ? cacheURL : legacyURL
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
               values.isRegularFile == true, values.isSymbolicLink == false,
               let size = values.fileSize, size <= 5 * 1024 * 1024,
               let data = try? Data(contentsOf: url) {
                // Older installations persisted just the signed JSON envelope.
                let saved = url == cacheURL ? try? PropertyListDecoder().decode(SavedDirectory.self, from: data) : nil
                guard url == legacyURL || saved != nil else { return [] }
                var known = saved?.history ?? PackageHistory()
                guard let result = try? verify(saved?.envelope ?? data, key: key, history: &known),
                      result.revision >= revisionFloor else { return [] }
                history = known
                last = result
                UserDefaults.standard.set(String(result.revision), forKey: revisionKey)
            }
        }
        return last?.stores ?? []
    }

    private func cancelWaiter(_ id: UUID) {
        refreshWaiters.removeValue(forKey: id)?.resume(returning: [])
    }

    func refresh(force: Bool = false) async -> [Store] {
        _ = cached()
        guard !Task.isCancelled else { return [] }
        // A transfer must not take the old approval while an incoming withdrawal is being checked.
        if refreshing {
            let id = UUID()
            return await withTaskCancellationHandler(operation: {
                await withCheckedContinuation { continuation in
                    refreshWaiters[id] = continuation
                }
            }, onCancel: { Task { await self.cancelWaiter(id) } })
        }
        guard let key = loadedKey(),
              force || (lastAttempt.map { Date().timeIntervalSince($0) >= 60 } ?? true)
        else { return last?.stores ?? [] }
        refreshing = true
        lastAttempt = Date()
        defer {
            refreshing = false
            let waiters = refreshWaiters
            refreshWaiters.removeAll()
            for waiter in waiters.values { waiter.resume(returning: last?.stores ?? []) }
        }
        do {
            let data = try await read(Self.freshEndpoint(), limit: Self.limit, fresh: true, firstPartyDirectory: true)
            var nextHistory = history
            let incoming = try verify(data, key: key, history: &nextHistory)
            guard incoming.revision > revisionFloor,
                  last.map({ incoming.revision > $0.revision }) ?? true
            else { return last?.stores ?? [] }
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let record = try encoder.encode(SavedDirectory(envelope: data, history: nextHistory))
            guard record.count <= 5 * 1024 * 1024 else { throw Invalid.directory }
            try Task.checkCancellation()
            try record.write(to: cacheURL, options: .atomic)
            history = nextHistory
            // Keep the signed envelope readable by older clients. It never supplies history for v2.
            try? data.write(to: legacyURL, options: .atomic)
            UserDefaults.standard.set(String(incoming.revision), forKey: revisionKey)
            last = incoming
            catalogCache.removeAll()
            let approvedKeys = Set(incoming.stores.map(\.catalogKey))
            for (key, request) in catalogRequests where !approvedKeys.contains(key) {
                request.task.cancel()
                complete(key, token: request.token, result: .failure(Invalid.directory))
            }
            await MainActor.run {
                NotificationCenter.default.post(name: .bloomBoxVerifiedDirectoryUpdated, object: nil)
            }
        } catch { /* An invalid or unavailable feed never replaces a verified snapshot. */ }
        return last?.stores ?? []
    }

    private func read(_ url: URL, limit: Int, fresh: Bool = false, firstPartyDirectory: Bool = false) async throws -> Data {
        try Task.checkCancellation()
        let consent = UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)
        if firstPartyDirectory {
            guard url.scheme == Self.endpoint.scheme, url.host == Self.endpoint.host,
                  url.path == Self.endpoint.path else { throw Invalid.directory }
        } else {
            guard BBExternalStoreConsent.accepted(consent) else { throw CancellationError() }
        }
        var request = URLRequest(url: url)
        if fresh {
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
            request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.expectedContentLength <= Int64(limit)
        else { throw Invalid.directory }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Invalid.directory }
            data.append(byte)
        }
        return data
    }

}


// Separate from the community directory: a directory edit must never
// implicitly resume a built-in catalog. Only this signed policy can do that.
enum BBBuiltInStoreID: String, Codable, CaseIterable, Sendable {
    case bloomBox = "bloombox"
    case accretion
}

struct BBBuiltInPolicy: Decodable {
    let kind: String
    let schemaVersion: Int
    let revision: Int64
    let paused: [BBBuiltInStoreID]

    var valid: Bool {
        kind == "bloombox-built-in-store-policy" && schemaVersion == 1 && revision > 0 &&
        Set(paused).count == paused.count
    }
}

@MainActor
final class BBBuiltInStoreGate: ObservableObject {
    static let shared = BBBuiltInStoreGate()
    private static let endpoint = URL(string: "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/built-in-store-policy.signed.json")!
    private static let cache = "BloomBox.SignedBuiltInStorePolicy.v1"

    @Published private var paused: Set<BBBuiltInStoreID> = []
    private var revision: Int64 = 0
    private var lastAttempt: Date?
    private var pending: Task<Void, Never>?

    private struct Envelope: Decodable { let payload: Data; let signature: Data }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }

    private init() {
        if let raw = UserDefaults.standard.data(forKey: Self.cache), let policy = Self.verify(raw) {
            revision = policy.revision
            paused = Set(policy.paused)
        }
    }

    func allows(_ source: BBBuiltInStoreID) -> Bool { !paused.contains(source) }

    func permitsDownload(_ source: BBBuiltInStoreID) async -> Bool {
        await refresh()
        return !Task.isCancelled && allows(source)
    }

    func refresh(force: Bool = false) async {
        if let pending { await pending.value; return }
        guard force || (lastAttempt.map { Date().timeIntervalSince($0) >= 20 } ?? true) else { return }
        lastAttempt = Date()
        let task = Task { @MainActor in
            guard let data = await Self.fetch(), let policy = Self.verify(data),
                  policy.revision > revision else { return }
            UserDefaults.standard.set(data, forKey: Self.cache)
            revision = policy.revision
            paused = Set(policy.paused)
        }
        pending = task
        await task.value
        pending = nil
    }

    private static func verify(_ data: Data) -> BBBuiltInPolicy? {
        let decoder = JSONDecoder()
        guard data.count <= 4096,
              let envelope = try? decoder.decode(Envelope.self, from: data),
              envelope.payload.count <= 1024, (8...80).contains(envelope.signature.count),
              let keyData = Data(base64Encoded: BBVerifiedDirectory.pinnedKey), keyData.count == 65,
              let key = try? P256.Signing.PublicKey(x963Representation: keyData),
              let signature = try? P256.Signing.ECDSASignature(derRepresentation: envelope.signature),
              key.isValidSignature(signature, for: envelope.payload),
              let policy = try? decoder.decode(BBBuiltInPolicy.self, from: envelope.payload), policy.valid
        else { return nil }
        return policy
    }

    private static func fetch() async -> Data? {
        // This is BloomBox's own policy endpoint, not a third-party catalog.
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "_bb_policy", value: String(Int64(Date().timeIntervalSince1970 * 1000)))]
        guard let url = components.url else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == url, http.expectedContentLength <= 4096 else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 4096 else { return nil }
                data.append(byte)
            }
            return data
        } catch { return nil }
    }
}

// MARK: - BloomStore 1. No entry names from the ZIP reach the filesystem.
import SQLite3

private enum BSFailure: Error { case invalid }
private func requireStore(_ condition: Bool) throws {
    guard condition else { throw BSFailure.invalid }
}

private extension Data {
    mutating func word(_ n: Int) {
        append(UInt8(truncatingIfNeeded: n))
        append(UInt8(truncatingIfNeeded: n >> 8))
    }
    mutating func long(_ n: Int) { word(n); word(n >> 16) }

    func little(_ index: Int, _ count: Int) throws -> Int {
        try requireStore(index >= 0 && index + count <= endIndex)
        return (0..<count).reduce(0) { $0 | (Int(self[index + $1]) << (8 * $1)) }
    }
}

/// STORE only. Require a canonical directory and local headers (including attributes,
/// offsets, CRC and sizes). Reject extra fields, aliases, encryption, gaps and trailers.
private enum BSZip {
    static let limit = 16 * 1024 * 1024
    static let maxFiles = 1027
    static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 0 ? value >> 1 : (value >> 1) ^ 0xedb88320 }
        return value
    }

    static func header(_ name: String, _ data: Data, offset: Int, central: inout Data) -> Data {
        var checksum: UInt32 = .max
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                checksum = (checksum >> 8) ^ crcTable[Int(UInt8(truncatingIfNeeded: checksum) ^ byte)]
            }
        }
        var fields = Data()
        fields.word(20); fields.word(0); fields.word(0); fields.word(0); fields.word(33)
        fields.long(Int(~checksum)); fields.long(data.count); fields.long(data.count)
        fields.word(name.utf8.count); fields.word(0)
        central.long(0x02014b50); central.word(20); central.append(fields)
        central.word(0); central.word(0); central.word(0); central.long(0); central.long(offset)
        central.append(contentsOf: name.utf8)
        var local = Data()
        local.long(0x04034b50); local.append(fields); local.append(contentsOf: name.utf8)
        return local
    }

    static func finish(_ central: inout Data, count: Int, offset: Int) {
        let size = central.count
        central.long(0x06054b50); central.long(0); central.word(count); central.word(count)
        central.long(size); central.long(offset); central.word(0)
    }

    static func allowed(_ name: String, _ size: Int) -> Bool {
        guard size > 0 else { return false }
        switch name {
        case "appearance.json": return size <= 65536
        case "catalog.sqlite": return size <= 12 * 1024 * 1024
        case "manifest.json": return size <= 262144
        case "resources/cover.jpg": return size <= 65536
        case "resources/icon.jpg": return size <= 24576
        default:
            return size <= 24576 && name.range(of: #"\Aresources/[0-9a-f]{64}\.jpg\z"#,
                                                 options: .regularExpression) != nil
        }
    }

    static func pack(_ files: [String: Data]) throws -> Data {
        try requireStore(files.count <= maxFiles)
        var result = Data(), central = Data()
        for name in files.keys.sorted() {
            try Task.checkCancellation()
            guard let bytes = files[name], allowed(name, bytes.count),
                  bytes.count <= limit - result.count else { throw BSFailure.invalid }
            result.append(header(name, bytes, offset: result.count, central: &central))
            result.append(bytes)
        }
        finish(&central, count: files.count, offset: result.count)
        try requireStore(result.count + central.count <= limit)
        result.append(central)
        return result
    }

    static func index(_ data: Data) throws -> [String: Range<Int>] {
        try requireStore(data.startIndex == 0 && data.count <= limit)
        var ranges = [String: Range<Int>](), central = Data()
        var cursor = 0
        while try data.little(cursor, 4) == 0x04034b50 {
            try Task.checkCancellation()
            let size = try data.little(cursor + 18, 4)
            let length = try data.little(cursor + 26, 2)
            let start = cursor + 30 + length
            let end = start + size
            guard ranges.count < maxFiles, length <= 90, end <= data.count,
                  let name = String(data: data[(cursor + 30)..<start], encoding: .ascii),
                  allowed(name, size), ranges[name] == nil,
                  data[cursor..<start] == header(name, data[start..<end], offset: cursor, central: &central)
            else { throw BSFailure.invalid }
            ranges[name] = start..<end
            cursor = end
        }
        finish(&central, count: ranges.count, offset: cursor)
        try requireStore(data[cursor...] == central)
        return ranges
    }
}

private enum BSJSON {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func decode<T: Codable>(_ type: T.Type, _ bytes: Data) throws -> T {
        let value = try JSONDecoder().decode(type, from: bytes)
        // The v1 wire format has a single spelling. Includes nested objects and duplicate keys.
        try requireStore(try encode(value) == bytes)
        return value
    }
}

private struct BSRow: Codable {
    let app: BBStoreDraft.App
    let image: String?
}

private final class BSDatabase: Sendable {
    private static let schema = [
        "CREATE TABLE listings(pos INTEGER PRIMARY KEY,id TEXT NOT NULL,category TEXT NOT NULL,name TEXT NOT NULL,body BLOB NOT NULL)",
        "CREATE UNIQUE INDEX byID ON listings(id)",
        "CREATE INDEX byCategory ON listings(category,pos)",
        "CREATE INDEX byName ON listings(name,pos)"
    ]
    private let folder: URL
    private var file: URL { folder.appendingPathComponent("catalog.sqlite") }

    init(required: Int = 12 * 1024 * 1024) throws {
        let manager = FileManager.default
        folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try BBPublicFetch.checkDisk(manager.temporaryDirectory, stored: 0, target: required)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func connection<T>(creating: Bool = false, _ body: (OpaquePointer) throws -> T) throws -> T {
        var handle: OpaquePointer?
        let flags = creating ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        let path = creating ? file.path : file.absoluteString + "?immutable=1&mode=ro"
        let status = sqlite3_open_v2(path, &handle, flags, nil)
        defer { sqlite3_close(handle) }
        guard status == SQLITE_OK, let db = handle else { throw BSFailure.invalid }
        sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 32768)
        sqlite3_limit(db, SQLITE_LIMIT_SQL_LENGTH, 1024)
        sqlite3_limit(db, SQLITE_LIMIT_COLUMN, 16)
        sqlite3_limit(db, SQLITE_LIMIT_ATTACHED, 0)
        sqlite3_limit(db, SQLITE_LIMIT_EXPR_DEPTH, 20)
        try execute(db, "PRAGMA trusted_schema=OFF; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-1024")
        if creating {
            try execute(db, "PRAGMA page_size=4096; PRAGMA max_page_count=3072")
        } else {
            try requireStore(sqlite3_db_readonly(db, "main") == 1)
            try execute(db, "PRAGMA query_only=ON; PRAGMA cell_size_check=ON")
        }
        var budget = 30000
        return try withUnsafeMutablePointer(to: &budget) { remaining in
            sqlite3_progress_handler(db, 1000, { context in
                guard let remaining = context?.assumingMemoryBound(to: Int.self) else { return 1 }
                remaining.pointee -= 1
                return remaining.pointee <= 0 || Task.isCancelled ? 1 : 0
            }, remaining)
            defer { sqlite3_progress_handler(db, 0, nil, nil) }
            return try body(db)
        }
    }

    private func execute(_ db: OpaquePointer, _ sql: String) throws {
        try requireStore(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    }

    private func statement(_ db: OpaquePointer, _ sql: String, _ action: (OpaquePointer) throws -> Void) throws {
        var result: OpaquePointer?
        let status = sqlite3_prepare_v2(db, sql, -1, &result, nil)
        defer { sqlite3_finalize(result) }
        guard status == SQLITE_OK, let result else { throw BSFailure.invalid }
        try action(result)
    }

    private func text(_ row: OpaquePointer, _ column: Int32) throws -> String {
        guard sqlite3_column_type(row, column) == SQLITE_TEXT, let raw = sqlite3_column_text(row, column),
              let value = String(bytes: UnsafeBufferPointer(start: raw, count: Int(sqlite3_column_bytes(row, column))),
                                 encoding: .utf8), !value.utf8.contains(0) else { throw BSFailure.invalid }
        return value
    }

    func build(_ rows: [BSRow]) throws -> Data {
        try connection(creating: true) { db in
            try execute(db, "BEGIN")
            for sql in Self.schema { try execute(db, sql) }
            try statement(db, "INSERT INTO listings VALUES(?,?,?,?,?)") { stmt in
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                for (index, row) in rows.enumerated() {
                    try Task.checkCancellation()
                    try requireStore(sqlite3_bind_int(stmt, 1, Int32(index)) == SQLITE_OK)
                    for (i, value) in [row.app.id, row.app.category, row.app.name].enumerated() {
                        try requireStore(sqlite3_bind_text(stmt, Int32(i + 2), value, -1, transient) == SQLITE_OK)
                    }
                    let bytes = try BSJSON.encode(row)
                    try requireStore(bytes.count <= 16384)
                    try requireStore(bytes.withUnsafeBytes {
                        sqlite3_bind_blob(stmt, 5, $0.baseAddress, Int32(bytes.count), transient)
                    } == SQLITE_OK)
                    try requireStore(sqlite3_step(stmt) == SQLITE_DONE && sqlite3_reset(stmt) == SQLITE_OK)
                }
            }
            try execute(db, "COMMIT")
        }
        return try Data(contentsOf: file)
    }

    func load(_ bytes: Data, count: Int) throws -> [BSRow] {
        try requireStore(bytes.count >= 4096 && bytes.count % 4096 == 0 &&
                         bytes.starts(with: Data("SQLite format 3\0".utf8)) &&
                         bytes[16..<20].elementsEqual([16, 0, 1, 1]))
        try bytes.write(to: file, options: .withoutOverwriting)
        return try connection { db in
            try statement(db, "SELECT sql FROM sqlite_master ORDER BY rowid") { stmt in
                for expected in Self.schema {
                    try requireStore(sqlite3_step(stmt) == SQLITE_ROW)
                    try requireStore(try text(stmt, 0) == expected)
                }
                try requireStore(sqlite3_step(stmt) == SQLITE_DONE)
            }
            try statement(db, "PRAGMA integrity_check(1)") { stmt in
                try requireStore(sqlite3_step(stmt) == SQLITE_ROW)
                try requireStore(try text(stmt, 0) == "ok")
                try requireStore(sqlite3_step(stmt) == SQLITE_DONE)
            }
            var rows = [BSRow]()
            try statement(db, "SELECT pos,id,category,name,body FROM listings NOT INDEXED ORDER BY pos") { stmt in
                for index in 0..<count {
                    try Task.checkCancellation()
                    guard sqlite3_step(stmt) == SQLITE_ROW, sqlite3_column_type(stmt, 0) == SQLITE_INTEGER,
                          sqlite3_column_int64(stmt, 0) == Int64(index), sqlite3_column_type(stmt, 4) == SQLITE_BLOB,
                          let pointer = sqlite3_column_blob(stmt, 4),
                          (1...16384).contains(sqlite3_column_bytes(stmt, 4)) else { throw BSFailure.invalid }
                    let bytes = Data(bytes: pointer, count: Int(sqlite3_column_bytes(stmt, 4)))
                    let row = try BSJSON.decode(BSRow.self, bytes)
                    try requireStore(try text(stmt, 1) == row.app.id && text(stmt, 2) == row.app.category &&
                                     text(stmt, 3) == row.app.name && row.app.iconJPEG == nil)
                    rows.append(row)
                }
                try requireStore(sqlite3_step(stmt) == SQLITE_DONE)
            }
            return rows
        }
    }

    func page(offset: Int, category: String?) throws -> [String] {
        try requireStore((0...10000).contains(offset))
        return try connection { db in
            let filter = category == nil ? "" : " WHERE category=?2"
            var ids = [String]()
            try statement(db, "SELECT id FROM listings" + filter + " ORDER BY pos LIMIT 50 OFFSET ?1") { stmt in
                try requireStore(sqlite3_bind_int(stmt, 1, Int32(offset)) == SQLITE_OK)
                if let category {
                    try requireStore(sqlite3_bind_text(stmt, 2, category, -1,
                                                       unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK)
                }
                while true {
                    let status = sqlite3_step(stmt)
                    if status == SQLITE_DONE { break }
                    try requireStore(status == SQLITE_ROW && ids.count < 50)
                    ids.append(try text(stmt, 0))
                }
            }
            return ids
        }
    }
}

/// One immutable snapshot. The catalog keeps validated text for existing search and
/// favorites. JPEGs are copied out of the ZIP only on demand after validation.
struct BBStoreArchive: Sendable {
    static let limit = BSZip.limit
    static let highestRevision: Int64 = 9_007_199_254_740_991
    private struct Manifest: Codable {
        let formatVersion: Int
        let minimumReader: Int
        let name: String
        let author: String
        let kind: String
        let id: String
        let revision: Int64
        let count: Int
        struct File: Codable {
            let path: String
            let sha256: String
        }
        let inventory: [File]
        let bloomLinkVersion: Int
    }
    let revision: Int64
    let digest: String
    let positions: [String: Int]
    private let database: BSDatabase
    private let data: Data
    private let images: [String: Range<Int>]

    static func sha(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func image(_ id: String) -> Data? { images[id].map { data.subdata(in: $0) } }

    func page(offset: Int, category: String?) throws -> [String] {
        try database.page(offset: offset, category: category)
    }

    // Validate the HTTPS origin separately from a simple public section anchor.
    // The archive preserves the full original page URL.
    private static func publicListingLink(_ address: String, allowAnchor: Bool) -> Bool {
        guard let target = BBExternalCatalog.link(address),
              var parts = URLComponents(url: target, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, parts.scheme?.lowercased() == "https",
              parts.queryItems?.allSatisfy({ ["id","v","usp","export","download","source","dl"].contains($0.name) }) ?? true
        else { return false }
        if let anchor = parts.percentEncodedFragment {
            guard allowAnchor,
                  anchor.range(of: #"\A[A-Za-z][A-Za-z0-9_-]{0,79}\z"#, options: .regularExpression) != nil
            else { return false }
            let reserved: Set<String> = ["token", "secret", "password", "passwd", "session", "credential", "credentials", "auth", "authorization", "apikey", "bearer", "key", "code"]
            guard reserved.isDisjoint(with: anchor.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init))
            else { return false }
        }
        parts.fragment = nil
        guard let origin = parts.url else { return false }
        return BBPublicFetch.valid(origin)
    }

    private static func checkLinks(_ draft: BBStoreDraft) throws {
        for (index, app) in draft.apps.enumerated() {
            try Task.checkCancellation()
            if !app.pageURL.isEmpty && !publicListingLink(app.pageURL, allowAnchor: true) {
                throw BBStoreDraft.Problem.archiveLink(index + 1)
            }
            if let file = app.romURL, !file.isEmpty && !publicListingLink(file, allowAnchor: false) {
                throw BBStoreDraft.Problem.archiveLink(index + 1)
            }
        }
        for button in draft.creatorLinks ?? [] {
            try Task.checkCancellation()
            guard publicListingLink(button.address, allowAnchor: true) else { throw BBStoreDraft.Problem.creatorLinks }
        }
    }

    fileprivate static func encode(_ draft: BBStoreDraft, revision: Int64) throws -> Data {
        try requireStore((1...highestRevision).contains(revision))
        try checkLinks(draft)
        var appearance = draft
        appearance.apps = []
        var files = [String: Data]()
        files["resources/icon.jpg"] = appearance.iconJPEG
        files["resources/cover.jpg"] = appearance.coverJPEG
        appearance.iconJPEG = nil
        appearance.coverJPEG = nil
        files["appearance.json"] = try BSJSON.encode(appearance)
        let rows = draft.apps.map { app -> BSRow in
            var stripped = app
            let image = app.iconJPEG.map { "resources/" + sha($0) + ".jpg" }
            if let image { files[image] = app.iconJPEG }
            stripped.iconJPEG = nil
            return BSRow(app: stripped, image: image)
        }
        files["catalog.sqlite"] = try BSDatabase().build(rows)
        let manifest = Manifest(formatVersion: 1, minimumReader: 1, name: draft.name, author: draft.author,
                                kind: draft.isROMStore ? "roms" : "apps", id: draft.id, revision: revision, count: rows.count,
                                inventory: files.map { .init(path: $0.key, sha256: sha($0.value)) }
                                    .sorted { $0.path < $1.path }, bloomLinkVersion: 0)
        files["manifest.json"] = try BSJSON.encode(manifest)
        return try BSZip.pack(files)
    }

    static func open(_ bytes: Data) throws -> BBCommunityCatalog {
        let ranges = try BSZip.index(bytes)
        func read(_ name: String) throws -> Data {
            guard let range = ranges[name] else { throw BSFailure.invalid }
            return bytes.subdata(in: range)
        }
        let manifest = try BSJSON.decode(Manifest.self, read("manifest.json"))
        try requireStore(manifest.formatVersion == 1 && manifest.minimumReader == 1 && manifest.bloomLinkVersion == 0 &&
                         (1...highestRevision).contains(manifest.revision) && (1...10000).contains(manifest.count) &&
                         manifest.inventory.map(\.path) == ranges.keys.filter { $0 != "manifest.json" }.sorted())
        var verified = [String: String]()
        for file in manifest.inventory {
            try Task.checkCancellation()
            try requireStore(try sha(read(file.path)) == file.sha256)
            verified[file.path] = file.sha256
        }
        var draft = try BSJSON.decode(BBStoreDraft.self, read("appearance.json"))
        try requireStore(draft.id == manifest.id && draft.name == manifest.name && draft.author == manifest.author &&
                         manifest.kind == (draft.isROMStore ? "roms" : "apps") && draft.apps.isEmpty &&
                         draft.iconJPEG == nil && draft.coverJPEG == nil)
        draft.iconJPEG = ranges["resources/icon.jpg"].map { bytes.subdata(in: $0) }
        draft.coverJPEG = ranges["resources/cover.jpg"].map { bytes.subdata(in: $0) }
        let database = try read("catalog.sqlite")
        let db = try BSDatabase(required: database.count)
        let rows = try db.load(database, count: manifest.count)
        var used = Set<String>(), images = [String: Range<Int>](), positions = [String: Int]()
        for (index, row) in rows.enumerated() {
            try Task.checkCancellation()
            try requireStore(draft.isROMStore || row.app.romURL == nil)
            if let image = row.image {
                guard let range = ranges[image], let digest = verified[image],
                      image == "resources/" + digest + ".jpg" else { throw BSFailure.invalid }
                if used.insert(image).inserted {
                    try requireStore(try BBStoreDraft.validImage(read(image), cover: false))
                }
                images[row.app.id] = range
            }
            positions[row.app.id] = index
            draft.apps.append(row.app)
        }
        try requireStore(Set(ranges.keys).subtracting(["manifest.json", "appearance.json", "catalog.sqlite",
                                                       "resources/icon.jpg", "resources/cover.jpg"]) == used)
        try checkLinks(draft)
        let entries = try draft.checkedApps(archive: true)
        let archive = Self(revision: manifest.revision, digest: sha(bytes), positions: positions,
                           database: db, data: bytes, images: images)
        return BBCommunityCatalog(id: draft.id, name: draft.name, author: draft.author, apps: entries,
                                  design: draft, archive: archive)
    }
}

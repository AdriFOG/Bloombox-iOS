import Foundation

// Feed metadata never grants installation authority.
enum BBPackage {
    static func isReviewCandidate(_ url: URL) -> Bool {
        let leaf = url.lastPathComponent.lowercased()
        let path = url.path.lowercased()
        guard url.scheme == "https", !leaf.isEmpty, leaf != "/", leaf != "releases",
              !path.contains("/releases/tag/"), !path.hasSuffix("/releases/latest") else { return false }
        return ["ipa", ""].contains(url.pathExtension.lowercased()) ||
            ["download.php", "download.aspx"].contains(leaf)
    }

    static func digest(_ value: Any?) -> String? {
        guard let hash = value as? String, hash.utf8.count == 64,
              hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        return hash
    }

    static func release(_ url: URL, filename: String) -> Bool {
        guard url.scheme == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              filename.hasSuffix(".ipa"), !filename.contains("/") else { return false }
        let parts = url.path.split(separator: "/").map(String.init)
        return parts.count == 6 && parts[2] == "releases" &&
            parts[3] == "download" && parts[5] == filename
    }
}

struct BBStoreRecord: Identifiable, Sendable {
    let id: String
    let bundle: String
    let title: String
    let author: String
    let summary: String
    let category: String
    let version: String?
    let icon: URL?
    let screenshots: [URL]
    let origin: URL?
    let publisherDigest: String?
    var directCandidate: Bool { origin?.pathExtension.lowercased() == "ipa" }
    func matchesApprovedPackage(url: URL, digest: String, bundleID: String?) -> Bool {
        guard external, directCandidate, let origin, origin.absoluteString == url.absoluteString,
              let publisherDigest, publisherDigest == digest, BBPackage.digest(digest) != nil,
              BBPackage.release(url, filename: url.lastPathComponent) else { return false }
        return bundleID == nil || bundleID?.lowercased() == bundle
    }
    let featured: Bool
    let search: String
    let sortKey: String
    var external: Bool { id.hasPrefix("accretion:") }

    init(id: String, bundle: String, title: String, author: String, summary: String,
         category: String, version: String?, icon: URL?, screenshots: [URL] = [],
         origin: URL? = nil, publisherDigest: String? = nil, featured: Bool = false) {
        self.id = id
        self.bundle = bundle.lowercased()
        self.title = title
        self.author = author
        self.summary = summary
        self.category = category
        self.version = version
        self.icon = icon
        self.screenshots = screenshots
        self.origin = origin
        self.publisherDigest = publisherDigest
        self.featured = featured
        sortKey = Self.fold(title)
        search = Self.fold([title, author, bundle, category, String(summary.prefix(512))].joined(separator: " "))
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }
}

enum BBStoreFilter: String, CaseIterable, Sendable {
    case all, games, emulation, tools, media, bloom, accretion, favorites, ports, social, lifestyle, other

    func matches(_ item: BBStoreRecord, favorites: Set<String>) -> Bool {
        switch self {
        case .all: return true
        case .bloom: return !item.external
        case .accretion: return item.external
        case .favorites: return favorites.contains(item.id)
        case .tools: return ["tools", "utilities", "developer"].contains(item.category)
        case .media: return ["photo-video", "entertainment", "multimedia"].contains(item.category)
        case .other: return ["other", "apps", ""].contains(item.category)
        default: return item.category == rawValue
        }
    }
}

struct BBStoreIndex: Sendable {
    let records: [BBStoreRecord]
    let externalCount: Int

    init(curated: [BBStoreRecord], external: [BBStoreRecord]) {
        // Editions from different stores keep distinct IDs, even for the same bundle.
        var seen = Set(curated.map(\.id))
        let additions = external.filter { !$0.bundle.isEmpty && seen.insert($0.id).inserted }
        externalCount = additions.count
        records = (curated + additions).sorted {
            $0.sortKey == $1.sortKey ? $0.id < $1.id : $0.sortKey < $1.sortKey
        }
    }

    func results(_ query: String, filter: BBStoreFilter, favorites: Set<String>, reverse: Bool) -> [BBStoreRecord] {
        let words = BBStoreRecord.fold(String(query.prefix(160))).split(whereSeparator: \.isWhitespace).map(String.init)
        let matches = records.filter { item in
            filter.matches(item, favorites: favorites) && words.allSatisfy { item.search.contains($0) }
        }
        return reverse ? Array(matches.reversed()) : matches
    }
}

enum BBExternalCatalog {
    static let manifestURL = URL(string: "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/ios-sources.json")!
    static let feedURL = URL(string: "https://getaccretion.app/source.json")!
    static let limit = 12 * 1024 * 1024
    enum Failure: Error { case invalid, oversized, transport }

    private struct Manifest: Decodable {
        struct Source: Decodable {
            let id: String
            let enabled: Bool?
            let sourceURL: String?
            let format: String?
            let sourceTrust: String?
            let requiresUserConfirmation: Bool?
        }
        let schemaVersion: Int
        let sources: [Source]
    }

    static func enabled(_ data: Data) throws -> Bool {
        guard data.count <= 128 * 1024 else { throw Failure.oversized }
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let sources = manifest.sources.filter { $0.id == "accretion" }
        guard manifest.schemaVersion == 1, sources.count == 1, let entry = sources.first else { return false }
        return entry.enabled == true && entry.sourceURL == feedURL.absoluteString &&
            entry.format == "altstore" && entry.sourceTrust == "third-party-unreviewed" &&
            entry.requiresUserConfirmation == true
    }

    // A listing is data, not a trusted network instruction. Keep HTTPS
    // fragments (for example MEGA's key), queries and provider-specific paths.
    static func listingLink(_ raw: String) -> URL? {
        let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty else { return nil }
        return parts.url
    }

    // Parsing never contacts a publisher. Review requires a separate user action.
    static func link(_ value: Any?) -> URL? {
        guard let string = value as? String, string.utf8.count <= 2048,
              !string.contains("\\"), !string.contains(where: { $0.isWhitespace }),
              let parts = URLComponents(string: string), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.port == nil,
              let host = parts.host?.lowercased(), host.count <= 253,
              parts.percentEncodedHost?.lowercased() == host else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let suffix = labels.last, suffix.count >= 2,
              suffix.allSatisfy({ $0.isASCII && $0.isLetter }),
              !["local","localhost","internal","lan","home","arpa","test","invalid","onion"].contains(String(suffix)),
              labels.allSatisfy({ label in
                  !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-" &&
                  label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return parts.url
    }

    static func artwork(_ value: Any?) -> URL? {
        guard let url = link(value), let host = url.host?.lowercased(),
              ["getaccretion.app","raw.githubusercontent.com","cdn.jsdelivr.net","i.imgur.com",
               "user-images.githubusercontent.com","private-user-images.githubusercontent.com"].contains(host),
              ["jpg","png","webp","jpeg","heic"].contains(url.pathExtension.lowercased()),
              !url.path.lowercased().contains(".ipa") else { return nil }
        return url
    }

    static func decode(_ data: Data) throws -> [BBStoreRecord] {
        guard !data.isEmpty, data.count <= limit else { throw Failure.oversized }
        typealias Object = [String: Any]
        guard let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let rows = root["apps"] as? [Any], rows.count <= 15000 else { throw Failure.invalid }
        var records = [BBStoreRecord]()
        var seen = Set<String>()
        for case let row as Object in rows {
            if records.count % 128 == 0 { try Task.checkCancellation() }
            func field(_ key: String, limit: Int) -> String {
                guard let raw = row[key] as? String else { return "" }
                return String(raw.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let title = field("name", limit: 160)
            let bundle = field("bundleIdentifier", limit: 256).lowercased()
            guard !title.isEmpty, !bundle.isEmpty, bundle.count < 256,
                  !bundle.contains(where: { $0.isWhitespace || $0.isNewline }),
                  seen.insert(bundle).inserted else { continue }
            let version = (row["versions"] as? [Object])?.first
            let release = (version?["version"] ?? row["version"]) as? String
            let source = version?["downloadURL"] != nil ? (version ?? row) : row
            let target = link(source["downloadURL"])
            let shots = row["screenshotURLs"] as? [String] ?? []
            let details = field("localizedDescription", limit: 4096)
            records.append(BBStoreRecord(id: "accretion:" + bundle, bundle: bundle, title: title,
                author: field("developerName", limit: 160),
                summary: details.isEmpty ? field("subtitle", limit: 512) : details,
                category: field("category", limit: 64).lowercased(),
                version: release.map { String($0.prefix(64)) }, icon: artwork(row["iconURL"]),
                screenshots: shots.prefix(8).compactMap { artwork($0) }, origin: target,
                publisherDigest: source["sha256"] == nil ? nil : (BBPackage.digest(source["sha256"]) ?? "invalid")))
        }
        guard !records.isEmpty else { throw Failure.invalid }
        return records
    }
}

// One actor serializes atomic cache updates and manifest revocation. A
// disabled manifest invalidates older snapshots before an offline reopen.
actor BBStoreRepository {
    static let snapshotUpdated = Notification.Name("BloomBoxAccretionSnapshotUpdated")
    enum State: String, Sendable { case fresh, cached, disabled, unavailable }
    struct Snapshot: Sendable {
        let rows: [BBStoreRecord]
        let state: State
    }
    typealias Fetch = @Sendable (URL, Int) async throws -> Data
    private let folder: URL
    private let fetch: Fetch
    private var file: URL { folder.appendingPathComponent("accretion-v1.json") }
    private var revoked: URL { folder.appendingPathComponent("disabled") }
    private var generation = 0

    init(folder: URL, fetch: @escaping Fetch) {
        self.folder = folder
        self.fetch = fetch
    }

    func offline() -> Snapshot {
        if FileManager.default.fileExists(atPath: revoked.path) { return Snapshot(rows: [], state: .disabled) }
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= BBExternalCatalog.limit, let data = try? Data(contentsOf: file),
              let rows = try? BBExternalCatalog.decode(data) else { return Snapshot(rows: [], state: .unavailable) }
        return Snapshot(rows: rows, state: .cached)
    }

    static func sample(_ rows: [BBStoreRecord], excluding curated: Set<String>, retaining ids: [String]) -> [BBStoreRecord] {
        let pool = rows.filter { $0.external && !curated.contains($0.bundle) }
        let kept = ids.compactMap { id in pool.first { $0.id == id } }
        let rest = pool.filter { !ids.contains($0.id) }
        return Array((kept + Array(rest.shuffled().prefix(3))).prefix(3))
    }

    func suggestions(excluding curated: Set<String>, retaining ids: [String], online: Bool) async -> [BBStoreRecord] {
        let snapshot: Snapshot
        if online && !refreshing { snapshot = await refresh() }
        else { snapshot = offline() }
        return Self.sample(snapshot.rows, excluding: curated, retaining: ids)
    }

    private var refreshing = false

    func refresh() async -> Snapshot {
        refreshing = true

        generation += 1
        let request = generation
        defer {
            if request == generation {
                refreshing = false
                Task { @MainActor in NotificationCenter.default.post(name: Self.snapshotUpdated, object: nil) }
            }
        }
        let fm = FileManager.default
        do {
            let manifest = try await fetch(BBExternalCatalog.manifestURL, 128 * 1024)
            guard request == generation else { return offline() }
            guard try BBExternalCatalog.enabled(manifest) else {
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try? Data().write(to: revoked, options: .atomic)
                try? fm.removeItem(at: file)
                return Snapshot(rows: [], state: .disabled)
            }
            let data = try await fetch(BBExternalCatalog.feedURL, BBExternalCatalog.limit)
            guard request == generation else { return offline() }
            let rows = try BBExternalCatalog.decode(data)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if (try? data.write(to: file, options: .atomic)) != nil { try? fm.removeItem(at: revoked) }
            return Snapshot(rows: rows, state: .fresh)
        } catch {
            return offline()
        }
    }
}

enum BBStoreFavorites {
    static func read(_ data: Data) -> Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    static func toggle(_ id: String, in data: Data) -> Data {
        var saved = read(data)
        if saved.remove(id) == nil { saved.insert(id) }
        return (try? JSONEncoder().encode(saved)) ?? data
    }
}

/// Converts recognized HTTPS file links only. The original remains available
/// for sharing, browser fallback and user-facing attribution.
func resolveDriveURL(_ url: URL) -> URL {
    guard url.host?.lowercased() != "drive.usercontent.google.com",
          let share = BBDriveROMSource(url) else { return url }
    return share.download
}

/// Public files only; no cookies, credentials or account-page handoffs.
struct BBDriveROMSource: Equatable, Sendable {
    let id: String
    let resourceKey: String?

    init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, let host = parts.host?.lowercased() else { return nil }
        let items = parts.queryItems ?? []
        let keys = items.filter { $0.name.lowercased() == "resourcekey" }
        let ids = items.filter { $0.name == "id" }
        guard keys.count <= 1, ids.count <= 1,
              keys.isEmpty || Self.token(keys.first?.value, length: 1...160) else { return nil }
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        let fileID: String?
        switch (host, parts.percentEncodedPath) {
        case ("drive.google.com", "/uc"), ("drive.google.com", "/open"),
             ("docs.google.com", "/uc"), ("docs.google.com", "/open"),
             ("drive.usercontent.google.com", "/download"):
            fileID = ids.first?.value
        case (let host, _) where ["drive.google.com", "docs.google.com"].contains(host) &&
                ids.isEmpty && (path.count == 4 || path.count == 5) &&
                path[1] == "file" && path[2] == "d" &&
                (path.count == 4 || path[4].isEmpty || ["view", "preview"].contains(path[4])):
            fileID = String(path[3])
        default: return nil
        }
        guard let fileID, Self.token(fileID, length: 8...160) else { return nil }
        id = fileID
        resourceKey = keys.first?.value
    }

    private static func token(_ string: String?, length: ClosedRange<Int>) -> Bool {
        guard let string, length.contains(string.utf8.count) else { return false }
        return string.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
            (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }

    var download: URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "drive.usercontent.google.com"
        parts.path = "/download"
        parts.queryItems = [.init(name: "id", value: id), .init(name: "export", value: "download"),
                            .init(name: "confirm", value: "t")]
        if let resourceKey { parts.queryItems?.append(.init(name: "resourcekey", value: resourceKey)) }
        // Scheme, host, path and all query values are already constrained above.
        return parts.url!
    }

    static func browserPage(for original: URL) -> URL {
        guard original.host?.lowercased() == "drive.usercontent.google.com",
              let share = Self(original) else { return original }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "drive.google.com"
        parts.path = "/file/d/\(share.id)/view"
        if let key = share.resourceKey { parts.queryItems = [.init(name: "resourcekey", value: key)] }
        return parts.url ?? original
    }

    func permitsHop(to url: URL) -> Bool {
        guard url.fragment == nil, let target = Self(url), target.id == id,
              let host = url.host?.lowercased(),
              (host == "drive.google.com" && url.path == "/uc") ||
              (host == "drive.usercontent.google.com" && url.path == "/download") else { return false }
        return target.resourceKey == nil || target.resourceKey == resourceKey
    }

    /// Only accept a server-provided attachment name. No URL path, file ID,
    /// catalog title, or assumed extension can become the destination filename.
    static func attachmentName(_ disposition: String?) -> String? {
        guard let disposition else { return nil }
        let fields = disposition.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.first?.lowercased() == "attachment" else { return nil }
        var normal: String?
        var extended: String?
        for field in fields.dropFirst() {
            guard let equal = field.firstIndex(of: "=") else { continue }
            let key = field[..<equal].trimmingCharacters(in: .whitespaces).lowercased()
            let value = field[field.index(after: equal)...].trimmingCharacters(in: .whitespaces)
            if key == "filename*" {
                guard extended == nil else { return nil }
                let parts = value.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
                guard parts.count == 3, parts[0].lowercased() == "utf-8",
                      let decoded = parts[2].removingPercentEncoding else { return nil }
                extended = decoded
            } else if key == "filename" {
                guard normal == nil else { return nil }
                if value.hasPrefix("\"") || value.hasSuffix("\"") {
                    guard value.count > 1, value.hasPrefix("\""), value.hasSuffix("\"") else { return nil }
                    normal = String(value.dropFirst().dropLast())
                } else { normal = value }
            }
        }
        guard let name = extended ?? normal, !name.isEmpty, name.utf8.count <= 220,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines), !name.hasPrefix("."),
              !name.contains(where: { "/\\%:\"".contains($0) }),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) ||
                  $0.properties.generalCategory == .format }) else { return nil }
        return name
    }
}

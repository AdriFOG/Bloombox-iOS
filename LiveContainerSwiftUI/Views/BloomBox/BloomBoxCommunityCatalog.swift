import Foundation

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
    static let maxBytes = 262144

    static func link(_ raw: String, feed: Bool) throws -> URL {
        guard let url = BBExternalCatalog.link(raw), BBPublicFetch.valid(url),
              url.query == nil, !url.path.contains("\\"), !url.path.contains("%"),
              !url.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !url.pathComponents.contains(".."), !url.pathComponents.contains(".") else { throw BBPublicFetch.Failure.origin }
        let ext = url.pathExtension.lowercased()
        let leaf = url.lastPathComponent.lowercased()
        guard feed ? ext == "json" : (["", "html", "htm"].contains(ext) &&
            !["download","install"].contains(leaf) && !url.path.lowercased().contains(".ipa")) else {
            throw BBPublicFetch.Failure.format
        }
        return url
    }

    static func decode(_ data: Data) throws -> Self {
        typealias Object = [String: Any]
        guard data.count <= maxBytes, let raw = String(data: data, encoding: .utf8),
              raw.trimmingCharacters(in: .whitespacesAndNewlines).first == "{",
              let root = try JSONSerialization.jsonObject(with: data) as? Object,
              Set(root.keys) == ["schemaVersion", "id", "name", "author", "apps"],
              let version = root["schemaVersion"] as? NSNumber, CFGetTypeID(version) != CFBooleanGetTypeID(),
              version == 1, let rows = root["apps"] as? [Object], (1...100).contains(rows.count)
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
            apps.append(try Entry(id: id, name: field(row, "name", 100), version: field(row, "version", 40),
                                  description: field(row, "description", 1200),
                                  page: link(field(row, "pageURL", 1024), feed: false)))
        }
        return try Self(id: field(root, "id", 80), name: field(root, "name", 100),
                        author: field(root, "author", 100), apps: apps)
    }

    static func read(_ file: URL) throws -> Data {
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false, let size = info.fileSize,
              size > 0, size <= maxBytes else { throw BBPublicFetch.Failure.size }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: maxBytes + 1), data.count == size else { throw BBPublicFetch.Failure.format }
        return data
    }
}

struct BBSubscription: Identifiable, Sendable {
    let id: UUID
    let source: URL?
    let data: Data
    let catalog: BBCommunityCatalog
    let saved: Date

    init(id: UUID = UUID(), source: URL?, data: Data, saved: Date = Date()) throws {
        if let source { _ = try BBCommunityCatalog.link(source.absoluteString, feed: true) }
        self.id = id
        self.source = source
        self.data = data
        self.catalog = try BBCommunityCatalog.decode(data)
        self.saved = saved
    }
}

actor BBCommunityCache {
    static let shared = BBCommunityCache(folder: FileManager.default.urls(for: .applicationSupportDirectory,
        in: .userDomainMask)[0].appendingPathComponent("BloomBoxCommunity-v1", isDirectory: true))
    private var folder: URL
    private var attempts: [URL: Date] = [:]
    init(folder: URL) { self.folder = folder }

    private struct Record: Codable {
        let source: URL?
        let data: Data
        let saved: Date
    }

    private func path(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".plist") }

    func list() -> [BBSubscription] {
        let fm = FileManager.default
        guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return urls.prefix(32).compactMap { url -> BBSubscription? in
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), url.standardizedFileURL.path == path(id).standardizedFileURL.path,
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? Int.max) < 300000,
                  let bytes = try? Data(contentsOf: url), bytes.count < 300000,
                  let record = try? PropertyListDecoder().decode(Record.self, from: bytes) else { return nil }
            return try? BBSubscription(id: id, source: record.source, data: record.data, saved: record.saved)
        }.sorted { $0.saved > $1.saved }
    }

    func save(_ subscription: BBSubscription) throws {
        let current = list()
        if let prior = current.first(where: { $0.id == subscription.id }) {
            guard prior.source == subscription.source && prior.catalog.id == subscription.catalog.id else {
                throw BBPublicFetch.Failure.origin
            }
        } else {
            guard current.count < 12, !current.contains(where: { $0.source == subscription.source &&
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
        let bytes = try encoder.encode(Record(source: subscription.source, data: subscription.data, saved: subscription.saved))
        try bytes.write(to: path(subscription.id), options: .atomic)
    }

    func remove(_ id: UUID) throws {
        guard list().contains(where: { $0.id == id }) else { throw BBPublicFetch.Failure.format }
        try FileManager.default.removeItem(at: path(id))
    }

    func fetch(_ source: URL, previous: BBSubscription?) async throws -> BBSubscription {
        _ = try BBCommunityCatalog.link(source.absoluteString, feed: true)
        attempts = attempts.filter { Date().timeIntervalSince($0.value) < 60 }
        guard attempts.count < 12, attempts[source] == nil else { throw BBPublicFetch.Failure.busy }
        attempts[source] = Date()
        return try await BBPublicFetch.staged(source, kind: .catalog) { file, destination in
            _ = try BBCommunityCatalog.link(destination.absoluteString, feed: true)
            let item = try BBSubscription(id: previous?.id ?? UUID(), source: source, data: BBCommunityCatalog.read(file))
            if let previous, previous.catalog.id != item.catalog.id { throw BBPublicFetch.Failure.origin }
            return item
        }
    }
}

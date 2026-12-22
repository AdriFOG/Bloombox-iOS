import Foundation

/// Limit downloaded News GIFs without deleting user wallpaper or widget media.
enum BloomBoxNewsCachePolicy {
    static let maxBytes = 64 * 1024 * 1024

    static let maxFeedBytes = 256_000
    static let maxFeedFiles = 8

    private static func feedFile(in folder: URL, key: String) -> URL? {
        guard key.utf8.count == 64,
              key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return folder.appendingPathComponent(key).appendingPathExtension("json")
    }

    static func readFeed(in folder: URL, key: String) throws -> Data? {
        guard let url = feedFile(in: folder, key: key),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (1...maxFeedBytes).contains(size) else { return nil }
        let data = try Data(contentsOf: url)
        return data.count <= maxFeedBytes ? data : nil
    }

    static func storeFeed(_ data: Data, in folder: URL, key: String) throws {
        guard let url = feedFile(in: folder, key: key), (1...maxFeedBytes).contains(data.count) else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if (try? readFeed(in: folder, key: key)) == data { return }
        try data.write(to: url, options: .atomic)
        let fields: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let entries = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(fields),
                                                 options: .skipsHiddenFiles).compactMap { file -> (URL, Date)? in
            // Foundation may enumerate a directory through a different URL spelling.
            // The canonical filename identifies the newly written file in this directory.
            guard file.pathExtension == "json", file.lastPathComponent != url.lastPathComponent,
                  feedFile(in: folder, key: file.deletingPathExtension().lastPathComponent) != nil,
                  let values = try? file.resourceValues(forKeys: fields),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return (file, values.contentModificationDate ?? .distantPast)
        }
        for (file, _) in entries.sorted(by: {
            $0.1 == $1.1 ? $0.0.lastPathComponent < $1.0.lastPathComponent : $0.1 > $1.1
        }).dropFirst(maxFeedFiles - 1) {
            try? fm.removeItem(at: file)
        }
    }

    static func feedLanguage(preferred: String, system: String) -> String {
        let effective = (preferred == "system" ? system : preferred)
            .lowercased().replacingOccurrences(of: "_", with: "-")
        if effective == "pt" || effective == "pt-br" || effective.hasPrefix("pt-br-") { return "pt-BR" }
        return effective.hasPrefix("en") ? "en" : "es"
    }

    static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" &&
        (url.host?.isEmpty == false) &&
        url.user == nil && url.password == nil
    }

    @discardableResult static func prune(
        in folder: URL, keeping pinned: URL? = nil, limitBytes: Int = maxBytes
    ) throws -> Int {
        let fm = FileManager.default
        let files = try fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey,
                                        .isRegularFileKey, .isSymbolicLinkKey],
            options: .skipsHiddenFiles
        )
        let entries: [(url: URL, bytes: Int, modified: Date)] = files.compactMap { url in
            guard url.pathExtension.lowercased() == "gif",
                  let values = try? url.resourceValues(forKeys: [
                    .fileSizeKey, .contentModificationDateKey,
                    .isRegularFileKey, .isSymbolicLinkKey
                  ]), values.isRegularFile == true,
                  values.isSymbolicLink != true else { return nil }
            return (url, max(0, values.fileSize ?? 0),
                    values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.bytes }
        let budget = max(0, limitBytes)
        for file in entries.sorted(by: {
            $0.modified == $1.modified ? $0.url.path < $1.url.path :
                $0.modified < $1.modified
        }) where total > budget {
            if file.url == pinned { continue }
            try fm.removeItem(at: file.url)
            total -= file.bytes
        }
        return total
    }
}

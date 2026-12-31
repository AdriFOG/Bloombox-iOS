import Foundation
import CryptoKit

/// Static, owner-supplied theme data only. The release pins both source and content.
enum BloomStarterDownload {
    static let id = "YellowBowser"
    static let revision = "3ceb79302c327468823a284f7084286179dcaa94"
    static let digest = "fa20237daf39266247eb9a5fc8d003da4bde87c235e0affef287d0f8d6e0a82a"
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BloomStarterThemes", isDirectory: true)
    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func file(in root: URL) -> URL { root.appendingPathComponent(digest + ".bbtheme") }

    static func verified(in root: URL = folder) -> URL? {
        let url = file(in: root)
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count == 5_520_302, hash(data) == digest else { return nil }
        return url
    }

    static func prepare(progress: @escaping @MainActor (Int) -> Void) async throws -> URL {
        if let ready = verified() { return ready }
        guard let manifest = Bundle.main.url(forResource: id, withExtension: "json", subdirectory: "StarterThemes")
        else { throw URLError(.fileDoesNotExist) }
        let hashes = try JSONDecoder().decode([String].self, from: Data(contentsOf: manifest))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        return try await assemble(in: folder, hashes: hashes, progress: progress) { part in
            let base = "https://raw.githubusercontent.com/AdriFOG/Bloombox-iOS/" + revision
            guard let url = URL(string: base + "/ThemeSources/" + part) else { throw URLError(.badURL) }
            let (bytes, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 30))
            guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == url else {
                throw URLError(.badServerResponse)
            }
            return bytes
        }
    }

    static func assemble(in root: URL, hashes: [String], progress: @MainActor (Int) -> Void,
                         fetch: (String) async throws -> Data) async throws -> URL {
        guard hashes.count == 9 else { throw URLError(.cannotDecodeContentData) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var directory = root
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        var result = Data()
        var parts = [URL]()
        for (index, expected) in hashes.enumerated() {
            try Task.checkCancellation()
            let name = String(format: "YellowBowser.part%02d", index + 1)
            let target = root.appendingPathComponent(name)
            parts.append(target)
            if let saved = try? Data(contentsOf: target), hash(saved) == expected {
                result.append(saved)
            } else {
                let bytes = try await fetch(name)
                try Task.checkCancellation()
                guard bytes.count <= 690_000, hash(bytes) == expected else { throw URLError(.cannotDecodeContentData) }
                try bytes.write(to: target, options: .atomic)
                result.append(bytes)
            }
            await progress(index + 1)
        }
        try Task.checkCancellation()
        guard result.count == 5_520_302, hash(result) == digest else { throw URLError(.cannotDecodeContentData) }
        let destination = file(in: root)
        try result.write(to: destination, options: .atomic)
        for part in parts { try? FileManager.default.removeItem(at: part) }
        return destination
    }
}

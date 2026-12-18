import Foundation

/// Builds a launch request only for the inventoried guest. The local ROM type
/// selects from fixed bundled frameworks, never a remotely provided core path.
enum BloomBoxRPGLegacyLaunch {
    static let testedNightly = "1.20261216.1609"

    enum Failure: Error {
        case invalidProject, noWriteGrant, coreMissing, invalidRequest
    }

    static func grantKey(bundleID: String, container: String) -> String {
        "CGFolders.v1.\(bundleID.utf16.count).\(bundleID).\(container)"
    }

    /// Even an empty saved dictionary is intentional: it may be a revocation.
    static func initialRetroArchROMGrant(savedValue: Any?) -> [String: String]? {
        guard savedValue == nil else { return nil }
        return [BloomBoxRPGGameLibrary.folder: "write"]
    }

    static func request(game: BloomBoxRPGGameLibrary.Game, documents: URL, guestApp: URL,
                        grants: [String: String]) throws -> URL {
        let parts = game.relativePath.components(separatedBy: "/")
        guard let name = parts.last, let platform = BloomBoxRPGGameLibrary.Platform.content(named: name),
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") &&
                  $0.rangeOfCharacter(from: .controlCharacters) == nil }) else {
            throw Failure.invalidProject
        }
        let content = [BloomBoxRPGGameLibrary.folder] + parts
        let project = content.dropLast().joined(separator: "/")
        // Use the supplied per-game permission or ROMs default. A specific
        // read-only permission never inherits write. This function does not persist grants.
        let effectiveGrant = grants[project] ?? grants[BloomBoxRPGGameLibrary.folder]
        guard effectiveGrant == "write" else { throw Failure.noWriteGrant }

        guard let database = existingRegularFile(under: documents, parts: content) else {
            throw Failure.invalidProject
        }
        let binary = platform.bundledCore + ".libretro"
        let coreParts = ["Frameworks", binary + ".framework", binary]
        guard let core = existingRegularFile(under: guestApp, parts: coreParts) else {
            throw Failure.coreMissing
        }
        guard database.path.utf8.count <= 1000, core.path.utf8.count <= 1000 else {
            throw Failure.invalidRequest
        }
        var request = URLComponents()
        request.scheme = "retroarch"
        request.host = "topshelf"
        request.queryItems = [URLQueryItem(name: "path", value: database.path),
                              URLQueryItem(name: "core_path", value: core.path)]
        guard let url = request.url else { throw Failure.invalidRequest }
        return url
    }

    private static func existingRegularFile(under base: URL, parts: [String]) -> URL? {
        guard base.isFileURL, !parts.isEmpty else { return nil }
        let flags: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey]
        var url = base.resolvingSymlinksInPath().standardizedFileURL
        for (index, part) in parts.enumerated() {
            let last = index == parts.count - 1
            url.appendPathComponent(part, isDirectory: !last)
            guard let values = try? url.resourceValues(forKeys: flags), values.isSymbolicLink == false,
                  url.resolvingSymlinksInPath().standardizedFileURL.path == url.path,
                  last ? values.isRegularFile == true : values.isDirectory == true else { return nil }
        }
        return url
    }
}

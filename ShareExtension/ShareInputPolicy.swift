import Foundation
import Darwin

/// Share is a link/file handoff to a selected app, not a general-purpose parser.
enum ShareInputPolicy {
    static let maximumURLBytes = 8_192
    static let maximumFileBytes: Int64 = 8 * 1_024 * 1_024 * 1_024

    struct InvalidInput: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func launchItem(_ validatedURL: String) -> URLQueryItem {
        URLQueryItem(name: "open-url", value: Data(validatedURL.utf8).base64EncodedString())
    }

    static func url(from item: Any?) throws -> URL {
        let candidate: URL?
        if let url = item as? URL {
            candidate = url
        } else if let data = item as? Data, data.count <= maximumURLBytes,
                  let string = String(data: data, encoding: .utf8) {
            candidate = URL(string: string)
        } else if let string = item as? String, string.utf8.count <= maximumURLBytes {
            candidate = URL(string: string)
        } else {
            candidate = nil
        }
        guard let url = candidate, url.absoluteString.utf8.count <= maximumURLBytes,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil else {
            throw InvalidInput(message: "The shared URL is invalid or too long.")
        }
        if url.isFileURL {
            guard (parts.host == nil || parts.host == "" || parts.host == "localhost"),
                  parts.query == nil, parts.fragment == nil, url.path.hasPrefix("/") else {
                throw InvalidInput(message: "Share a local file URL.")
            }
        } else {
            guard ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
                  let host = parts.host, !host.isEmpty else {
                throw InvalidInput(message: "Share an HTTP or HTTPS link, or a local file.")
            }
        }
        return url
    }

    static func validateFile(_ url: URL) throws {
        guard url.isFileURL else { throw InvalidInput(message: "Expected a local file.") }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isPackageKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, values.isPackage != true else {
            throw InvalidInput(message: "Share a regular file, not a folder, package or symbolic link.")
        }
        // Inspect the opened object, not just path metadata. NONBLOCK prevents
        // a changed path pointing at a FIFO from blocking the extension.
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) } ?? -1
        }
        guard descriptor >= 0 else { throw InvalidInput(message: "The shared file cannot be opened. Download it in Files and try again.") }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1, info.st_size >= 0, info.st_size <= maximumFileBytes else {
            throw InvalidInput(message: "Share a regular file with one link, no larger than 8 GiB.")
        }
    }
}

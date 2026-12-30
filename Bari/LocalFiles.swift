import Foundation

enum LocalFiles {
    static func location(_ folder: String, token: String) throws -> URL {
        guard UUID(uuidString: token) != nil else { throw CocoaError(.fileReadInvalidFileName) }
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                              appropriateFor: nil, create: false)
        return base.appendingPathComponent("Firmas").appendingPathComponent(folder)
            .appendingPathComponent(token).appendingPathExtension("ipa")
    }

    static func stage(_ source: URL, token: String, representation: Bool = false) throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        guard source.isFileURL, representation || ["ipa", "tipa"].contains(source.pathExtension.lowercased()),
              try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { throw CocoaError(.fileReadCorruptFile) }
        // A cloud placeholder may not be a regular file until coordination finishes.
        var coordinationError: NSError?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true,
                      let expected = values.fileSize, expected > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                try write(token: token) { output in
                    var count = 0
                    while let bytes = try input.read(upToCount: 512 * 1024), !bytes.isEmpty {
                        try output.write(contentsOf: bytes)
                        count += bytes.count
                    }
                    guard count == expected else { throw CocoaError(.fileReadCorruptFile) }
                }
            } catch { readError = error }
        }
        if let error = readError ?? coordinationError { throw error }
    }

    static func write(token: String, copy: (FileHandle) throws -> Void) throws {
        let destination = try location("Inbox", token: token)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.complete])
        try Data().write(to: destination, options: [.withoutOverwriting, .completeFileProtection])
        do {
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            try copy(output)
            try output.synchronize()
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }
}

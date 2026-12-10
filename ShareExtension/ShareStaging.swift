import Foundation

enum ShareStaging {
    static let lifetime: TimeInterval = 24 * 60 * 60
    static var root: URL? {
        LCSharedUtils.appGroupPath()?.appendingPathComponent("Library/Caches/BloomBoxShare-v1", isDirectory: true)
    }

    static func copy(_ source: URL) throws -> URL {
        guard let root else { throw ShareExtensionError("Shared storage is unavailable.") }
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700, .protectionKey: FileProtectionType.complete
        ])
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw ShareExtensionError("Invalid shared storage.")
        }
        cleanup(root: root)
        guard try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).count < 16 else {
            throw ShareExtensionError("Too many pending shared files. Try again after older copies expire.")
        }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [
            .posixPermissions: 0o700, .protectionKey: FileProtectionType.complete
        ])
        var retained = false
        defer { if !retained { try? fm.removeItem(at: folder) } }
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var excludedFolder = folder
        try excludedFolder.setResourceValues(excluded)
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        guard !source.lastPathComponent.isEmpty, source.lastPathComponent != ".", source.lastPathComponent != "..",
              fm.createFile(atPath: destination.path, contents: nil, attributes: [
                .posixPermissions: 0o600, .protectionKey: FileProtectionType.complete
              ]) else { throw ShareExtensionError("Cannot create a protected shared copy.") }
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        try ShareInputPolicy.validateFile(source)
        var coordinationError: NSError?
        var copyError: Error?
        var copied = false
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: source, options: [], error: &coordinationError) { coordinated in
            let status = bb_share_copy(coordinated.path, destination.path, ShareInputPolicy.maximumFileBytes)
            if status == 0 { copied = true }
            else { copyError = NSError(domain: NSPOSIXErrorDomain, code: Int(status)) }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        guard copied else { throw ShareExtensionError("The file provider could not supply the shared file.") }
        try Task.checkCancellation()
        retained = true
        return destination
    }

    // Handoffs retain their snapshot for 24 hours; cancellation releases it now.
    // Only our UUID children are eligible. Never recursively clean provider paths.
    static func discard(_ file: URL) {
        guard let root, file.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
              UUID(uuidString: file.deletingLastPathComponent().lastPathComponent) != nil else { return }
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    static func cleanup(root: URL, now: Date = Date()) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey, .isSymbolicLinkKey, .isDirectoryKey]) else { return }
        for folder in folders where UUID(uuidString: folder.lastPathComponent) != nil {
            guard let info = try? folder.resourceValues(forKeys: [.creationDateKey, .isSymbolicLinkKey, .isDirectoryKey]),
                  info.isDirectory == true, info.isSymbolicLink != true,
                  let created = info.creationDate, now.timeIntervalSince(created) >= lifetime else { continue }
            try? fm.removeItem(at: folder)
        }
    }
}

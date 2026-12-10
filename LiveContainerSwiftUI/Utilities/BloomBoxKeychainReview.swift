import Foundation
import CryptoKit

/// Metadata-only review. No Security.framework calls and no credential migration.
/// Unique metadata is insufficient proof of ownership/exportability of old items.
enum BloomBoxKeychainReview {
    struct Container: Codable, Equatable {
        let folder: String
        let owner: String?
        let group: Int
    }
    struct Pending: Codable, Equatable {
        let container: Container
        let reasons: [String]
    }
    struct Report: Codable, Equatable {
        let version: Int
        let app: String
        let scope: String
        let state: String
        let containers: [Pending]
    }

    static func review(app: String, scope: String, containers: [Container]) -> Report {
        let groups = Dictionary(grouping: containers, by: \.group)
        let folders = Dictionary(grouping: containers, by: \.folder)
        let pending = containers.map { container -> Pending in
            var reasons = ["global-ownership-unverified", "item-exportability-unverified"]
            if app.isEmpty || container.owner != app || container.folder.isEmpty {
                reasons.append("invalid-owner-metadata")
            }
            if !(0..<128).contains(container.group) { reasons.append("invalid-group") }
            if (groups[container.group]?.count ?? 0) > 1 { reasons.append("group-shared-in-app") }
            if (folders[container.folder]?.count ?? 0) > 1 { reasons.append("duplicate-container-metadata") }
            return Pending(container: container, reasons: reasons.sorted())
        }.sorted {
            if $0.container.folder != $1.container.folder { return $0.container.folder < $1.container.folder }
            if $0.container.group != $1.container.group { return $0.container.group < $1.container.group }
            return ($0.container.owner ?? "") < ($1.container.owner ?? "")
        }
        return Report(version: 1, app: app, scope: scope, state: "pending-human-review", containers: pending)
    }

    @discardableResult
    static func save(_ report: Report, appKey: String, root: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700, .protectionKey: FileProtectionType.complete
        ])
        let rootInfo = try root.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard rootInfo.isDirectory == true, rootInfo.isSymbolicLink != true else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let keyData = try JSONEncoder().encode([report.scope, appKey, report.app])
        let name = SHA256.hash(data: keyData).map { String(format: "%02x", $0) }.joined()
        let target = root.appendingPathComponent(name + ".json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let bytes = try encoder.encode(report)
        if fm.fileExists(atPath: target.path) {
            let info = try target.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? Int.max) <= 1_048_576 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            if try Data(contentsOf: target) == bytes { return target }
        }
        try bytes.write(to: target, options: [.atomic, .completeFileProtection])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        return target
    }
}

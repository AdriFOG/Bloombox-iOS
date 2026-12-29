import Foundation
import CoreFoundation
import CryptoKit

/// BloomBox's remote pairing validation. No private keys are logged or uploaded.
enum BloomBoxRemotePairingRecord {
    static let maximumBytes = 2_000_000

    enum PairingError: LocalizedError {
        case invalid
        case missing

        var errorDescription: String? {
            switch self {
            case .invalid:
                return "Choose a valid remote pairing file. A classic USB pairing file cannot be used for on-device JIT."
            case .missing:
                return "Import a remote pairing file in BloomBox JIT setup first."
            }
        }
    }

    static func validate(_ data: Data) throws {
        guard !data.isEmpty, data.count < maximumBytes,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let publicKey = plist["public_key"] as? Data, publicKey.count == 32,
              let privateKey = plist["private_key"] as? Data, privateKey.count == 32,
              let identifier = plist["identifier"] as? String,
              !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              identifier.count <= 256,
              let signingKey = try? Curve25519.Signing.PrivateKey(rawRepresentation: privateKey),
              signingKey.publicKey.rawRepresentation == publicKey else {
            throw PairingError.invalid
        }
    }
}

/// Migrates pairing data from the previous launcher directory without losing it on updates.
/// Legacy and installer sources are retained for rollback; explicit Remove pairing file deletes local copies.
struct BloomBoxJITPairingStorage {
    let documentsDirectory: URL

    init(documentsDirectory: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        self.documentsDirectory = documentsDirectory
    }

    var pairingURL: URL {
        documentsDirectory.appendingPathComponent("BloomBoxJIT/pairingFile.plist")
    }

    var legacyURL: URL {
        documentsDirectory.appendingPathComponent("StrataJIT/pairingFile.plist")
    }

    /// siboot seeds the installed host sandbox, not BloomBox’s Documents directory.
    var installerURL: URL {
        documentsDirectory.deletingLastPathComponent()
            .appendingPathComponent("Library/Application Support/rp_pairing_file.plist")
    }

    private var installerPathIsLocal: Bool { isLocal(installerURL) }

    private func isLocal(_ url: URL) -> Bool {
        let root = documentsDirectory.deletingLastPathComponent().standardizedFileURL
        let rootPrefix = root.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPrefix) else { return false }
        let components = path.dropFirst(rootPrefix.count).split(separator: "/")
        guard !components.isEmpty else { return false }
        // Resolving the final URL alone is insufficient when a descendant
        // doesn't exist yet. Reject symlinks at every existing component,
        // including a dangling link, before any directory or file is created.
        let fm = FileManager.default
        var cursor = root
        for component in components {
            cursor.appendPathComponent(String(component))
            if (try? fm.destinationOfSymbolicLink(atPath: cursor.path)) != nil { return false }
            if !fm.fileExists(atPath: cursor.path) { break }
        }
        return true
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path) ||
            (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func readLocal(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard isLocal(url), values.isRegularFile == true, values.isSymbolicLink == false,
              let size = values.fileSize, size > 0, size < BloomBoxRemotePairingRecord.maximumBytes else {
            throw BloomBoxRemotePairingRecord.PairingError.invalid
        }
        let data = try Data(contentsOf: url)
        guard data.count < BloomBoxRemotePairingRecord.maximumBytes else {
            throw BloomBoxRemotePairingRecord.PairingError.invalid
        }
        return data
    }

    func readInstallerSeed() throws -> Data {
        guard exists(installerURL) else { throw BloomBoxRemotePairingRecord.PairingError.missing }
        let data = try readLocal(installerURL)
        try BloomBoxRemotePairingRecord.validate(data)
        return data
    }

    /// Read-only inspection for diagnostics/export, without migration or synchronization.
    func readCurrentPairing() throws -> Data {
        let url = exists(pairingURL) ? pairingURL : legacyURL
        guard exists(url) else { throw BloomBoxRemotePairingRecord.PairingError.missing }
        let data = try readLocal(url)
        try BloomBoxRemotePairingRecord.validate(data)
        return data
    }

    // Preserve every known remote key, including the optional alt_irk.
    static func remoteXML(_ data: Data) throws -> Data {
        try BloomBoxRemotePairingRecord.validate(data)
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw BloomBoxRemotePairingRecord.PairingError.invalid
        }
        let keys: Set<String> = ["private_key", "public_key", "identifier", "alt_irk"]
        return try PropertyListSerialization.data(fromPropertyList: dict.filter { keys.contains($0.key) }, format: .xml, options: 0)
    }

    static func matches(_ lhs: Data, _ rhs: Data) -> Bool {
        guard let a = try? remoteXML(lhs), let b = try? remoteXML(rhs),
              let ad = try? PropertyListSerialization.propertyList(from: a, format: nil) as? NSDictionary,
              let bd = try? PropertyListSerialization.propertyList(from: b, format: nil) as? NSDictionary else { return false }
        return ad.isEqual(bd)
    }

    var hasRecord: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: pairingURL.path) || fm.fileExists(atPath: legacyURL.path)
    }

    func save(_ data: Data) throws {
        try BloomBoxRemotePairingRecord.validate(data)
        guard isLocal(pairingURL) else { throw BloomBoxRemotePairingRecord.PairingError.invalid }
        if exists(pairingURL) {
            let values = try pairingURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false else {
                throw BloomBoxRemotePairingRecord.PairingError.invalid
            }
        }
        try FileManager.default.createDirectory(at: pairingURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: pairingURL, options: [.atomic, .completeFileProtection])
    }

    func load() throws -> Data {
        let fm = FileManager.default
        let source: URL
        if fm.fileExists(atPath: pairingURL.path) {
            source = pairingURL
        } else if fm.fileExists(atPath: legacyURL.path) {
            source = legacyURL
        } else if fm.fileExists(atPath: installerURL.path) {
            let data = try readInstallerSeed()
            try save(data)
            return data
        } else {
            throw BloomBoxRemotePairingRecord.PairingError.missing
        }
        let data = try readLocal(source)
        try BloomBoxRemotePairingRecord.validate(data)
        if source != pairingURL { try save(data) }
        return data
    }

    func remove() throws {
        let fm = FileManager.default
        // Explicit removal also removes the seed from this app’s own sandbox,
        // so it cannot be silently re-imported at the next launch.
        let localFiles = installerPathIsLocal ? [pairingURL, legacyURL, installerURL] : [pairingURL, legacyURL]
        for file in localFiles where fm.fileExists(atPath: file.path) {
            try fm.removeItem(at: file)
        }
    }
}

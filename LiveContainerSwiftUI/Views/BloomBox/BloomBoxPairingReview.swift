import Foundation
import CryptoKit

/// Identifies local pairing material, not the remote peer or the provenance of the file.
struct BloomBoxPairingReview: Equatable {
    let current: String?
    let proposed: String
    let filename: String

    static func fingerprint(_ data: Data) throws -> String {
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let key = plist["public_key"] as? Data, key.count == 32,
              let identifier = plist["identifier"] as? String, !identifier.isEmpty
        else { throw CocoaError(.fileReadCorruptFile) }
        return SHA256.hash(data: key + Data(identifier.utf8)).map { String(format: "%02X", $0) }.joined()
    }

    func needsConsent(approval: Self?) -> Bool {
        current != proposed && approval != self
    }
}

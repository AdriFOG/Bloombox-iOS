import Foundation
import CryptoKit

enum BBPackageInspection {
    enum Failure: Error { case checksum, archive, bundle }

    static func inspect(_ file: URL, final: URL, bundle: String?, digest: String?) throws -> String {
        try check(file, final: final, bundle: bundle, digest: digest).report
    }

    static func check(_ file: URL, final: URL, bundle: String?, digest: String?) throws -> (report: String, hash: String) {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        var count = 0
        while let bytes = try handle.read(upToCount: 262144), !bytes.isEmpty {
            try Task.checkCancellation()
            count += bytes.count
            hash.update(data: bytes)
        }
        let measured = hash.finalize().map { String(format: "%02x", $0) }.joined()
        if let digest, measured != digest { throw Failure.checksum }
        let metadata = try {
            do { return try BloomBoxArchive.inspectGuestIPA(file) }
            catch { throw Failure.archive }
        }()
        guard let identifier = metadata["bundle"] as? String, identifier.utf8.count <= 255,
              identifier.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || $0 == 45 || $0 == 46 }),
              bundle == nil || identifier.lowercased() == bundle?.lowercased() else { throw Failure.bundle }
        return ("\(final.host ?? "")\n\(identifier)\n\(count) bytes\nSHA-256\n\(measured)", measured)
    }
}

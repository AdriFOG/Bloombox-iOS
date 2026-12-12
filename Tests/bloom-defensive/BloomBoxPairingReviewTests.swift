import Foundation

@main enum PairingTests {
    static func main() throws {
        func sample(_ id: String, _ value: UInt8) throws -> String {
            let data = try PropertyListSerialization.data(fromPropertyList:
                ["public_key": Data(repeating: value, count: 32), "identifier": id] as [String: Any],
                format: .binary, options: 0)
            return try BloomBoxPairingReview.fingerprint(data)
        }
        let a = try sample("fixture", 1), b = try sample("fixture", 2), c = try sample("other", 2)
        precondition(a != b && b != c && a.count == 64)
        let initial = BloomBoxPairingReview(current: nil, proposed: a, filename: "fixture")
        precondition(initial.needsConsent(approval: nil))
        let update = BloomBoxPairingReview(current: a, proposed: b, filename: "fixture")
        precondition(update.needsConsent(approval: initial))
        precondition(!update.needsConsent(approval: update))
        precondition(!BloomBoxPairingReview(current: a, proposed: a, filename: "fixture").needsConsent(approval: nil))
        print("Pairing review passed")
    }
}

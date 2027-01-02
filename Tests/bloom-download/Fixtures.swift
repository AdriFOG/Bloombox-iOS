// Test doubles for Apple frameworks, the signed directory and package inspection.
// This suite exercises routing and lifetime, not real package signatures or TLS.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
enum NWError: Error { case posix(POSIXErrorCode), other }
enum BloomBoxProfileStore { static let active = (id: "test", name: "Test") }
enum BloomBoxL10n {
    static let isEnglish = false
    static func pick(_ es: String, _ en: String, useEnglish: Bool) -> String { useEnglish ? en : es }
}
func communityText(_ es: String, _ en: String) -> String { es }
enum LCPath { static let docPath = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true) }
struct BBSubscription {
    let id = 1, source = "fixture", data = Data()
    var radarOrigin: BBVerifiedDirectory.Store? { nil }
    func permitsTransfer(preview: BBVerifiedDirectory.Store?) async -> Bool {
        BBExternalStoreConsent.accepted(1) && preview == nil
    }
}
enum BBVerifiedDirectory {
    struct Store {}
    static let shared = Store()
}
extension BBVerifiedDirectory.Store {
    func catalog(_ store: Self, preview: Bool) async throws -> BBSubscription { BBSubscription() }
}
struct BBCommunityCache {
    static let shared = Self()
    func list() async -> [BBSubscription] { [BBSubscription()] }
}
enum BBExternalStoreConsent {
    static let key = "Fixture"
    static func accepted(_ version: Int) -> Bool { true }
}
enum BBStoreDraft { enum Category { case gba } }
enum BBRomFile {
    static func link(_ raw: String, console: BBStoreDraft.Category) -> URL? { URL(string: raw) }
    static func folder(_ console: BBStoreDraft.Category) -> String { "GBA" }
    static func permitsFilename(_ name: String, console: BBStoreDraft.Category) -> Bool { true }
}
extension Notification.Name { static let bloomBoxROMFilesChanged = Self("BloomBox.ROMFilesChanged") }
enum BloomBoxROMStoreArtwork {
    static func recordDownload(for game: BloomBoxRPGGameLibrary.Game, documents: URL, icon: Data) throws {
        precondition(game.relativePath == "GBA/Test/Test.gba")
        try icon.write(to: documents.appendingPathComponent("icon.fixture"))
    }
}
enum BloomBoxArchive {
    static func validateAPK(_ url: URL) throws {
        guard try Data(contentsOf: url) == Data("APK-test".utf8) else { throw BBPublicFetch.Failure.format }
    }
}
enum BBPackageInspection {
    enum Failure: Error { case checksum, bundle, archive }
    static func check(_ url: URL, final: URL, bundle: String?, digest: String?) throws -> Bool {
        guard try Data(contentsOf: url) == Data("PK-test!".utf8) else { throw Failure.archive }
        if digest != "test" { throw Failure.checksum }
        return true
    }
}
enum BBCommunityCatalog { static func link(_ raw: String, feed: Bool) throws -> String { raw } }
enum BBPublicFetch {
    static func valid(_ url: URL) -> Bool { url.host == "fixture.invalid" }
    static func romReleaseHop(_ source: URL, _ final: URL) -> Bool { false }
    static func destination(_ next: String, from: URL, kind: Kind, count: Int) throws -> URL { fatalError() }
    final class Exchange {
        let progress: @Sendable (Int, Int?) -> Void
        var reader = Reader(kind: .package)
        init(progress: @escaping @Sendable (Int, Int?) -> Void) { self.progress = progress }
        func start(_ url: URL, kind: Kind, file: URL) async throws -> String? {
            let local = URL(string: "http://127.0.0.1:" + CommandLine.arguments[2] + url.path)!
            let (response, _) = try await URLSession.shared.data(from: local)
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            reader = Reader(kind: kind)
            for bytes in [Data(response.dropLast(4)), Data(response.suffix(4))] {
                _ = try reader.consume(bytes) { try handle.write(contentsOf: $0) }
                progress(reader.written, reader.expected)
                try await Task.sleep(nanoseconds: 150_000_000)
            }
            try reader.endOfStream()
            return nil
        }
    }
}

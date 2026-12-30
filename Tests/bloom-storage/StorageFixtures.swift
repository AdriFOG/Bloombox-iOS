import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Intercept the entire request in memory. No live server or package is needed.
private final class FixtureDownload: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = URLResponse(url: request.url!, mimeType: "application/octet-stream",
                                   expectedContentLength: 30_000_000, textEncodingName: nil)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(repeating: 91, count: 30_000_000))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct StorageFixtures {
    static func main() async throws {
        let fm = FileManager.default
        let test = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let home = test.appendingPathComponent("own")
        let group = test.appendingPathComponent("group")
        let host = test.appendingPathComponent("host")
        try fm.createDirectory(at: test, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: test) } // Only the newly created fixture tree.
        for path in ["own/Documents/ROMs", "own/Documents/Data/Application", "own/Documents/SideStore",
                     "own/Documents/Applications/Example.app", "own/Library/Caches", "own/Library/Application Support",
                     "own/tmp", "group/LiveContainer", "group/Database", "host", "outside"] {
            try fm.createDirectory(at: test.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        let sentinel = Data(repeating: 23, count: 8192)
        let preserved = ["own/Documents/Data/Application/private", "own/Documents/SideStore/login",
                         "group/Database/private", "outside/secret", "own/tmp/save", "own/Library/Caches/icon",
                         "own/Library/Application Support/history", "group/LiveContainer/owned",
                         "host/resource", "own/Documents/Applications/Example.app/bundle"]
        for path in preserved { try sentinel.write(to: test.appendingPathComponent(path)) }
        try fm.linkItem(at: home.appendingPathComponent("tmp/save"), to: home.appendingPathComponent("tmp/hard"))
        for (path, target) in [("own/Documents/link", "outside"), ("own/Library/Caches/link", "outside/secret"),
                               ("own/tmp/loop", "own"), ("own/Documents/Tweaks", "outside")] {
            try fm.createSymbolicLink(at: test.appendingPathComponent(path), withDestinationURL: test.appendingPathComponent(target))
        }
        func scan() throws -> BloomStorageTotals {
            try BloomStorageScan.measure(home: home, host: host, authorizedGroup: group).totals
        }
        let before = try scan()
        precondition(!before.incomplete)
        precondition(BloomStorageTotals.Bucket.allCases.reduce(0) { $0 + before.length($1) } == 6 * 8192)
        for bucket: BloomStorageTotals.Bucket in [.temporary, .caches, .support, .packages, .group, .host] {
            precondition(before.length(bucket) == 8192)
        }
        let limited = try BloomStorageScan.measure(home: home, host: nil, authorizedGroup: nil)
        precondition(limited.totals.length(.group) == 0 && limited.totals.length(.host) == 0)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureDownload.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (payload, _) = try await session.data(from: URL(string: "https://fixture.invalid/game")!)
        precondition(payload.count == 30_000_000, "Unexpected response length")
        let part = home.appendingPathComponent("tmp/test.part")
        try payload.write(to: part)
        let staged = try scan()
        precondition(staged.length(.temporary) - before.length(.temporary) == 30_000_000)
        let game = home.appendingPathComponent("Documents/ROMs/PRIVATE-GAME.bin")
        try fm.moveItem(at: part, to: game)
        let after = try scan()
        precondition(after.length(.games) == 30_000_000)
        precondition(after.length(.temporary) == before.length(.temporary))
        precondition(after.total - before.total == after[.games] && after[.games] > 0)
        precondition(after.total == staged.total)
        let csv = after.report(since: before)
        for value in ["PRIVATE-GAME", "login", "Example.app", "save", "secret", "/", home.path] {
            precondition(!csv.contains(value))
        }
        precondition(csv.contains("games,\(after[.games]),30000000,\(after[.games]),30000000"))
        precondition(staged.report(since: after).contains(",-30000000,"))
        print(csv)
        for path in preserved {
            let data = try Data(contentsOf: test.appendingPathComponent(path))
            precondition(data == sentinel)
        }
        let received = try Data(contentsOf: game)
        precondition(received == payload)
        let trash = home.appendingPathComponent("Documents/ROMs/.Trash")
        let project = trash.appendingPathComponent("PRIVATE-GAME")
        let empty = home.appendingPathComponent("Documents/BloomBox Files/Empty")
        let cache = home.appendingPathComponent("Library/Caches/BloomBoxNewsGIF")
        let handoff = home.appendingPathComponent("tmp/BloomBoxSideStoreHandoff")
        for url in [project, empty, cache, handoff] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try fm.moveItem(at: game, to: project.appendingPathComponent("assets.bin"))
        let trashed = try scan()
        precondition(trashed.length(.trash) == 30_000_000 && trashed.length(.games) == 0)
        precondition(trashed.total == after.total)
        try fm.createSymbolicLink(at: trash.appendingPathComponent("linked"), withDestinationURL: test.appendingPathComponent("outside"))
        try fm.createSymbolicLink(at: home.appendingPathComponent("Library/Caches/BloomBoxNewsFeeds"),
                                  withDestinationURL: test.appendingPathComponent("outside"))
        let cached = cache.appendingPathComponent("cache.gif")
        try sentinel.write(to: cached)
        let copy = handoff.appendingPathComponent(UUID().uuidString + ".ipa")
        try sentinel.write(to: copy)
        let installed = try scan()
        precondition(installed.length(.installers) == 8192)
        let plan = BloomStorageCleanup.plan(home: home)
        precondition(plan.count == 3 && !plan.contains { $0.kind == .temporary })
        let future = BloomStorageCleanup.plan(home: home, now: Date().addingTimeInterval(86400))
        precondition(future.count == 4)
        let changed = project.appendingPathComponent("save")
        try sentinel.write(to: changed)
        precondition(!BloomStorageCleanup.remove(plan.first { $0.kind == .trash }!, home: home))
        precondition(fm.fileExists(atPath: changed.path))
        for entry in plan where entry.kind != .trash {
            precondition(BloomStorageCleanup.remove(entry, home: home))
        }
        precondition(!fm.fileExists(atPath: empty.path) && !fm.fileExists(atPath: cached.path))
        precondition(fm.fileExists(atPath: copy.path))
        let reviewed = BloomStorageCleanup.plan(home: home)
        precondition(reviewed.count == 1 && reviewed[0].kind == .trash)
        precondition(BloomStorageCleanup.remove(reviewed[0], home: home))
        let cleaned = try scan()
        precondition(cleaned.length(.trash) == 0)
        for path in preserved {
            let data = try Data(contentsOf: test.appendingPathComponent(path))
            precondition(data == sentinel)
        }
        print("PASS trash reclassification, stale plan, fresh handoff, symlinks, cache and empty folders")
        let alias = test.appendingPathComponent("alias")
        try fm.createDirectory(at: alias, withIntermediateDirectories: false)
        try fm.createSymbolicLink(at: alias.appendingPathComponent("Documents"), withDestinationURL: test.appendingPathComponent("outside"))
        let linked = try BloomStorageScan.measure(home: alias, host: nil, authorizedGroup: nil)
        precondition(linked.totals.total == 0)
        print("PASS allocated before \(before.total), staged \(staged.total), after \(after.total); all sentinels intact")
    }
}

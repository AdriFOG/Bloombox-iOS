import Foundation

@main struct StoreFixtures {
    static func main() async throws {
        let start = Date()
        for address in ["https://mega.nz/file/Test1234#SyntheticKey",
                        "https://download.example.org:9443/file.exe?a=1#file",
                        "https://download.example.org/%2Fdownload/path?p=a%2Bb#tab"] {
            precondition(BBExternalCatalog.listingLink(address)?.absoluteString == address)
        }
        for address in ["http://example.org/file", "file:///tmp/game.nes", "javascript:alert(1)", "https://", ""] {
            precondition(BBExternalCatalog.listingLink(address) == nil)
        }
        let asset = URL(string: "https://github.com/example/fixture/releases/download/v1/demo.ipa")!
        let digest = String(repeating: "a", count: 64)
        let candidate = BBStoreRecord(id: "accretion:sample", bundle: "sample", title: "Fixture", author: "",
            summary: "", category: "", version: "1", icon: nil, origin: asset, publisherDigest: digest)
        precondition(candidate.matchesApprovedPackage(url: asset, digest: digest, bundleID: "sample"))
        precondition(!candidate.matchesApprovedPackage(url: asset, digest: digest, bundleID: "different"))
        precondition(!candidate.matchesApprovedPackage(url: asset, digest: String(repeating: "b", count: 64), bundleID: nil))
        precondition(!BBPackage.release(asset, filename: "other.ipa"))
        precondition(BBPackage.digest("short") == nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let enabled = Data("""
        {"schemaVersion":1,"sources":[{"id":"accretion","enabled":true,"format":"altstore","sourceURL":"https://getaccretion.app/source.json","sourceTrust":"third-party-unreviewed","requiresUserConfirmation":true}]}
        """.utf8)
        let disabled = Data(#"{"schemaVersion":1,"sources":[{"id":"accretion","enabled":false}]}"#.utf8)
        let rows: [[String:Any]] = (0..<6000).map { n in
            ["name": "Música \(n)", "bundleIdentifier": "org.example.fixture\(n)", "developerName": "Example",
             "category": n.isMultiple(of: 2) ? "games" : "utilities",
             "localizedDescription": String(repeating: "Fixture ", count: 64),
             "iconURL": "https://getaccretion.app/icons/placeholder.jpg",
             "screenshotURLs": ["https://i.imgur.com/test.png"],
             "versions": [["version":"1.0", "downloadURL":"https://example.org/fixture.ipa"]]]
        }
        let duplicate: [String:Any] = ["name":"Duplicate","bundleIdentifier":"ORG.EXAMPLE.FIXTURE3"]
        let data = try JSONSerialization.data(withJSONObject: ["apps": rows + [duplicate, [:]]])
        let repository = BBStoreRepository(folder: folder) { url, _ in
            if url == BBExternalCatalog.manifestURL { return enabled }
            precondition(url == BBExternalCatalog.feedURL)
            return data
        }
        let live = await repository.refresh()
        precondition(live.state == .fresh && live.rows.count == 6000)
        precondition(live.rows[3].title == "Música 3" && live.rows[3].screenshots.count == 1)
        precondition(live.rows[3].version == "1.0" && live.rows[3].origin?.host == "example.org")
        precondition(live.rows[3].directCandidate && live.rows[3].publisherDigest == nil)
        precondition(!live.rows[3].matchesApprovedPackage(url: asset, digest: digest, bundleID: nil))
        let own = (0..<35).map { n in
            BBStoreRecord(id:"bloom:\(n)", bundle:"ORG.EXAMPLE.FIXTURE\(n)", title:"Local \(n)", author:"Local",
                          summary:"", category:"apps", version:nil, icon:nil)
        }
        let curated = Set(own.map(\.bundle))
        let sample = BBStoreRepository.sample(live.rows, excluding: curated, retaining: [])
        precondition(sample.count == 3 && sample.allSatisfy { !curated.contains($0.bundle) })
        precondition(BBStoreRepository.sample(live.rows, excluding: curated, retaining: sample.map(\.id)).map(\.id) == sample.map(\.id))
        precondition(BBStoreRepository.sample([], excluding: curated, retaining: sample.map(\.id)).isEmpty)
        let index = BBStoreIndex(curated: own, external: live.rows)
        precondition(index.records.count == 6035 && index.externalCount == 6000)
        precondition(index.results("", filter: .bloom, favorites: [], reverse: false).count == 35)
        let bothEditions = index.records.filter { $0.bundle == "org.example.fixture3" }
        precondition(Set(bothEditions.map(\.id)) == ["bloom:3", "accretion:org.example.fixture3"])
        let begin = Date()
        let result = index.results("musica 5999", filter: .tools, favorites: [], reverse: true)
        let elapsed = Date().timeIntervalSince(begin)
        precondition(result.count == 1 && result[0].title == "Música 5999")
        precondition(index.results("absent item", filter: .all, favorites: [], reverse: false).isEmpty)
        precondition(index.results("", filter: .all, favorites: [], reverse: true).first?.id == index.records.last?.id)
        let saved = BBStoreFavorites.toggle(result[0].id, in: Data())
        let savedFile = folder.appendingPathComponent("favorites")
        try saved.write(to: savedFile)
        let restored = BBStoreFavorites.read(try Data(contentsOf: savedFile))
        precondition(index.results("", filter: .favorites, favorites: restored, reverse: false).count == 1)
        precondition(BBStoreFavorites.read(BBStoreFavorites.toggle(result[0].id, in: saved)).isEmpty)
        for bad in ["http://example.org/x", "https://127.0.0.1/x", "https://[::1]/x",
                    "https://printer.local/x", "https://u:p@example.org/x", "https://10.0.0.1/x"] {
            precondition(BBExternalCatalog.link(bad) == nil)
        }
        precondition(BBExternalCatalog.artwork("https://example.org/file.ipa") == nil)
        precondition((try? BBExternalCatalog.decode(Data(count: BBExternalCatalog.limit + 1))) == nil)
        let offline = BBStoreRepository(folder: folder) { _, _ in throw URLError(.notConnectedToInternet) }
        let cached = await offline.refresh()
        precondition(cached.state == .cached && cached.rows.count == 6000)
        let broken = BBStoreRepository(folder: folder) { url, _ in
            url == BBExternalCatalog.manifestURL ? enabled : Data("bad JSON".utf8)
        }
        let fallback = await broken.refresh()
        precondition(fallback.state == .cached && fallback.rows.count == 6000)
        let off = BBStoreRepository(folder: folder) { url, _ in
            precondition(url == BBExternalCatalog.manifestURL)
            return disabled
        }
        let hidden = await off.refresh()
        let reopened = await offline.refresh()
        precondition(hidden.state == .disabled && reopened.state == .disabled && reopened.rows.isEmpty)
        print("PASS: store 6000 fixtures, \(data.count) bytes, 35 curated priority, search \(elapsed)s, favorites, offline, corrupt response, remote disable. Total \(Date().timeIntervalSince(start))s")
    }
}

// 1x1 solid blue, generated locally. No account, third-party store or network request.
let fixtureDefaults = UserDefaults(suiteName: "BloomStoreTests." + UUID().uuidString)!
let fixtureJPEG = Data(base64Encoded: "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgICAgMCAgIDAwMDBAYEBAQEBAgGBgUGCQgKCgkICQkKDA8MCgsOCwkJDRENDg8QEBEQCgwSExIQEw8QEBD/2wBDAQMDAwQDBAgEBAgQCwkLEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBD/wAARCAABAAEDAREAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAVAQEBAAAAAAAAAAAAAAAAAAAGCf/EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/AD3VTB3/2Q==")!

func rejects<T>(_ body: () throws -> T, line: UInt = #line) {
    do { _ = try body(); fatalError("unexpected acceptance at \(line)") } catch {}
}

func fixture(_ count: Int) -> BBStoreDraft {
    var draft = BBStoreDraft()
    draft.id = "demo"; draft.author = "Fixture"; draft.name = "Flores"; draft.description = "Olá 👋"
    draft.categories = [.init(id: "test", name: "Jardín")]
    draft.apps = (0..<count).map { i in
        .init(id: "app-\(i)", name: "O'Brien \(i)", version: "1", description: "Synthetic",
              pageURL: "https://example.org/project/\(i)", category: i % 2 == 0 ? "test" : "")
    }
    return draft
}

@main enum Suite {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let file = root.appendingPathComponent("sample.bstore")
        var draft = fixture(3)
        draft.iconJPEG = fixtureJPEG; draft.coverJPEG = fixtureJPEG
        draft.apps[1].iconJPEG = fixtureJPEG
        let bytes = try draft.export(archiveRevision: 1)
        try bytes.write(to: file)
        let local = try BBSubscription.localCopy(file, existing: [])
        let opened = try BBStoredDraft.editableFile(file)
        let copy = opened.content
        let export = try opened.prepareExport(archive: true, now: Date(timeIntervalSince1970: 0))
        let reexport = try export.receipt.prepareExport(archive: true, now: Date(timeIntervalSince1970: 0))
        precondition(export.receipt.importedRevision == 2 && reexport.receipt.importedRevision == 3)
        precondition(copy == draft && local.catalog.design?.apps[1].iconJPEG == nil)
        precondition(local.catalog.listing("app-1")?.iconJPEG == fixtureJPEG)
        let json = try opened.prepareExport(archive: false).bytes
        try json.write(to: root.appendingPathComponent("legacy.json"))
        try bytes.write(to: root.appendingPathComponent("revision-1.bstore"))
        let roundTrip = try BBCommunityCatalog.decode(json).editableCopy
        precondition(roundTrip == draft)
        let legacy = Data(#"{"schemaVersion":1,"id":"demo","name":"Garden","author":"Fixture","apps":[{"id":"app","name":"Garden","version":"1","description":"Sample","pageURL":"https://example.org/a"}]}"#.utf8)
        var converted = try BBCommunityCatalog.decode(legacy).editableCopy
        converted.description = "Sample"
        let restored = try BBCommunityCatalog.decode(converted.export(archiveRevision: 2))
        precondition(restored.id == "demo" && restored.apps[0].id == "app")
        let library = BBStoreDraftLibrary(folder: root.appendingPathComponent("Drafts"))
        let record = BBStoredDraft(content: copy, importedRevision: local.catalog.archive?.revision)
        try await library.save(record)
        try await library.markExported(reexport.receipt)
        try await library.save(opened)
        let drafts = try await library.list()
        precondition(drafts.count == 2 && drafts.first { $0.id == opened.id }?.importedRevision == 3)
        var roms = fixture(1)
        roms.kind = .roms
        roms.categories[0].name = "GBA"
        roms.apps[0].romURL = "https://example.org/own.gba"
        let rom = try BBSubscription(source: nil, data: roms.export(archiveRevision: 4))
        precondition(rom.catalog.editableCopy == roms && BBROMSearchResult.matching("GBA", activeStores: [rom]).count == 1)
        var anchored = fixture(1)
        anchored.apps[0].pageURL = "https://example.org/nuevo.html#actualizar"
        anchored.iconJPEG = fixtureJPEG; anchored.coverJPEG = fixtureJPEG; anchored.apps[0].iconJPEG = fixtureJPEG
        let anchoredArchive = try BBCommunityCatalog.decode(anchored.export(archiveRevision: 1)).editableCopy
        precondition(anchoredArchive == anchored)
        let anchoredJSON = try BBCommunityCatalog.decode(anchored.export()).editableCopy
        precondition(anchoredJSON == anchored)
        print("PASS public section-anchor round trip in BloomStore and JSON")
        print("PASS Files, editor, legacy 1/2, UTF-8, stable IDs, images, drafts")
        try attacks(bytes, draft)
        try await directory(bytes)
        try await updates(root, file, local, draft)
        try await inventory(root, file, draft)
        try await ranking()
        try await cancellation()
        try await benchmark()
    }

    static func attacks(_ bytes: Data, _ draft: BBStoreDraft) throws {
        func reject(_ bytes: Data) { rejects { try BBSubscription(source: nil, data: bytes) } }
        reject(bytes.dropLast())
        reject(bytes + Data([0]))
        var bad = bytes
        bad[8] = 8
        reject(bad)
        bad = bytes
        bad[18..<22] = Data(repeating: 255, count: 4)
        reject(bad)
        var names = try BSZip.index(bytes).mapValues { bytes.subdata(in: $0) }
        func raw(_ names: [String], symlink: Bool = false) -> Data {
            var d = Data(), c = Data()
            for name in names {
                let file = Data([1])
                d.append(BSZip.header(name, file, offset: d.count, central: &c))
                d.append(file)
            }
            if symlink { c[5] = 3; c[41] = 0xa1 }
            BSZip.finish(&c, count: names.count, offset: d.count)
            return d + c
        }
        for name in ["../evil", "/evil", "a\\b", "script.js", "resources/../icon.jpg", "Manifest.json"] {
            rejects { try BSZip.index(raw([name])) }
        }
        rejects { try BSZip.index(raw(["manifest.json"], symlink: true)) }
        rejects { try BSZip.index(raw(["manifest.json", "manifest.json"])) }
        rejects { try BSZip.pack(["resources/icon.jpg": Data(count: 24577)]) }
        rejects { try BSZip.index(Data(count: BBStoreArchive.limit + 1)) }
        rejects { try draft.export(archiveRevision: 0) }
        var duplicate = draft
        duplicate.apps.append(duplicate.apps[0])
        rejects { try duplicate.export(archiveRevision: 1) }
        for address in ["http://example.org/a", "https://127.0.0.1/a", "https://user:pw@example.org/a",
                        "https://example.org/?token=secret", "https://example.org/#token",
                        "https://example.org/#access_token=secret", "https://example.org/#access-token",
                        "https://example.org/#%74oken", "https://example.org/#session-secret",
                        "https://example.org/#route/with/slashes", "https://127.0.0.1/#actualizar"] {
            var bad = draft
            bad.apps[0].pageURL = address
            rejects { try bad.export(archiveRevision: 1) }
        }
        let manifest = names.removeValue(forKey: "manifest.json")!
        func repack(_ parts: [String: Data], key: String = "formatVersion", value: Int = 1) throws -> Data {
            var result = parts
            var meta = try JSONSerialization.jsonObject(with: manifest) as! [String: Any]
            meta[key] = value
            meta["inventory"] = parts.keys.sorted().map { ["path": $0, "sha256": BBStoreArchive.sha(parts[$0]!)] }
            result["manifest.json"] = try JSONSerialization.data(withJSONObject: meta, options: [.sortedKeys, .withoutEscapingSlashes])
            return try BSZip.pack(result)
        }
        _ = try BBStoreArchive.open(repack(names))
        reject(try repack(names, value: 2))
        reject(try repack(names, key: "bloomLinkVersion", value: 1))
        reject(try repack(names, key: "revision", value: 0))
        reject(try repack(names, key: "count", value: 10001))
        var missing = names
        missing.removeValue(forKey: names.keys.first { $0.count > 70 }!)
        reject(try repack(missing))
        var broken = names
        broken["catalog.sqlite"]![100] = 255
        reject(try repack(broken))
        broken = names
        let position = broken["catalog.sqlite"]!.range(of: Data("byName".utf8), options: .backwards)!
        broken["catalog.sqlite"]![position] = Data("byWhat".utf8)
        reject(try repack(broken))
        broken = names
        broken["appearance.json"] = Data([0xff,0])
        reject(try repack(broken))
        broken["manifest.json"] = manifest
        reject(try BSZip.pack(broken))
        for address in ["https://localhost/catalog.bstore", "https://example.org/a.bstore?token=1",
                        "https://example.org/a%2fb.bstore","http://example.org/a.bstore"] {
            rejects { try BBCommunityCatalog.link(address, feed: true) }
        }
        var parser = BBPublicFetch.Reader(kind: .bstore)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: "
        var received = Data()
        _ = try parser.consume(Data((header + "\(bytes.count)\r\n\r\n").utf8) + bytes) { received.append($0) }
        precondition(parser.done && received == bytes)
        var tooBig = BBPublicFetch.Reader(kind: .bstore)
        rejects { try tooBig.consume(Data((header + "16777217\r\n\r\n").utf8)) { _ in } }
        precondition(!BBPublicFetch.spaceFits(free: 1000, stored: 0, target: bytes.count))
        print("PASS routes, duplicates, symlink, bomb, sizes, SQL corruption/schema, hash, missing JPEG, unsafe links, HTTP bounds")
    }

    static func directory(_ bytes: Data) async throws {
        let origin = "https://raw.githubusercontent.com/example/garden/" + String(repeating: "a", count: 40) + "/bloombox-store.bstore"
        let row: [String: Any] = ["repoID": 30, "ownerID": 7, "repository": "example/garden", "featured": true,
            "name": "Garden", "manifestPath": "bloombox-store.bstore", "catalogFormat": "bstore-v1",
            "catalogRevision": 1, "catalogOrigin": origin, "catalogSHA256": BBStoreArchive.sha(bytes)]
        func approved(_ edit: [String: Any] = [:], blocked: [String: Any] = [:]) throws -> [BBVerifiedDirectory.Store] {
            var doc: [String: Any] = ["schemaVersion": 1,"revision": 40,"stores": [],"packagesV1": [row.merging(edit) { _, b in b }],
                                       "blockedRepoIDs": [],"blockedOwnerIDs": []]
            doc.merge(blocked) { _, b in b }
            return try BBVerifiedDirectory.approved(JSONSerialization.data(withJSONObject: doc))
        }
        let store = try approved()[0]
        let contract: [String: Any] = ["schemaVersion": 1, "revision": 40, "stores": [], "packagesV1": [row],
                                       "blockedRepoIDs": [], "blockedOwnerIDs": []]
        try JSONSerialization.data(withJSONObject: contract, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("directory-unsigned.json"))
        let subscription = try BBSubscription(source: store.catalogURL, data: bytes, radarOrigin: store)
        precondition(subscription.radarOrigin?.catalogKey == store.catalogKey)
        let repo = try approved(blocked: ["blockedRepoIDs":[30]])
        let owner = try approved(blocked: ["blockedOwnerIDs":[7]])
        precondition(repo.isEmpty && owner.isEmpty)
        rejects { try approved(["catalogRevision": 0]) }
        rejects { try approved(["catalogOrigin": origin + "?token=secret"]) }
        rejects { try approved(["catalogOrigin": origin.replacingOccurrences(of: "raw.githubusercontent.com", with: "example.org")]) }
        rejects { try approved(["repository": "other/garden"]) }
        rejects { try approved(["catalogFormat": "bstore-v2"]) }
        for edit: [String: Any] in [["catalogRevision": 2], ["catalogSHA256": String(repeating: "0", count: 64)]] {
            let other = try approved(edit)[0]
            precondition(other.catalogKey != store.catalogKey && other.identityKey == store.identityKey)
            rejects { try BBSubscription(source: store.catalogURL, data: bytes, radarOrigin: other) }
        }
        fixtureDefaults.set(BBExternalStoreConsent.currentVersion, forKey: BBExternalStoreConsent.key)
        await BBVerifiedDirectory.shared.replace([store])
        let permitted = await subscription.permitsTransfer(preview: store)
        await BBVerifiedDirectory.shared.replace([])
        let withdrawn = await subscription.permitsTransfer(preview: store)
        precondition(permitted && !withdrawn)
        let rebound = try approved(["catalogOrigin": origin.replacingOccurrences(of: String(repeating: "a", count: 40),
                                                                               with: String(repeating: "b", count: 40))])[0]
        let directory = BBVerifiedDirectory.shared
        await directory.replace([store])
        let cache = BBCommunityCache.shared
        try await cache.save(subscription, activateNew: true)
        let before = await subscription.permitsTransfer(preview: nil)
        fixtureDefaults.set(BBStoreVisibility.settingHome(subscription.id, enabled: false, in: Data()),
                            forKey: BBStoreVisibility.homeOverridesKey)
        let paused = await subscription.permitsTransfer(preview: nil)
        fixtureDefaults.removeObject(forKey: BBStoreVisibility.homeOverridesKey)
        await directory.replace([rebound])
        let changed = await cache.refreshLinked()
        let active = await cache.list()
        let oldAllowed = await subscription.permitsTransfer(preview: nil)
        precondition(before && !paused && changed && !oldAllowed && active.count == 1)
        let current = active[0]
        precondition(current.id == subscription.id && current.defaultVisibleOnHome &&
                     current.radarOrigin?.catalogKey == rebound.catalogKey && current.data == bytes)
        let newAllowed = await current.permitsTransfer(preview: nil)
        try await cache.remove(current.id)
        let missing = await current.permitsTransfer(preview: nil)
        let preview = await current.permitsTransfer(preview: rebound)
        precondition(newAllowed && !missing && preview)
        print("PASS saved signed source, pause, exact rebind, removal, independent preview")

        let higher = try approved(["catalogRevision": 2])[0]
        let conflict = try approved(["catalogRevision": 2, "catalogSHA256": String(repeating: "0", count: 64)])[0]
        var history = BBVerifiedDirectory.PackageHistory()
        precondition(history.accept([store]).count == 1 && history.accept([rebound]).count == 1)
        precondition(history.accept([higher]).count == 1 && history.accept([]).isEmpty)
        let persisted = try PropertyListEncoder().encode(history)
        var reopened = try PropertyListDecoder().decode(BBVerifiedDirectory.PackageHistory.self, from: persisted)
        precondition(reopened.accept([store]).isEmpty && reopened.accept([conflict]).isEmpty)
        precondition(reopened.accept([higher]).count == 1)
        print("PASS persisted revision and digest floor across withdrawal, rollback and equivocation")

        await directory.hold(true)
        let baseline = await directory.counts(rebound)
        let first = Task { try await directory.catalog(rebound, preview: false) }
        let second = Task { try await directory.catalog(rebound, preview: false) }
        for _ in 0..<500 {
            if await directory.counts(rebound).2 == 2 { break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        let waiting = await directory.counts(rebound)
        precondition(waiting.2 == 2)
        first.cancel()
        do { _ = try await first.value; fatalError("cancelled waiter delivered") } catch is CancellationError {}
        await directory.hold(false)
        _ = try await second.value
        let completed = await directory.counts(rebound)
        precondition(completed.0 == baseline.0 + 1 && completed.1 == baseline.1 && completed.2 == 0)
        await directory.hold(true)
        let last = Task { try await directory.catalog(rebound, preview: false) }
        for _ in 0..<500 {
            if await directory.counts(rebound).0 > completed.0 { break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        last.cancel()
        do { _ = try await last.value; fatalError("orphan delivered") } catch is CancellationError {}
        for _ in 0..<500 {
            if await directory.counts(rebound).1 > completed.1 { break }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        let end = await directory.counts(rebound)
        precondition(end.1 == completed.1 + 1 && end.2 == 0)
        await directory.hold(false)
        print("PASS one cancelled subscriber leaves the other alive, last waiter cancels the fetch")
        print("PASS signed payload extension, origin pin, revision, repository/owner block, digest replacement")
    }

    @MainActor static func updates(_ root: URL, _ file: URL, _ local: BBSubscription, _ draft: BBStoreDraft) async throws {
        let dir = root.appendingPathComponent("Cache")
        let cache = BBCommunityCache(folder: dir)
        let remoteURL = URL(string:"https://example.org/sample.bstore")!
        let remote = try await cache.fetch(remoteURL, previous: nil)
        precondition(remote.data == local.data)
        try await BBCommunityCache.shared.save(local, activateNew: true)
        let permitted = await local.permitsTransfer(preview: nil)
        fixtureDefaults.removeObject(forKey: BBExternalStoreConsent.key)
        let withdrawn = await local.permitsTransfer(preview: nil)
        fixtureDefaults.set(BBExternalStoreConsent.currentVersion, forKey: BBExternalStoreConsent.key)
        try await BBCommunityCache.shared.remove(local.id)
        let removed = await local.permitsTransfer(preview: nil)
        precondition(permitted && !withdrawn && !removed)
        try await cache.save(local)
        let first = await cache.list()
        precondition(first.count == 1 && !first[0].defaultVisibleOnHome)
        var next = draft
        next.name = "New"
        try next.export(archiveRevision: 2).write(to: file)
        let candidate = try BBSubscription.localCopy(file, existing: first)
        precondition(candidate.id == local.id && candidate.catalog.name == "New")
        try await cache.save(candidate)
        do { try await cache.save(local); fatalError("rollback accepted") } catch {}
        let equivocation = try BBSubscription(id: local.id, source: nil, data: draft.export(archiveRevision: 2))
        do { try await cache.save(equivocation); fatalError("conflict accepted") } catch {}
        let third = try BBSubscription(id: local.id, source: nil, data: draft.export(archiveRevision: 3))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await cache.save(third)
        }
        do { try await task.value; fatalError("cancellation ignored") } catch is CancellationError {}
        let blobs = dir.appendingPathComponent("Packages")
        let obstacle = blobs.appendingPathComponent(local.id.uuidString + "-" + third.catalog.archive!.digest + ".bstore")
        try FileManager.default.createDirectory(at: obstacle, withIntermediateDirectories: false)
        do { try await cache.save(third); fatalError("write failure ignored") } catch {}
        let reopened = BBCommunityCache(folder: dir)
        let current = await reopened.list()
        precondition(current.count == 1 && current[0].data == candidate.data && !current[0].defaultVisibleOnHome)
        let overrides = [local.id.uuidString: true]
        precondition(BBStoreVisibility.onHome(current[0], overrides: overrides, legacyPaused: []))
        let query = BBCommunityListing.matching(current, query: "O'Brien")
        precondition(query.count == 3 && query[0].id == local.id.uuidString + ":app-0")
        let ui = StorefrontFixture()
        ui.query = "O'Brien"
        ui.enabledCommunityStores = current
        await ui.check(3)
        ui.saved = BBStoreFavorites.toggle("community:" + local.id.uuidString + ":app-0", in: Data())
        ui.query = ""
        ui.filter = .favorites
        await ui.check(1)
        ui.enabledCommunityStores = []
        await ui.check(0)
        print("PASS unified search, favorites, disabled source, revoked consent and withdrawn preview")
        try await reopened.remove(local.id)
        let empty = await reopened.list()
        precondition(empty.isEmpty)
        print("PASS staged mock, updates, readback, identity, visibility, rollback, cancellation, failed atomic write, removal")
    }

    static func inventory(_ root: URL, _ file: URL, _ draft: BBStoreDraft) async throws {
        let dir = root.appendingPathComponent("Inventory")
        let cache = BBCommunityCache(folder: dir)
        let original = try BBSubscription(source: nil, data: draft.export())
        try await cache.save(original, activateNew: true)
        let incoming = try BBSubscription.localCopy(file, existing: [original])
        precondition(incoming.id == original.id && incoming.migrationDigest != nil)
        do { try await cache.save(incoming); fatalError("silent migration") } catch {}
        var wrong = draft
        wrong.apps[0].pageURL = "https://example.org/other"
        let bad = root.appendingPathComponent("unrelated.bstore")
        try wrong.export(archiveRevision: 2).write(to: bad)
        rejects { try BBSubscription.localCopy(bad, existing: [original]) }
        try FileManager.default.removeItem(at: bad)
        try await cache.save(incoming, reviewedMigration: true)
        let items = await cache.list()
        precondition(items[0].id == original.id && items[0].defaultVisibleOnHome)
        let id = "community:" + original.id.uuidString + ":app-0"
        precondition("community:" + BBCommunityListing(store: items[0], entry: items[0].catalog.apps[0]).id == id)
        do { try await cache.save(original); fatalError("downgrade accepted") } catch {}
        let blob = dir.appendingPathComponent("Packages/" + original.id.uuidString + "-" + incoming.catalog.archive!.digest + ".bstore")
        try Data([1, 2]).write(to: blob, options: .atomic)
        let broken = try await cache.snapshot()
        precondition(broken.items.isEmpty && broken.unavailable == [original.id])
        do { try await cache.save(original); fatalError("damaged record replaced") } catch {}
        do { try await cache.save(BBSubscription(source: nil, data: original.data)); fatalError("duplicate") } catch {}
        var other = draft
        other.id = "separate-catalog"
        let unrelated = try BBSubscription(source: nil, data: other.export())
        try await cache.save(unrelated)
        try await cache.remove(unrelated.id)
        try await cache.remove(original.id)
        let cleared = try await cache.snapshot()
        precondition(cleared.unavailable.isEmpty && !FileManager.default.fileExists(atPath: blob.path))
        for n in 0..<12 {
            var copy = draft
            copy.id = "catalog-\(n)"
            try await cache.save(BBSubscription(source: nil, data: copy.export()))
        }
        let first = await cache.list()[0]
        try Data([0]).write(to: dir.appendingPathComponent(first.id.uuidString + ".plist"), options: .atomic)
        do { try await cache.save(original); fatalError("invisible quota bypass") } catch {}
        try await cache.remove(first.id)
        try await cache.save(original)
        let final = await cache.list()
        precondition(final.count == 12)
        let free = 133 * 1024 * 1024
        precondition(BBPublicFetch.spaceFits(free: free, stored: 0, target: 40960))
        precondition(!BBPublicFetch.spaceFits(free: free, stored: 0, target: BSZip.limit))
        print("PASS reviewed migration, favorite identity, downgrade, damaged blob/plist, inventory quota and removal")
    }

    @MainActor static func ranking() async throws {
        var draft = fixture(169)
        for i in draft.apps.indices { draft.apps[i].name = "Garden \(i % 37)" }
        let source = try BBSubscription(source: nil, data: draft.export(archiveRevision: 1))
        let ui = StorefrontFixture()
        ui.enabledCommunityStores = [source]
        for reverse in [false, true] {
            ui.reverse = reverse
            let expected = BBCommunityListing.matching([source], query: "garden", reverse: reverse)
            for size in [1, 48, 96, 192] {
                ui.limit = size
                let (ids, total) = await ui.checkRows()
                precondition(total == 169 && ids == expected.prefix(size).map { "community:" + $0.id })
            }
        }
        let stores = (1...12).map { BBVerifiedDirectory.Store(repoID: Int64($0), ownerID: 7,
            repository: "example/r\($0)", name: "Test", featured: false) }
        ui.unaddedSearchStores = stores
        ui.approvedCommunityKeys = Set(stores.map(\.catalogKey))
        for page in [6, 12, 6] {
            ui.previewSearchLimit = page
            for key in ui.activePageKeys { ui.previewSearchCatalogs[key] = BBPreviewLease(source) }
            await ui.loadPage()
            precondition(ui.previewSearchCatalogs.count == 6 && Set(ui.previewSearchCatalogs.keys) == Set(ui.activePageKeys))
        }
        ui.unaddedSearchStores = []
        await ui.loadPage()
        precondition(ui.previewSearchCatalogs.isEmpty)
        print("PASS ascending/descending prefixes, ties, exact totals, preview eviction and back navigation")
    }

    static func cancellation() async throws {
        let runner = Task {
            try await BBStoreWork.run(priority: .utility) {
                for _ in 0..<5000 {
                    try Task.checkCancellation()
                    Thread.sleep(forTimeInterval: 0.001)
                }
                return 1
            }
        }
        try await Task.sleep(nanoseconds: 10_000_000)
        let started = Date()
        runner.cancel()
        do { _ = try await runner.value; fatalError("cancelled worker returned") } catch is CancellationError {}
        precondition(Date().timeIntervalSince(started) < 3)
        print("PASS detached work cancellation")
    }

    static func benchmark() async throws {
        func elapsed(_ start: Date) -> Int { Int(-start.timeIntervalSinceNow * 1000) }
        for size in [100, 1000, 10000] {
            var draft = fixture(size)
            draft.id = "demo-\(size)"
            if size == 100 {
                let json = try draft.export()
                let begin = Date()
                _ = try BBSubscription(source: nil, data: json)
                print("Legacy", size, json.count, "bytes", elapsed(begin), "ms")
            } else { rejects { try draft.export() } }
            let bytes = try draft.export(archiveRevision: 10)
            try bytes.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("garden-\(size).bstore"))
            let begin = Date()
            let item = try BBSubscription(source: nil, data: bytes)
            let opened = elapsed(begin)
            let query = Date()
            let matches = BBCommunityListing.matching([item], query: "\(size-1)")
            precondition(matches.count == 1)
            let search = elapsed(query)
            let pages = Date()
            for offset in stride(from: 0, to: size, by: 50) {
                let rows = try item.catalog.page(offset: offset, category: nil)
                precondition(rows.count == 50 && rows.first?.id == "app-\(offset)")
            }
            let filtered = try item.catalog.page(offset: 0, category: "test")
            precondition(filtered.count == 50 && filtered[1].id == "app-2")
            let injection = try item.catalog.page(offset: 0, category: "' OR 1=1 --")
            precondition(injection.isEmpty)
            let duration = elapsed(pages)
            let ranges = try BSZip.index(bytes)
            let disk = bytes.count + ranges["catalog.sqlite"]!.count
            var rss = "n/a"
            #if os(Linux)
            rss = (try String(contentsOfFile: "/proc/self/status", encoding: .utf8)).components(separatedBy: "\n").first { $0.hasPrefix("VmHWM:") } ?? rss
            #endif
            print(size, "ZIP", bytes.count, "disk", disk, "import", opened, "search", search, "pages", duration, "ms", rss)
        }
    }
}

import Foundation
import ImageIO

@main enum PublicFixtures {
    static func main() async throws {
        let sample = Data(#"{"schemaVersion":1,"id":"sample","name":"Sample","author":"Fixture","apps":[{"id":"item","name":"Sample app","description":"Demo","version":"1","pageURL":"https://example.org/sample"}]}"#.utf8)
        let file = try BBSubscription(source: nil, data: sample)
        let source = URL(string: "https://example.org/catalog.json")!
        let online = try BBSubscription(source: source, data: sample)
        precondition(file.catalog.apps.count == 1 && online.catalog.name == file.catalog.name)
        precondition((try? BBCommunityCatalog.decode(Data(count: 262145))) == nil)
        let package = try BBCommunityCatalog.link("https://example.org/sample.ipa?source=store", feed: false)
        precondition(package.pathExtension == "ipa" && package.query == "source=store")
        let mediaFire = try BBCommunityCatalog.link("https://www.mediafire.com/file/abc123/Demo.ipa/file?from=share", feed: false)
        precondition(mediaFire.lastPathComponent == "file" && mediaFire.query == "from=share")
        precondition((try? BBCommunityCatalog.link("https://files.example.org/share/Demo.ipa/download?id=2", feed: false)) != nil)
        precondition((try? BBCommunityCatalog.link("https://example.org/catalog.json?source=store", feed: true)) == nil)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let cache = BBCommunityCache(folder: temp)
        try await cache.save(file)
        try await cache.save(online)
        let reopened = BBCommunityCache(folder: temp)
        let saved = await reopened.list()
        precondition(saved.count == 2 && saved.contains { $0.id == file.id })
        try await reopened.remove(file.id)
        let remaining = await cache.list()
        precondition(remaining.count == 1 && remaining.first?.source == source)
        // The default cache write is not consent to enable a store; only the reviewed addition is.
        do {
            let defaults = UserDefaults.standard
            let key = BBExternalStoreConsent.key
            let previous = defaults.object(forKey: key)
            defer { defaults.set(previous, forKey: key) }
            let reviewed = BBCommunityCache(folder: temp.appendingPathComponent("Reviewed"))
            defaults.removeObject(forKey: key)
            do { try await reviewed.save(file, activateNew: true); preconditionFailure("Missing consent accepted") }
            catch BBPublicFetch.Failure.origin {}
            let denied = await reviewed.list()
            precondition(denied.isEmpty)
            defaults.set(BBExternalStoreConsent.currentVersion, forKey: key)
            try await reviewed.save(file, activateNew: true)
            try await reviewed.save(online)
            let added = await reviewed.list()
            let active = added.first { $0.id == file.id }!
            let inactive = added.first { $0.id == online.id }!
            precondition(BBStoreVisibility.onHome(active, overrides: [:], legacyPaused: []))
            precondition(!BBStoreVisibility.onHome(inactive, overrides: [:], legacyPaused: []))
            try await reviewed.save(file) // The refresh path retains the initial user-approved setting.
            try await reviewed.save(online, activateNew: true) // An existing disabled store must not be re-enabled.
            let refreshed = await reviewed.list()
            precondition(refreshed.first { $0.id == file.id }?.defaultVisibleOnHome == true)
            precondition(refreshed.first { $0.id == online.id }?.defaultVisibleOnHome == false)
            precondition(!BBStoreVisibility.onHome(active, overrides: [active.id.uuidString: false], legacyPaused: []))
        }
        print("PASS: synthetic Community JSON, local and HTTPS schema parity, consented additions, offline cache and removal")
        try communityAppFixtures()
        try storeConsentAndROMFixtures()
        try await creatorFixtures(temp, legacy: sample)
        let origin = URL(string: "https://example.org/download")!
        precondition(BBPackage.isReviewCandidate(origin))
        precondition(!BBPackage.isReviewCandidate(URL(string: "https://example.org/releases")!))
        precondition(!BBDownloadChoice.completed(start: 24, translation: 247, width: 300))
        precondition(!BBDownloadChoice.completed(start: 88, translation: 248, width: 300))
        precondition(BBDownloadChoice.completed(start: 24, translation: 248, width: 300))
        let html = Data("""
        <script><a href="auto.ipa"></a></script><a target="_blank" href="new.ipa">
        <a href="https://other.org/other.ipa"><a href="http://example.org/plain.ipa">
        <a href="/sample.ipa">Download</a><a href="/sample.ipa">Duplicate</a>
        """.utf8)
        let choices = try BBDownloadChoice.links(html, base: origin)
        precondition(choices.map(\.absoluteString) == ["https://example.org/sample.ipa"])
        let cancelled = Task { () throws -> [URL] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try BBDownloadChoice.links(html, base: origin)
        }
        do { _ = try await cancelled.value; preconditionFailure() } catch is CancellationError {}
        var page = BBPublicFetch.Reader(kind: .page)
        _ = try page.consume(Data("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(html.count)\r\n\r\n".utf8)) { _ in }
        precondition(!page.done && page.page)
        _ = try page.consume(html) { _ in }
        precondition(page.done)
        var wrongType = BBPublicFetch.Reader(kind: .page)
        do {
            _ = try wrongType.consume(Data("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: 2\r\n\r\nxx".utf8)) { _ in preconditionFailure() }
            preconditionFailure()
        } catch BBPublicFetch.Failure.format {}
        print("PASS: slider threshold, static same-host choices, cancellation and page-only framing")
        let moved = try BBPublicFetch.redirect("/artifact", from: origin, count: 1)
        precondition(moved.host == origin.host && moved.path == "/artifact")
        precondition((try? BBPublicFetch.redirect("/artifact", from: origin, count: 3)) == nil)
        precondition(!BBPublicFetch.routable([192,168,1,10]))
        precondition(!BBPublicFetch.routable([127,0,0,1]))
        var reader = BBPublicFetch.Reader(kind: .catalog)
        var output = Data()
        for part in ["HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n",
                     "\r\n2\r\n{", "}\r\n0\r\n", "\r\n"] {
            _ = try reader.consume(Data(part.utf8)) { output.append($0) }
        }
        precondition(reader.done && output == Data("{}".utf8))
        var bounded = BBPublicFetch.Reader(kind: .catalog)
        do {
            _ = try bounded.consume(Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 262145\r\n\r\n".utf8)) { _ in }
            preconditionFailure()
        } catch BBPublicFetch.Failure.size {}
        let asset = URL(string: "https://github.com/sample/fixture/releases/download/v1/demo.ipa")!
        let location = "https://release-assets.githubusercontent.com/github-production-release-asset/123/abcd0000-0000-0000-0000-000000000000?sig=fixture&rscd=attachment%3B%20filename%3Ddemo.ipa"
        let accepted = try BBPublicFetch.destination(location, from: asset, kind: .selection, count: 0)
        precondition(BBPublicFetch.releaseHop(asset, accepted))
        for wrong in [location + "2", location.replacingOccurrences(of: "https:", with: "http:"),
                      location.replacingOccurrences(of: "githubusercontent.com", with: "example.org"),
                      location.replacingOccurrences(of: "sig=", with: "other="), "/other.ipa"] {
            precondition((try? BBPublicFetch.destination(wrong, from: asset, kind: .selection, count: 0)) == nil)
        }
        precondition((try? BBPublicFetch.destination(location, from: asset, kind: .page, count: 0)) == nil)
        precondition((try? BBPublicFetch.destination(location, from: asset, kind: .selection, count: 1)) == nil)
        let headers = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
        var big = BBPublicFetch.Reader(kind: .selection)
        var declared: Int?
        _ = try big.consume(Data((headers + "Content-Length: 536870912\r\n\r\nab").utf8), prepare: { declared = $0 }) { _ in }
        precondition(declared == 536870912 && big.written == 2)
        do { try big.endOfStream(); preconditionFailure() } catch BBPublicFetch.Failure.truncated {}
        for body in ["\r\nab","Transfer-Encoding: chunked\r\n\r\n2\r\nab\r\n0\r\n\r\n"] {
            var unknown = BBPublicFetch.Reader(kind: .selection)
            var saved = Data()
            for byte in (headers + body).utf8 {
                _ = try unknown.consume(Data([byte])) { saved.append($0) }
            }
            try unknown.endOfStream()
            precondition(unknown.expected == nil && saved == Data("ab".utf8))
        }
        var noDisk = BBPublicFetch.Reader(kind: .selection)
        do {
            _ = try noDisk.consume(Data((headers + "Content-Length: 2\r\n\r\nab").utf8),
                                   prepare: { _ in throw BBPublicFetch.Failure.space }) { _ in preconditionFailure() }
            preconditionFailure()
        } catch BBPublicFetch.Failure.space {}
        precondition(BBPublicFetch.spaceFits(free: 2_000_000_000, stored: 0, target: 536870912))
        precondition(!BBPublicFetch.spaceFits(free: 600_000_000, stored: 280_000_000, target: 300_000_000))
        precondition(!BBPublicFetch.spaceFits(free: Int.max, stored: 1, target: Int.max))
        var largePage = BBPublicFetch.Reader(kind: .selection)
        do {
            _ = try largePage.consume(Data("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 1048577\r\n\r\n".utf8)) { _ in }
            preconditionFailure()
        } catch BBPublicFetch.Failure.size {}
        print("PASS: selected Release redirect policy, disk reserve, large IPA header, unknown length, truncation and page limit")
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
        let report = try BBPackageInspection.inspect(fixture, final: origin, bundle: "org.example.bloom", digest: nil)
        precondition(report.contains("org.example.bloom") && report.contains("SHA-256"))
        precondition((try? BBPackageInspection.inspect(fixture, final: origin, bundle: "org.example.other", digest: nil)) == nil)
        print("PASS: public transport framing and limits, read-only synthetic guest IPA review")
    }

    static func communityAppFixtures() throws {
        // Synthetic data. The store website, feed, first app and selected page all differ.
        let source = URL(string: "https://example.org/bloombox-store.json")!
        let page = "https://apps.example.org/refile.html"
        var draft = BBStoreDraft()
        draft.name = "Tienda épica"
        draft.author = "Autor de prueba"
        draft.description = "Portada de prueba"
        draft.creatorLinks = [.init(kind: .web, label: "Portada", address: "https://example.org/home")]
        draft.apps = [
            .init(name: "Otra", version: "2", description: "Otra app", pageURL: "https://apps.example.org/otra"),
            .init(name: "Refile", version: "1", description: "Organiza tus archivos.", pageURL: page, icon: .book)
        ]
        let store = try BBSubscription(source: source, data: draft.export())
        for address in ["https://files.example.org/download?file=ipa", "https://files.example.org/download.php?id=7",
                        "https://files.example.org/app.ipa?sig=abc%2B123", "https://files.example.org/app.apk?download=1",
                        "https://www.mediafire.com/file/AbC123/Sample.ipa/file?source=share"] {
            var alternate = draft
            alternate.apps[0].pageURL = address
            let imported = try BBSubscription(source: source, data: alternate.export())
            precondition(imported.catalog.apps[0].page.absoluteString == address)
            precondition((try? BBCommunityCatalog.link(address, feed: true)) == nil)
        }
        func visible(_ settings: Data) -> [BBSubscription] {
            [store].filter {
                BBStoreVisibility.onHome($0, overrides: BBStoreVisibility.overrides(settings), legacyPaused: [])
            }
        }
        let enabled = BBStoreVisibility.settingHome(store.id, enabled: true, in: Data())
        let disabled = BBStoreVisibility.settingHome(store.id, enabled: false, in: enabled)
        for off in [Data(), disabled] {
            precondition(BBCommunityListing.recommendations(visible(off)).isEmpty)
            precondition(BBCommunityListing.matching(visible(off), query: "Refile").isEmpty)
        }
        let picks = BBCommunityListing.recommendations(visible(enabled))
        let search = BBCommunityListing.matching(visible(enabled), query: "refile")
        precondition(picks.count == 2 && search.count == 1 && picks[1].id == search[0].id)
        for row in [picks[1], search[0]] {
            precondition(row.entry.name == "Refile" && row.sourceLine == "Tienda épica · Autor de prueba")
            precondition(row.summary == "Organiza tus archivos." && row.designApp?.icon == .book)
            precondition(row.downloadPage?.absoluteString == page && row.downloadPage != source)
            precondition(row.downloadPage?.absoluteString != draft.creatorLinks?.first?.address)
        }
        // Same app ID, different subscription. Never look up the URL globally by app ID.
        draft.apps[1].pageURL = "https://other.example.org/refile"
        let other = try BBSubscription(source: nil, data: draft.export())
        let second = BBCommunityListing.matching([other], query: "Refile")[0]
        precondition(second.id != search[0].id && second.downloadPage != search[0].downloadPage)
        let duplicateNameResults = BBCommunityListing.matching([store, other], query: "Refile")
        precondition(duplicateNameResults.count == 2 && Set(duplicateNameResults.map(\.id)).count == 2)
        precondition(Set(duplicateNameResults.compactMap { $0.downloadPage?.host }).count == 2)
        let legacy = Data(#"{"schemaVersion":1,"id":"legacy","name":"Local","author":"Fixture","apps":[{"id":"app","name":"Refile","version":"1","description":"Demo","pageURL":"https://example.org/refile"}]}"#.utf8)
        let local = try BBSubscription(source: nil, data: legacy)
        let row = BBCommunityListing.recommendations([local])[0]
        precondition(row.designApp == nil && row.downloadPage?.absoluteString == "https://example.org/refile")
        var json = try JSONSerialization.jsonObject(with: legacy) as! [String: Any]
        var app = (json["apps"] as! [[String: Any]])[0]
        for address in ["https://example.org/sample.exe", "https://example.org/file#part",
                        "https://example.org:9443/download?item=2", source.absoluteString] {
            app["pageURL"] = address
            json["apps"] = [app]
            let accepted = try BBSubscription(source: source, data: JSONSerialization.data(withJSONObject: json))
            precondition(accepted.catalog.apps[0].page.absoluteString == address)
        }
        for invalid in [nil, "", "http://example.org/refile", "https://", "file:///tmp/demo"] as [String?] {
            app["pageURL"] = invalid
            json["apps"] = [app]
            let bad = try JSONSerialization.data(withJSONObject: json)
            precondition((try? BBSubscription(source: source, data: bad)) == nil)
        }
        print("PASS: Refile from Home and Stores, source and summary, own page, missing/invalid URLs, catalog off")
    }

    static func storeConsentAndROMFixtures() throws {
        let suite = "bb-stores-fixture-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let consent = BBExternalStoreConsent.currentVersion
        precondition(!BBExternalStoreConsent.accepted(defaults.integer(forKey: BBExternalStoreConsent.key)))
        defaults.set(true, forKey: BBStoreVisibility.accretionHomeKey)
        precondition(!BBExternalStoreConsent.permits(defaults.bool(forKey: BBStoreVisibility.accretionHomeKey), version: 0))
        precondition(!BBExternalStoreConsent.permits(true, version: consent + 1))
        precondition(!BBExternalStoreConsent.permits(false, version: consent))
        BBExternalStoreConsent.finishWizard(bloom: false, accretion: false, acknowledged: true,
                                             preview: true, defaults: defaults)
        precondition(defaults.bool(forKey: BBStoreVisibility.accretionHomeKey))
        precondition(defaults.object(forKey: BBStoreVisibility.bloomKey) == nil)
        precondition(defaults.object(forKey: BBExternalStoreConsent.key) == nil)
        BBExternalStoreConsent.finishWizard(bloom: true, accretion: true, acknowledged: true,
                                             preview: false, defaults: defaults)
        let reopened = UserDefaults(suiteName: suite)!
        precondition(reopened.bool(forKey: BBStoreVisibility.bloomKey))
        precondition(BBExternalStoreConsent.permits(reopened.bool(forKey: BBStoreVisibility.accretionHomeKey),
                                                    version: reopened.integer(forKey: BBExternalStoreConsent.key)))
        reopened.removePersistentDomain(forName: suite)
        BBExternalStoreConsent.finishWizard(bloom: true, accretion: false, acknowledged: false,
                                             preview: false, defaults: reopened)
        precondition(reopened.bool(forKey: BBStoreVisibility.bloomKey) && !reopened.bool(forKey: BBStoreVisibility.accretionHomeKey))
        precondition(!BBExternalStoreConsent.accepted(reopened.integer(forKey: BBExternalStoreConsent.key)))

        var draft = BBStoreDraft()
        draft.name = "Example ROM catalog"
        draft.author = "Creator"
        draft.description = "Synthetic fixture"
        draft.categories = [.init(id: "local-nes", name: "NES")]
        draft.useROMTemplate()
        let seed = draft.categories
        draft.useROMTemplate()
        precondition(draft.categories == seed && seed.contains { $0.name == "NSW" } && seed.contains { $0.name == "SNES" })
        let nes = seed.first { $0.id == "local-nes" }!
        let nsw = seed.first { $0.name == "NSW" }!
        draft.apps = [.init(id: "homebrew-one", name: "Fixture 1", description: "Homebrew fixture",
                            pageURL: "https://example.org/demo-one", category: nes.id, icon: .game),
                      .init(id: "homebrew-two", name: "Fixture 2", description: "Homebrew fixture",
                            pageURL: "https://example.org/demo-two", category: nsw.id, icon: .game)]
        draft.apps[0].romURL = "https://example.org/demo-one.nes"
        let json = try draft.export()
        let subscribed = try BBSubscription(source: nil, data: json)
        precondition(subscribed.catalog.isROMStore && subscribed.catalog.editableCopy == draft)
        precondition(subscribed.catalog.entries(in: nes).map(\.id) == ["homebrew-one"])
        precondition(subscribed.catalog.entries(in: nsw).map(\.id) == ["homebrew-two"])
        precondition(BBCommunityListing.matching([subscribed], query: "Fixture").isEmpty)
        precondition(BBCommunityListing.recommendations([subscribed]).isEmpty)
        let ds = seed.first { $0.name == "Nintendo DS" }!
        precondition(BBRomFile.folder(ds) == "NDS")
        precondition(BBRomFile.link("https://example.org/fixture.nds", console: ds)?.lastPathComponent == "fixture.nds")
        precondition(BBRomFile.link("https://example.org/fixture.zip", console: ds) != nil)
        for rejected in ["https://example.org/fixture.ipa", "https://example.org/fixture.nes",
                         "https://example.org/%2e%2e/fixture.nds", "https://example.org/unsafe%2fwhatever.nds",
                         "http://example.org/fixture.nds"] {
            precondition(BBRomFile.link(rejected, console: ds) == nil)
        }
        var invalid = draft
        invalid.removeCategory(nes.id)
        precondition((try? invalid.export()) == nil)
        let snes = seed.first { $0.name == "SNES" }!
        let signedROM = "https://downloads.example.org/Test.sfc?token=abc%2B123"
        var reopenedDraft = try JSONDecoder().decode(BBStoreDraft.self, from: JSONEncoder().encode(draft))
        reopenedDraft.description = " Test\nSegunda línea 🧑‍💻 "
        reopenedDraft.apps[0].description = "Test\nInfo de la ROM"
        reopenedDraft.apps[0].category = snes.id
        reopenedDraft.apps[0].pageURL = ""
        reopenedDraft.apps[0].romURL = signedROM
        let imported = try BBCommunityCatalog.decode(reopenedDraft.export())
        precondition(imported.apps[0].page.absoluteString == signedROM)
        precondition(imported.design?.description == "Test\nSegunda línea 🧑‍💻")
        precondition(imported.design?.directROM(reopenedDraft.apps[0], console: snes)?.absoluteString == signedROM)
        precondition(imported.design?.directROM(reopenedDraft.apps[0], console: ds) == nil)
        precondition(reopenedDraft.apps[0].pageURL.isEmpty)
        reopenedDraft.apps[0].romURL = nil
        reopenedDraft.apps[0].pageURL = signedROM
        precondition((try? reopenedDraft.export()) != nil)
        reopenedDraft.apps[0].pageURL = "https://files.example.org/download.php?game=demo"
        precondition((try? reopenedDraft.export()) != nil)
        precondition(reopenedDraft.directROM(reopenedDraft.apps[0], console: snes) == nil)
        let mega = "https://mega.nz/file/Test1234#SyntheticKey_NotARealFile"
        reopenedDraft.apps[0].category = ds.id
        reopenedDraft.apps[0].pageURL = mega
        let megaImported = try BBCommunityCatalog.decode(reopenedDraft.export())
        precondition(megaImported.apps[0].page.absoluteString == mega)
        precondition(megaImported.design?.apps[0].pageURL == mega)
        precondition(megaImported.design?.directROM(reopenedDraft.apps[0], console: ds) == nil)
        precondition(BBPublicFetch.validWebPage(megaImported.apps[0].page))
        precondition(!BBPublicFetch.valid(megaImported.apps[0].page))
        precondition((try? BBCommunityCatalog.link("https://mega.nz/catalog.json#key", feed: true)) == nil)
        reopenedDraft.apps[0].pageURL = ""
        precondition((try? reopenedDraft.export()) == nil)
        reopenedDraft = draft
        reopenedDraft.description = String(repeating: "á", count: 300)
        precondition((try? reopenedDraft.export()) != nil)
        reopenedDraft.description += "a"
        precondition((try? reopenedDraft.export()) == nil)
        reopenedDraft = draft
        reopenedDraft.apps[0].romURL = "http://example.org/not-public.nes"
        precondition((try? reopenedDraft.export()) == nil)
        var root = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        for wrong: Any in ["unknown", NSNull(), true] {
            root["kind"] = wrong
            let bad = try JSONSerialization.data(withJSONObject: root)
            precondition((try? BBCommunityCatalog.decode(bad)) == nil)
        }
        var oldApps = draft
        oldApps.kind = nil
        oldApps.apps[0].version = "1"
        oldApps.apps[1].version = "2"
        let oldData = try oldApps.export()
        let oldRoot = try JSONSerialization.jsonObject(with: oldData) as! [String: Any]
        precondition(oldRoot["kind"] == nil)
        let oldCatalog = try BBCommunityCatalog.decode(oldData)
        precondition(!oldCatalog.isROMStore && oldCatalog.design?.apps[0].romURL == nil)
        print("PASS: persisted consent, upgrade without consent, untouched preview, ROM categories and compatible app JSON")
    }

    static func creatorFixtures(_ temp: URL, legacy: Data) async throws {
        var draft = BBStoreDraft()
        draft.name = "Órbita"
        draft.author = "Eva"
        draft.creatorLinks = [
            .init(kind: .youtube, label: "Mi canal", address: "https://www.youtube.com/@example"),
            .init(kind: .github, label: "Código", address: "https://github.com/octocat"),
            .init(kind: .web, label: "Mi página", address: "https://example.org/"),
        ]
        let draftsURL = temp.appendingPathComponent("Drafts")
        let drafts = BBStoreDraftLibrary(folder: draftsURL)
        var record = BBStoredDraft(content: draft)
        try await drafts.save(record)
        let partial = try await BBStoreDraftLibrary(folder: draftsURL).list()
        precondition(partial == [record] && (try? draft.export()) == nil)
        draft.description = "Selección para iPhone"
        draft.icon = .game
        draft.cover = .stripes
        draft.primary = .teal
        let canvas = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let photo = NSMutableData()
        let destination = CGImageDestinationCreateWithData(photo as CFMutableData, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, canvas.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))
        draft.iconJPEG = photo as Data
        draft.coverJPEG = photo as Data
        let group = BBStoreDraft.Category(name: "Utilidades")
        draft.categories = [group]
        draft.apps = [.init(name: "A", version: "1", description: "Uno", pageURL: "https://example.org/a", category: group.id),
                      .init(name: "B", version: "2", description: "Dos", pageURL: "https://example.org/b.html")]
        draft.apps.swapAt(0, 1)
        draft.apps[0].version = "3"
        draft.apps[0].iconJPEG = photo as Data
        record.content = draft
        try await drafts.save(record)
        let updated = try await drafts.list()
        let exportedAt = Date(timeIntervalSince1970: 1234)
        try await drafts.markExported(record, at: exportedAt)
        try await drafts.save(record) // A subsequent autosave must not lose the receipt.
        let exportedDrafts = try await drafts.list()
        precondition(exportedDrafts.first?.id == record.id && exportedDrafts.first?.exportedAt == exportedAt)

        precondition(updated == [record])
        let data = try draft.export()
        let fileURL = temp.appendingPathComponent(BBStoreDraft.filename)
        try data.write(to: fileURL)
        let local = try BBSubscription(source: nil, data: BBCommunityCatalog.read(fileURL))
        let source = URL(string: "https://example.org/bloombox-store.json")!
        let remote = try BBSubscription(source: source, data: data)
        precondition(local.catalog.design == draft && remote.catalog.design == draft)
        let byName = BBCommunityListing.matching([local], query: "dos")
        precondition(byName.count == 1 && byName[0].entry.name == "B" && byName[0].store.id == local.id)
        let byStore = BBCommunityListing.matching([local, remote], query: "orbita")
        precondition(byStore.count == 4 && Set(byStore.map(\.id)).count == 4)
        precondition(BBCommunityListing.matching([local], query: "missing app").isEmpty)
        let switchedOff = BBStoreVisibility.setting(local.id, enabled: false, in: Data())
        precondition(BBStoreVisibility.paused(switchedOff) == Set([local.id]))
        precondition(BBStoreVisibility.paused(BBStoreVisibility.setting(local.id, enabled: true, in: switchedOff)).isEmpty)
        precondition(BBStoreVisibility.paused(Data()).isEmpty)
        let suggestions = BBCommunityListing.recommendations([local, remote])
        precondition(suggestions.count == 4 && suggestions[0].store.id == local.id && suggestions[1].store.id == remote.id)
        precondition(BBCommunityListing.recommendations([]).isEmpty)

        precondition(local.catalog.apps.map(\.name) == ["B", "A"] && remote.catalog.apps[0].version == "3")
        let cache = BBCommunityCache(folder: temp.appendingPathComponent("Subscriptions"))
        try await cache.save(remote)
        let original = try BBSubscription(source: nil, data: legacy)
        try await cache.save(original)
        var converted = original.catalog.editableCopy
        converted.description = "Legacy copy"
        let convertedCatalog = try BBCommunityCatalog.decode(converted.export())
        precondition(convertedCatalog.id == original.catalog.id && convertedCatalog.apps[0].page == original.catalog.apps[0].page)
        let invalidUpdate = try BBSubscription(id: remote.id, source: source, data: legacy)
        do { try await cache.save(invalidUpdate); preconditionFailure() } catch BBPublicFetch.Failure.origin {}
        let restored = await cache.list()
        precondition(restored.count == 2 && restored.contains { $0.catalog.design == draft })
        let newlySaved = restored.first { $0.id == remote.id }!
        precondition(!BBStoreVisibility.onHome(newlySaved, overrides: [:], legacyPaused: []))
        let override = BBStoreVisibility.settingHome(newlySaved.id, enabled: true, in: Data())
        precondition(BBStoreVisibility.onHome(newlySaved, overrides: BBStoreVisibility.overrides(override), legacyPaused: []))
        precondition(BBCommunityListing.matching([newlySaved], query: "orbita").count == 2)

        struct OldSubscription: Encodable { let data: Data; let saved: Date }
        let oldFolder = temp.appendingPathComponent("LegacyHomeVisibility")
        try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
        let oldID = UUID()
        try PropertyListEncoder().encode(OldSubscription(data: data, saved: Date()))
            .write(to: oldFolder.appendingPathComponent(oldID.uuidString + ".plist"))
        let oldCache = BBCommunityCache(folder: oldFolder)
        let oldItems = await oldCache.list()
        let oldItem = oldItems.first!
        precondition(oldItem.id == oldID && BBStoreVisibility.onHome(oldItem, overrides: [:], legacyPaused: []))
        precondition(!BBStoreVisibility.onHome(oldItem, overrides: [:], legacyPaused: [oldID]))
        try await oldCache.save(oldItem)
        let refreshed = await oldCache.list()
        precondition(refreshed.first?.defaultVisibleOnHome == true)

        precondition(restored.contains { $0.catalog.design == nil && $0.data == legacy })
        typealias Object = [String: Any]
        let root = try JSONSerialization.jsonObject(with: data) as! Object
        func reject(_ mutate: (inout Object) -> Void) throws {
            var bad = root
            mutate(&bad)
            let bytes = try JSONSerialization.data(withJSONObject: bad)
            precondition((try? BBCommunityCatalog.decode(bytes)) == nil)
        }
        for flag in ["verified", "sourceVerified", "trust", "downloadURL", "script"] {
            try reject { $0[flag] = true }
            try reject { object in
                var rows = object["apps"] as! [Object]
                rows[0][flag] = true
                object["apps"] = rows
            }
        }
        for version: Any in [true, 0, 2.1, "2", 99] as [Any] { try reject { $0["schemaVersion"] = version } }
        try reject { $0["name"] = " " }
        try reject { $0["name"] = String(repeating: "é", count: 101) }
        try reject { $0["name"] = NSNull() }
        precondition((try? BBCommunityCatalog.decode(Data("{".utf8))) == nil)
        precondition((try? BBCommunityCatalog.decode(Data([0xff, 0xab]))) == nil)
        try reject { $0["author"] = "\u{202E}Hello" }
        try reject { $0["description"] = "<script>" }
        try reject { $0["icon"] = "../image" }
        try reject { $0["cover"] = "https://example.org/file" }
        try reject { $0["primary"] = "transparent" }
        try reject { $0["iconJPEG"] = Data("not an image".utf8).base64EncodedString() }
        try reject { $0["coverJPEG"] = Data(count: 65537).base64EncodedString() }
        try reject { root in
            var apps = root["apps"] as! [[String: Any]]
            apps[0]["iconJPEG"] = Data("not an app icon".utf8).base64EncodedString()
            root["apps"] = apps
        }
        try reject { root in
            var apps = root["apps"] as! [[String: Any]]
            apps[0]["iconJPEG"] = 42
            root["apps"] = apps
        }
        try reject { $0["creatorLinks"] = [["kind": "youtube", "label": "Canal", "address": "https://example.org/"]] }
        try reject { $0["creatorLinks"] = [["kind": "web", "label": "Página", "address": "http://example.org/"]] }
        var withDownloadLink = root
        withDownloadLink["creatorLinks"] = [["kind": "web", "label": "Página",
                                             "address": "https://example.org/installer.ipa?source=store"]]
        let withDownloadData = try JSONSerialization.data(withJSONObject: withDownloadLink)
        let linkCatalog = try BBCommunityCatalog.decode(withDownloadData)
        precondition(linkCatalog.design?.creatorLinks?.first?.address == "https://example.org/installer.ipa?source=store")
        try reject { $0["creatorLinks"] = [["kind": "web", "label": "Página", "address": "https://example.org/", "verified": true]] }
        var withoutPhotos = draft
        withoutPhotos.creatorLinks = nil
        withoutPhotos.apps[0].iconJPEG = nil
        let legacyV2 = try BBCommunityCatalog.decode(withoutPhotos.export())
        precondition(legacyV2.design == withoutPhotos)

        try reject { $0["categories"] = [] }
        try reject { $0["categories"] = [["id":group.id, "name":"Tools", "verified":"yes"]] }
        try reject { $0["apps"] = [] }
        try reject { $0["apps"] = Array(repeating: (root["apps"] as! [Object])[0], count: 2) }
        try reject { $0["apps"] = Array(repeating: (root["apps"] as! [Object])[0], count: 101) }
        for path in ["file:///tmp/demo", "javascript:demo", "http://example.org", "https://", ""] {
            var invalid = draft
            invalid.apps[0].pageURL = path
            precondition((try? invalid.export()) == nil)
            try reject { object in
                var rows = object["apps"] as! [Object]
                rows[0]["pageURL"] = path
                object["apps"] = rows
            }
        }
        draft.removeCategory(group.id)
        draft.apps.removeFirst()
        precondition(draft.apps[0].category.isEmpty && (try? draft.export()) != nil)
        try await drafts.remove(record.id)
        let empty = try await drafts.list()
        precondition(empty.isEmpty)
        print("PASS: create, autosave incomplete, reopen, edit, export, reimport, v1/v2 coexistence and invalid inputs")
    }
}

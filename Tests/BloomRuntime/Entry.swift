import Foundation

@main struct Entry {
    static func main() async throws {
        let mode = CommandLine.arguments[1]
        let output = URL(fileURLWithPath: CommandLine.arguments[2])
        let expected: BREngine = mode == "stub" ? .fixture : .python313
        precondition(BREngine.linked == expected)

        if mode == "missing" || mode == "broken" {
            do {
                _ = try await BRCatalog.load()
                fatalError("A broken package must not fall back silently")
            } catch BRCatalog.Failure.runtime {
                print("PASS \(mode) bundled package, no fallback")
                return
            }
        }
        testCapabilities()
        let expectedCards = try BRCatalog.decode(BRCatalog.fixture)
        var session = BRSession()
        session.start()
        let ticket = session.generation
        let catalog = try await BRCatalog.load()
        if mode == "python" {
            precondition(catalog.items.count == 6 && Array(catalog.items.suffix(3)) == expectedCards.items)
            precondition(catalog.items.prefix(3).map(\.title) == ["Madeira", "LinuxRunner", "Stremio"])
            precondition(catalog.runtime?.hasPrefix("3.13.") == true && catalog.reading == 1)
            let again = try await BRCatalog.load()
            precondition(again.items == catalog.items && again.reading == 2)
        } else {
            precondition(catalog == expectedCards && catalog.items.count == 3)
        }
        session.receive(.success(catalog), generation: ticket)
        precondition(session.phase == .visible(catalog, .catalog))
        let html = BRPage.html(catalog, route: .catalog)
        try html.write(to: output.appendingPathComponent("catalog.html"), atomically: true, encoding: .utf8)
        precondition(!html.contains("http:") && !html.contains("https:") && !html.contains("<script"))
        var nav = BRNavigation()
        func decide(_ url: String, _ tap: Bool = true, main: Bool = true, fromMain: Bool = true) -> BRNavigation.Decision {
            nav.decide(address: url, main: main, fromMain: fromMain, other: !tap, tapped: tap)
        }
        precondition(decide("bloomruntime://card/orbit") == .deny)
        precondition(decide("about:blank", false) == .document)
        precondition(decide("about:blank", false) == .deny)
        let target = BRRoute.detail(.orbit).address
        precondition(decide(target, false) == .deny)
        precondition(decide(target, main: false) == .deny)
        precondition(decide(target, fromMain: false) == .deny)
        for link in ["https://example.invalid", "file:///tmp/test", "javascript:void(0)",
                     "bloomruntime://card/unknown", target + "?x=y", target + "#test",
                     "bloomruntime://card/%6Frbit", "bloomruntime://catalog/"] {
            precondition(decide(link) == .deny)
            session.follow(link, generation: ticket, from: .catalog)
            precondition(session.phase == .visible(catalog, .catalog))
        }
        for item in catalog.items {
            let route = BRRoute.detail(item.id)
            precondition(html.contains("href=\"\(route.address)\""))
            guard case .tap(let address) = decide(route.address) else { fatalError() }
            session.follow(address, generation: ticket, from: .catalog)
            precondition(session.phase == .visible(catalog, route))
            let detail = BRPage.html(catalog, route: route)
            precondition(detail.contains(item.summary) && detail.contains(BRRoute.catalog.address))
            try detail.write(to: output.appendingPathComponent(item.id.rawValue + ".html"), atomically: true, encoding: .utf8)
            session.webFailed(generation: ticket, route: .catalog)
            precondition(session.phase == .visible(catalog, route))
            session.follow(BRRoute.catalog.address, generation: ticket, from: route)
            precondition(session.phase == .visible(catalog, .catalog))
        }
        session.webFailed(generation: ticket, route: .catalog)
        precondition(session.phase == .failed(.web))
        session.start()
        let old = session.generation
        session.stop()
        session.receive(.success(catalog), generation: old)
        precondition(session.phase == .paused)
        session.start()
        session.receive(.success(catalog), generation: old)
        precondition(session.phase == .loading)
        session.receive(.failure(.invalid), generation: session.generation)
        precondition(session.phase == .failed(.invalid))
        session.start()
        session.receive(.success(catalog), generation: session.generation)
        session.follow(target, generation: old, from: .catalog)
        precondition(session.phase == .visible(catalog, .catalog))

        let original = String(decoding: BRCatalog.fixture, as: UTF8.self)
        for bad in ["", "{}", "[]", String(repeating: " ", count: 8193),
                    original.replacingOccurrences(of: "\"schema\":\"1\"", with: "\"schema\":2"),
                    original.replacingOccurrences(of: "\"garden\"", with: "\"orbit\""),
                    original.replacingOccurrences(of: "garden", with: "other"),
                    original.replacingOccurrences(of: "\"title\":", with: "\"extra\":1,\"title\":"),
                    original.replacingOccurrences(of: "1.2", with: "1.next"),
                    original.replacingOccurrences(of: "Creatividad", with: String(repeating: "a", count: 49)),
                    original.replacingOccurrences(of: "Creatividad", with: "a\\u0000b")] {
            do {
                _ = try BRCatalog.decode(Data(bad.utf8))
                fatalError("Invalid catalogue accepted")
            } catch BRCatalog.Failure.invalid {}
        }
        let escaped = try BRCatalog.decode(Data(original.replacingOccurrences(of: "Creatividad", with: "<strong>A & B</strong>").utf8))
        let page = BRPage.html(escaped, route: .catalog)
        precondition(page.contains("&lt;strong&gt;A &amp; B&lt;/strong&gt;"))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await BRCatalog.load()
        }
        do { _ = try await cancelled.value; fatalError() } catch is CancellationError {}
        var byte: UInt8 = 87
        precondition(BRPythonCatalog(&byte, 1) == -1 && byte == 87)
        try await withThrowingTaskGroup(of: BRCatalog.self) { group in
            for _ in 0..<12 { group.addTask { try await BRCatalog.load() } }
            for try await result in group { precondition(result.items == catalog.items && result.runtime == catalog.runtime) }
        }
        print("PASS \(mode) · entry, presentation, routes, validation, cancellation, retry and isolation")
    }
}

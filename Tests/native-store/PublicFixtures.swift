import Foundation

@main enum PublicFixtures {
    static func main() async throws {
        let sample = Data(#"{"schemaVersion":1,"id":"sample","name":"Sample","author":"Fixture","apps":[{"id":"item","name":"Sample app","description":"Demo","version":"1","pageURL":"https://example.org/sample"}]}"#.utf8)
        let file = try BBSubscription(source: nil, data: sample)
        let source = URL(string: "https://example.org/catalog.json")!
        let online = try BBSubscription(source: source, data: sample)
        precondition(file.catalog.apps.count == 1 && online.catalog.name == file.catalog.name)
        precondition((try? BBCommunityCatalog.decode(Data(count: 262145))) == nil)
        precondition((try? BBCommunityCatalog.link("https://example.org/sample.ipa", feed: false)) == nil)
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
        print("PASS: synthetic Community JSON, local and HTTPS schema parity, offline cache and removal")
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
}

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
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
        let report = try BBPackageInspection.inspect(fixture, final: origin, bundle: "org.example.bloom", digest: nil)
        precondition(report.contains("org.example.bloom") && report.contains("SHA-256"))
        precondition((try? BBPackageInspection.inspect(fixture, final: origin, bundle: "org.example.other", digest: nil)) == nil)
        print("PASS: public transport framing and limits, read-only synthetic guest IPA review")
    }
}

import Foundation

enum BBDownloadChoice {
    static func completed(start: CGFloat, translation: CGFloat, width: CGFloat) -> Bool {
        width >= 160 && start >= 0 && start <= 54 && translation >= width - 52
    }

    // Deliberately a link reader, not a browser engine. Only explicit,
    // quoted static anchors can become choices. Never load a subresource.
    static func links(_ bytes: Data, base: URL) throws -> [URL] {
        guard bytes.count <= 1024 * 1024, BBPublicFetch.valid(base),
              var html = String(data: bytes, encoding: .utf8) else { throw BBPublicFetch.Failure.format }
        let inert = try NSRegularExpression(pattern: #"(?is)<!--.*?(?:-->|\z)|<(script|style|template|noscript|iframe|textarea)\b[^>]*>.*?(?:</\1\s*>|\z)"#)
        html = inert.stringByReplacingMatches(in: html, range: NSRange(html.startIndex..., in: html), withTemplate: " ")
        let anchor = try NSRegularExpression(pattern: #"(?i)<a\s+([^<>]{1,4096})>"#)
        let href = try NSRegularExpression(pattern: #"(?i)(?:^|\s)href\s*=\s*["']([^"']{1,2048})["']"#)
        var links = [URL]()
        var seen = Set<String>()
        for match in anchor.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(512) {
            try Task.checkCancellation()
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let attrs = String(html[range])
            let lower = attrs.lowercased()
            guard !lower.contains("target"), !lower.contains("onclick"), !lower.contains("hidden"),
                  !lower.contains("javascript:"), !lower.contains("data-href") else { continue }
            let values = href.matches(in: attrs, range: NSRange(attrs.startIndex..., in: attrs))
            guard values.count == 1, let field = Range(values[0].range(at: 1), in: attrs) else { continue }
            let raw = String(attrs[field]).replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: raw, relativeTo: base)?.absoluteURL,
                  BBPublicFetch.valid(url), url.host?.lowercased() == base.host?.lowercased(),
                  url.pathExtension.lowercased() == "ipa", seen.insert(url.absoluteString).inserted else { continue }
            links.append(url)
            if links.count == 20 { break }
        }
        return links
    }
}

import Foundation

/// Read-only diagnostics for libretro/RetroArch@085f445006df450f6e941209b8ef436613673707.
/// This interface cannot promise an unambiguous or complete library. Deliberately
/// do not construct a game URL or expose paths from a callback.
enum BloomBoxRetroArchLibrary {
    static let guestBundleID = "com.libretro.retroarchios11"
    static let guestScheme = "retroarch"
    static let requestKey = "BloomBoxRetroArchLibraryRequestV1"
    static let maxURLBytes = 96 * 1024
    static let maxEntries = 512
    static let requestLifetime: TimeInterval = 60

    struct Scope: Codable, Equatable {
        let profileID: String
        let guestKey: String
        let container: String
        let installedAt: Date?
        let version: String
    }

    struct Pending: Codable {
        let scope: Scope
        let callbackScheme: String
        let startedAt: Date

        func accepts(scope: Scope, scheme: String, now: Date) -> Bool {
            let age = now.timeIntervalSince(startedAt)
            return self.scope == scope && callbackScheme == scheme &&
                age >= 0 && age <= BloomBoxRetroArchLibrary.requestLifetime
        }
    }

    struct Entry: Decodable, Identifiable {
        let titleId: String
        let titleName: String
        let filename: String
        let gameId: String
        let system: String?
        let coreName: String?

        var id: String { gameId }
        var possibleEasyRPG: Bool {
            let core = coreName?.lowercased() ?? ""
            return core.contains("easyrpg") || filename.caseInsensitiveCompare("RPG_RT.ldb") == .orderedSame
        }
    }

    struct Report {
        struct Row: Identifiable {
            let entry: Entry
            let observedMatches: Int
            var id: String { entry.id }
        }
        let rows: [Row]
        var repeatedRowCount: Int { rows.filter { $0.observedMatches > 1 }.count }
    }

    static func callbackMatches(_ url: URL, appScheme: String?) -> Bool {
        guard let appScheme, allowedCallbackScheme(appScheme) else { return false }
        return url.scheme?.lowercased() == appScheme && url.host?.lowercased() == guestScheme
    }

    struct Delivery {
        enum Transport: String { case direct, wrapped = "open-url" }
        let url: URL
        let transport: Transport
    }

    /// Recognize only this reply, never dispatch an arbitrary wrapped URL.
    /// Accept at most one wrapper, addressed to this installation's scheme.
    static func delivery(_ url: URL, appScheme: String?) -> Delivery? {
        guard let appScheme, allowedCallbackScheme(appScheme) else { return nil }
        if callbackMatches(url, appScheme: appScheme) {
            return .init(url: url, transport: .direct)
        }

        let maxWrappedBytes = 4 * ((maxURLBytes + 2) / 3) + 256
        guard url.scheme?.lowercased() == appScheme, url.host?.lowercased() == "open-url",
              url.absoluteString.utf8.count <= maxWrappedBytes,
              let outer = URLComponents(url: url, resolvingAgainstBaseURL: false),
              outer.user == nil, outer.password == nil, outer.port == nil, outer.fragment == nil,
              outer.percentEncodedPath.isEmpty || outer.percentEncodedPath == "/",
              let items = outer.queryItems, items.count == 1,
              items[0].name == "url", let encoded = items[0].value,
              let bytes = Data(base64Encoded: encoded), bytes.count <= maxURLBytes,
              bytes.base64EncodedString() == encoded,
              let raw = String(data: bytes, encoding: .utf8), let inner = URL(string: raw),
              callbackMatches(inner, appScheme: appScheme) else { return nil }
        return .init(url: inner, transport: .wrapped)
    }

    /// Only call with fixed status codes; URLs and decoded data stay out of logs.
    static func trace(_ event: String, transport: Delivery.Transport) {
        NSLog("[BloomBox RetroArch] %@ %@", transport.rawValue, event)
    }

    static func libraryRequest(callbackScheme: String) -> URL? {
        guard allowedCallbackScheme(callbackScheme) else { return nil }
        var components = URLComponents()
        components.scheme = guestScheme
        components.host = "library"
        components.queryItems = [URLQueryItem(name: "scheme", value: callbackScheme)]
        return components.url
    }

    static func decode(_ url: URL, appScheme: String) -> Report? {
        guard callbackMatches(url, appScheme: appScheme), url.absoluteString.utf8.count <= maxURLBytes,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil, components.port == nil,
              components.fragment == nil,
              components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/",
              let query = components.percentEncodedQuery, query.hasPrefix("games=") else { return nil }
        let encoded = String(query.dropFirst("games=".count))
        guard !encoded.isEmpty, encoded.utf8.allSatisfy(isBase64URL) else { return nil }
        var base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              data.base64EncodedString() == base64,
              let entries = try? JSONDecoder().decode([Entry].self, from: data),
              entries.count <= maxEntries else { return nil }

        var ids = Set<String>()
        var counts: [String: Int] = [:]
        for entry in entries {
            guard validText(entry.gameId, max: 400), ids.insert(entry.gameId).inserted,
                  let separator = entry.gameId.lastIndex(of: ":"), separator != entry.gameId.startIndex,
                  let index = Int(entry.gameId[entry.gameId.index(after: separator)...]), index >= 0,
                  validText(entry.titleName, max: 512),
                  validText(entry.filename, max: 255),
                  entry.filename != ".", entry.filename != "..",
                  !entry.filename.contains("/"), !entry.filename.contains("\\"),
                  entry.titleId.utf8.elementsEqual(entry.filename.utf8),
                  entry.system.map({ validText($0, max: 255) }) ?? true,
                  entry.coreName.map({ validText($0, max: 255) }) ?? true else { return nil }
            counts[collisionKey(entry.filename), default: 0] += 1
        }
        return Report(rows: entries.map { .init(entry: $0, observedMatches: counts[collisionKey($0.filename), default: 0]) })
    }

    private static func allowedCallbackScheme(_ scheme: String) -> Bool {
        ["bloombox", "livecontainer", "livecontainer2"].contains(scheme)
    }

    private static func isBase64URL(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte) ||
            (48...57).contains(byte) || byte == 45 || byte == 95
    }

    private static func collisionKey(_ name: String) -> String {
        // Conservative reporting: also count equivalent names irrespective
        // of case or Unicode normalization. Never use this to resolve a game.
        name.precomposedStringWithCanonicalMapping
            .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func validText(_ value: String, max: Int) -> Bool {
        value.utf8.count <= max && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !value.unicodeScalars.contains {
                CharacterSet.controlCharacters.contains($0) ||
                    $0.properties.generalCategory == .format ||
                    $0.properties.generalCategory == .lineSeparator ||
                    $0.properties.generalCategory == .paragraphSeparator
            }
    }
}

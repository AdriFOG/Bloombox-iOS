import Foundation

/// The MeloNX URL interface exchanges metadata, never file paths or ROM bytes.
enum BloomBoxMeloNXLibrary {
    static let maxURLBytes = 4 * 1024 * 1024
    static let maxGames = 300
    enum Provider: String, Codable, CaseIterable {
        case nx = "melonx"
        case cafe = "melocafe"

        var name: String { self == .nx ? "MeloNX" : "MeloCafe" }
        var bundleID: String { "com.stossy11." + rawValue }
    }
    static let requestKey = "BloomBoxMeloNXCatalogRequestV1"

    struct Scope: Codable, Equatable {
        let profileID: String
        let guestKey: String
        let container: String
    }

    struct Pending: Codable {
        let scope: Scope
        let startedAt: Date
        var provider: Provider? = nil
        var source: Provider { provider ?? .nx }

        func isCurrent(profileID: String, now: Date) -> Bool {
            let age = now.timeIntervalSince(startedAt)
            return profileID == scope.profileID && age >= 0 && age <= 150
        }
    }

    struct Game: Codable, Equatable, Identifiable {
        let titleId: String
        let titleName: String
        var provider: Provider? = nil

        var source: Provider { provider ?? .nx }
        var id: String { source.rawValue + "/" + titleId.lowercased() }
    }

    struct Snapshot: Codable {
        let scope: Scope
        let games: [Game]
    }

    static func acceptsCallback(_ url: URL, appScheme: String?) -> Bool {
        guard let appScheme, !appScheme.isEmpty else { return false }
        return url.scheme == appScheme && callbackProvider(url) != nil
    }

    static func callbackProvider(_ url: URL) -> Provider? {
        url.host.flatMap(Provider.init(rawValue:))
    }

    static func catalogRequest(callbackScheme: String, provider: Provider = .nx) -> URL? {
        guard callbackScheme == "bloombox" || callbackScheme == "livecontainer" ||
              callbackScheme == "livecontainer2" else { return nil }
        return link(provider: provider, host: "gameInfo", field: "scheme", value: callbackScheme)
    }

    static func gameLink(_ game: Game) -> URL? {
        guard validTitleID(game.titleId, provider: game.source) else { return nil }
        return link(provider: game.source, host: "game", field: "id", value: game.titleId)
    }

    static func decodeCatalog(_ url: URL, appScheme: String, provider: Provider = .nx) -> [Game]? {
        guard acceptsCallback(url, appScheme: appScheme), callbackProvider(url) == provider,
              url.absoluteString.utf8.count <= maxURLBytes,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.path.isEmpty || components.path == "/",
              components.user == nil, components.password == nil, components.fragment == nil, components.port == nil,
              let fields = components.queryItems, fields.count == 1, let field = fields.first,
              field.name == "games", let encoded = field.value, !encoded.isEmpty,
              encoded.utf8.allSatisfy({
                  (65...90).contains($0) || (97...122).contains($0) ||
                  (48...57).contains($0) || $0 == 45 || $0 == 95
              }) else { return nil }
        var base64 = encoded.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: base64) else { return nil }
        let decoded: [Game]
        switch provider {
        case .nx:
            guard let response = try? JSONDecoder().decode([NXEntry].self, from: data),
                  response.count <= maxGames else { return nil }
            decoded = response.map { Game(titleId: $0.titleId, titleName: $0.titleName) }
        case .cafe:
            // Decode UInt64 directly, not via Double or string conversion of an
            // untyped JSON number. Ignore MeloCafe's path, icon and bundleId.
            guard let response = try? JSONDecoder().decode([CafeEntry].self, from: data),
                  response.count <= maxGames else { return nil }
            decoded = response.map { Game(titleId: String($0.id), titleName: $0.title, provider: .cafe) }
        }
        var seen = Set<String>()
        return decoded.compactMap { game in
            guard validTitleID(game.titleId, provider: provider) else { return nil }
            let title = game.titleName.unicodeScalars.prefix(160).filter {
                !CharacterSet.controlCharacters.contains($0) &&
                $0.properties.generalCategory != .format
            }.map { String($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, seen.insert(game.id).inserted else { return nil }
            return Game(titleId: game.titleId, titleName: title, provider: game.provider)
        }
    }

    private struct NXEntry: Decodable {
        let titleId: String
        let titleName: String
    }

    private struct CafeEntry: Decodable {
        let id: UInt64
        let title: String
    }

    static func snapshots(_ data: Data) -> [String: Snapshot] {
        (try? JSONDecoder().decode([String: Snapshot].self, from: data)) ?? [:]
    }

    static func saving(_ catalog: Snapshot, into data: Data) -> Data? {
        var all = snapshots(data)
        all[catalog.scope.profileID] = catalog
        return try? JSONEncoder().encode(all)
    }

    private static func validTitleID(_ id: String, provider: Provider) -> Bool {
        if provider == .cafe {
            guard !id.isEmpty, id.utf8.count <= 20, id.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = UInt64(id) else { return false }
            return value != 0 && String(value) == id
        }
        return id.utf8.count == 16 && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    private static func link(provider: Provider, host: String, field: String, value: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = provider.rawValue
        parts.host = host
        parts.queryItems = [URLQueryItem(name: field, value: value)]
        return parts.url
    }
}

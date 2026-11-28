import Foundation

enum BloomBoxUpdateChannel: String, CaseIterable, Identifiable {
    case stable, beta, nightly
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct BloomBoxUpdateRelease: Identifiable, Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: URL
        let digest: String?
        let size: Int64
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let published_at: Date?
    let target_commitish: String?
    let body: String?
    let assets: [Asset]
    var id: String { tag_name }
    var channel: BloomBoxUpdateChannel? {
        if tag_name.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil && !prerelease { return .stable }
        if tag_name.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[0-9]+$"#, options: .regularExpression) != nil && prerelease { return .beta }
        if tag_name.range(of: #"^nightly-[0-9]+-[0-9a-f]{7,40}$"#, options: .regularExpression) != nil && prerelease { return .nightly }
        return nil
    }
    var officialAsset: Asset? {
        guard !draft, channel != nil, published_at != nil else { return nil }
        let matches = assets.filter { $0.name == BloomBoxRAMRelease.assetName }
        guard matches.count == 1, let asset = matches.first,
              asset.size > 0, asset.size < 1024 * 1024 * 1024,
              let digest = asset.digest, digest.range(of: #"^sha256:[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil,
              let parts = URLComponents(url: asset.browser_download_url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "github.com", parts.port == nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath == "/AdriFOG/Bloombox-iOS/releases/download/\(tag_name)/\(asset.name)" else { return nil }
        return asset
    }
    var versionParts: [Int] {
        tag_name.dropFirst().split(whereSeparator: { $0 == "." || $0 == "-" }).map { Int($0) ?? 0 }
    }
    static func newer(_ a: Self, _ b: Self) -> Bool {
        if a.channel != .nightly && b.channel != .nightly && a.versionParts != b.versionParts {
            return b.versionParts.lexicographicallyPrecedes(a.versionParts)
        }
        return (a.published_at ?? .distantPast) > (b.published_at ?? .distantPast)
    }
}


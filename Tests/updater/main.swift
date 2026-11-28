import Foundation

func release(_ tag: String, _ pre: Bool, host: String = "github.com", digest: String? = "sha256:" + String(repeating: "a", count: 64), draft: Bool = false, count: Int = 1) -> BloomBoxUpdateRelease {
    let asset = BloomBoxUpdateRelease.Asset(name: BloomBoxRAMRelease.assetName,
        browser_download_url: URL(string: "https://\(host)/AdriFOG/Bloombox-iOS/releases/download/\(tag)/\(BloomBoxRAMRelease.assetName)")!,
        digest: digest, size: 123)
    return BloomBoxUpdateRelease(tag_name: tag, draft: draft, prerelease: pre, published_at: Date(), target_commitish: nil, body: nil, assets: Array(repeating: asset, count: count))
}
precondition(release("v4.0.0", false).channel == .stable)
precondition(release("v4.0.0-beta.3", true).channel == .beta)
precondition(release("nightly-123-abcdef123456", true).channel == .nightly)
precondition(release("v4.0.0-beta.3", false).officialAsset == nil)
precondition(release("v3.4.0-installer-pairing.4", true).officialAsset == nil)
precondition(release("v4.0.0", false, host: "example.com").officialAsset == nil)
precondition(release("v4.0.0", false, digest: nil).officialAsset == nil)
precondition(release("v4.0.0", false, draft: true).officialAsset == nil)
precondition(release("v4.0.0", false, count: 2).officialAsset == nil)
precondition(release("v4.0.0", false).officialAsset != nil)
precondition(BloomBoxUpdateRelease.newer(release("v4.0.0-beta.10", true), release("v4.0.0-beta.9", true)))
precondition(BloomBoxUpdateRelease.newer(release("v4.10.0", false), release("v4.9.0", false)))
print("PASS: BloomBox update release channels, strict official asset validation and semantic sorting")

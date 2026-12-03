import Foundation

func release(_ tag: String, _ pre: Bool, host: String = "github.com", digest: String? = "sha256:" + String(repeating: "a", count: 64), draft: Bool = false, count: Int = 1, date: Date = Date(), commit: String? = nil) -> BloomBoxUpdateRelease {
    let asset = BloomBoxUpdateRelease.Asset(name: BloomBoxRAMRelease.assetName,
        browser_download_url: URL(string: "https://\(host)/AdriFOG/Bloombox-iOS/releases/download/\(tag)/\(BloomBoxRAMRelease.assetName)")!,
        digest: digest, size: 123)
    return BloomBoxUpdateRelease(tag_name: tag, draft: draft, prerelease: pre, published_at: date, target_commitish: commit, body: nil, assets: Array(repeating: asset, count: count))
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

let built = Date(timeIntervalSince1970: 1000)
let later = Date(timeIntervalSince1970: 2000)
let stable = release("v4.0.0", false, date: later, commit: "same")
let beta = release("v4.0.0-beta.4", true, date: later)
let nightly = release("nightly-123-abcdef123456", true, date: later)
let oldStable = release("v3.6.0", false, date: later)
let catalog = [nightly, oldStable, beta, stable]
func announced(_ beta: Bool, _ nightly: Bool, skip: String = "", catalog: [BloomBoxUpdateRelease] = catalog) -> [String] {
    BloomBoxUpdatePolicy.announcements(releases: catalog, installedTag: "v4.0.0-beta.3",
        installedCommit: "same", installedDate: built, skippedTag: skip, beta: beta, nightly: nightly).map(\.id)
}
precondition(announced(false, false) == [stable.id])
precondition(announced(true, false) == [stable.id, beta.id])
precondition(announced(false, true) == [stable.id, nightly.id])
precondition(announced(true, true) == [stable.id, beta.id, nightly.id])
precondition(announced(false, false, skip: stable.id) == [stable.id])
precondition(announced(true, false, skip: beta.id) == [stable.id])
precondition(announced(false, false, catalog: [oldStable]).isEmpty)
precondition(announced(false, false, catalog: [beta, nightly]).isEmpty)
precondition(announced(false, true, catalog: [beta, nightly]) == [nightly.id])
precondition(!BloomBoxUpdatePolicy.isNewer(beta, installedTag: "v4.0.0", installedCommit: "", installedDate: built))
precondition(!BloomBoxUpdatePolicy.isNewer(nightly, installedTag: "nightly-124-abcdef123456", installedCommit: "", installedDate: built))
precondition(!BloomBoxUpdatePolicy.isNewer(release("v3.6.0", false, date: built), installedTag: nightly.id, installedCommit: "", installedDate: later))
precondition(!BloomBoxUpdatePolicy.isNewer(release("v4.0.0-beta.3", true), installedTag: "v4.0.0-beta.3", installedCommit: "", installedDate: built))
print("PASS: Stable always announced, independent Beta/Nightly opt-in, no older builds and correct priority")

let storageFM = FileManager.default
let storageRoot = storageFM.temporaryDirectory.appendingPathComponent("BloomBoxUpdateStorageTest-" + UUID().uuidString, isDirectory: true)
try storageFM.createDirectory(at: storageRoot, withIntermediateDirectories: true)
defer { try? storageFM.removeItem(at: storageRoot) }
let asset = beta.officialAsset!
let ready = try BloomBoxUpdateStorage.destination(asset, in: storageRoot)
precondition(!BloomBoxUpdateStorage.hasExpectedFile(ready, size: asset.size))
let temporaryDownload = storageRoot.appendingPathComponent("download.tmp")
try Data(repeating: 7, count: Int(asset.size)).write(to: temporaryDownload)
let partial = try BloomBoxUpdateStorage.retainDownload(temporaryDownload, in: storageRoot)
precondition(!storageFM.fileExists(atPath: temporaryDownload.path))
precondition(!BloomBoxUpdateStorage.hasExpectedFile(ready, size: asset.size))
try storageFM.moveItem(at: partial, to: ready)
precondition(BloomBoxUpdateStorage.hasExpectedFile(ready, size: asset.size))
let staged = try BloomBoxUpdateStorage.stage(ready, size: asset.size, in: storageRoot)
precondition(BloomBoxUpdateStorage.isOwnedHandoff(staged, in: storageRoot))
precondition(!BloomBoxUpdateStorage.isOwnedHandoff(ready, in: storageRoot))
try storageFM.removeItem(at: ready)
precondition(!BloomBoxUpdateStorage.hasExpectedFile(ready, size: asset.size))
precondition(BloomBoxUpdateStorage.hasExpectedFile(staged, size: asset.size))
do {
    _ = try BloomBoxUpdateStorage.stage(ready, size: asset.size, in: storageRoot)
    preconditionFailure("Missing IPA should not be staged")
} catch {}
try Data([0]).write(to: ready)
precondition(!BloomBoxUpdateStorage.hasExpectedFile(ready, size: asset.size))
print("PASS: durable update staging, missing/truncated IPA readiness and independent SideStore handoff")

let callbackFile = storageRoot.appendingPathComponent("callback.tmp")
try Data(repeating: 9, count: Int(asset.size)).write(to: callbackFile)
let httpOK = HTTPURLResponse(url: asset.browser_download_url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
let retained = try BloomBoxUpdateTransfer.finish(file: callbackFile, response: httpOK, error: nil, in: storageRoot)
precondition(!storageFM.fileExists(atPath: callbackFile.path))
precondition(BloomBoxUpdateStorage.hasExpectedFile(retained, size: asset.size))
do {
    _ = try BloomBoxUpdateTransfer.finish(file: callbackFile, response: httpOK, error: nil, in: storageRoot)
    preconditionFailure("Missing callback file must fail")
} catch {
    precondition((error as NSError).domain == "BloomBoxUpdateTransfer" && (error as NSError).code == 4)
}
let http404 = HTTPURLResponse(url: asset.browser_download_url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
do {
    _ = try BloomBoxUpdateTransfer.finish(file: nil, response: http404, error: nil, in: storageRoot)
    preconditionFailure("HTTP errors must fail")
} catch {
    precondition((error as NSError).domain == "BloomBoxUpdateHTTP" && (error as NSError).code == 404)
}
let redacted = NSError(domain: "NSCocoaErrorDomain", code: 260, userInfo: [NSFilePathErrorKey: "/private/user/account-secret"])
precondition(!BloomBoxUpdateLog.safeError(redacted).contains("account-secret"))
try BloomBoxUpdateLog.append("download.start expectedBytes=123", in: storageRoot)
try BloomBoxUpdateLog.append("error " + BloomBoxUpdateLog.safeError(redacted), in: storageRoot)
let log = try String(contentsOf: BloomBoxUpdateLog.file(in: storageRoot), encoding: .utf8)
precondition(log.contains("download.start") && log.contains("NSCocoaErrorDomain:260") && !log.contains("account-secret"))
for _ in 0..<80 { try BloomBoxUpdateLog.append("test " + String(repeating: "x", count: 1024), in: storageRoot) }
let logData = try Data(contentsOf: BloomBoxUpdateLog.file(in: storageRoot))
precondition(logData.count <= BloomBoxUpdateLog.maximumBytes)
print("PASS: callback-time retention, HTTP/missing file diagnostics and bounded private log")

let cleanupRoot = storageRoot.appendingPathComponent("cleanup-regression", isDirectory: true)
try storageFM.createDirectory(at: cleanupRoot, withIntermediateDirectories: true)
let active = try BloomBoxUpdateStorage.destination(asset, in: cleanupRoot)
try Data(repeating: 4, count: Int(asset.size)).write(to: active)
// A relative URL with a base is a different representation of the same file.
let alternateActive = URL(fileURLWithPath: active.lastPathComponent, relativeTo: cleanupRoot)
precondition(alternateActive.standardizedFileURL.path == active.standardizedFileURL.path)
let listed = try storageFM.contentsOfDirectory(at: cleanupRoot, includingPropertiesForKeys: nil).first!
precondition(listed.lastPathComponent == active.lastPathComponent)
let oldIPA = cleanupRoot.appendingPathComponent(String(repeating: "b", count: 64) + ".ipa")
try Data([1]).write(to: oldIPA)
let unrelated = cleanupRoot.appendingPathComponent("personal.ipa")
try Data([2]).write(to: unrelated)
let stagedActive = try BloomBoxUpdateStorage.stage(active, size: asset.size, in: cleanupRoot)
precondition(BloomBoxUpdateStorage.hasExpectedFile(oldIPA, size: 1), "Staging must not prune")
let handoffRoot = stagedActive.deletingLastPathComponent()
let expired = handoffRoot.appendingPathComponent(UUID().uuidString + ".ipa")
try Data([3]).write(to: expired)
try storageFM.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: expired.path)
var cleanupLog: [String] = []
BloomBoxUpdateStorage.pruneIdle(in: cleanupRoot, preserving: alternateActive, log: { cleanupLog.append($0) })
precondition(BloomBoxUpdateStorage.hasExpectedFile(active, size: asset.size), "Cleanup must preserve the active IPA even with an alternate URL")
precondition(BloomBoxUpdateStorage.hasExpectedFile(stagedActive, size: asset.size), "Recent handoff must remain intact")
precondition(!storageFM.fileExists(atPath: oldIPA.path))
precondition(!storageFM.fileExists(atPath: expired.path))
precondition(storageFM.fileExists(atPath: unrelated.path))
precondition(cleanupLog.contains { $0.contains("cleanup.remove.success") && $0.contains("reason=obsolete_cache") })
precondition(cleanupLog.contains { $0.contains("cleanup.remove.success") && $0.contains("reason=expired_handoff") })
precondition(!cleanupLog.contains { $0.contains("file=" + active.lastPathComponent) })
print("PASS: installation staging never prunes; idle cleanup preserves active IPA across URL representations and logs owned deletions")

precondition(release("v4.2.0-alpha.2", true).officialAsset == nil)
for (tag, pre, expected) in [("v4.1.0", false, false), ("v4.2.0-beta.1", true, true), ("v4.2.0", false, true)] {
    precondition(BloomBoxUpdatePolicy.isNewer(release(tag, pre), installedTag: "v4.2.0-alpha.2", installedCommit: "", installedDate: nil) == expected)
}

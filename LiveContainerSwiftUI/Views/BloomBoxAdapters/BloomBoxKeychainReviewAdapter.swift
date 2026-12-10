import Foundation

enum BloomBoxKeychainReviewAdapter {
    @discardableResult
    static func record(app: LCAppInfo, containers: [LCContainer]) throws -> URL? {
        guard !(app is BuiltInSideStoreAppInfo) else { return nil }
        let snapshot = containers.map {
            BloomBoxKeychainReview.Container(folder: $0.folderName, owner: $0.appIdentifier, group: $0.keychainGroupId)
        }
        let report = BloomBoxKeychainReview.review(app: app.bundleIdentifier() ?? "",
            scope: app.isShared ? "shared" : "private", containers: snapshot)
        let support = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        return try BloomBoxKeychainReview.save(report, appKey: app.relativeBundlePath ?? "",
            root: support.appendingPathComponent("BloomBoxKeychainReview-v1", isDirectory: true))
    }
}

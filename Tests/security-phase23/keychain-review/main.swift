import Foundation

typealias Review = BloomBoxKeychainReview
let fixtures = [
    Review.Container(folder: "profile2", owner: "example.app", group: 2),
    Review.Container(folder: "profile1", owner: "example.app", group: 2),
    Review.Container(folder: "unknown", owner: nil, group: -1)
]
let report = Review.review(app: "example.app", scope: "private", containers: fixtures)
precondition(report == Review.review(app: "example.app", scope: "private", containers: Array(fixtures.reversed())))
precondition(report.state == "pending-human-review")
precondition(report.containers.filter { $0.reasons.contains("group-shared-in-app") }.count == 2)
let unknown = report.containers.first { $0.container.folder == "unknown" }!
precondition(unknown.reasons.contains("invalid-owner-metadata") && unknown.reasons.contains("invalid-group"))
let unique = Review.review(app: "example.app", scope: "private", containers: [fixtures[0]])
precondition(unique.containers[0].reasons.contains("global-ownership-unverified"))
precondition(unique.containers[0].reasons.contains("item-exportability-unverified"))
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? fm.removeItem(at: root) }
let url = try Review.save(report, appKey: "Guest.app", root: root)
let before = try Data(contentsOf: url)
let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
let repeated = try Review.save(report, appKey: "Guest.app", root: root)
let after = try Data(contentsOf: repeated)
let repeatedDate = try repeated.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
precondition(url == repeated && before == after && modified == repeatedDate)
let shared = Review.review(app: "example.app", scope: "shared", containers: fixtures)
let sharedURL = try Review.save(shared, appKey: "Guest.app", root: root)
precondition(sharedURL != url)
let decoded = try JSONDecoder().decode(Review.Report.self, from: before)
precondition(decoded == report)
print("PASS: metadata-only review, conservative reasons, deterministic ordering, idempotent persistence and scope separation.")

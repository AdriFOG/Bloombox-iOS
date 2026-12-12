import Foundation

// Stub only the app-group lookup and UI error; exercise production staging.
enum LCSharedUtils {
    static let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static func appGroupPath() -> URL? { base }
}
struct ShareExtensionError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
let fm = FileManager.default
try fm.createDirectory(at: LCSharedUtils.base, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: LCSharedUtils.base) }
let original = LCSharedUtils.base.appendingPathComponent("fixture.txt")
let bytes = Data("benign shared document".utf8)
try bytes.write(to: original)
let copy = try ShareStaging.copy(original)
precondition(copy != original)
let copied = try Data(contentsOf: copy)
precondition(copied == bytes)
let bookmark = try copy.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
var stale = false
let resolved = try URL(resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale)
let resolvedBytes = try Data(contentsOf: resolved)
precondition(!stale && resolvedBytes == bytes && resolved.standardizedFileURL == copy.standardizedFileURL)
ShareStaging.discard(original)
precondition(fm.fileExists(atPath: original.path))
ShareStaging.discard(copy)
precondition(!fm.fileExists(atPath: copy.path))
let retained = try ShareStaging.copy(original)
ShareStaging.cleanup(root: ShareStaging.root!, now: Date())
precondition(fm.fileExists(atPath: retained.path))
let unrelated = ShareStaging.root!.appendingPathComponent("not-owned")
try fm.createDirectory(at: unrelated, withIntermediateDirectories: false)
ShareStaging.cleanup(root: ShareStaging.root!, now: Date().addingTimeInterval(ShareStaging.lifetime + 60))
precondition(!fm.fileExists(atPath: retained.path))
precondition(fm.fileExists(atPath: unrelated.path))
let unchanged = try Data(contentsOf: original)
precondition(unchanged == bytes)
print("PASS: native staging copy, discard, expiration and preservation of originals/unowned paths.")

// A cancelled producer must release its private UUID directory before returning.
let before = try fm.contentsOfDirectory(atPath: ShareStaging.root!.path).sorted()
let done = DispatchSemaphore(value: 0)
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    do { _ = try ShareStaging.copy(original); fatalError("Cancelled copy succeeded") }
    catch is CancellationError { done.signal() }
    catch { fatalError("Unexpected cancellation error") }
}
precondition(done.wait(timeout: .now() + 10) == .success)
let after = try fm.contentsOfDirectory(atPath: ShareStaging.root!.path).sorted()
let retainedBytes = try Data(contentsOf: original)
precondition(before == after && retainedBytes == bytes)
print("PASS: cancelled producer leaves no staging directory or original changes.")

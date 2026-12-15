import Foundation

enum BBMiniDownloadKind: String, Sendable {
    case ipa, apk

    // Extension, attachment name and specific MIME must not disagree.
    static func infer(url: URL, attachment: String? = nil, mime: String? = nil) -> Self? {
        let type = mime?.lowercased()
        if type == "text/html" || type == "application/xhtml+xml" { return nil }
        var candidates = [Self(rawValue: url.pathExtension.lowercased())]
        if let attachment {
            candidates.append(Self(rawValue: (attachment as NSString).pathExtension.lowercased()))
        }
        if type == "application/vnd.android.package-archive" { candidates.append(.apk) }
        if ["application/x-itunes-ipa", "application/ipa", "application/x-ios-app"].contains(type ?? "") {
            candidates.append(.ipa)
        }
        let kinds = candidates.compactMap { $0 }
        guard let first = kinds.first, kinds.allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}


// Retry only a transient transport error, once, after cancelling/cleaning the first request.
// A new attempt always starts with the original selected URL and all the same checks.
enum BBMiniDownloadRecovery {
    @MainActor static func run<T>(
        isTransient: (Error) -> Bool, beforeRetry: () -> Void,
        pause: () async throws -> Void = { try await Task.sleep(nanoseconds: 450_000_000) },
        attempt: () async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        do { return try await attempt() }
        catch {
            try Task.checkCancellation()
            guard !(error is CancellationError), isTransient(error) else { throw error }
            beforeRetry()
            try await pause()
            try Task.checkCancellation()
            return try await attempt()
        }
    }
}

import Foundation

enum BBMiniDownloadKind: String, Sendable {
    case ipa, tipa, apk, zip, sevenZip = "7z", rar

    var isArchive: Bool { self == .zip || self == .sevenZip || self == .rar }

    static func iOSDownload(_ url: URL) -> Self? {
        guard let kind = infer(url: url), kind != .apk else { return nil }
        return kind
    }

    // MediaFire can start a file navigation with script rather than a link action.
    // This only proposes a candidate; the normal confirmation and validation still run.
    static func mediaFireHandoff(from page: URL, to target: URL) -> Bool {
        guard page.scheme?.lowercased() == "https", target.scheme?.lowercased() == "https",
              let source = page.host?.lowercased(), ["mediafire.com", "www.mediafire.com"].contains(source),
              page.pathComponents.dropFirst().first == "file",
              let host = target.host?.lowercased(), host.hasSuffix(".mediafire.com") else { return false }
        let label = host.dropLast(".mediafire.com".count)
        return label.hasPrefix("download") && label.dropFirst("download".count).utf8.allSatisfy { (48...57).contains($0) }
    }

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
            if !candidates.contains(.tipa) { candidates.append(.ipa) }
        }
        if type == "application/x-7z-compressed" { candidates.append(.sevenZip) }
        if ["application/x-rar-compressed", "application/vnd.rar"].contains(type ?? "") { candidates.append(.rar) }
        // Generic ZIP MIME is also used for direct IPA/TIPA/APK downloads.
        // It cannot by itself opt a download into unpacking.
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

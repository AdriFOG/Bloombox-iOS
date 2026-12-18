import Foundation

@main struct MiniDownloadFixtures {
    private enum Issue: Error { case interrupted, checksum }

    @MainActor static func main() async throws {
        let generic = URL(string: "https://downloads.example.org/file")!
        let ipa = URL(string: "https://downloads.example.org/MyApp.IPA?token=demo")!
        let apk = URL(string: "https://downloads.example.org/MyApp.apk")!
        let page = URL(string: "https://www.mediafire.com/file/id123/App.ipa/file?ref=store")!
        let download = URL(string: "https://download123.mediafire.com/abc/App.ipa?token=demo")!
        precondition(BBMiniDownloadKind.mediaFireHandoff(from: page, to: download))
        precondition(BBMiniDownloadKind.infer(url: page) == nil)
        precondition(BBMiniDownloadKind.infer(url: download) == .ipa)
        for target in ["https://download123.mediafire.com.other.org/App.ipa", "https://ads.mediafire.com/App.ipa",
                       "https://download.ads.mediafire.com/App.ipa", "http://download123.mediafire.com/App.ipa"] {
            precondition(!BBMiniDownloadKind.mediaFireHandoff(from: page, to: URL(string: target)!))
        }
        precondition(!BBMiniDownloadKind.mediaFireHandoff(from: generic, to: download))
        precondition(BBMiniDownloadKind.infer(url: ipa) == .ipa)
        precondition(BBMiniDownloadKind.infer(url: apk) == .apk)
        precondition(BBMiniDownloadKind.infer(url: generic, attachment: "name.apk") == .apk)
        precondition(BBMiniDownloadKind.infer(url: generic, mime: "application/ipa") == .ipa)
        precondition(BBMiniDownloadKind.infer(url: generic, mime: "application/vnd.android.package-archive") == .apk)
        precondition(BBMiniDownloadKind.infer(url: ipa, mime: "text/html") == nil)
        precondition(BBMiniDownloadKind.infer(url: ipa, attachment: "a.apk") == nil)
        precondition(BBMiniDownloadKind.infer(url: apk, mime: "application/x-itunes-ipa") == nil)
        precondition(BBMiniDownloadKind.infer(url: generic, attachment: "a.zip", mime: "application/zip") == .zip)
        precondition(BBMiniDownloadKind.infer(url: generic, mime: "application/zip") == nil)
        precondition(BBMiniDownloadKind.infer(url: ipa, mime: "application/zip") == .ipa)
        precondition(BBMiniDownloadKind.infer(url: apk, mime: "application/zip") == .apk)
        precondition(BBMiniDownloadKind.infer(url: ipa, attachment: "a.rar") == nil)
        precondition(BBMiniDownloadKind.iOSDownload(apk) == nil)
        for kind in [BBMiniDownloadKind.tipa, .zip, .sevenZip, .rar] {
            let url = generic.appendingPathExtension(kind.rawValue)
            precondition(BBMiniDownloadKind.iOSDownload(url) == kind)
        }
        print("PASS: Confirmed archives, direct IPA/TIPA/APK, ambiguous MIME and conflicting metadata.")

        var attempts = 0
        var retryNotices = 0
        let result = try await BBMiniDownloadRecovery.run(
            isTransient: { ($0 as? Issue) == .interrupted },
            beforeRetry: { retryNotices += 1 }, pause: {}
        ) {
            attempts += 1
            if attempts == 1 { throw Issue.interrupted }
            return "verified IPA"
        }
        precondition(attempts == 2 && retryNotices == 1 && result == "verified IPA")

        attempts = 0
        do {
            let _: Bool = try await BBMiniDownloadRecovery.run(
                isTransient: { _ in true }, beforeRetry: {}, pause: {}
            ) {
                attempts += 1
                throw Issue.interrupted
            }
            preconditionFailure("Repeated interruption must not loop")
        } catch Issue.interrupted { precondition(attempts == 2) }

        attempts = 0
        do {
            let _: Bool = try await BBMiniDownloadRecovery.run(
                isTransient: { ($0 as? Issue) == .interrupted },
                beforeRetry: { preconditionFailure("Must not retry a checksum mismatch") }, pause: {}
            ) {
                attempts += 1
                throw Issue.checksum
            }
            preconditionFailure("Checksum mismatch must not be swallowed")
        } catch Issue.checksum { precondition(attempts == 1) }

        attempts = 0
        do {
            let _: Bool = try await BBMiniDownloadRecovery.run(
                isTransient: { _ in true },
                beforeRetry: { preconditionFailure("Must not retry a cancellation") }, pause: {}
            ) {
                attempts += 1
                throw CancellationError()
            }
            preconditionFailure("Cancellation must not be swallowed")
        } catch is CancellationError { precondition(attempts == 1) }
        print("PASS: One retry for a transient interruption, no retries for invalid files or cancellation.")
    }
}

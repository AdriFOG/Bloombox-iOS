import Foundation

@main struct MiniDownloadFixtures {
    private enum Issue: Error { case interrupted, checksum }

    @MainActor static func main() async throws {
        let generic = URL(string: "https://downloads.example.org/file")!
        let ipa = URL(string: "https://downloads.example.org/MyApp.IPA?token=demo")!
        let apk = URL(string: "https://downloads.example.org/MyApp.apk")!
        precondition(BBMiniDownloadKind.infer(url: ipa) == .ipa)
        precondition(BBMiniDownloadKind.infer(url: apk) == .apk)
        precondition(BBMiniDownloadKind.infer(url: generic, attachment: "name.apk") == .apk)
        precondition(BBMiniDownloadKind.infer(url: generic, mime: "application/ipa") == .ipa)
        precondition(BBMiniDownloadKind.infer(url: generic, mime: "application/vnd.android.package-archive") == .apk)
        precondition(BBMiniDownloadKind.infer(url: ipa, mime: "text/html") == nil)
        precondition(BBMiniDownloadKind.infer(url: ipa, attachment: "a.apk") == nil)
        precondition(BBMiniDownloadKind.infer(url: apk, mime: "application/x-itunes-ipa") == nil)
        precondition(BBMiniDownloadKind.infer(url: generic, attachment: "a.zip", mime: "application/zip") == nil)
        print("PASS: Mini browser classifies only IPA/APK without accepting HTML or conflicting metadata.")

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

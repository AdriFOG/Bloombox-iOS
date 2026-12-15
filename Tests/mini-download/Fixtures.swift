import Foundation

@main struct MiniDownloadFixtures {
    static func main() {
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
    }
}

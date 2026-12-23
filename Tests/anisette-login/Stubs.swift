// Only local stand-ins. No Apple requests, credentials, Keychain or user defaults.
import Foundation
final class UserDefaults {
    static let standard = UserDefaults()
    var menuAnisetteURL = "https://new.ani.sidestore.io"
    var useOnDeviceAnisette = false
    var isAnisetteOfflineMode = false
    func bool(forKey key: String) -> Bool { false }
    func object(forKey key: String) -> Any? { nil }
    func set(_ value: Any?, forKey key: String) {}
}
final class AuthManager {
    static let shared = AuthManager()
    var isAuthenticated = false
}
actor AnisetteServersManager {
    static let shared = AnisetteServersManager()
    var visible = true
    func setVisible(_ flag: Bool) { visible = flag }
    func getActiveServerURLs() -> [String] { visible ? [UserDefaults.standard.menuAnisetteURL] : [] }
}
struct AnisetteConfig: Codable, Equatable {
    var clientInfo = "old"
    var userAgent = "old"
    var customXcodeVersion: String? = "original"
    var customDeviceID = "unchanged"
    var customLocalUserID = "unchanged"
}
actor AnisetteConfigManager {
    static let shared = AnisetteConfigManager()
    let configFileURL = URL(fileURLWithPath: CommandLine.arguments[1])
    nonisolated var anisetteIdentifier: String? { nil }
    nonisolated var anisetteAdiBlob: String? { nil }
    var config = AnisetteConfig()
    var writes = true
    func setWrites(_ value: Bool) { writes = value }
    func hasConfigFile() -> Bool { FileManager.default.fileExists(atPath: configFileURL.path) }
    func deleteConfigFile() { try? FileManager.default.removeItem(at: configFileURL) }
    func loadConfig() -> AnisetteConfig { config }
    func saveConfig(_ value: AnisetteConfig) {
        if writes {
            try! JSONEncoder().encode(value).write(to: configFileURL, options: .atomic)
            config = value
        }
    }
}
enum SideSign {
    actor AnisetteDataManager {
        static let shared = AnisetteDataManager()
        var cleared = 0
        func clearCache() { cleared += 1 }
    }
    enum ServerError: Error { case underlyingError(Int, String) }
    enum AnisetteError: Error { case badServerResponse(Int, String) }
}
// Match the pinned engine: OperationError.cancelled is a CancellationError, not an OperationError case.
enum OperationError: Error { static var cancelled: CancellationError { CancellationError() } }
enum DeveloperPortalError: Error {
    case userCancelled, accountRepairRequired, incorrectCredentials, appSpecificPasswordRequired
    case tooManyAttempts, incorrectVerificationCode, invalid2FAResponse, requiresTwoFactorAuthentication, other
}
struct ALTAccount {}
struct ALTAppleAPISession {}
class SignInFlowHandler {
    @MainActor var bbLoginVisible = true
}
final class SignInOperation {
    var signInHandler: AnyObject = SignInFlowHandler()
    var isCancelled = false
    func signIn(appleID: String, password: String) async throws -> (ALTAccount, ALTAppleAPISession) {
        fatalError("No real sign-in in local tests")
    }
}

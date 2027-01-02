// Only local stand-ins. No Apple requests, credentials, Keychain or user defaults.
import Foundation
final class UserDefaults {
    static let standard = UserDefaults()
    var menuAnisetteURL = "https://new.ani.sidestore.io"
    var menuAnisetteList = AnisetteServersManager.defaultSource
    var useOnDeviceAnisette = false
    var isAnisetteOfflineMode = false
    private var values: [String: Any] = [:]
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    func object(forKey key: String) -> Any? { values[key] }
    func string(forKey key: String) -> String? { values[key] as? String }
    func set(_ value: Any?, forKey key: String) {
        if let value { values[key] = value }
        else { values.removeValue(forKey: key) }
    }
}
final class AuthManager {
    static let shared = AuthManager()
    var isAuthenticated = false
    var hasStoredPassword = false
    var hasStoredXcodeToken = false
    var currentAppleID: String?
    var adsid: String?
}
struct AnisetteServerItem {
    let name: String
    let address: String
    var isHidden: Bool = false
}
actor AnisetteServersManager {
    static let defaultSource = "https://servers.sidestore.io/servers.json"
    var items: [AnisetteServerItem]?
    func loadLocalServers() -> [AnisetteServerItem] {
        items ?? [AnisetteServerItem(name: "fixture", address: UserDefaults.standard.menuAnisetteURL)]
    }
    func saveLocalServers(_ value: [AnisetteServerItem]) { items = value }
    static let shared = AnisetteServersManager()
    var visible = true
    func setVisible(_ flag: Bool) { visible = flag }
    func getActiveServerURLs() -> [String] { visible ? loadLocalServers().filter { !$0.isHidden }.map(\.address) : [] }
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
    nonisolated(unsafe) var anisetteIdentifier: String?
    nonisolated(unsafe) var anisetteAdiBlob: String?
    var config = AnisetteConfig()
    var writes = true
    func setWrites(_ value: Bool) { writes = value }
    nonisolated func hasConfigFile() -> Bool { FileManager.default.fileExists(atPath: configFileURL.path) }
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
    enum ServerError: Error { case underlyingError(Int, String), invalidResponseFormat(rawPayload: String) }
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
    @MainActor var bbLoginPermit: BBLoginPermit?
}
// Compile the real XPC adapter against local stand-ins for upstream types.
protocol SignInHandler {}
protocol AnisetteServerHandler {}
struct ALTTeam { var name: String }
struct ALTX509Certificate {}
enum ALTTeamType { case fixture }
enum RevokeDecision { case keepExisting }
enum ProvisioningErrorDecision { case cancel }
enum AccountRepairDecision { case cancel }
struct CodeSignValidationReason {}
struct StandaloneOperationContext {}
struct FixturePhone { let id: String; let number: String }
typealias TrustedPhoneNumber = FixturePhone
enum TwoFactorDeliveryMode { case trustedDevice, sms, voice }
enum TwoFactorRequest {
    case selectDeliveryMethod(preferredMode: TwoFactorDeliveryMode, phoneNumbers: [FixturePhone])
    case trustedDevice(error: String? = nil)
    case sms(phoneNumbers: [FixturePhone], activeID: String, error: String? = nil)
    case voice(phoneNumbers: [FixturePhone], activeID: String, error: String? = nil)
}
enum TwoFactorResponse {
    case cancel, requestTrustedDevice, requestSMS(phoneID: String), requestVoice(phoneID: String), verificationCode(String)
}
final class SignInOperation {
    var signInHandler: AnyObject = SignInFlowHandler()
    var isCancelled = false
    func signIn(appleID: String, password: String) async throws -> (ALTAccount, ALTAppleAPISession) {
        fatalError("No real sign-in in local tests")
    }
}

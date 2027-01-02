// BloomBox integration, scoped to the interactive SignInOperation task.
// Capture status at the point where the transport would otherwise discard it.
// Never retain request/response bodies, URLs with query strings, or account data.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(OSLog)
import OSLog
#endif

// Apple has answered a client info spelled "<macOS;" with HTTP 503 since November 2026.
// "<Mac OS X;" names the same Mac. Same normalization as siboot / SideSign 7167e5d.
public enum BBClientInfo {
    // Pinned BloomSign identity. Apple accepts a 2FA code for the Sierra
    // identity advertised by the trusted Anisette servers, then asks again.
    public static let coherentClientInfo = "<MacBookPro18,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
    public static let coherentUserAgent = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.akd/1.0)"

    public static func normalize(_ value: String) -> String {
        value.replacingOccurrences(of: "<macOS;", with: "<Mac OS X;")
    }

    // The public servers currently answer /v3/client_info with macOS 10.12.6.
    // That string can stay on the Anisette request. Apple must not see it.
    public static func isStaleSierra(_ value: String) -> Bool {
        let normalized = normalize(value)
        return normalized.contains("<Mac OS X;10.12.6;") || normalized.contains("<Mac OS X;10.12;")
    }

    public static func appleClientInfo(_ value: String) -> String {
        let normalized = normalize(value)
        return isStaleSierra(normalized) ? coherentClientInfo : normalized
    }

    public static func appleUserAgent(_ value: String) -> String {
        value.contains("Darwin/16.7.0") || value.contains("CFNetwork/811.5.4") ? coherentUserAgent : value
    }

    public static func logValue(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "-" }
        let cleaned = String(value.unicodeScalars.filter { (32...126).contains($0.value) })
        return cleaned.isEmpty ? "-" : String(cleaned.prefix(1024))
    }

    // Product token only (e.g. "AuthKit/1", "akd/1.0"), never OS build or device identifiers.
    public static func userAgentProduct(_ value: String?) -> String {
        guard let value else { return "-" }
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        let safe = String(token.unicodeScalars.filter {
            (48...57).contains($0.value) || (65...90).contains($0.value) || (97...122).contains($0.value)
                || $0.value == 45 || $0.value == 46 || $0.value == 47 || $0.value == 95
        })
        return safe.isEmpty ? "-" : String(safe.prefix(64))
    }
}

// Synthetic provisioning serial matching LiveContainer/SideSign@1127a43 and siboot.
// Only used when provisioning a new identity (never mutates a stored identity).
public enum BBLoginSerial {
    public static let setUpSerial = "C02000010000"

    // The identifier of the identity this app provisioned with setUpSerial.
    // Only a marker: the stored identifier and adi.pb are never rewritten.
    static let markerKey = "BBAnisetteSetUpSerialIdentifier"

    public static func rememberProvisioned(_ identifier: UUID) {
        UserDefaults.standard.set(identifier.uuidString, forKey: markerKey)
    }

    public static func wasProvisionedWithSetUpSerial(_ identifier: UUID) -> Bool {
        UserDefaults.standard.string(forKey: markerKey) == identifier.uuidString
    }

    public static func forgetProvisioned() {
        UserDefaults.standard.set(nil, forKey: markerKey)
    }

    /// Serial for Apple after provisioning. A new identity, or a saved one this
    /// app provisioned with setUpSerial, signs in with that serial (siboot, and
    /// LiveContainer#1857: signing in with "0" after provisioning with
    /// C02000010000 gets -20970). An older saved identity keeps the serial it
    /// was made with, to avoid -22410. A serial set by hand is never changed.
    public static func appleSerial(current: String, provisionedNow: Bool, reusedMarkedIdentity: Bool,
                                   customSerial: String?) -> String {
        if let customSerial, !customSerial.isEmpty { return current }
        return provisionedNow || reusedMarkedIdentity ? setUpSerial : current
    }

    public static func serialClass(_ value: String?) -> String {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "0" { return "zero" }
        if trimmed == setUpSerial || trimmed.hasPrefix("C0200001") { return "C0200001" }
        return "custom"
    }
}

// Identify our own app consistently during the two SRP exchanges.
// No credentials, client spoofing, or alternate identity are involved.
enum BBLoginClientIdentity {
    static func apply(to request: inout URLRequest, operation: String?, bundleIdentifier: String?) {
        guard operation == "init" || operation == "complete" else { return }
        request.setValue("BloomBox", forHTTPHeaderField: "X-Apple-Client-App-Name")
        if let id = bundleIdentifier, !id.isEmpty, id.utf8.count <= 255,
           id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
               (97...122).contains($0) || $0 == 45 || $0 == 46 }) {
            request.setValue(id, forHTTPHeaderField: "X-Apple-I-Client-Bundle-Id")
        }
    }

    // Match the anisette client's User-Agent on GrandSlam unless a custom UA was configured (SideSign 7167e5d).
    static func grandSlamUserAgent(configured: String, defaultUserAgent: String, anisetteUserAgent: String) -> String {
        let chosen = configured == defaultUserAgent && !anisetteUserAgent.isEmpty ? anisetteUserAgent : configured
        return BBClientInfo.appleUserAgent(chosen)
    }
}

// Only interactive remote Anisette calls attach this per-task delegate.
final class BBLoginNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public final class BBLoginAttempt: @unchecked Sendable {
    @TaskLocal public static var current: BBLoginAttempt?
    public enum Stage: Sendable { case anisette, apple, verification, account, sync, portal }
    public struct Failure: Error, Sendable {
        public let code: Int
        public let wait: Bool
        public let confirmed: Bool
    }

    public struct Unreadable: Error, Sendable {
        public let status: Int
    }

    private let lock = NSLock()
    private var phase: Stage = .anisette
    public let selected: String
    // An isolated first-login enrollment. Never publish it until Apple has
    // authenticated successfully; its credentials and blob are not logged.
    public let recoveryIdentifier: UUID?
    public struct RecoveryEnrollment: Sendable {
        public let identifier: UUID
        public let blob: Data
        public let previousIdentifier: String?
        public let previousBlob: String?
        public let configSnapshot: Data
    }
    private var enrollment: RecoveryEnrollment?
    private var usedSavedIdentity: Bool
    private var lastURL = "-"
    private var lastStatus: Int?
    public init(selected: String, recoverEnvironment: Bool = false, reusedSavedIdentity: Bool = false) {
        self.selected = selected
        self.recoveryIdentifier = recoverEnvironment ? UUID() : nil
        self.usedSavedIdentity = reusedSavedIdentity && !recoverEnvironment
        lastURL = BBAnisetteDiag.sanitize(selected)
    }

    public func noteSavedIdentity(_ reused: Bool) {
        lock.lock()
        usedSavedIdentity = reused && recoveryIdentifier == nil
        lock.unlock()
    }

    public var reusedSavedIdentity: Bool {
        lock.lock()
        defer { lock.unlock() }
        return usedSavedIdentity
    }

    public func noteRequest(_ url: URL?) {
        lock.lock()
        lastURL = BBAnisetteDiag.sanitize(url)
        lastStatus = nil
        lock.unlock()
    }

    public func noteHTTP(_ response: HTTPURLResponse?) {
        lock.lock()
        if let url = response?.url { lastURL = BBAnisetteDiag.sanitize(url) }
        lastStatus = response?.statusCode
        lock.unlock()
    }

    public var recordedURL: String {
        lock.lock()
        defer { lock.unlock() }
        return lastURL
    }

    public var recordedStatus: Int? {
        lock.lock()
        defer { lock.unlock() }
        return lastStatus
    }

    public func stageRecovery(blob: Data?, previousIdentifier: String?, previousBlob: String?, configSnapshot: Data) throws {
        guard let recoveryIdentifier, let blob, !blob.isEmpty, blob.count <= 1_048_576
        else { throw URLError(.badServerResponse) }
        lock.lock()
        defer { lock.unlock() }
        guard enrollment == nil else { throw URLError(.badServerResponse) }
        enrollment = RecoveryEnrollment(identifier: recoveryIdentifier, blob: blob,
                                        previousIdentifier: previousIdentifier, previousBlob: previousBlob,
                                        configSnapshot: configSnapshot)
    }

    public func recoveryEnrollment() -> RecoveryEnrollment? {
        lock.lock()
        defer { lock.unlock() }
        return enrollment
    }
    public var stage: Stage {
        lock.lock()
        defer { lock.unlock() }
        return phase
    }

    public func enter(_ next: Stage) {
        lock.lock()
        defer { lock.unlock() }
        // A recursive post-2FA authentication must never regain retry eligibility.
        if phase == .anisette || phase == .apple { phase = next }
    }

    func check(_ response: HTTPURLResponse?, metadata: Bool = false, data: Data? = nil) throws {
        try Task.checkCancellation()
        noteHTTP(response)
        guard let response else { throw URLError(.badServerResponse) }
        let status = response.statusCode
        // A server hold (delta seconds, date, or malformed) always suppresses replay.
        let wait = response.value(forHTTPHeaderField: "Retry-After") != nil || status == 429
        if wait || [401, 403, 502, 503].contains(status) {
            let exact = response.url?.absoluteString == selected + "/v3/get_headers"
            BBAnisetteDiag.log("http-failure", shown: status, url: BBAnisetteDiag.sanitize(response.url), status: status)
            throw Failure(code: status, wait: wait, confirmed: !wait && metadata && exact && stage == .anisette)
        }
        // Never let a gateway's HTML page look like a successful verification.
        // No body or header values leave the transport.
        if let data {
            let start = String(decoding: data.prefix(256), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let html = response.mimeType?.lowercased() == "text/html" && !start.isEmpty &&
                !start.hasPrefix("<?xml") && !start.hasPrefix("<plist") && !start.hasPrefix("{")
            if html || start.hasPrefix("<!doctype html") || start.hasPrefix("<html") {
                BBAnisetteDiag.log("unreadable-http", shown: status, url: BBAnisetteDiag.sanitize(response.url), status: status)
                throw Unreadable(status: status)
            }
        }
    }

    func rejection(_ code: Int, operation: String?, status: [String: any Sendable],
                   body: [String: any Sendable], http: Int) throws {
        guard code != 0 else { return }
        let hint = status["hsc"] as? Int
        let plain = status["au"] == nil && body["au"] == nil && body["spd"] == nil &&
            (status["hsc"] == nil || hint == 200)
        let limit = hint == 429 || [-22411, -20102, -21668, 429].contains(code)
        // A reused saved identity provisioned with a retired/zero serial can trigger
        // -20970 during GrandSlam init before credentials are checked (SideSign 1127a43).
        // Allow one isolated fresh-identity retry only when a saved identity was reused;
        // non-saved, post-init, or second -20970 still stop immediately.
        if code == -20970 {
            let recoverable = !limit && stage == .apple && operation == "init" && plain && http == 200
                && reusedSavedIdentity && recoveryIdentifier == nil
            throw Failure(code: code, wait: limit, confirmed: recoverable)
        }
        // A rejection during init is unambiguous. Never replay complete, token
        // exchange, a challenge, or an HTTP gateway error from Apple.
        if limit || [502, 503, -80045, -22441, -45063, -45061, -29004, 1100, 401, 403].contains(code) {
            throw Failure(code: code, wait: limit, confirmed: !limit && stage == .apple &&
                operation == "init" && plain && http == 200 && ![502, 503].contains(code))
        }
    }
}

// Sanitized Anisette diagnostics. Never log credentials, tokens, cookies,
// anisette header values, machine IDs, query strings, or response bodies.
public enum BBAnisetteDiag {
    public static func sanitize(_ raw: String?) -> String {
        guard let raw, let url = URL(string: raw) else { return sanitizePathOnly(raw) }
        return sanitize(url)
    }

    public static func sanitize(_ url: URL?) -> String {
        guard let url else { return "-" }
        var parts = URLComponents()
        parts.scheme = url.scheme
        parts.host = url.host
        parts.port = url.port
        parts.path = url.path
        if let value = parts.string, !value.isEmpty { return value }
        let host = url.host ?? ""
        let port = url.port.map { ":\($0)" } ?? ""
        return "\(url.scheme ?? "-")://\(host)\(port)\(url.path)"
    }

    public static func log(_ event: String, error: Error? = nil, shown: Int? = nil, url: String? = nil, status: Int? = nil) {
        let attempt = BBLoginAttempt.current
        let recordedURL = url ?? attempt?.recordedURL ?? "-"
        let recordedStatus = status ?? attempt?.recordedStatus
        var line = "[BloomBox Anisette] \(event) stage=\(attempt?.stage.rawValue ?? "-")"
        line += " shown=\(shown.map(String.init) ?? "-")"
        line += " url=\(recordedURL)"
        line += " status=\(recordedStatus.map(String.init) ?? "-")"
        line += " bundle=\(Bundle.main.bundleIdentifier ?? "-")"
        line += " proxy=\(proxySummary())"
        if let error {
            line += " chain=\(describe(error))"
        }
        NSLog("%@", line)
        #if canImport(OSLog)
        Logger(subsystem: "com.bloombox.anisette", category: "login").error("\(line, privacy: .public)")
        #endif
    }

    public static func clientInfoLine(kind: String, clientInfo: String?, status: Int?,
                                      serial: String? = nil, userAgent: String? = nil) -> String {
        "[BloomBox Anisette] client-info kind=\(kind) client-info=\(BBClientInfo.logValue(clientInfo)) serial=\(BBLoginSerial.serialClass(serial)) ua=\(BBClientInfo.userAgentProduct(userAgent)) status=\(status.map(String.init) ?? "-")"
    }

    // Records only the final client-info string, serial class, UA product token, endpoint kind, and HTTP status.
    public static func logClientInfo(kind: String, clientInfo: String?, status: Int?,
                                     serial: String? = nil, userAgent: String? = nil) {
        let line = clientInfoLine(kind: kind, clientInfo: clientInfo, status: status,
                                  serial: serial, userAgent: userAgent)
        NSLog("%@", line)
        #if canImport(OSLog)
        Logger(subsystem: "com.bloombox.anisette", category: "login").error("\(line, privacy: .public)")
        #endif
    }

    public static func describe(_ error: Error, depth: Int = 0) -> String {
        guard depth < 8 else { return "truncated" }
        let ns = error as NSError
        var parts = ["domain=\(ns.domain)", "code=\(ns.code)"]
        let info = ns.userInfo
        if let failing = info[NSURLErrorFailingURLErrorKey] as? URL {
            parts.append("failingURL=\(sanitize(failing))")
        } else if let failing = info[NSURLErrorFailingURLStringErrorKey] as? String {
            parts.append("failingURL=\(sanitize(failing))")
        }
        if let streamDomain = info["_kCFStreamErrorDomainKey"] {
            parts.append("cfstreamDomain=\(streamDomain)")
        }
        if let streamCode = info["_kCFStreamErrorCodeKey"] {
            parts.append("cfstreamCode=\(streamCode)")
        }
        for key in info.keys.sorted() where isTLSKey(key) {
            parts.append("\(key)=\(safeValue(info[key]))")
        }
        if let underlying = info[NSUnderlyingErrorKey] as? Error {
            parts.append("underlying={\(describe(underlying, depth: depth + 1))}")
        }
        if let multiple = info["NSMultipleUnderlyingErrorsKey"] as? [Error], !multiple.isEmpty {
            let nested = multiple.prefix(4).map { describe($0, depth: depth + 1) }.joined(separator: " | ")
            parts.append("underlyingMulti={\(nested)}")
        }
        return parts.joined(separator: " ")
    }

    private static func sanitizePathOnly(_ raw: String?) -> String {
        guard var raw, !raw.isEmpty else { return "-" }
        if let cut = raw.firstIndex(of: "?") { raw = String(raw[..<cut]) }
        if let cut = raw.firstIndex(of: "#") { raw = String(raw[..<cut]) }
        return raw
    }

    private static func isTLSKey(_ key: String) -> Bool {
        let lowered = key.lowercased()
        if ["_kcfstreamerrordomainkey", "_kcfstreamerrorcodekey"].contains(lowered) { return false }
        return lowered.contains("ssl") || lowered.contains("tls") || lowered.contains("securetransport")
            || lowered.contains("servertrust") || lowered.contains("peertrust")
    }

    private static func safeValue(_ value: Any?) -> String {
        switch value {
        case let url as URL: return sanitize(url)
        case let text as String: return sanitize(text)
        case let number as NSNumber: return number.stringValue
        case let number as Int: return String(number)
        default: return String(describing: type(of: value as Any))
        }
    }

    private static func proxySummary() -> String {
        #if canImport(Darwin)
        guard let proxy = URLSession.shared.configuration.connectionProxyDictionary, !proxy.isEmpty else {
            return "none"
        }
        let keys = proxy.keys.map { String(describing: $0) }.sorted()
        return keys.joined(separator: ",")
        #else
        return "n/a"
        #endif
    }
}

extension BBLoginAttempt.Stage {
    var rawValue: String {
        switch self {
        case .anisette: return "anisette"
        case .apple: return "apple"
        case .verification: return "verification"
        case .account: return "account"
        case .sync: return "sync"
        case .portal: return "portal"
        }
    }
}

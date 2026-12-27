// BloomBox integration, scoped to the interactive SignInOperation task.
// Capture status at the point where the transport would otherwise discard it.
// Never retain request/response bodies, URLs with query strings, or account data.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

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
    public init(selected: String, recoverEnvironment: Bool = false) {
        self.selected = selected
        self.recoveryIdentifier = recoverEnvironment ? UUID() : nil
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
        guard let response else { throw URLError(.badServerResponse) }
        let status = response.statusCode
        // A server hold (delta seconds, date, or malformed) always suppresses replay.
        let wait = response.value(forHTTPHeaderField: "Retry-After") != nil || status == 429
        if wait || [401, 403, 502, 503].contains(status) {
            let exact = response.url?.absoluteString == selected + "/v3/get_headers"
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
        // Preserve the exact error without making it eligible for automatic replay.
        if code == -20970 {
            throw Failure(code: code, wait: limit, confirmed: false)
        }
        // A rejection during init is unambiguous. Never replay complete, token
        // exchange, a challenge, or an HTTP gateway error from Apple.
        if limit || [502, 503, -80045, -22441, -45063, -45061, -29004, 1100, 401, 403].contains(code) {
            throw Failure(code: code, wait: limit, confirmed: !limit && stage == .apple &&
                operation == "init" && plain && http == 200 && ![502, 503].contains(code))
        }
    }
}

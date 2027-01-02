// Automatic Anisette server selection and guarded adi.pb reset for first login.
// Probes never send Apple credentials, tokens, OTP values, or account data.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Wizard Anisette choice. Missing or unknown values stay on automatic selection
// so existing installations keep the login-time server scan.
enum BBWizardAnisetteChoice {
    static let key = "BBWizardAnisetteChoice"
    static let automatic = "automatic"

    static func resolved(_ stored: String? = UserDefaults.standard.string(forKey: key)) -> String {
        guard let stored, stored != automatic, BBPublicClient.trusted(stored) else { return automatic }
        return stored
    }

    static func manualServer(_ stored: String? = UserDefaults.standard.string(forKey: key)) -> String? {
        let value = resolved(stored)
        return value == automatic ? nil : value
    }

    static var isAutomatic: Bool { manualServer() == nil }

    @discardableResult
    static func save(_ raw: String) -> Bool {
        let ud = UserDefaults.standard
        if raw == automatic {
            ud.set(automatic, forKey: key)
            return ud.string(forKey: key) == automatic
        }
        guard BBPublicClient.trusted(raw) else { return false }
        ud.set(raw, forKey: key)
        ud.menuAnisetteURL = raw
        return ud.string(forKey: key) == raw && ud.menuAnisetteURL == raw
    }
}

enum BBLoginSelect {
    enum Provision: Equatable { case ready, missing, unknown }
    enum Usable: Equatable { case headers, provision, unavailable }

    struct Probe: Equatable {
        var address: String
        var client: BBPublicClient
    }

    // Current server first, then the remaining trusted servers. Hidden catalog
    // entries do not hide a trusted host from this login-time scan.
    static func candidates(current: String) -> [String] {
        var ordered: [String] = []
        if BBPublicClient.trusted(current) { ordered.append(current) }
        for address in BBPublicClient.trustedServers where !ordered.contains(address) {
            ordered.append(address)
        }
        return ordered
    }

    static func valid(_ data: Data) -> BBPublicClient? {
        BBPublicClient.decode(data)
    }

    // Reset only an unlinked remote identity that cannot be reused as-is.
    // A missing identity is left alone so login can provision a fresh one.
    static func shouldReset(identifier: String?, blob: String?, selected: String,
                            previousSelected: String, recordedServer: String?,
                            provision: Provision) -> Bool {
        guard BBLoginIdentity.existing(identifier, blob) != nil else { return false }
        guard let uuid = BBLoginIdentity.uuid(identifier) else { return true }
        if !BBLoginSerial.wasProvisionedWithSetUpSerial(uuid) { return true }
        if let recordedServer { return recordedServer != selected || provision == .missing }
        if previousSelected != selected { return true }
        return provision == .missing
    }

    static func headersRequest(_ endpoint: URL, identifier: String, blob: String) throws -> URLRequest {
        guard BBPublicClient.trusted("https://" + (endpoint.host ?? "")),
              endpoint.absoluteString == "https://" + (endpoint.host ?? "") + "/v3/get_headers",
              let uuid = BBLoginIdentity.uuid(identifier),
              let adi = Data(base64Encoded: blob), !adi.isEmpty, adi.count <= 1_048_576 else {
            throw BBLoginNotice(.sync, action: .configuration)
        }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let hex = withUnsafeBytes(of: uuid.uuid) { $0.map { String(format: "%02x", $0) }.joined() }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "identifier": hex,
            "adi_pb": adi.base64EncodedString()
        ])
        return request
    }

    static func held(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        return http.statusCode == 429 || http.value(forHTTPHeaderField: "Retry-After") != nil
    }

    static func provisionStatus(_ data: Data, response: URLResponse, endpoint: URL) -> Provision {
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { return .unknown }
        if held(response) { return .unknown }
        guard http.statusCode == 200, data.count <= 32768,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unknown }
        if let result = json["result"] as? String, result == "GetHeadersError" { return .missing }
        let keys = ["X-Apple-I-MD", "X-Apple-I-MD-M"]
        if keys.allSatisfy({ (json[$0] as? String)?.isEmpty == false }) { return .ready }
        return .unknown
    }

    static func probeProvision(selected: String, identifier: String, blob: String,
                               download: (URLRequest) async throws -> (Data, URLResponse) = headersData) async -> Provision {
        (try? await probeHeaders(selected: selected, identifier: identifier, blob: blob, download: download)) ?? .unknown
    }

    // Distinguishes a rate-limit hold from a server that cannot return Anisette data.
    static func probeHeaders(selected: String, identifier: String, blob: String,
                             download: (URLRequest) async throws -> (Data, URLResponse) = headersData) async throws -> Provision {
        guard let url = URL(string: selected + "/v3/get_headers") else { return .unknown }
        do {
            let request = try headersRequest(url, identifier: identifier, blob: blob)
            let (data, response) = try await download(request)
            if held(response) {
                let status = (response as? HTTPURLResponse)?.statusCode
                throw BBLoginNotice(.sync, status, wait: true)
            }
            return provisionStatus(data, response: response, endpoint: url)
        } catch let issue as BBLoginNotice {
            throw issue
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .unknown
        }
    }

    static func provisioningRequest(_ selected: String) throws -> URLRequest {
        guard BBPublicClient.trusted(selected),
              let url = URL(string: selected + "/v3/provisioning_session") else {
            throw BBLoginNotice(.sync, action: .configuration)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpShouldHandleCookies = false
        return request
    }

    // A reachable provisioning session is enough to know a fresh C02000010000
    // identity can be created. The probe never finishes ADI or writes adi.pb.
    static func probeProvisioningStart(selected: String) async throws -> Bool {
        let request = try provisioningRequest(selected)
        #if canImport(Darwin)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForResource = 6
        let session = URLSession(configuration: cfg, delegate: BBSelectNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let task = session.webSocketTask(with: request)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }
        do {
            let message = try await task.receive()
            try Task.checkCancellation()
            let payload: Data
            switch message {
            case .string(let text): payload = Data(text.utf8)
            case .data(let data): payload = data
            @unknown default: return false
            }
            guard payload.count <= 32768,
                  let json = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                  let result = json["result"] as? String else { return false }
            return result == "GiveIdentifier"
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let response = task.response as? HTTPURLResponse, held(response) {
                throw BBLoginNotice(.sync, response.statusCode, wait: true)
            }
            return false
        }
        #else
        _ = request
        return false
        #endif
    }

    static func headersData(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForResource = 6
        let session = URLSession(configuration: cfg, delegate: BBSelectNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        return (data, response)
    }

    @MainActor static func resetKeepingHeaders() async {
        let manager = AnisetteConfigManager.shared
        manager.anisetteAdiBlob = nil
        manager.anisetteIdentifier = nil
        BBLoginSerial.forgetProvisioned()
        BBLoginIdentity.forgetServer()
        await SideSign.AnisetteDataManager.shared.clearCache()
    }
}

private final class BBSelectNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

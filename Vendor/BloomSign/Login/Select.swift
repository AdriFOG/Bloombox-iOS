// Automatic Anisette server selection and guarded adi.pb reset for first login.
// Probes never send Apple credentials, tokens, OTP values, or account data.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum BBLoginSelect {
    enum Provision: Equatable { case ready, missing, unknown }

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

    static func provisionStatus(_ data: Data, response: URLResponse, endpoint: URL) -> Provision {
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { return .unknown }
        if http.value(forHTTPHeaderField: "Retry-After") != nil || http.statusCode == 429 { return .unknown }
        guard http.statusCode == 200, data.count <= 32768,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unknown }
        if let result = json["result"] as? String, result == "GetHeadersError" { return .missing }
        let keys = ["X-Apple-I-MD", "X-Apple-I-MD-M"]
        if keys.allSatisfy({ (json[$0] as? String)?.isEmpty == false }) { return .ready }
        return .unknown
    }

    static func probeProvision(selected: String, identifier: String, blob: String,
                               download: (URLRequest) async throws -> (Data, URLResponse) = headersData) async -> Provision {
        guard let url = URL(string: selected + "/v3/get_headers") else { return .unknown }
        do {
            let request = try headersRequest(url, identifier: identifier, blob: blob)
            let (data, response) = try await download(request)
            return provisionStatus(data, response: response, endpoint: url)
        } catch {
            return .unknown
        }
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

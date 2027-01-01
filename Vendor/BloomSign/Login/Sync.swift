// Appended to the pinned AnisetteConfigManager. Keep writes on its actor.
// Metadata-only repair remains separate from the guarded first-login enrollment.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension AnisetteConfigManager {
    func bbCommit(_ incoming: BBPublicClient, replacing before: AnisetteConfig, selected: String) -> Bool {
        guard BBLoginSync.enabled(selected), !Task.isCancelled, loadConfig() == before else { return false }
        var updated = before
        updated.clientInfo = incoming.client
        updated.userAgent = incoming.agent
        if let version = incoming.xcode { updated.customXcodeVersion = version }
        guard updated != before else { return false }
        let wasPresent = hasConfigFile()
        let previous = try? Data(contentsOf: configFileURL)
        if wasPresent {
            guard let previous, (try? JSONDecoder().decode(AnisetteConfig.self, from: previous)) != nil else { return false }
        }
        let ud = UserDefaults.standard
        let keys = ["customAnisetteClientInfo", "customAnisetteUserAgent", "customAnisetteXcodeVersion",
                    "customAnisetteDeviceID", "customAnisetteLocalUserID", "customAnisetteLocale",
                    "customAnisetteTimeZone", "customAnisetteSerialNumber", "customAnisetteRoutingInfo"]
        let original = keys.map { ud.object(forKey: $0) }
        saveConfig(updated)
        // saveConfig swallows file errors. Check the file AND the effective values.
        let disk = (try? Data(contentsOf: configFileURL)).flatMap { try? JSONDecoder().decode(AnisetteConfig.self, from: $0) }
        guard disk == updated, loadConfig() == updated, BBLoginSync.enabled(selected), !Task.isCancelled else {
            if let previous { try? previous.write(to: configFileURL, options: .atomic) }
            else if !wasPresent { deleteConfigFile() }
            for (key, value) in zip(keys, original) { ud.set(value, forKey: key) }
            return false
        }
        return true
    }
}

private final class BBNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum BBLoginSync {
    static var unlinkedAccount: Bool {
        let auth = AuthManager.shared
        return !auth.isAuthenticated && !auth.hasStoredPassword && !auth.hasStoredXcodeToken &&
            auth.currentAppleID == nil && auth.adsid == nil
    }

    static func enabled(_ selected: String) -> Bool {
        let ud = UserDefaults.standard
        return BBPublicClient.trusted(selected) && selected == ud.menuAnisetteURL &&
            !ud.useOnDeviceAnisette && !ud.isAnisetteOfflineMode &&
            !ud.bool(forKey: "AnisetteServersManager.isOfflineMode") && !AuthManager.shared.isAuthenticated
    }

    static func active(_ selected: String) async -> Bool {
        let servers = await AnisetteServersManager.shared.getActiveServerURLs()
        return enabled(selected) && servers.contains(selected)
    }

    // A single public GET. No application headers, cookies, redirects or URL supplied by a prompt.
    static func request(_ endpoint: URL) throws -> URLRequest {
        guard endpoint.absoluteString == AnisetteServersManager.defaultSource ||
                (BBPublicClient.trusted("https://" + (endpoint.host ?? "")) &&
                 endpoint.absoluteString == "https://" + (endpoint.host ?? "") + "/v3/client_info") else {
            throw BBLoginNotice(.sync, action: .configuration)
        }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpShouldHandleCookies = false
        return request
    }

    static func validate(_ response: URLResponse, endpoint: URL) throws {
        guard let http = response as? HTTPURLResponse, http.url == endpoint else {
            throw BBLoginNotice(.sync, action: .response)
        }
        let hold = http.value(forHTTPHeaderField: "Retry-After") != nil
        if hold || http.statusCode == 429 {
            BBAnisetteDiag.log("sync-http", shown: http.statusCode, url: BBAnisetteDiag.sanitize(endpoint), status: http.statusCode)
            throw BBLoginNotice(.sync, http.statusCode, wait: true)
        }
        if http.statusCode != 200 {
            BBAnisetteDiag.log("sync-http", shown: http.statusCode, url: BBAnisetteDiag.sanitize(endpoint), status: http.statusCode)
            if endpoint.absoluteString == AnisetteServersManager.defaultSource && [502, 503].contains(http.statusCode) {
                throw BBLoginNotice(.sync, http.statusCode, wait: true)
            }
            if [404, 405].contains(http.statusCode) {
                throw BBLoginNotice(.sync, action: .configuration, status: http.statusCode)
            }
            throw BBLoginNotice(.sync, http.statusCode)
        }
        guard http.expectedContentLength <= 32768 else { throw BBLoginNotice(.sync, action: .response) }
    }

    static func publicData(_ endpoint: URL) async throws -> Data {
        let request = try request(endpoint)
        BBLoginAttempt.current?.noteRequest(endpoint)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForResource = 6
        let session = URLSession(configuration: cfg, delegate: BBNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            #if canImport(FoundationNetworking)
            let (data, response) = try await session.data(for: request)
            BBLoginAttempt.current?.noteHTTP(response as? HTTPURLResponse)
            let decoded = BBPublicClient.decode(data)
            BBAnisetteDiag.logClientInfo(kind: "anisette client_info", clientInfo: decoded?.client,
                                         status: (response as? HTTPURLResponse)?.statusCode)
            try validate(response, endpoint: endpoint)
            guard data.count <= 32768 else { throw BBLoginNotice(.sync, action: .response) }
            #else
            let (bytes, response) = try await session.bytes(for: request)
            BBLoginAttempt.current?.noteHTTP(response as? HTTPURLResponse)
            try validate(response, endpoint: endpoint)
            var data = Data()
            for try await byte in bytes {
                guard data.count < 32768 else { throw BBLoginNotice(.sync, action: .response) }
                data.append(byte)
            }
            BBAnisetteDiag.logClientInfo(kind: "anisette client_info", clientInfo: BBPublicClient.decode(data)?.client,
                                         status: (response as? HTTPURLResponse)?.statusCode)
            #endif
            try Task.checkCancellation()
            return data
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            BBAnisetteDiag.log("sync", error: error, shown: error.errorCode, url: BBAnisetteDiag.sanitize(endpoint))
            throw BBLoginNotice(.sync, error.errorCode)
        }
    }

    static func fetch(_ endpoint: URL) async throws -> BBPublicClient {
        guard let values = BBPublicClient.decode(try await publicData(endpoint)) else {
            throw BBLoginNotice(.sync, action: .response)
        }
        return values
    }

    static func repair(_ selected: String, before: AnisetteConfig, check: () async throws -> Void,
                       download: (URL) async throws -> BBPublicClient = fetch) async throws -> Bool {
        guard await active(selected), let url = URL(string: selected + "/v3/client_info") else { return false }
        try await check()
        try Task.checkCancellation()
        let values: BBPublicClient
        do { values = try await download(url) }
        catch let error as URLError where error.code != .cancelled {
            BBAnisetteDiag.log("repair", error: error, shown: error.errorCode, url: BBAnisetteDiag.sanitize(url))
            throw BBLoginNotice(.sync, error.errorCode)
        }
        guard await active(selected) else { return false }
        try await check()
        try Task.checkCancellation()
        guard await AnisetteConfigManager.shared.bbCommit(values, replacing: before, selected: selected) else { return false }
        await SideSign.AnisetteDataManager.shared.clearCache()
        try await check()
        return await active(selected)
    }
}

#if canImport(ObjectiveC)
@MainActor @objc(BBLoginManualSync)
final class BBLoginManualSync: NSObject {
    @objc(runWithCheck:completion:)
    static func run(check: @escaping @MainActor @Sendable () -> Bool,
                    completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard !BBLoginPreflight.running else { completion(false); return }
        BBLoginPreflight.running = true
        Task {
            defer { BBLoginPreflight.running = false }
            let server = UserDefaults.standard.menuAnisetteURL
            let before = await AnisetteConfigManager.shared.loadConfig()
            let changed = try? await BBLoginSync.repair(server, before: before, check: {
                guard await check() else { throw CancellationError() }
            })
            completion(changed == true)
        }
    }
}
#endif

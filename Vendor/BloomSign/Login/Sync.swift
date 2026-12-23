// Appended to the pinned AnisetteConfigManager. Keep writes on its actor.
// Never reset provisioning, replace identifiers, or persist a server response.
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

    static func fetch(_ endpoint: URL) async throws -> BBPublicClient {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForResource = 12
        let session = URLSession(configuration: cfg, delegate: BBNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8))
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { throw BBLoginNotice(.sync, nil) }
        let hold = http.value(forHTTPHeaderField: "Retry-After") != nil
        guard http.statusCode == 200, !hold else { throw BBLoginNotice(.sync, http.statusCode, wait: hold) }
        guard let values = BBPublicClient.decode(data) else { throw BBLoginNotice(.sync, nil) }
        return values
    }

    static func repair(_ selected: String, before: AnisetteConfig, check: () async throws -> Void,
                       download: (URL) async throws -> BBPublicClient = fetch) async throws -> Bool {
        guard await active(selected), let url = URL(string: selected + "/v3/client_info") else { return false }
        try await check()
        try Task.checkCancellation()
        let values: BBPublicClient
        do { values = try await download(url) }
        catch let error as URLError where error.code != .cancelled { throw BBLoginNotice(.sync, error.errorCode) }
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
        Task {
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

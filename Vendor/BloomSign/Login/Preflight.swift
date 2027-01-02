// Shared by the original SideStore screen and the BloomSign XPC prompt.
// Nothing here accepts credentials, a device identifier or an auth challenge.
import Foundation

struct BBLoginPermit: Sendable {
    let selected: String
    let status: BBLoginNotice.Check
    let allowRepair: Bool
    let local = UserDefaults.standard.useOnDeviceAnisette
    let active = AuthManager.shared.isAuthenticated
    let offline = BBLoginSync.offline

    func validate() throws {
        try Task.checkCancellation()
        guard selected == UserDefaults.standard.menuAnisetteURL,
              local == UserDefaults.standard.useOnDeviceAnisette,
              active == AuthManager.shared.isAuthenticated, offline == BBLoginSync.offline
        else { throw BBLoginNotice(.sync, action: .changed) }
    }
}

extension AnisetteConfigManager {
    func bbRecoveryConfigSnapshot() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(loadConfig())
    }

    func bbEnrollmentStillValid(_ enrollment: BBLoginAttempt.RecoveryEnrollment, selected: String) -> Bool {
        !Task.isCancelled && BBLoginSync.enabled(selected) && BBLoginSync.unlinkedAccount &&
            anisetteIdentifier == enrollment.previousIdentifier &&
            anisetteAdiBlob == enrollment.previousBlob &&
            (try? bbRecoveryConfigSnapshot()) == enrollment.configSnapshot
    }

    // Called only after successful authentication, before storing the Apple
    // session. Compare the exact prior local state and rollback failed writes.
    func bbCommitEnrollment(_ enrollment: BBLoginAttempt.RecoveryEnrollment, selected: String) -> Bool {
        guard bbEnrollmentStillValid(enrollment, selected: selected) else { return false }
        let identifier = enrollment.identifier.uuidString
        let blob = enrollment.blob.base64EncodedString()
        anisetteIdentifier = identifier
        anisetteAdiBlob = blob
        guard anisetteIdentifier == identifier, anisetteAdiBlob == blob,
              BBLoginSync.enabled(selected), BBLoginSync.unlinkedAccount, !Task.isCancelled,
              (try? bbRecoveryConfigSnapshot()) == enrollment.configSnapshot else {
            anisetteIdentifier = enrollment.previousIdentifier
            anisetteAdiBlob = enrollment.previousBlob
            return false
        }
        BBLoginIdentity.rememberServer(selected)
        if let uuid = BBLoginIdentity.uuid(identifier) { BBLoginSerial.rememberProvisioned(uuid) }
        return true
    }
}

extension BBLoginSync {
    static var offline: Bool {
        UserDefaults.standard.isAnisetteOfflineMode ||
            UserDefaults.standard.bool(forKey: "AnisetteServersManager.isOfflineMode")
    }
}

extension AnisetteServersManager {
    // Avoid syncWithRemote's implicit selection of the first server. Seed an
    // empty list only from the official catalog, preserving an existing choice.
    func bbSeed(_ data: Data, selected: String) throws {
        guard loadLocalServers().isEmpty else { return }
        struct Entry: Decodable { var address: String; var isHidden: Bool? }
        struct Catalog: Decodable { var servers: [Entry] }
        let decoder = JSONDecoder()
        let items = (try? decoder.decode(Catalog.self, from: data).servers)
            ?? (try? decoder.decode([Entry].self, from: data)) ?? []
        var seen = Set<String>()
        let trusted = items.compactMap { entry -> AnisetteServerItem? in
            guard entry.isHidden != true, BBPublicClient.trusted(entry.address),
                  seen.insert(entry.address).inserted else { return nil }
            return AnisetteServerItem(name: entry.address, address: entry.address)
        }
        guard BBLoginSync.enabled(selected), seen.contains(selected),
              ["", Self.defaultSource].contains(UserDefaults.standard.menuAnisetteList) else {
            throw BBLoginNotice(.sync, action: .configuration)
        }
        try Task.checkCancellation()
        saveLocalServers(trusted)
    }

    // Login pins Anisette to the selected URL. Keep that URL visible locally.
    func bbEnsure(_ address: String) {
        guard BBPublicClient.trusted(address) else { return }
        var items = loadLocalServers()
        if items.contains(where: { $0.address == address && !$0.isHidden }) { return }
        items.removeAll { $0.address == address }
        items.append(AnisetteServerItem(name: address, address: address))
        saveLocalServers(items)
    }
}

@MainActor enum BBLoginPreflight {
    static var running = false
    typealias Choice = @MainActor (_ message: String, _ options: [String]) async throws -> Int

    // Scan trusted servers, apply the first valid Anisette reply, then decide
    // metadata and adi.pb locally. The choose callback is unused: login no
    // longer asks the user to pick a server or answer the metadata prompt.
    static func prepare(check: @MainActor () throws -> Void, choose: Choice,
                        download: (URL) async throws -> Data = BBLoginSync.publicData,
                        provision: ((String, String, String) async -> BBLoginSelect.Provision)? = nil) async throws -> BBLoginPermit {
        _ = choose
        guard !running else { throw BBLoginNotice(.sync, action: .busy) }
        running = true
        defer { running = false }
        let ud = UserDefaults.standard
        let servers = AnisetteServersManager.shared
        let config = AnisetteConfigManager.shared
        let previousSelected = ud.menuAnisetteURL
        var selected = previousSelected
        try Task.checkCancellation()
        try check()
        if !ud.useOnDeviceAnisette && !BBPublicClient.trusted(selected) {
            throw BBLoginNotice(.sync, action: .configuration)
        }
        if ud.useOnDeviceAnisette || AuthManager.shared.isAuthenticated || BBLoginSync.offline {
            return BBLoginPermit(selected: selected, status: .skipped, allowRepair: false)
        }
        guard BBLoginSync.enabled(selected) else { throw BBLoginNotice(.sync, action: .configuration) }
        func validate(_ expected: String) throws {
            try Task.checkCancellation()
            try check()
            guard ud.menuAnisetteURL == expected, BBLoginSync.enabled(expected) else {
                throw BBLoginNotice(.sync, action: .changed)
            }
        }
        func read(_ endpoint: URL, expected: String) async throws -> Data {
            try validate(expected)
            do {
                let bytes = try await download(endpoint)
                try validate(expected)
                return bytes
            } catch {
                try validate(expected)
                if error is CancellationError { throw CancellationError() }
                if let issue = error as? BBLoginNotice { throw issue }
                BBAnisetteDiag.log("preflight", error: error, shown: (error as? URLError)?.errorCode ?? (error as NSError).code,
                                   url: BBAnisetteDiag.sanitize(endpoint))
                if let network = error as? URLError {
                    if network.code == .cancelled { throw CancellationError() }
                    throw BBLoginNotice(.sync, network.errorCode)
                }
                throw BBLoginNotice(.sync, action: .response)
            }
        }
        if await servers.loadLocalServers().isEmpty,
           ["", AnisetteServersManager.defaultSource].contains(ud.menuAnisetteList),
           let catalog = URL(string: AnisetteServersManager.defaultSource) {
            let data = try await read(catalog, expected: previousSelected)
            try await servers.bbSeed(data, selected: previousSelected)
        }
        let deadline = Date().addingTimeInterval(20)
        var chosen: BBLoginSelect.Probe?
        var lastIssue: BBLoginNotice?
        for address in BBLoginSelect.candidates(current: previousSelected) {
            try Task.checkCancellation()
            try check()
            guard Date() < deadline else { break }
            guard let url = URL(string: address + "/v3/client_info") else { continue }
            do {
                let data = try await download(url)
                try validate(previousSelected)
                if let client = BBLoginSelect.valid(data) {
                    chosen = BBLoginSelect.Probe(address: address, client: client)
                    break
                }
                lastIssue = BBLoginNotice(.sync, action: .response)
            } catch is CancellationError {
                throw CancellationError()
            } catch let issue as BBLoginNotice {
                if [.offline, .changed, .busy].contains(issue.action) { throw issue }
                lastIssue = issue
            } catch let network as URLError {
                if network.code == .cancelled { throw CancellationError() }
                if network.code == .notConnectedToInternet {
                    throw BBLoginNotice(.sync, network.errorCode)
                }
                lastIssue = BBLoginNotice(.sync, network.errorCode)
            } catch {
                lastIssue = BBLoginNotice(.sync, action: .response)
            }
        }
        guard let chosen else {
            throw lastIssue ?? BBLoginNotice(.sync, action: .provider)
        }
        if chosen.address != previousSelected {
            ud.menuAnisetteURL = chosen.address
        }
        selected = chosen.address
        await servers.bbEnsure(selected)
        try validate(selected)
        guard BBPublicClient.trusted(selected) else { throw BBLoginNotice(.sync, action: .configuration) }
        let before = await config.loadConfig()
        let customized = config.hasConfigFile() || ["customAnisetteClientInfo", "customAnisetteUserAgent",
            "customAnisetteXcodeVersion"].contains { ud.object(forKey: $0) != nil }
        let matches = chosen.client.matches(before)
        // Keep installer/user headers when they already exist. Fresh installs
        // without custom metadata still take the server's public values, because
        // empty or stale defaults can break the first Apple request.
        let keep = !matches && customized
        try validate(selected)
        let status: BBLoginNotice.Check
        if matches || keep {
            status = keep ? .kept : .unchanged
        } else {
            guard await config.bbCommit(chosen.client, replacing: before, selected: selected) else {
                throw BBLoginNotice(.sync, action: .configuration)
            }
            await SideSign.AnisetteDataManager.shared.clearCache()
            status = .updated
        }
        try validate(selected)
        if BBLoginSync.unlinkedAccount {
            let identifier = config.anisetteIdentifier
            let blob = config.anisetteAdiBlob
            var state = BBLoginSelect.Provision.unknown
            if BBLoginIdentity.existing(identifier, blob) != nil,
               let identifier, let blob,
               BBLoginIdentity.recordedServer() == nil || BBLoginIdentity.recordedServer() == selected,
               previousSelected == selected || BBLoginIdentity.recordedServer() == selected {
                if let provision {
                    state = await provision(selected, identifier, blob)
                } else {
                    state = await BBLoginSelect.probeProvision(selected: selected, identifier: identifier, blob: blob)
                }
                try validate(selected)
            }
            if BBLoginSelect.shouldReset(identifier: identifier, blob: blob, selected: selected,
                                         previousSelected: previousSelected,
                                         recordedServer: BBLoginIdentity.recordedServer(),
                                         provision: state) {
                await BBLoginSelect.resetKeepingHeaders()
            } else if BBLoginIdentity.existing(identifier, blob) != nil {
                BBLoginIdentity.rememberServer(selected)
            }
        }
        try validate(selected)
        return BBLoginPermit(selected: selected, status: status, allowRepair: !customized && !keep)
    }
}

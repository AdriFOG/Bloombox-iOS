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
}

@MainActor enum BBLoginPreflight {
    static var running = false
    typealias Choice = @MainActor (_ message: String, _ options: [String]) async throws -> Int

    // At most one explicit provider change, only before starting authentication.
    static func prepare(check: @MainActor () throws -> Void, choose: Choice,
                        download: (URL) async throws -> Data = BBLoginSync.publicData) async throws -> BBLoginPermit {
        guard !running else { throw BBLoginNotice(.sync, action: .busy) }
        running = true
        defer { running = false }
        let ud = UserDefaults.standard
        let servers = AnisetteServersManager.shared
        let config = AnisetteConfigManager.shared
        var selected = ud.menuAnisetteURL
        try Task.checkCancellation()
        try check()
        if !ud.useOnDeviceAnisette && !BBPublicClient.trusted(selected) {
            throw BBLoginNotice(.sync, action: .configuration)
        }
        if ud.useOnDeviceAnisette || AuthManager.shared.isAuthenticated || BBLoginSync.offline {
            return BBLoginPermit(selected: selected, status: .skipped, allowRepair: false)
        }
        guard BBLoginSync.enabled(selected) else { throw BBLoginNotice(.sync, action: .configuration) }
        let language = Locale.preferredLanguages.first ?? "en"
        func t(_ es: String, _ en: String, _ pt: String) -> String {
            language.hasPrefix("es") ? es : (language.hasPrefix("pt") ? pt : en)
        }
        func validate() throws {
            try Task.checkCancellation()
            try check()
            guard BBLoginSync.enabled(selected) else { throw BBLoginNotice(.sync, action: .changed) }
        }
        func read(_ endpoint: URL) async throws -> Data {
            try validate()
            do {
                let bytes = try await download(endpoint)
                try validate()
                return bytes
            } catch {
                try validate()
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
            let data = try await read(catalog)
            try await servers.bbSeed(data, selected: selected)
        }
        let before = await config.loadConfig()
        let customized = config.hasConfigFile() || ["customAnisetteClientInfo", "customAnisetteUserAgent",
            "customAnisetteXcodeVersion"].contains { ud.object(forKey: $0) != nil }
        for pass in 0...1 {
            guard await BBLoginSync.active(selected), let url = URL(string: selected + "/v3/client_info") else {
                throw BBLoginNotice(.sync, action: .configuration)
            }
            let data: Data
            do { data = try await read(url) }
            catch let issue as BBLoginNotice where issue.action == .provider && pass == 0 {
                let addresses = await servers.getActiveServerURLs()
                let options = Set(addresses.filter { $0 != selected && BBPublicClient.trusted($0) }).sorted()
                guard !options.isEmpty else { throw issue }
                try validate()
                let save = t("Guardar y usar", "Save and use", "Salvar e usar")
                let index = try await choose(issue.message(language), options.map { save + " " + $0 })
                let current = await servers.getActiveServerURLs()
                try validate()
                guard options.indices.contains(index), current.contains(options[index]), current.contains(selected)
                else { throw BBLoginNotice(.sync, action: .changed) }
                selected = options[index]
                ud.menuAnisetteURL = selected
                try validate()
                continue
            }
            guard let values = BBPublicClient.decode(data) else { throw BBLoginNotice(.sync, action: .response) }
            let matches = values.matches(before)
            var keep = false
            if !matches && customized {
                let question = t("¿Actualizar los metadatos públicos de Anisette?",
                                 "Update public Anisette metadata?", "Atualizar os metadados públicos do Anisette?")
                let decision = try await choose(question, [t("Actualizar", "Update", "Atualizar"),
                                                           t("Conservar mis ajustes", "Keep my settings", "Manter meus ajustes")])
                guard decision == 0 || decision == 1 else { throw CancellationError() }
                keep = decision == 1
            }
            guard await BBLoginSync.active(selected), await config.loadConfig() == before else {
                throw BBLoginNotice(.sync, action: .changed)
            }
            try validate()
            if matches || keep {
                return BBLoginPermit(selected: selected, status: keep ? .kept : .unchanged,
                                     allowRepair: pass == 0 && !customized && !keep)
            }
            guard await config.bbCommit(values, replacing: before, selected: selected) else {
                throw BBLoginNotice(.sync, action: .configuration)
            }
            await SideSign.AnisetteDataManager.shared.clearCache()
            try validate()
            return BBLoginPermit(selected: selected, status: .updated, allowRepair: pass == 0 && !customized)
        }
        throw BBLoginNotice(.sync, action: .configuration)
    }
}

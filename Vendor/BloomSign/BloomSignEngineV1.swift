
// BloomSign source API v1. Added by BloomBox to the pinned upstream source.
// Copyright (c) BloomBox contributors. AGPL-3.0-or-later.
import Foundation
import UIKit
import SideSign
import CryptoKit

@MainActor
@objc(BloomSignEngineV1)
final class BloomSignEngineV1: NSObject {
    private static var busy = false

    @objc(login:progress:prompt:completion:)
    static func login(_ operation: String, progress: @escaping @Sendable (Double) -> Void,
                      prompt: @escaping BloomSignAuthPrompt,
                      completion: @escaping @Sendable (String?) -> Void) {
        guard !busy else { completion("busy"); return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await DatabaseManager.shared.start()
                let handler = BloomSignAuthHandler(prompt: prompt)
                if operation.hasPrefix("certificate-file:"),
                   let id = UUID(uuidString: String(operation.dropFirst("certificate-file:".count))) {
                    try await certificateFile(id: id, handler: handler)
                    progress(1)
                    completion(nil)
                    return
                }
                guard operation == "account-login", !AuthManager.shared.isAuthenticated else { completion("already-linked"); return }
                let context = StandaloneOperationContext(steps: .signIn, dbBackgroundContext: DatabaseManager.shared.persistentContainer.newBackgroundContext())
                let signIn = try SignInOperation(context: context, signInHandler: handler, anisetteServerHandler: handler)
                progress(0.15)
                let result = try await signIn.execute()
                guard AuthManager.shared.isAuthenticated, result.certificate != nil,
                      UserDefaults.standard.isDeviceRegistered else { completion("setup-incomplete"); return }
                do {
                    _ = try await SignInOperation.bbPortal { try await DeveloperPortalProxy.shared.fetchAppIDs() }
                } catch let notice as BBLoginNotice {
                    await handler.handleSignInResult(.failure(notice))
                    throw notice
                }
                progress(1)
                completion(nil)
            } catch is CancellationError where operation == "account-login" {
                completion("login-cancelled")
            } catch is BBLoginNotice where operation == "account-login" {
                completion("login-reported")
            } catch { completion("login-not-confirmed") }
        }
    }

    @objc(execute:progress:completion:)
    static func execute(_ operation: String, progress: @escaping @Sendable (Double) -> Void,
                        completion: @escaping @Sendable (String?) -> Void) {
        guard !busy else { completion("busy"); return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await DatabaseManager.shared.start()
                if operation == "configure" {
                    // Startup hook has already applied allowlisted preference commands.
                } else if operation == "refresh" {
                    guard AuthManager.shared.isAuthenticated else { completion("account"); return }
                    do {
                        try await refresh(progress: progress)
                    } catch {
                        // A batch may have renewed some apps before another failed.
                        // Publish the actual stored dates before reporting a failure.
                        // Callers inspect the dates and MUST NOT retry a partial batch.
                        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
                        await WidgetDataManager.publishCurrentInstalledApps(in: context)
                        completion(Self.isLocalVPNConnectivityFailure(error)
                            ? "vpn-connection" : "refresh-not-confirmed")
                        return
                    }
                    let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
                    await WidgetDataManager.publishCurrentInstalledApps(in: context)
                } else if operation == "refresh-status" {
                    let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
                    await WidgetDataManager.publishCurrentInstalledApps(in: context)
                } else if operation.hasPrefix("inventory:"),
                          let id = UUID(uuidString: String(operation.dropFirst("inventory:".count))) {
                    guard AuthManager.shared.isAuthenticated else { completion("account"); return }
                    try await inventory(id: id)
                } else if operation.hasPrefix("sources:"),
                          let id = UUID(uuidString: String(operation.dropFirst("sources:".count))) {
                    try await sources(id: id)
                } else if operation.hasPrefix("source-add:"),
                          let id = UUID(uuidString: String(operation.dropFirst("source-add:".count))) {
                    try await changeSource(id: id, adding: true)
                    try await sources(id: id)
                } else if operation.hasPrefix("source-remove:"),
                          let id = UUID(uuidString: String(operation.dropFirst("source-remove:".count))) {
                    try await changeSource(id: id, adding: false)
                    try await sources(id: id)
                } else if operation.hasPrefix("pairing:"),
                          let id = UUID(uuidString: String(operation.dropFirst("pairing:".count))) {
                    try importRemotePairing(id: id)
                } else if operation.hasPrefix("account-profile:"),
                          let id = UUID(uuidString: String(operation.dropFirst("account-profile:".count))) {
                    try await accountProfile(id: id, verify: false)
                } else if operation.hasPrefix("account-profile-check:"),
                          let id = UUID(uuidString: String(operation.dropFirst("account-profile-check:".count))) {
                    try await accountProfile(id: id, verify: true)
                } else if operation == "account-check" {
                    guard AuthManager.shared.isAuthenticated else { completion("account"); return }
                    _ = try await DeveloperPortalProxy.shared.fetchAppIDs()
                } else if operation == "account-signout" {
                    await AuthManager.shared.signOut(keepCertificate: true)
                    guard !AuthManager.shared.isAuthenticated else { throw CocoaError(.fileWriteUnknown) }
                } else if operation.hasPrefix("manage:"),
                          let id = UUID(uuidString: String(operation.dropFirst("manage:".count))) {
                    do {
                        try await manage(id: id, progress: progress)
                    } catch {
                        // Even a failed single-app refresh may have signed the
                        // target before reporting a transport error. Publish
                        // current dates BEFORE returning "vpn-connection":
                        // BloomBox checks that the expiry did not change.
                        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
                        await WidgetDataManager.publishCurrentInstalledApps(in: context)
                        completion(Self.isLocalVPNConnectivityFailure(error)
                            ? "vpn-connection" : "engine-error")
                        return
                    }
                } else if operation.hasPrefix("install:"),
                          let id = UUID(uuidString: String(operation.dropFirst("install:".count))) {
                    guard AuthManager.shared.isAuthenticated else { completion("account"); return }
                    let file = try sourceRoot().appendingPathComponent("BloomSign-install-" + id.uuidString + ".ipa")
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                    guard info.isRegularFile == true, info.isSymbolicLink == false,
                          let size = info.fileSize, size > 0, size <= 2_147_483_648 else { throw CocoaError(.fileReadCorruptFile) }
                    try await AppManager.shared.bloomSignInstall(id: id, url: file, progress: progress)
                    let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
                    await WidgetDataManager.publishCurrentInstalledApps(in: context)
                } else {
                    completion("unsupported"); return
                }
                progress(1)
                completion(nil)
            } catch {
                // Do not return authentication details, server payloads or credentials.
                completion("engine-error")
            }
        }
    }

    /// Only classify actual *device/local VPN* failures as recoverable.
    /// Apple ID, signing profiles, certificates, pairing and general internet
    /// errors must NEVER automatically retry a signing operation.
    private static func isLocalVPNConnectivityFailure(_ error: Error) -> Bool {
        guard let failure = error as? OperationError else { return false }
        switch failure {
        case .noVPN, .invalidVPN:
            return true
        case .noDevice, .notReachable:
            // An endpoint is a VPN endpoint only in Local VPN mode.
            return UserDefaults.standard.useLocalVPN
        default:
            return false
        }
    }

    private static func refresh(progress: @escaping @Sendable (Double) -> Void) async throws {
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let apps = await context.perform { InstalledApp.fetchAppsForRefreshingAll(in: context) }
        var observation: NSKeyValueObservation?
        defer { observation?.invalidate() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            do {
                let operation = try AppManager.shared.backgroundRefresh(apps, presentsNotifications: false) { result in
                    do {
                        for (_, value) in try result.get() { _ = try value.get() }
                        continuation.resume()
                    } catch { continuation.resume(throwing: error) }
                }
                operation.ignoresServerNotFoundError = false
                observation = operation.progress.observe(\.fractionCompleted, options: [.initial, .new]) { p, _ in
                    progress(p.fractionCompleted)
                }
            } catch { continuation.resume(throwing: error) }
        }
    }

    // Read only the active account/team. The full email stays inside the signer.
    private static func accountProfile(id: UUID, verify: Bool) async throws {
        guard AuthManager.shared.isAuthenticated,
              let currentEmail = AuthManager.shared.currentAppleID else { throw OperationError.notAuthenticated }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let account = try await context.perform {
            guard let account = DatabaseManager.shared.activeAccount(in: context),
                  account.appleID.caseInsensitiveCompare(currentEmail) == .orderedSame else {
                throw OperationError.notAuthenticated
            }
            let team = DatabaseManager.shared.activeTeam(in: context)
            let ownTeam = team.flatMap { $0.account?.identifier == account.identifier ? $0 : nil }
            let type: String
            switch ownTeam?.type {
            case .free?: type = "free"
            case .individual?: type = "individual"
            case .organization?: type = "organization"
            default: type = "unknown"
            }
            return (String(account.localizedName.prefix(256)),
                    ownTeam.map { String($0.name.prefix(256)) },
                    ownTeam.map { String($0.identifier.prefix(256)) }, type)
        }
        let parts = currentEmail.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
              parts[1].count <= 310 else { throw CocoaError(.fileReadCorruptFile) }
        let prefix = parts[0].count > 3 ? String(parts[0].prefix(2)) : ""
        var payload: [String: Any] = [
            "id": id.uuidString,
            "name": account.0,
            "maskedEmail": prefix + "•••@" + String(parts[1]),
            "teamType": account.3,
            "localCertificates": CertificateManager.shared.getAllLocalCertificates().count
        ]
        if let name = account.1 { payload["teamName"] = name }
        if let teamID = account.2 { payload["teamID"] = teamID }
        if verify {
            // Successful authenticated portal request is required before claiming verification.
            let ids = try await DeveloperPortalProxy.shared.fetchAppIDs()
            payload["appIDCount"] = ids.count
            payload["validatedAt"] = Date().timeIntervalSinceReferenceDate
            if let devices = try? await DeveloperPortalProxy.shared.fetchDevices(types: .all) {
                payload["devices"] = devices.map { String($0.name.prefix(128)) }
                    .filter { !$0.isEmpty }.sorted().prefix(500).map { $0 }
            }
            if let certificates = try? await DeveloperPortalProxy.shared.fetchCertificates() {
                payload["remoteCertificates"] = certificates.count
            }
        }
        let bytes = try JSONSerialization.data(withJSONObject: payload)
        guard bytes.count <= 131_072 else { throw CocoaError(.fileWriteOutOfSpace) }
        try bytes.write(to: sourceRoot().appendingPathComponent("BloomSign-account-profile-" + id.uuidString + ".json"),
                        options: [.atomic, .completeFileProtection])
    }

    private static func inventory(id: UUID) async throws {
        _ = try await AuthManager.shared.getAuthenticatedTeam()
        // Read-only calls through SideStore's own authenticated portal API.
        let certs = try await DeveloperPortalProxy.shared.fetchCertificates()
        let profiles = try await DeveloperPortalProxy.shared.listProvisioningProfiles()
        let devices = try await DeveloperPortalProxy.shared.fetchDevices(types: .all)
        let ids = try await DeveloperPortalProxy.shared.fetchAppIDs()
        guard let root = FileManager.default.altstoreSharedDirectory else { throw CocoaError(.fileNoSuchFile) }
        let result: [String: Any] = [
            "id": id.uuidString,
            "certificates": certs.map { String($0.name.prefix(128)) }.sorted().prefix(500).map { $0 },
            "profiles": profiles.map { String($0.name.prefix(128)) }.sorted().prefix(500).map { $0 },
            "devices": devices.map { String($0.name.prefix(128)) }.sorted().prefix(500).map { $0 },
            "appIDs": ids.map { String($0.name.prefix(128)) }.sorted().prefix(500).map { $0 },
            "truncated": [certs.count, profiles.count, devices.count, ids.count].contains { $0 > 500 }
        ]
        let data = try JSONSerialization.data(withJSONObject: result)
        guard data.count <= 1_048_576 else { throw CocoaError(.fileWriteOutOfSpace) }
        let url = root.appendingPathComponent("BloomSign-inventory-" + id.uuidString + ".json")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    // Only public HTTPS source URLs, no credentials, query tokens or fragments.
    private static func publicSourceURL(_ value: String) -> URL? {
        guard value.utf8.count <= 2048,
              let parts = URLComponents(string: value),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port == nil || parts.port == 443 else { return nil }
        return parts.url
    }

    private static func sourceRoot() throws -> URL {
        guard let root = FileManager.default.altstoreSharedDirectory else { throw CocoaError(.fileNoSuchFile) }
        return root
    }

    private static func boundedFile(_ url: URL, maximum: Int) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= maximum else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: maximum + 1), bytes.count <= maximum else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return bytes
    }

    private static func sources(id: UUID) async throws {
        struct Row: Codable, Sendable {
            let name: String
            let url: String
            let removable: Bool
        }
        struct Reply: Codable {
            let id: UUID
            let sources: [Row]
            let omitted: Int
        }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let (rows, omitted) = try await context.perform {
            let stored = try context.fetch(Source.fetchRequest())
            let visible = stored.compactMap { source -> Row? in
                let value = source.sourceURL.absoluteString
                guard let parts = URLComponents(string: value), value.utf8.count <= 2048,
                      parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false,
                      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
                      parts.port == nil || parts.port == 443 else { return nil }
                return Row(name: String(source.name.prefix(128)), url: value, removable: source.identifier != Source.altStoreIdentifier)
            }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return (Array(visible.prefix(500)), stored.count - min(visible.count, 500))
        }
        let bytes = try JSONEncoder().encode(Reply(id: id, sources: rows, omitted: omitted))
        guard bytes.count <= 2_097_152 else { throw CocoaError(.fileWriteOutOfSpace) }
        try bytes.write(to: sourceRoot().appendingPathComponent("BloomSign-sources-" + id.uuidString + ".json"),
                        options: [.atomic, .completeFileProtection])
    }

    private static func changeSource(id: UUID, adding: Bool) async throws {
        let file = try sourceRoot().appendingPathComponent("BloomSign-source-request-" + id.uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try boundedFile(file, maximum: 8192)
        struct Request: Decodable { let id: UUID; let url: String }
        let request = try JSONDecoder().decode(Request.self, from: data)
        guard request.id == id, let url = publicSourceURL(request.url) else { throw CocoaError(.fileReadCorruptFile) }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        if adding {
            // User already explicitly confirmed trusting this exact URL in BloomBox.
            let source = try await AppManager.shared.fetchSource(sourceURL: url, managedObjectContext: context)
            let exists = try await source.isAdded()
            guard !exists else { throw CocoaError(.fileWriteFileExists) }
            try await context.perform { try context.save() }
            NotificationCenter.default.post(name: AppManager.didAddSourceNotification, object: source)
        } else {
            try await context.perform {
                let all = try context.fetch(Source.fetchRequest())
                guard let source = all.first(where: { $0.sourceURL.absoluteString == url.absoluteString }),
                      source.identifier != Source.altStoreIdentifier else { throw CocoaError(.fileWriteNoPermission) }
                context.delete(source)
                try context.save()
            }
            // Existing installed apps are not uninstalled by source removal.
            NotificationCenter.default.post(name: AppManager.didRemoveSourceNotification, object: nil)
        }
    }

    private static func importRemotePairing(id: UUID) throws {
        // Staged inside the signer's own private Documents, never in the shared group.
        let root = FileManager.default.documentsDirectory
        let file = root.appendingPathComponent("BloomSign-pairing-" + id.uuidString + ".plist")
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try boundedFile(file, maximum: 2_000_000)
        guard let content = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        let manager = PairingFileManager.shared
        let record = try manager.parse(content: content, preferred: .rppairing)
        guard record.mode == .rppairing else { throw CocoaError(.fileReadCorruptFile) }
        let destination = manager.pairingFileURL(for: .rppairing)
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: destination.path)) != nil {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        // Atomic replacement; unlike the upstream delete-then-write path, a failed write retains the old file.
        try data.write(to: destination, options: [.atomic, .completeFileProtection])
        guard try boundedFile(destination, maximum: 2_000_000) == data else { throw CocoaError(.fileWriteUnknown) }
        manager.persistedActiveProtocol = .rppairing
        manager.preferredProtocol = .rppairing
        UserDefaults.standard.isPairingReset = false
        guard UserDefaults.standard.synchronize() else { throw CocoaError(.fileWriteUnknown) }
    }

    private struct ManagementRequest: Decodable {
        let id: UUID
        let action: String
        let target: String?
    }
    private struct ManagementRow: Codable {
        let id: String
        let name: String
        let active: Bool
    }
    private struct ManagementReply: Codable {
        let id: UUID
        let certificates: [ManagementRow]
        let servers: [ManagementRow]
        let profiles: [ManagementRow]
        let remoteCertificates: [ManagementRow]
    }
    // Certificate serials are used by upstream as local key passwords. Only
    // opaque digests leave the engine, never serials, private keys or passwords.
    private static func token(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private static func manage(id: UUID, progress: @escaping @Sendable (Double) -> Void) async throws {
        let root = try sourceRoot()
        let requestURL = root.appendingPathComponent("BloomSign-manage-request-" + id.uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: requestURL) }
        let req = try JSONDecoder().decode(ManagementRequest.self, from: boundedFile(requestURL, maximum: 8192))
        guard req.id == id, (req.target?.utf8.count ?? 0) <= 512 else { throw CocoaError(.fileReadCorruptFile) }
        let certManager = CertificateManager.shared
        switch req.action {
        case "list":
            break
        case "app-refresh", "app-refresh-host", "app-activate", "app-deactivate", "app-backup", "app-restore", "app-delete":
            guard AuthManager.shared.isAuthenticated, let target = req.target else { throw OperationError.notAuthenticated }
            try await AppManager.shared.bloomSignManageApp(id: id, target: target, action: req.action, progress: progress)
            let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
            await WidgetDataManager.publishCurrentInstalledApps(in: context)
        case "certificate-activate":
            guard AuthManager.shared.isAuthenticated, let target = req.target,
                  let cert = certManager.getAllLocalCertificates().first(where: { token($0.serialNumber) == target }) else {
                throw OperationError.notAuthenticated
            }
            try certManager.setActiveCertificate(cert)
            guard try certManager.loadActiveCertificate()?.serialNumber == cert.serialNumber else { throw CocoaError(.fileWriteUnknown) }
        case "certificate-create":
            guard AuthManager.shared.isAuthenticated else { throw OperationError.notAuthenticated }
            let cert = try await DeveloperPortalProxy.shared.createCertificate(machineName: "BloomBox", type: .development)
            certManager.saveCertificate(cert)
            guard certManager.getLocalCertificate(serialNumber: cert.serialNumber) != nil else { throw CocoaError(.fileWriteUnknown) }
        case "certificate-delete", "certificate-revoke":
            guard let target = req.target else { throw OperationError.cancelled }
            if req.action == "certificate-delete" {
                guard let cert = certManager.getAllLocalX509Certificates().first(where: { token($0.serialNumber) == target }) else { throw OperationError.cancelled }
                try await protectCertificate(cert.serialNumber)
                certManager.deleteCertificate(serialNumber: cert.serialNumber)
                guard certManager.getLocalX509Certificate(serialNumber: cert.serialNumber) == nil else { throw CocoaError(.fileWriteUnknown) }
            } else {
                guard AuthManager.shared.isAuthenticated,
                      let cert = try await DeveloperPortalProxy.shared.fetchCertificates().first(where: { token($0.serialNumber) == target }) else { throw OperationError.cancelled }
                try await protectCertificate(cert.serialNumber)
                guard try await DeveloperPortalProxy.shared.revokeCertificate(cert) else { throw CocoaError(.fileWriteUnknown) }
            }
        case "profile-import":
            let file = FileManager.default.documentsDirectory.appendingPathComponent("BloomSign-asset-" + id.uuidString + ".mobileprovision")
            defer { try? FileManager.default.removeItem(at: file) }
            let bytes = try boundedFile(file, maximum: 4_194_304)
            let profile = try ALTProvisioningProfile(data: bytes)
            guard profile.expirationDate > Date(), ProfileManager.shared.getProfile(uuid: profile.uuid) == nil else { throw OperationError.cancelled }
            _ = try ProfileManager.shared.importProfile(data: bytes)
            guard ProfileManager.shared.getProfile(uuid: profile.uuid) != nil else { throw CocoaError(.fileWriteUnknown) }
        case "profile-delete":
            guard let target = req.target, let uuid = UUID(uuidString: target),
                  ProfileManager.shared.getProfile(uuid: uuid) != nil,
                  ProfileManager.shared.getAppsUsingProfile(uuid: uuid).isEmpty else { throw OperationError.cancelled }
            ProfileManager.shared.deleteProfile(uuid: uuid)
            guard ProfileManager.shared.getProfile(uuid: uuid) == nil else { throw CocoaError(.fileWriteUnknown) }
        case "profile-assign", "profile-unassign":
            guard let target = req.target else { throw OperationError.cancelled }
            let parts = target.components(separatedBy: "|")
            let bundle = parts[0]
            guard !bundle.isEmpty, !bundle.isAltStoreAppID,
                  !["com.sidestore", "com.rileytestut.altstore", "com.kdt.livecontainer", "com.bloombox", "org.bloombox"].contains(where: { bundle.lowercased().hasPrefix($0) }) else { throw OperationError.cancelled }
            let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
            let exists = try await context.perform {
                let request = InstalledApp.fetchRequest()
                request.predicate = NSPredicate(format: "bundleIdentifier == %@", bundle)
                return try context.count(for: request) == 1
            }
            guard exists else { throw OperationError.cancelled }
            if req.action == "profile-assign" {
                guard parts.count == 2, let profile = ProfileManager.shared.getProfile(uuidString: parts[1]),
                      ProfileManager.shared.isProfileReadyToSign(profile) else { throw OperationError.cancelled }
                ProfileManager.shared.setAssignedProfile(profile, for: bundle)
                guard ProfileManager.shared.getAssignedProfile(for: bundle)?.uuid == profile.uuid else { throw CocoaError(.fileWriteUnknown) }
            } else {
                guard parts.count == 1 else { throw OperationError.cancelled }
                ProfileManager.shared.setAssignedProfile(nil, for: bundle)
                guard ProfileManager.shared.getAssignedProfile(for: bundle) == nil else { throw CocoaError(.fileWriteUnknown) }
            }
        case "certificate-list-remote":
            guard AuthManager.shared.isAuthenticated else { throw OperationError.cancelled }
        case "anisette-sync":
            _ = try await AnisetteServersManager.shared.syncWithRemote()
        case "anisette-select":
            let servers = await AnisetteServersManager.shared.loadLocalServers()
            guard let target = req.target,
                  let server = servers.first(where: { !$0.isHidden && token($0.address) == target }),
                  publicSourceURL(server.address) != nil else { throw CocoaError(.fileReadCorruptFile) }
            UserDefaults.standard.menuAnisetteURL = server.address
            guard UserDefaults.standard.synchronize() else { throw CocoaError(.fileWriteUnknown) }
        case "anisette-choice":
            guard let target = req.target, BBWizardAnisetteChoice.save(target),
                  UserDefaults.standard.synchronize() else { throw CocoaError(.fileWriteUnknown) }
        case "anisette-reset":
            // Same guarded reset as login recovery: headers, certificates,
            // pairing data and account credentials stay in place.
            let headers = await AnisetteConfigManager.shared.loadConfig()
            await BBLoginSelect.resetKeepingHeaders()
            let kept = await AnisetteConfigManager.shared.loadConfig()
            guard AnisetteConfigManager.shared.anisetteIdentifier == nil,
                  AnisetteConfigManager.shared.anisetteAdiBlob == nil,
                  kept.clientInfo == headers.clientInfo,
                  kept.userAgent == headers.userAgent else { throw CocoaError(.fileWriteUnknown) }
        default:
            throw OperationError.cancelled
        }
        let active = certManager.activeCertificate?.serialNumber
        let certificates = certManager.getAllLocalCertificates().map {
            ManagementRow(id: token($0.serialNumber), name: String($0.name.prefix(128)), active: $0.serialNumber == active)
        }
        let servers = await AnisetteServersManager.shared.loadLocalServers()
        let selected = UserDefaults.standard.menuAnisetteURL
        let visible = servers.filter { !$0.isHidden && publicSourceURL($0.address) != nil }.map {
            ManagementRow(id: token($0.address), name: String(($0.name + " · " + $0.address).prefix(256)), active: $0.address == selected)
        }
        let profiles = ProfileManager.shared.getAllLocalProfiles().map {
            ManagementRow(id: $0.uuid.uuidString, name: String($0.name.prefix(128)), active: ProfileManager.shared.isProfileReadyToSign($0))
        }
        var remote: [ManagementRow] = []
        if req.action == "certificate-list-remote" || req.action == "certificate-revoke" {
            let fetched = try await DeveloperPortalProxy.shared.fetchCertificates()
            remote = fetched.map { ManagementRow(id: token($0.serialNumber), name: String($0.name.prefix(128)), active: $0.serialNumber == active) }
        }
        let reply = ManagementReply(id: id, certificates: Array(certificates.prefix(500)), servers: Array(visible.prefix(500)), profiles: Array(profiles.prefix(500)), remoteCertificates: Array(remote.prefix(500)))
        let data = try JSONEncoder().encode(reply)
        guard data.count <= 1_048_576 else { throw CocoaError(.fileWriteOutOfSpace) }
        try data.write(to: root.appendingPathComponent("BloomSign-manage-reply-" + id.uuidString + ".json"), options: [.atomic, .completeFileProtection])
    }

    private static func protectCertificate(_ serial: String) async throws {
        guard CertificateManager.shared.activeCertificate?.serialNumber.caseInsensitiveCompare(serial) != .orderedSame else { throw OperationError.cancelled }
        // Protect the certificate currently signing the host and any registered app.
        if let hostSerial = Bundle.main.object(forInfoDictionaryKey: Bundle.Info.certificateID) as? String,
           hostSerial.caseInsensitiveCompare(serial) == .orderedSame { throw OperationError.cancelled }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let inUse = try await context.perform {
            let request = InstalledApp.fetchRequest()
            request.predicate = NSPredicate(format: "certificateSerialNumber ==[c] %@", serial)
            return try context.count(for: request) > 0
        }
        guard !inUse else { throw OperationError.cancelled }
    }

    private struct CertificateFileRequest: Codable {
        let id: UUID
        let action: String
        let target: String?
    }
    private static func certificateFile(id: UUID, handler: BloomSignAuthHandler) async throws {
        let root = FileManager.default.documentsDirectory
        let reqURL = root.appendingPathComponent("BloomSign-asset-" + id.uuidString + ".json")
        let p12URL = root.appendingPathComponent("BloomSign-asset-" + id.uuidString + ".p12")
        defer { try? FileManager.default.removeItem(at: reqURL) }
        let request = try JSONDecoder().decode(CertificateFileRequest.self, from: boundedFile(reqURL, maximum: 8192))
        guard request.id == id else { throw OperationError.cancelled }
        let manager = CertificateManager.shared
        if request.action == "import" {
            defer { try? FileManager.default.removeItem(at: p12URL) }
            let bytes = try boundedFile(p12URL, maximum: 4_194_304)
            let password = try await handler.assetPassword(exporting: false)
            let cert = try CertificateManager.parse(bytes, password: password.isEmpty ? nil : password)
            guard manager.getLocalCertificate(serialNumber: cert.serialNumber) == nil else { throw OperationError.cancelled }
            // Confirm a usable signable PKCS12 can be encoded before caching.
            _ = try CertificateManager.convert(cert, password: cert.serialNumber)
            manager.saveCertificate(cert)
            guard manager.getLocalCertificate(serialNumber: cert.serialNumber) != nil else { throw CocoaError(.fileWriteUnknown) }
        } else if request.action == "export", let target = request.target,
                  let cert = manager.getAllLocalCertificates().first(where: { token($0.serialNumber) == target }) {
            let password = try await handler.assetPassword(exporting: true)
            guard password.count >= 12 else { throw OperationError.cancelled }
            let bytes = try CertificateManager.convert(cert, password: password)
            guard !bytes.isEmpty, bytes.count <= 4_194_304 else { throw CocoaError(.fileWriteOutOfSpace) }
            try bytes.write(to: p12URL, options: [.withoutOverwriting, .completeFileProtection])
        } else { throw OperationError.cancelled }
    }
}

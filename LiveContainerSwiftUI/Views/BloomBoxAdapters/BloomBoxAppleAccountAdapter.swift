import Foundation
import SwiftUI
import Darwin
import UIKit
import Security

/// Check existence only, never retrieve credential values or query passwords.
@MainActor
enum BloomBoxAppleAccount {
    private static func presence(_ account: String) -> BloomBoxAccountPolicy.Presence {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.kdt.livecontainer",
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: false,
            kSecReturnAttributes as String: false,
            kSecReturnRef as String: false
        ]
        switch SecItemCopyMatching(query as CFDictionary, nil) {
        case errSecSuccess: return .present
        case errSecItemNotFound: return .absent
        default: return .unknown
        }
    }

    // Host-only JIT-less setup; keep the SwiftUI account screen independent
    // from LCUtils, as required by the module boundary checks.
    @discardableResult
    static func importBundledJITLessCertificate() -> Bool {
        LCUtils.bloomBoxImportBundledJITLessCertificate()
    }

    static func state() -> BloomBoxAccountPolicy.State {
        guard UserDefaults.sideStoreExist() else { return .unavailable }
        return BloomBoxAccountPolicy.state(available: true,
            email: presence("appleIDEmailAddress"),
            token: presence("appleIDXcodeToken"),
            adsid: presence("appleIDAdsid"))
    }

    /// Use the original bundled SideStore login and 2FA, not a replica form.
    static func open(mode: String) async throws {
        guard UserDefaults.sideStoreExist() else {
            throw NSError(domain: "BloomBoxAccount", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "SideStore is not included in this build."])
        }
        guard BloomBoxAccountPolicy.Destination(rawValue: mode) != nil else {
            throw CocoaError(.featureUnsupported)
        }
        let defaults = LCUtils.appGroupUserDefault
        let request = BloomBoxAccountPolicy.request(mode: mode)
        defaults.set(request, forKey: BloomBoxAccountPolicy.requestKey)
        defaults.synchronize()
        do {
            let app = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared)
            try await app.runApp(multitask: false, bundleIdOverride: "builtinSideStore")
        } catch {
            let current = defaults.dictionary(forKey: BloomBoxAccountPolicy.requestKey)?["id"] as? String
            if current == (request["id"] as? String) {
                defaults.removeObject(forKey: BloomBoxAccountPolicy.requestKey)
            }
            throw error
        }
    }
}


/// Only published app metadata and the existing presence-only account policy
/// cross this boundary. Do not open the signer's private database.
@MainActor
struct BloomSignEmbeddedStatusAdapter: BloomSignStatusProvider {
    func snapshot() -> BloomSignSnapshot {
        let interval = BloomPerformance.begin("SignerSnapshot")
        defer { BloomPerformance.end("SignerSnapshot", interval) }
        let account: BloomSignAccountStatus
        switch BloomBoxAppleAccount.state() {
        case .unavailable: account = .unavailable
        case .notLinked: account = .notLinked
        case .incomplete: account = .incomplete
        case .saved: account = .saved
        case .unknown: account = .unknown
        }
        guard account != .unavailable else {
            return BloomSignSnapshot(engineVersion: nil, account: account, publishedApps: nil)
        }
        let framework = Bundle.main.bundleURL
            .appendingPathComponent("Frameworks/SideStoreApp.framework", isDirectory: true)
        let version = Bundle(url: framework)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return BloomSignSnapshot(engineVersion: version, account: account,
                                 publishedApps: Self.readPublishedApps())
    }

    static func publishedIcon(_ identifier: String) -> UIImage? {
        guard !identifier.isEmpty, identifier.utf8.count <= 512,
              identifier.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_")).contains($0) }),
              let group = LCSharedUtils.appGroupID(),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        let directory = root.appendingPathComponent("WidgetIcons", isDirectory: true)
        guard let dirInfo = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              dirInfo.isDirectory == true, dirInfo.isSymbolicLink == false else { return nil }
        let file = directory.appendingPathComponent(identifier + ".png")
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 1_048_576 else { return nil }
        return UIImage(contentsOfFile: file.path)
    }

    static func readPublishedApps() -> BloomSignPublishedApps? {
        guard let groupID = LCSharedUtils.appGroupID(),
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        else { return nil }
        let file = directory.appendingPathComponent("widget_data.json")
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: BloomSignPublishedApps.maximumBytes + 1) else { return nil }
        return BloomSignPublishedApps.decode(data)
    }
}

/// Launch the existing embedded signer, never the external URL handler.
/// The caller owns the staged file until the signer has consumed it.
@MainActor
enum BloomSignNativeInstallAdapter {
    static func submit(_ file: URL, delegate: LCAppModelDelegate) async throws {
        guard UserDefaults.sideStoreExist() else {
            throw CocoaError(.featureUnsupported)
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BloomBoxSideStoreHandoff", isDirectory: true)
        guard file.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
              let attributes = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              attributes.isRegularFile == true, attributes.isSymbolicLink == false,
              (attributes.fileSize ?? 0) > 0,
              let link = BloomSignNativeInstallRequest.link(for: file) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let signer = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared, delegate: delegate)
        try await signer.runApp(bundleIdOverride: "builtinSideStore", urlStr: link.absoluteString)
    }
}



/**
 Error-driven, at-most-once signer recovery.

 The source engine returns "vpn-connection" only for typed device/VPN
 failures, never for Apple ID, certificates, invalid pairing or a generic timeout.
 We never change user-defined IP/port or pairing; "configure" cold-starts
 the embedded signer after applying only the allowlisted Local VPN boolean.
 */
@MainActor
enum BloomSignVPNRecovery {
    static func isConnectionFailure(_ error: Error) -> Bool {
        let value = error as NSError
        return value.domain == "BloomSignSource" && value.localizedDescription == "vpn-connection"
    }

    private static var prerequisites: Bool {
        BloomBoxAutoRenewal.tunnelPresent &&
        BloomSignSourceAdapter.available &&
        BloomSignPreferencesAdapter.pairingStatus().signer
    }

    static func canRetryApp(_ error: Error, bundle: String, expiration: Date) -> Bool {
        guard prerequisites, isConnectionFailure(error),
              let app = BloomSignEmbeddedStatusAdapter.readPublishedApps()?.apps.first(where: { $0.id == bundle })
        else { return false }
        // Avoid re-signing when the engine completed the work before it failed.
        return app.isActive && app.expiration == expiration
    }

    static func canRetryBatch(_ error: Error, baseline: BloomSignPublishedApps?) -> Bool {
        guard prerequisites, isConnectionFailure(error),
              let baseline, let published = BloomSignEmbeddedStatusAdapter.readPublishedApps()
        else { return false }
        let before = baseline.apps.filter { $0.isActive }
        let after = published.apps.filter { $0.isActive }
        guard !before.isEmpty, before.count == after.count else { return false }
        // Batch is retried only if every active record is still unchanged.
        // A partial renewal, missing snapshot or concurrent inventory change
        // requires user review, not an automatic second signing run.
        return before.allSatisfy { old in
            after.contains { $0.id == old.id && $0.expiration == old.expiration }
        }
    }

    static func repairConnection() async throws {
        guard prerequisites else { throw CocoaError(.featureUnsupported) }
        let state = BloomSignPreferencesAdapter.status(.localVPN)
        if !state.value || !state.known || state.pending {
            try BloomSignPreferencesAdapter.set(.localVPN, value: true)
        }
        // The "configure" operation relaunches BloomSign and rebinds network
        // preferences; it never signs/reinstalls an app or resets pairing.
        try await BloomSignSourceAdapter.applyPreferences()
        let confirmed = BloomSignPreferencesAdapter.status(.localVPN)
        guard confirmed.value && confirmed.known && !confirmed.pending else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    static func renewApp(
        id: UUID, bundle: String, expiration: Date,
        progress: @escaping (Double) -> Void = { _ in },
        onRepair: (() -> Void)? = nil
    ) async throws {
        do {
            _ = try await BloomSignSourceAdapter.manage(
                id: id, action: "app-refresh", target: bundle, progress: progress
            )
        } catch {
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                  canRetryApp(error, bundle: bundle, expiration: expiration) else { throw error }
            onRepair?()
            try await repairConnection()
            // The signer may publish a different inventory during configuration.
            try Task.checkCancellation()
            guard UIApplication.shared.applicationState == .active,
                  canRetryApp(error, bundle: bundle, expiration: expiration) else { throw error }
            // Exactly one second attempt; never recurse on a second failure.
            _ = try await BloomSignSourceAdapter.manage(
                id: id, action: "app-refresh", target: bundle, progress: progress
            )
        }
    }

    static func renewHost(
        id: UUID, bundle: String, expiration: Date,
        onRepair: (() -> Void)? = nil
    ) async throws {
        do {
            _ = try await BloomSignSourceAdapter.manage(
                id: id, action: "app-refresh-host", target: bundle
            )
        } catch {
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                  canRetryApp(error, bundle: bundle, expiration: expiration) else { throw error }
            onRepair?()
            try await repairConnection()
            // The signer may publish a different inventory during configuration.
            try Task.checkCancellation()
            guard UIApplication.shared.applicationState == .active,
                  canRetryApp(error, bundle: bundle, expiration: expiration) else { throw error }
            guard BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.renewalKey) else { throw error }
            // The host is refreshed only once more, using the exact bundle ID.
            _ = try await BloomSignSourceAdapter.manage(
                id: id, action: "app-refresh-host", target: bundle
            )
        }
    }
}

/// Local, non-secret receipt survives the embedded app switching processes.
@MainActor
enum BloomSignRenewalAdapter {
    private static let key = "BloomSignRenewalReceiptV1"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    static func receipt() -> BloomSignRenewalReceipt? {
        guard let data = defaults.data(forKey: key), data.count <= BloomSignPublishedApps.maximumBytes else { return nil }
        return try? JSONDecoder().decode(BloomSignRenewalReceipt.self, from: data)
    }
    static func clear() { defaults.removeObject(forKey: key) }

    static func renewDirectly(progress: @escaping (Double) -> Void) async throws {
        let previous = defaults.data(forKey: key)
        let originalSnapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps()
        if let snapshot = originalSnapshot,
           let baseline = BloomSignRenewalReceipt(snapshot: snapshot),
           let data = try? JSONEncoder().encode(baseline) {
            defaults.set(data, forKey: key)
        } else {
            clear()
        }
        do {
            try await BloomSignSourceAdapter.refresh(progress: progress)
        } catch {
            // A competing operation did not start a new renewal.
            if (error as NSError).localizedDescription == "busy" {
                if let previous { defaults.set(previous, forKey: key) } else { clear() }
                throw error
            }
            // BloomSign publishes its actual dates even after batch failure.
            // Retry only if the failure is VPN-specific and NO app was renewed.
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                  BloomSignVPNRecovery.canRetryBatch(error, baseline: originalSnapshot) else {
                throw error
            }
            try await BloomSignVPNRecovery.repairConnection()
            try Task.checkCancellation()
            // Configuration can change the published list while the task is suspended.
            guard UIApplication.shared.applicationState == .active,
                  BloomSignVPNRecovery.canRetryBatch(error, baseline: originalSnapshot) else {
                throw error
            }
            try await BloomSignSourceAdapter.refresh(progress: progress)
            // Second failure propagates without another repair or retry.
        }
    }

    static func openRenewal() async throws {
        let previous = receipt()
        // Never overwrite a still-pending baseline simply because the user
        // reopens the signing engine to finish a renewal.
        let snapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps()
        if let previous, ![.verified, .expired].contains(previous.result(snapshot: snapshot)) {
            try await BloomBoxAppleAccount.open(mode: "apps")
            return
        }
        guard let snapshot, let newReceipt = BloomSignRenewalReceipt(snapshot: snapshot),
              let bytes = try? JSONEncoder().encode(newReceipt) else {
            // Allow manual renewal even without a usable baseline; do not claim success.
            try await BloomBoxAppleAccount.open(mode: "apps")
            return
        }
        defaults.set(bytes, forKey: key)
        defaults.synchronize()
        do { try await BloomBoxAppleAccount.open(mode: "apps") }
        catch {
            if receipt()?.id == newReceipt.id {
                if let previous, let old = try? JSONEncoder().encode(previous) { defaults.set(old, forKey: key) }
                else { clear() }
            }
            throw error
        }
    }
}


/// Commands contain only a UUID and an allowlisted boolean. The embedded
/// engine applies them to its own UserDefaults at its next cold launch.
@MainActor
enum BloomSignPreferencesAdapter {
    private static var group: URL? {
        guard let id = LCSharedUtils.appGroupID() else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
    static var available: Bool { UserDefaults.sideStoreExist() && group != nil }

    private static func read(_ name: String) -> BloomSignPreferenceCommand? {
        guard let file = group?.appendingPathComponent(name),
              let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 4096,
              let data = try? Data(contentsOf: file), data.count <= 4096 else { return nil }
        return try? PropertyListDecoder().decode(BloomSignPreferenceCommand.self, from: data)
    }

    static func status(_ key: BloomSignPreference) -> BloomSignPreferenceStatus {
        BloomSignPreferenceStatus.resolve(
            saved: BloomBoxJITPairingStorage().bloomSignBoolean(key.rawValue),
            command: read(key.commandName), receipt: read(key.receiptName), fallback: key.defaultValue)
    }

    static func set(_ key: BloomSignPreference, value: Bool) throws {
        guard available, let file = group?.appendingPathComponent(key.commandName) else {
            throw CocoaError(.featureUnsupported)
        }
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let command = BloomSignPreferenceCommand(value: value)
        let bytes = try PropertyListEncoder().encode(command)
        try bytes.write(to: file, options: [.atomic, .completeFileProtection])
        guard read(key.commandName) == command else { throw CocoaError(.fileWriteUnknown) }
    }

    static func pairingStatus() -> (host: Bool, signer: Bool, matches: Bool) {
        let storage = BloomBoxJITPairingStorage()
        let host = try? storage.readCurrentPairing()
        let signer = try? storage.readSideStoreRemote()
        let matches = host.flatMap { lhs in signer.map { BloomBoxJITPairingStorage.matches(lhs, $0) } } ?? false
        return (host != nil, signer != nil, matches)
    }
}


/// Real source-engine operations; never calls the guest UI launcher.
@MainActor
enum BloomSignSourceAdapter {
    static var available: Bool {
        let framework = Bundle.main.bundleURL.appendingPathComponent("Frameworks/SideStoreApp.framework")
        return (Bundle(url: framework)?.object(forInfoDictionaryKey: "BloomSignSourceAPIVersion") as? NSNumber)?.intValue == 1
    }

    private(set) static var operationInProgress = false

    private static func run(_ operation: String, progress: @escaping (Double) -> Void) async throws {
        guard available else { throw CocoaError(.featureUnsupported) }
        guard !operationInProgress else { throw NSError(domain: "BloomSignSource", code: 1, userInfo: [NSLocalizedDescriptionKey: "busy"]) }
        operationInProgress = true
        defer { operationInProgress = false }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            LCUtils.runBloomSignOperation(operation, progress: progress) { error in
                if let error {
                    continuation.resume(throwing: NSError(domain: "BloomSignSource", code: 1, userInfo: [NSLocalizedDescriptionKey: error]))
                } else { continuation.resume() }
            }
        }
    }

    private static func installFile(_ name: String, id: UUID, ext: String) throws -> URL {
        guard let group = LCSharedUtils.appGroupID(),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return root.appendingPathComponent("BloomSign-install-" + name + id.uuidString + ext)
    }

    static func installPrompt(id: UUID) -> BloomSignInstallPrompt? {
        guard let file = try? installFile("prompt-", id: id, ext: ".json"),
              let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 512_000,
              let data = try? Data(contentsOf: file) else { return nil }
        return BloomSignInstallPrompt.decode(data, request: id)
    }

    static func stageInstallIcon(_ png: Data, prompt: BloomSignInstallPrompt) throws {
        guard prompt.kind == "icon", installPrompt(id: prompt.requestID) == prompt,
              !png.isEmpty, png.count <= 1_048_576 else { throw CocoaError(.fileReadCorruptFile) }
        let file = try installFile("icon-", id: prompt.requestID, ext: ".png")
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil { throw CocoaError(.fileWriteInvalidFileName) }
        try png.write(to: file, options: [.atomic, .completeFileProtection])
    }

    static func answer(_ prompt: BloomSignInstallPrompt, choice: String) throws {
        guard installPrompt(id: prompt.requestID) == prompt, prompt.accepts(choice) else {
            throw CocoaError(.fileWriteUnknown)
        }
        struct Answer: Codable { let requestID: UUID; let id: UUID; let choice: String }
        let data = try JSONEncoder().encode(Answer(requestID: prompt.requestID, id: prompt.id, choice: choice))
        try data.write(to: installFile("answer-", id: prompt.requestID, ext: ".json"), options: [.atomic, .completeFileProtection])
    }

    static func install(_ local: URL, id: UUID, progress: @escaping (Double) -> Void) async throws {
        guard available else { throw CocoaError(.featureUnsupported) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BloomBoxSideStoreHandoff", isDirectory: true)
        guard local.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              UUID(uuidString: local.deletingPathExtension().lastPathComponent) != nil,
              local.pathExtension.lowercased() == "ipa" else { throw CocoaError(.fileReadCorruptFile) }
        let info = try local.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 2_147_483_648 else { throw CocoaError(.fileReadCorruptFile) }
        let staged = try installFile("", id: id, ext: ".ipa")
        defer {
            try? FileManager.default.removeItem(at: staged)
            if let icon = try? installFile("icon-", id: id, ext: ".png") { try? FileManager.default.removeItem(at: icon) }
            for name in ["prompt-", "answer-"] {
                if let url = try? installFile(name, id: id, ext: ".json") { try? FileManager.default.removeItem(at: url) }
            }
        }
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: local, to: staged)
        }.value
        try await run("install:" + id.uuidString, progress: progress)
    }

    static func login() async throws {
        try await run("account-login", progress: { _ in })
    }

    static func checkAccount() async throws {
        try await run("account-check", progress: { _ in })
    }

    static func accountProfile(verify: Bool) async throws -> BloomSignAccountProfile {
        let id = UUID()
        let file = try installAccountProfileFile(id: id)
        defer { try? FileManager.default.removeItem(at: file) }
        try await run((verify ? "account-profile-check:" : "account-profile:") + id.uuidString, progress: { _ in })
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 131_072 else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: 131_073),
              let profile = BloomSignAccountProfile.decode(bytes, expected: id) else { throw CocoaError(.fileReadCorruptFile) }
        return profile
    }

    private static func installAccountProfileFile(id: UUID) throws -> URL {
        guard let group = LCSharedUtils.appGroupID(),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return root.appendingPathComponent("BloomSign-account-profile-" + id.uuidString + ".json")
    }

    static func signOut() async throws {
        try await run("account-signout", progress: { _ in })
    }

    static func manage(id: UUID = UUID(), action: String = "list", target: String? = nil, progress: @escaping (Double) -> Void = { _ in }) async throws -> BloomSignManagementReply {
        let exactHost = action == "app-refresh-host" && target != nil && target == Bundle.main.bundleIdentifier
        guard exactHost || ["list", "certificate-activate", "certificate-create", "certificate-delete", "certificate-list-remote", "certificate-revoke", "profile-import", "profile-delete", "profile-assign", "profile-unassign", "anisette-sync", "anisette-select", "anisette-choice", "anisette-reset"].contains(action) ||
              (BloomSignAppAction(rawValue: action).map { item in target.map { BloomSignAppAction.permits($0, action: item) } == true } == true) else {
            throw CocoaError(.featureUnsupported)
        }
        guard let group = LCSharedUtils.appGroupID(),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { throw CocoaError(.fileNoSuchFile) }
        let request = root.appendingPathComponent("BloomSign-manage-request-" + id.uuidString + ".json")
        let reply = root.appendingPathComponent("BloomSign-manage-reply-" + id.uuidString + ".json")
        defer {
            try? FileManager.default.removeItem(at: request)
            try? FileManager.default.removeItem(at: reply)
            for name in ["prompt-", "answer-"] {
                if let url = try? installFile(name, id: id, ext: ".json") { try? FileManager.default.removeItem(at: url) }
            }
        }
        struct Request: Codable { let id: UUID; let action: String; let target: String? }
        try JSONEncoder().encode(Request(id: id, action: action, target: target)).write(to: request, options: [.withoutOverwriting, .completeFileProtection])
        try await run("manage:" + id.uuidString, progress: progress)
        let info = try reply.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false, let size = info.fileSize,
              size > 0, size <= 1_048_576,
              let result = BloomSignManagementReply.decode(try Data(contentsOf: reply), expected: id) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    private static func readAsset(_ url: URL) throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 4_194_305), !data.isEmpty, data.count <= 4_194_304 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    static func importProfile(_ url: URL) async throws -> BloomSignManagementReply {
        let id = UUID()
        let storage = BloomBoxJITPairingStorage()
        let file = try storage.bloomSignAssetURL(id: id, ext: "mobileprovision")
        defer { try? FileManager.default.removeItem(at: file) }
        try storage.stageBloomSignAsset(readAsset(url), id: id, ext: "mobileprovision")
        return try await manage(id: id, action: "profile-import")
    }

    static func certificateFile(importing url: URL? = nil, exporting target: String? = nil) async throws -> Data? {
        guard (url != nil) != (target != nil) else { throw CocoaError(.featureUnsupported) }
        let id = UUID()
        let storage = BloomBoxJITPairingStorage()
        let req = try storage.bloomSignAssetURL(id: id, ext: "json")
        let file = try storage.bloomSignAssetURL(id: id, ext: "p12")
        defer {
            try? FileManager.default.removeItem(at: req)
            try? FileManager.default.removeItem(at: file)
        }
        struct Request: Codable { let id: UUID; let action: String; let target: String? }
        try storage.stageBloomSignAsset(JSONEncoder().encode(Request(id: id, action: url != nil ? "import" : "export", target: target)), id: id, ext: "json")
        if let url { try storage.stageBloomSignAsset(readAsset(url), id: id, ext: "p12") }
        try await run("certificate-file:" + id.uuidString, progress: { _ in })
        if url != nil { return nil }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false, let size = info.fileSize, size > 0, size <= 4_194_304 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try readAsset(file)
    }

    static func applyPreferences() async throws {
        try await run("configure", progress: { _ in })
    }

    static func sources(url: URL? = nil, remove: Bool = false) async throws -> BloomSignSourceInventory {
        let id = UUID()
        guard let group = LCSharedUtils.appGroupID(),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let request = root.appendingPathComponent("BloomSign-source-request-" + id.uuidString + ".json")
        let reply = root.appendingPathComponent("BloomSign-sources-" + id.uuidString + ".json")
        defer {
            try? FileManager.default.removeItem(at: request)
            try? FileManager.default.removeItem(at: reply)
        }
        var operation = "sources:"
        if let url {
            guard BloomSignSourceURLPolicy.parse(url.absoluteString) == url else { throw CocoaError(.fileReadCorruptFile) }
            struct Request: Codable { let id: UUID; let url: String }
            let data = try JSONEncoder().encode(Request(id: id, url: url.absoluteString))
            try data.write(to: request, options: [.withoutOverwriting, .completeFileProtection])
            operation = remove ? "source-remove:" : "source-add:"
        }
        try await run(operation + id.uuidString, progress: { _ in })
        let info = try reply.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 2_097_152 else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: reply)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: 2_097_153),
              let result = BloomSignSourceInventory.decode(bytes, expected: id) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    static func importPairing(from url: URL? = nil) async throws {
        let storage = BloomBoxJITPairingStorage()
        let data: Data
        if let url {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let bytes = try handle.read(upToCount: BloomBoxRemotePairingRecord.maximumBytes),
                  bytes.count < BloomBoxRemotePairingRecord.maximumBytes else { throw CocoaError(.fileReadCorruptFile) }
            data = bytes
        } else {
            data = try storage.readCurrentPairing()
        }
        let id = UUID()
        let staged = try storage.stageBloomSignPairing(data, id: id)
        defer { try? FileManager.default.removeItem(at: staged) }
        try await run("pairing:" + id.uuidString, progress: { _ in })
        guard BloomBoxJITPairingStorage.matches(try storage.readSideStoreRemote(), data) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    static func refresh(progress: @escaping (Double) -> Void) async throws {
        try await run("refresh", progress: progress)
    }

    // Read-only inventory publication; not a signature renewal or an iOS scan.
    static func refreshPublishedApps() async throws {
        try await run("refresh-status", progress: { _ in })
    }

    static func inventory(progress: @escaping (Double) -> Void) async throws -> BloomSignDeveloperInventory {
        let id = UUID()
        guard let group = LCSharedUtils.appGroupID(),
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let file = root.appendingPathComponent("BloomSign-inventory-" + id.uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await run("inventory:" + id.uuidString, progress: progress)
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 1_048_576,
              let result = BloomSignDeveloperInventory.decode(try Data(contentsOf: file), expected: id) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return result
    }
}


/// Foreground only. A tunnel is a hint, not proof of a working
/// LocalDevVPN or Clash Mi + Loopback connection.
/// The original signing pipeline still performs its own connection/preflight checks.
@MainActor
final class BloomBoxAutoRenewal: ObservableObject {
    static let shared = BloomBoxAutoRenewal()
    @Published private(set) var message: String?
    @Published private(set) var running = false
    private let attemptKey = "BloomBoxAutoRenewLastAttempt"
    private let appAttemptsKey = "BloomBoxAutoRenewAppAttemptsV1"
    private let defaults = UserDefaults.standard
    @Published private(set) var selectedApps = BloomBoxAutomaticPolicy.selectedApps()

    func setAutomaticRenewal(_ enabled: Bool, for app: BloomSignPublishedApp) {
        guard !running, let snapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps(),
              let current = snapshot.apps.first(where: { $0.id == app.id }),
              BloomBoxAutomaticPolicy.canAutomaticallyRenew(current,
                  currentHostID: BloomBoxAutomaticPolicy.host(in: snapshot, currentBundle: Bundle.main.bundleIdentifier)?.id)
        else { return }
        var selection = selectedApps
        if enabled {
            guard selection.count < 500 || selection.contains(app.id) else { return }
            selection.insert(app.id)
        } else { selection.remove(app.id) }
        defaults.set(selection.sorted(), forKey: BloomBoxAutomaticPolicy.appRenewalKey)
        selectedApps = selection
    }

    private func canStart() -> Bool {
        UIApplication.shared.applicationState == .active &&
        BloomSignSourceAdapter.available && !BloomSignSourceAdapter.operationInProgress &&
        Self.tunnelPresent && BloomSignPreferencesAdapter.pairingStatus().signer &&
        BloomSignPreferencesAdapter.status(.localVPN).value
    }

    private func shouldAttempt(_ id: String, now: Date = Date()) -> Bool {
        let last = (defaults.dictionary(forKey: appAttemptsKey)?[id] as? Date) ?? .distantPast
        return now.timeIntervalSince(last) >= 3600
    }

    private func recordAttempt(_ id: String, now: Date = Date()) {
        var attempts = (defaults.dictionary(forKey: appAttemptsKey) ?? [:]).filter {
            guard let date = $0.value as? Date else { return false }
            return now.timeIntervalSince(date) < 3600
        }
        attempts[id] = now
        defaults.set(attempts, forKey: appAttemptsKey)
    }

    private func text(_ es: String, _ en: String, _ pt: String) -> String {
        BloomBoxL10n.isBrazilianPortuguese ? pt : (BloomBoxL10n.isEnglish ? en : es)
    }

    private func cancelUnexpectedPrompts(_ id: UUID) -> Task<Void, Never> {
        Task { @MainActor in
            while !Task.isCancelled {
                if let prompt = BloomSignSourceAdapter.installPrompt(id: id), prompt.accepts("cancel") {
                    try? BloomSignSourceAdapter.answer(prompt, choice: "cancel")
                }
                do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
            }
        }
    }

    static var tunnelPresent: Bool {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return false }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let item = entry.pointee
            guard let interfaceName = item.ifa_name else { cursor = item.ifa_next; continue }
            let name = String(cString: interfaceName)
            if name.hasPrefix("utun"), item.ifa_flags & UInt32(IFF_UP) != 0,
               let addr = item.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) { return true }
            cursor = item.ifa_next
        }
        return false
    }

    func check() async {
        guard !running, canStart(), let bundle = Bundle.main.bundleIdentifier,
              let snapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps() else { return }
        let hostID = BloomBoxAutomaticPolicy.host(in: snapshot, currentBundle: bundle)?.id
        let due = BloomBoxAutomaticPolicy.dueApps(in: snapshot, selected: selectedApps, currentHostID: hostID)
            .filter { shouldAttempt($0.id) }
        let hostDue = BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.renewalKey) &&
            BloomBoxAutomaticPolicy.host(in: snapshot, currentBundle: bundle)
                .map { BloomBoxAutomaticPolicy.needsRenewal($0.expiration) } == true &&
            Date().timeIntervalSince(defaults.object(forKey: attemptKey) as? Date ?? .distantPast) >= 3600
        guard !due.isEmpty || hostDue else { return }

        running = true
        defer { running = false }
        // Renew opted-in companions before the host, which may restart itself.
        // The published inventory and opt-in are rechecked before each operation.
        for candidate in due {
            guard canStart(), !Task.isCancelled else { break }
            guard selectedApps.contains(candidate.id), shouldAttempt(candidate.id),
                  let latest = BloomSignEmbeddedStatusAdapter.readPublishedApps(),
                  let app = latest.apps.first(where: { $0.id == candidate.id }),
                  BloomBoxAutomaticPolicy.canAutomaticallyRenew(app,
                      currentHostID: BloomBoxAutomaticPolicy.host(in: latest, currentBundle: bundle)?.id),
                  BloomBoxAutomaticPolicy.needsRenewal(app.expiration) else { continue }
            await renewCompanion(app)
        }
        // Preserve independent host policy, including its existing one-hour throttle.
        if canStart(), !Task.isCancelled,
           BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.renewalKey),
           let latest = BloomSignEmbeddedStatusAdapter.readPublishedApps(),
           let likelyHost = BloomBoxAutomaticPolicy.host(in: latest, currentBundle: bundle),
           BloomBoxAutomaticPolicy.needsRenewal(likelyHost.expiration),
           Date().timeIntervalSince(defaults.object(forKey: attemptKey) as? Date ?? .distantPast) >= 3600 {
            await renewHost(bundle: bundle, likelyHost: likelyHost)
        }
        let result = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !running && message == result { message = nil }
        }
    }

    private func renewCompanion(_ app: BloomSignPublishedApp) async {
        recordAttempt(app.id)
        let id = UUID()
        message = text("Renovando", "Renewing", "Renovando") + " " + app.name + "…"
        let promptGuard = cancelUnexpectedPrompts(id)
        defer { promptGuard.cancel() }
        do {
            try await BloomSignVPNRecovery.renewApp(id: id, bundle: app.id, expiration: app.expiration)
            let updated = BloomSignEmbeddedStatusAdapter.readPublishedApps()?.apps.first(where: { $0.id == app.id })
            let extended = updated.map { $0.isActive && $0.expiration > app.expiration } == true
            message = app.name + " · " + (extended
                ? text("Renovada", "Renewed", "Renovado")
                : text("Renovación aún no comprobada", "Renewal not yet verified", "Renovação ainda não confirmada"))
        } catch {
            message = app.name + " · " + text("Renovación no confirmada", "Renewal not confirmed", "Renovação não confirmada")
        }
    }

    private func renewHost(bundle: String, likelyHost: BloomSignPublishedApp) async {
        let english = BloomBoxL10n.isEnglish
        message = english ? "Renewing BloomBox…" : "Renovando BloomBox…"
        defaults.set(Date(), forKey: attemptKey)
        let id = UUID()
        let promptGuard = cancelUnexpectedPrompts(id)
        defer { promptGuard.cancel() }
        do {
            try await BloomSignVPNRecovery.renewHost(
                id: id, bundle: bundle, expiration: likelyHost.expiration,
                onRepair: { self.message = english
                    ? "VPN connection failed · Auto Fix applied, retrying…"
                    : "Falló la conexión VPN · aplicando Auto Fix y reintentando…" }
            )
            // The engine resolved exactly one active record by its signed bundle ID.
            // No claim of an extended expiry without a new published record.
            let updated = BloomSignEmbeddedStatusAdapter.readPublishedApps()?.apps.first(where: { $0.id == likelyHost.id })
            let extended = updated.map { $0.isActive && $0.expiration > likelyHost.expiration } == true
            message = extended ? (english ? "BloomBox renewed" : "BloomBox renovado")
                : (english ? "Renewal not yet verified" : "Renovación aún no comprobada")
        } catch {
            message = english
                ? "Automatic renewal not confirmed. Check VPN, pairing and expiration before retrying."
                : "Renovación no confirmada. Revisa VPN, pairing y fecha de caducidad antes de reintentar."
        }
    }
}

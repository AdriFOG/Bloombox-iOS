
// BloomBox contributors — AGPL-3.0-or-later.
// Appended to the pinned AppManager.swift so the original metadata parser is reused.
// Native installation accepts a manually selected host IPA after explicit replacement confirmation.
import Foundation
import UIKit
import SideSign
import Minimuxer

private final class BloomSignInstallOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if fired { return false }
        fired = true
        return true
    }
}

extension AppManager {
    @MainActor
    func bloomSignManageApp(id: UUID, target: String, action: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        let automaticHost = action == "app-refresh-host"
        let cellularProfileOnly = action == "app-refresh-cellular"
        let lower = target.lowercased()
        let protected = target.isAltStoreAppID || lower.hasPrefix("com.kdt.livecontainer") ||
            lower.hasPrefix("com.bloombox") || lower.hasPrefix("org.bloombox") ||
            lower == Bundle.main.bundleIdentifier?.lowercased()
        let hostRefresh = action == "app-refresh" &&
            ["com.kdt.livecontainer", "com.bloombox", "org.bloombox", "com.sidestore", "com.rileytestut.altstore"].contains(lower)
        guard automaticHost || !protected || hostRefresh else { throw OperationError.cancelled }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let app = try await context.perform {
            let request = InstalledApp.fetchRequest()
            request.predicate = automaticHost
                ? NSPredicate(format: "resignedBundleIdentifier == %@ AND isActive == YES", target)
                : NSPredicate(format: "bundleIdentifier == %@", target)
            request.fetchLimit = 2
            let matches = try context.fetch(request)
            guard matches.count == 1, let app = matches.first else { throw OperationError.cancelled }
            if cellularProfileOnly {
                // This experiment only renews the profiles of an already active app.
                // No host replacement, reinstallation or first-time provisioning.
                guard app.isActive, app.expirationDate > Date(), app.appExtensions.isEmpty else {
                    throw OperationError.invalidParameters("Cellular prototype requires an active, unexpired app without extensions.")
                }
            }
            if automaticHost {
                let remaining = app.expirationDate.timeIntervalSinceNow
                guard remaining > 0, remaining <= 3 * 86400 else { throw OperationError.cancelled }
            }
            return app
        }
        let operation: AppOperation
        switch action {
        case "app-refresh", "app-refresh-host", "app-refresh-cellular": operation = .refresh(app)
        case "app-activate": operation = .activate(app)
        case "app-deactivate": operation = .deactivate(app)
        case "app-backup": operation = .backup(app)
        case "app-restore": operation = .restore(app)
        case "app-delete": operation = .deleteApp(app)
        default: throw OperationError.cancelled
        }
        let once = BloomSignInstallOnce()
        var observation: NSKeyValueObservation?
        defer { observation?.invalidate() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let group = self.pipelineRunner.performSingleOperation(operation, handler: BloomSignInstallHandler(id: id, cellularProfileOnly: cellularProfileOnly), dbContext: context) { result in
                guard once.claim() else { return }
                switch result {
                case .success: continuation.resume()
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
            observation = group.progress.observe(\.fractionCompleted, options: [.initial, .new]) { p, _ in progress(p.fractionCompleted) }
        }
    }

    @MainActor
    func bloomSignInstall(id: UUID, url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let (bundle, name) = try Self.readAppMetadata(from: url, packageType: .ipa)
        let lower = bundle.lowercased()
        // Identify a possible host replacement by the IPA's metadata, never its filename.
        let replacesHost = bundle.isAltStoreAppID ||
            ["com.kdt.livecontainer", "com.bloombox", "org.bloombox"].contains(where: { lower.hasPrefix($0) }) ||
            lower == Bundle.main.bundleIdentifier?.lowercased()
        let handler = BloomSignInstallHandler(id: id, replacingHost: replacesHost)
        if replacesHost {
            try await handler.confirmHostReplacement(bundle: bundle, name: name)
        }
        let app = AnyApp(name: name, bundleIdentifier: bundle, url: url, storeApp: nil)
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let once = BloomSignInstallOnce()
        var observation: NSKeyValueObservation?
        defer { observation?.invalidate() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let group = self.pipelineRunner.performSingleOperation(.install(app), handler: handler, dbContext: context) { result in
                guard once.claim() else { return }
                switch result {
                case .success: continuation.resume()
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
            observation = group.progress.observe(\.fractionCompleted, options: [.initial, .new]) { p, _ in progress(p.fractionCompleted) }
        }
    }
}

final class BloomSignInstallHandler: PipelineExecutionHandler, PreflightChecksHandler,
    EntitlementsReviewHandler, ExtensionRemovalHandler, UnsupportedVersionHandler,
    InstallAppHandler, UserCustomizationHandler, Sendable {
    let id: UUID
    let replacingHost: Bool
    let cellularProfileOnly: Bool
    init(id: UUID, replacingHost: Bool = false, cellularProfileOnly: Bool = false) {
        self.id = id
        self.replacingHost = replacingHost
        self.cellularProfileOnly = cellularProfileOnly
    }

    // Inspired by BariStore (MIT): prepare profiles online, then ask the user to
    // change connectivity for the local transfer. Never change radio state ourselves.
    @MainActor func validateCellularPreparation() async throws {
        guard cellularProfileOnly, ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27,
              AuthManager.shared.isAuthenticated, UserDefaults.standard.isDeviceRegistered,
              UserDefaults.standard.useLocalVPN, !UserDefaults.standard.enableEMPforWireguard,
              !minimuxer.network.isWifiSatisfied else {
            throw OperationError.invalidParameters("Cellular prototype requires iOS 27, a linked account, registered device and compatible local VPN without Wi-Fi.")
        }
    }

    @MainActor func confirmCellularLocalPhase() async throws {
        try await validateCellularPreparation()
        // Only the existing request-scoped prompt can approve this transition.
        _ = try await ask(kind: "cellular-local-phase", details: [], allowed: ["cellular-ready"])
        let deadline = ProcessInfo.processInfo.systemUptime + 15
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            guard !minimuxer.network.isWifiSatisfied, UserDefaults.standard.useLocalVPN,
                  !UserDefaults.standard.enableEMPforWireguard else { throw OperationError.cancelled }
            await minimuxer.network.refreshEndpoint()
            // Offline local endpoint: the upstream check of the actual session is
            // still required, as is normal provisioning profile installation.
            if case .localVPN = await getDeviceConnectionMode(),
               case .success(true) = await minimuxer.core.isReady(withNetworkCheck: false) {
                return
            }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        throw OperationError.noDevice(reason: "Local paired device was not ready after the network change.")
    }
    @MainActor func confirmHostReplacement(bundle: String, name: String) async throws {
        _ = try await ask(kind: "host-replace", details: [String(name.prefix(128)), String(bundle.prefix(200))], allowed: ["replace-host"])
    }
    var preflightChecksHandler: PreflightChecksHandler { self }
    var entitlementsReviewHandler: EntitlementsReviewHandler { self }
    var extensionRemovalHandler: ExtensionRemovalHandler { self }
    var unsupportedVersionHandler: UnsupportedVersionHandler { self }
    var installAppHandler: InstallAppHandler { self }
    var userCustomizationHandler: UserCustomizationHandler { self }
    let isResignActive = false

    private struct Prompt: Codable {
        let requestID: UUID
        let id: UUID
        let kind: String
        let details: [String]
    }
    private struct Answer: Codable {
        let requestID: UUID
        let id: UUID
        let choice: String
    }

    @MainActor
    private func ask(kind: String, details: [String], allowed: Set<String>) async throws -> String {
        guard details.count <= 200, details.allSatisfy({ $0.utf8.count <= 1024 }),
              let root = FileManager.default.altstoreSharedDirectory else { throw OperationError.cancelled }
        let prompt = Prompt(requestID: id, id: UUID(), kind: kind, details: details)
        let promptURL = root.appendingPathComponent("BloomSign-install-prompt-" + id.uuidString + ".json")
        let answerURL = root.appendingPathComponent("BloomSign-install-answer-" + id.uuidString + ".json")
        defer {
            try? FileManager.default.removeItem(at: promptURL)
            try? FileManager.default.removeItem(at: answerURL)
        }
        try? FileManager.default.removeItem(at: answerURL)
        try JSONEncoder().encode(prompt).write(to: promptURL, options: [.atomic, .completeFileProtection])
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            try Task.checkCancellation()
            if let info = try? answerURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
               info.isRegularFile == true, info.isSymbolicLink == false,
               let size = info.fileSize, size > 0, size <= 4096,
               let data = try? Data(contentsOf: answerURL), data.count <= 4096,
               let answer = try? JSONDecoder().decode(Answer.self, from: data),
               answer.id == prompt.id, answer.requestID == id {
                let custom = kind == "bundle-id" && Self.customBundle(answer.choice) != nil
                let name = kind == "display-name" && Self.customDisplayName(answer.choice) != nil
                guard allowed.contains(answer.choice) || custom || name else { throw OperationError.cancelled }
                return answer.choice
            }
            try await Task.sleep(nanoseconds: 400_000_000)
        }
        throw OperationError.cancelled
    }

    @MainActor func reviewPermissions(_ permissions: [ALTEntitlement], for app: AppProtocol, mode: PermissionReviewMode) async throws {
        // All entitlement names, including unknown ones, remain visible. No auto-approval.
        let details = permissions.map { $0.rawValue }.sorted()
        _ = try await ask(kind: "permissions", details: details, allowed: ["approve"])
    }

    @MainActor func selectAppExtensionsToRemove(appBundle: ALTApplication, localAppExtensions: [ALTApplication], excessExtensions: Set<ALTApplication>) async throws -> ExtensionRemovalDecision {
        let details = appBundle.appExtensions.map { $0.bundleIdentifier }.sorted()
        let choice = try await ask(kind: "extensions", details: details, allowed: ["keep-main", "keep-separate"])
        return .keepAll(useMainProfile: choice == "keep-main")
    }

    @MainActor func resolveBundleIDMismatch(targetID: String, activeEffectiveID: String) async -> Bool { false }
    @MainActor func resolveUnsupportediOSVersion(errorDescription: String, appName: String, compatibleVersion: String) async throws -> Bool { false }
    // The host UI warns the user that iOS may require leaving BloomBox.
    // Do not force-kill the host or pretend the replacement has completed.
    func requestBackgroundSuspension() async {}
    func suspendToHomeScreen() async {}
    func isAppInForeground() async -> Bool { await MainActor.run { UIApplication.shared.applicationState == .active } }

    // Bundle identifier input is strictly bounded and cannot select protected signer identities.
    private static func customBundle(_ choice: String) -> (String, Bool)? {
        let prefix: String
        if choice.hasPrefix("custom-team:") { prefix = "custom-team:" }
        else if choice.hasPrefix("custom-exact:") { prefix = "custom-exact:" }
        else { return nil }
        let bundle = String(choice.dropFirst(prefix.count))
        guard bundle.utf8.count <= 200, bundle.contains("."),
              bundle.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty }),
              bundle.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46 }),
              !bundle.isAltStoreAppID,
              !["com.sidestore", "com.rileytestut.altstore", "com.kdt.livecontainer", "com.bloombox", "org.bloombox"].contains(where: { bundle.lowercased().hasPrefix($0) }) else { return nil }
        return (bundle, prefix == "custom-team:")
    }
    @MainActor func resolveBundleIDOverride(initialBundleID: String) async throws -> (customID: String, appendTeamID: Bool)? {
        let team = try await AuthManager.shared.getAuthenticatedTeam()
        let suffix = "." + team.identifier
        let original = initialBundleID.hasSuffix(suffix) ? String(initialBundleID.dropLast(suffix.count)) : initialBundleID
        // For an explicitly approved host replacement, retain the upstream
        // original identity convention rather than offering a new custom ID.
        if replacingHost { return (original, true) }
        let choice = try await ask(kind: "bundle-id", details: [original], allowed: ["original-team", "original-exact"])
        if let (bundle, append) = Self.customBundle(choice) { return (bundle, append) }
        guard Self.customBundle("custom-exact:" + original) != nil else { throw OperationError.cancelled }
        return (original, choice == "original-team")
    }
    // Only cosmetic plist keys can be edited by the initial native editor.
    private static func customDisplayName(_ choice: String) -> String? {
        guard choice.hasPrefix("display-name:") else { return nil }
        let value = String(choice.dropFirst("display-name:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 128,
              value.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return value
    }
    @MainActor func resolveInfoPlistCustomization(targets: [InfoPlistTarget], initialBundleID: String, appendTeamID: Bool, installedAppIdentities: [String: String], teamID: String) async throws -> (modifiedPlists: [String: [String: any Sendable]], appendTeamID: Bool)? {
        guard targets.count <= 200, Set(targets.map(\.id)).count == targets.count else { throw OperationError.cancelled }
        var result: [String: [String: any Sendable]] = [:]
        for target in targets { result[target.id] = target.initialPlist }
        if let main = targets.first(where: { !$0.isExtension }) {
            let current = (main.initialPlist["CFBundleDisplayName"] as? String) ?? main.name
            let choice = try await ask(kind: "display-name", details: [String(current.prefix(128))], allowed: ["original-name"])
            if let name = Self.customDisplayName(choice) { result[main.id]?["CFBundleDisplayName"] = name }
        }
        return (result, appendTeamID)
    }
    @MainActor func resolveInfoPlistCustomization(initialPlist: [String: any Sendable], initialBundleID: String, appendTeamID: Bool, installedAppIdentities: [String: String], teamID: String) async throws -> (modifiedPlist: [String: any Sendable], appendTeamID: Bool)? {
        var result = initialPlist
        let current = (initialPlist["CFBundleDisplayName"] as? String) ?? initialBundleID
        let choice = try await ask(kind: "display-name", details: [String(current.prefix(128))], allowed: ["original-name"])
        if let name = Self.customDisplayName(choice) { result["CFBundleDisplayName"] = name }
        return (result, appendTeamID)
    }
    // Review requested entitlement names without granting extra capabilities or
    // bypassing the original provisioning/signing validation.
    @MainActor func resolveEntitlementsCustomization(targets: [EntitlementsTarget], teamType: ALTTeamType) async throws -> [String: [String: any Sendable]]? {
        guard targets.count <= 200, Set(targets.map(\.id)).count == targets.count else { throw OperationError.cancelled }
        var result: [String: [String: any Sendable]] = [:]
        for target in targets {
            let keys = target.initialEntitlements.keys.sorted()
            _ = try await ask(kind: "entitlement-review", details: [target.id] + keys, allowed: ["original-entitlements"])
            result[target.id] = target.initialEntitlements
        }
        return result
    }
    @MainActor func resolveEntitlementsCustomization(initialEntitlements: [String: any Sendable], bundleID: String, teamType: ALTTeamType) async throws -> [String: any Sendable]? {
        _ = try await ask(kind: "entitlement-review", details: [bundleID] + initialEntitlements.keys.sorted(), allowed: ["original-entitlements"])
        return initialEntitlements
    }
    @MainActor func resolveAppGroupMismatch(originalGroup: String, correctedGroup: String) async throws -> AppGroupResolution {
        let choice = try await ask(kind: "app-group", details: [originalGroup, correctedGroup], allowed: ["group-correct", "group-original"])
        return choice == "group-correct" ? .correctAndProceed(correctedGroup) : .keepOriginal(originalGroup)
    }
    @MainActor func resolveAppIconCustomization(appName: String) async throws -> URL? {
        let choice = try await ask(kind: "icon", details: [appName], allowed: ["original-icon", "custom-icon"])
        if choice == "original-icon" { return nil }
        guard let root = FileManager.default.altstoreSharedDirectory else { throw OperationError.cancelled }
        let file = root.appendingPathComponent("BloomSign-install-icon-" + id.uuidString + ".png")
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= 1_048_576 else { throw OperationError.cancelled }
        let bytes = try Data(contentsOf: file)
        guard bytes.count <= 1_048_576, let image = UIImage(data: bytes),
              let cg = image.cgImage, cg.width <= 512, cg.height <= 512,
              cg.width > 0, cg.height > 0 else { throw OperationError.cancelled }
        return file
    }
    @MainActor func resolveProvisioningProfileCustomization(appName: String, bundleID: String) async throws -> ProfileCustomizationChoice? {
        let profile = ProfileManager.shared.getAssignedProfile(for: bundleID)
        let ready = profile.map { ProfileManager.shared.isProfileReadyToSign($0) } ?? false
        let choice = try await ask(kind: ready ? "profile-assigned" : "profile-auto", details: [appName, bundleID] + (ready ? [profile?.name ?? ""] : []), allowed: ready ? ["profile-default", "profile-use-assigned"] : ["profile-default"])
        if choice == "profile-use-assigned", let profile, ProfileManager.shared.isProfileReadyToSign(profile) { return .profile(profile) }
        guard choice == "profile-default" else { throw OperationError.cancelled }
        return .defaultProfile
    }
}

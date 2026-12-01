
// BloomBox contributors — AGPL-3.0-or-later.
// Appended to the pinned AppManager.swift so the original metadata parser is reused.
// Native install is intentionally not used for self-update or arbitrary customization.
import Foundation
import UIKit
import SideSign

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
        let lower = target.lowercased()
        guard !target.isAltStoreAppID, !lower.hasPrefix("com.kdt.livecontainer"),
              !lower.hasPrefix("com.bloombox"), !lower.hasPrefix("org.bloombox"),
              lower != Bundle.main.bundleIdentifier?.lowercased() else {
            throw OperationError.cancelled
        }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let app = try await context.perform {
            let request = InstalledApp.fetchRequest()
            request.predicate = NSPredicate(format: "bundleIdentifier == %@", target)
            request.fetchLimit = 2
            let matches = try context.fetch(request)
            guard matches.count == 1, let app = matches.first else { throw OperationError.cancelled }
            return app
        }
        let operation: AppOperation
        switch action {
        case "app-refresh": operation = .refresh(app)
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
            let group = self.pipelineRunner.performSingleOperation(operation, handler: BloomSignInstallHandler(id: id), dbContext: context) { result in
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
        guard !bundle.isAltStoreAppID,
              !lower.hasPrefix("com.kdt.livecontainer"),
              !lower.hasPrefix("com.bloombox"),
              !lower.hasPrefix("org.bloombox"),
              lower != Bundle.main.bundleIdentifier?.lowercased() else {
            throw OperationError.invalidParameters("Self-install requires the original updater.")
        }
        let app = AnyApp(name: name, bundleIdentifier: bundle, url: url, storeApp: nil)
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let handler = BloomSignInstallHandler(id: id)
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
    init(id: UUID) { self.id = id }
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
                guard allowed.contains(answer.choice) else { throw OperationError.cancelled }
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
    // Self-reinstallation is blocked before reaching the pipeline.
    func requestBackgroundSuspension() async {}
    func suspendToHomeScreen() async {}
    func isAppInForeground() async -> Bool { await MainActor.run { UIApplication.shared.applicationState == .active } }

    // Advanced customization remains in the explicit recovery installer. Fail closed.
    @MainActor func resolveBundleIDOverride(initialBundleID: String) async throws -> (customID: String, appendTeamID: Bool)? { throw OperationError.cancelled }
    @MainActor func resolveInfoPlistCustomization(targets: [InfoPlistTarget], initialBundleID: String, appendTeamID: Bool, installedAppIdentities: [String: String], teamID: String) async throws -> (modifiedPlists: [String: [String: any Sendable]], appendTeamID: Bool)? { throw OperationError.cancelled }
    @MainActor func resolveInfoPlistCustomization(initialPlist: [String: any Sendable], initialBundleID: String, appendTeamID: Bool, installedAppIdentities: [String: String], teamID: String) async throws -> (modifiedPlist: [String: any Sendable], appendTeamID: Bool)? { throw OperationError.cancelled }
    @MainActor func resolveEntitlementsCustomization(targets: [EntitlementsTarget], teamType: ALTTeamType) async throws -> [String: [String: any Sendable]]? { throw OperationError.cancelled }
    @MainActor func resolveEntitlementsCustomization(initialEntitlements: [String: any Sendable], bundleID: String, teamType: ALTTeamType) async throws -> [String: any Sendable]? { throw OperationError.cancelled }
    @MainActor func resolveAppGroupMismatch(originalGroup: String, correctedGroup: String) async throws -> AppGroupResolution { throw OperationError.cancelled }
    @MainActor func resolveAppIconCustomization(appName: String) async throws -> URL? { throw OperationError.cancelled }
    @MainActor func resolveProvisioningProfileCustomization(appName: String, bundleID: String) async throws -> ProfileCustomizationChoice? { throw OperationError.cancelled }
}

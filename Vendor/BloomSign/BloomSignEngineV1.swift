
// BloomSign source API v1. Added by BloomBox to the pinned upstream source.
// Copyright (c) BloomBox contributors. AGPL-3.0-or-later.
import Foundation
import UIKit
import SideSign

@MainActor
@objc(BloomSignEngineV1)
final class BloomSignEngineV1: NSObject {
    private static var busy = false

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
                    try await refresh(progress: progress)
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
}

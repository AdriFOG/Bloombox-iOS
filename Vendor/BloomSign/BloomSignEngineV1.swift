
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
                guard AuthManager.shared.isAuthenticated else { completion("account"); return }
                if operation == "refresh" {
                    try await refresh(progress: progress)
                    let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
                    await WidgetDataManager.publishCurrentInstalledApps(in: context)
                } else if operation.hasPrefix("inventory:"),
                          let id = UUID(uuidString: String(operation.dropFirst("inventory:".count))) {
                    try await inventory(id: id)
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
}

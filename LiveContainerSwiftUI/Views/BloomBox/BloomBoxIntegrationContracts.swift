import Foundation

// Stable, host-independent payloads for future BloomBox ↔ LiveContainer/SideStore adapters.
// This file deliberately has no imports or references to either host's implementation.
// Actual bridges are introduced separately and tested before the old direct calls go away.

enum BloomBoxLaunchMode: String, Codable, Sendable {
    case normal
    case game
    case multitask
}

enum BloomBoxJITPreference: String, Codable, Sendable {
    case automatic
    case requested
    case off
}

struct BloomBoxGuestDescriptor: Codable, Hashable, Sendable {
    /// Persistent launcher key; the host adapter translates it to its internal app model.
    let stableKey: String
    let bundleIdentifier: String
    let displayName: String
    let isShared: Bool
}

/// Snapshot for Home presentation only: never carries the host's mutable model.
/// A new LiveContainer version only needs to update its mapping to these fields.
struct BloomBoxHomeGuestSnapshot: Equatable, Sendable {
    let stableKey: String
    let bundleIdentifier: String
    let displayName: String
    let isShared: Bool
    let isRunning: Bool
    let isSigning: Bool
    let isEmbeddedSigner: Bool
    let isNetworkBlocked: Bool
}

struct BloomBoxLaunchRequest: Codable, Hashable, Sendable {
    let guestKey: String
    let mode: BloomBoxLaunchMode
    let jit: BloomBoxJITPreference

    /// A requested JIT attach cannot silently reuse a running guest.
    var requiresFreshAttach: Bool { jit == .requested }
}


 
/// Commands are expressed in saved BloomBox keys; the host maps them back to
/// its own mutable application objects. No signing or auth data crosses here.
enum BloomBoxHomeGuestCommand: Codable, Hashable, Sendable {
    case open(key: String, jit: Bool)
    case manage(key: String)
    case uninstall(key: String)
}

enum BloomBoxRefreshState: String, Codable, Sendable {
    case unavailable
    case submitted
    case verified
}

struct BloomBoxRefreshRequest: Codable, Hashable, Sendable {
    let bundleIdentifier: String
    let preserveExtensions: Bool
}

/// LiveContainer owns executable loading, guest containers and runtime hooks.
@MainActor
protocol BloomBoxGuestHost: AnyObject {
    func installedGuests() async throws -> [BloomBoxGuestDescriptor]
    func launch(_ request: BloomBoxLaunchRequest) async throws
}

/// SideStore (or another signer) owns authentication, certificates and signing.
/// No credential, session token or pairing-record types cross this boundary.
@MainActor
protocol BloomBoxSigningService: AnyObject {
    func refresh(_ request: BloomBoxRefreshRequest) async throws -> BloomBoxRefreshState
}

enum BloomBoxIntegrationProtocol {
    static let majorVersion = 1
}

struct SideStoreWidgetApp: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let expiration: Date
    let isActive: Bool
}

struct SideStoreWidgetApps: Equatable, Sendable {
    let apps: [SideStoreWidgetApp]
    let includesInactiveApps: Bool
    let count: Int
    let nearestExpiration: Date?
    let publishedAt: Date

    static let maximumBytes = 1_048_576

    private struct Payload: Decodable {
        struct App: Decodable {
            let bundleIdentifier: String
            let expirationDate: Date
            let name: String?
        }
        let activeApps: [App]
        let allApps: [App]?
        let lastUpdated: Date
    }

    static func decode(_ data: Data, now: Date = Date()) -> Self? {
        guard !data.isEmpty, data.count <= maximumBytes,
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.lastUpdated.timeIntervalSinceReferenceDate.isFinite,
              payload.lastUpdated <= now.addingTimeInterval(300),
              payload.activeApps.count <= 10_000 else { return nil }
        var identifiers = Set<String>()
        var earliest: Date?
        for app in payload.activeApps {
            guard !app.bundleIdentifier.isEmpty,
                  app.expirationDate.timeIntervalSinceReferenceDate.isFinite,
                  identifiers.insert(app.bundleIdentifier).inserted else { return nil }
            earliest = earliest.map { min($0, app.expirationDate) } ?? app.expirationDate
        }
        let source = payload.allApps ?? payload.activeApps
        guard source.count <= 10_000 else { return nil }
        var seen = Set<String>()
        var apps: [SideStoreWidgetApp] = []
        for app in source {
            guard !app.bundleIdentifier.isEmpty,
                  app.expirationDate.timeIntervalSinceReferenceDate.isFinite,
                  seen.insert(app.bundleIdentifier).inserted else { return nil }
            let name = app.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            apps.append(SideStoreWidgetApp(id: app.bundleIdentifier,
                name: String((name.isEmpty ? app.bundleIdentifier : name).prefix(256)),
                expiration: app.expirationDate, isActive: identifiers.contains(app.bundleIdentifier)))
        }
        guard identifiers.isSubset(of: seen) else { return nil }
        apps.sort {
            if $0.isActive != $1.isActive { return $0.isActive }
            if $0.expiration != $1.expiration { return $0.expiration < $1.expiration }
            return $0.id < $1.id
        }
        return Self(apps: apps, includesInactiveApps: payload.allApps != nil,
                    count: identifiers.count, nearestExpiration: earliest,
                    publishedAt: payload.lastUpdated)
    }
}

enum SideStoreInstallLink {
    static func link(for localIPA: URL) -> URL? {
        guard localIPA.isFileURL, localIPA.pathExtension.lowercased() == "ipa",
              localIPA.host == nil || localIPA.host == "" || localIPA.host == "localhost",
              localIPA.query == nil, localIPA.fragment == nil else { return nil }
        var link = URLComponents()
        link.scheme = "sidestore"
        link.host = "install"
        link.queryItems = [URLQueryItem(name: "url", value: localIPA.absoluteString)]
        return link.url
    }
}

enum BloomBoxAutomaticPolicy {
    static let installKey = "BloomBoxAutoInstallStable"
    static let cleanupKey = "BloomBoxAutoSafeCleanup"
    static let alertsKey = "BloomBoxImportantNotifications"
    static func enabled(_ key: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}

// A host-only local reminder. A seven-day provisioning profile reaches this
// milestone 72 hours after creation (four days before expiration).
enum BloomBoxHostRenewalReminderPolicy {
    static let realID = "BloomBoxHostRenewal72h"
    static let demoID = "BloomBoxHostRenewal72h.demo"
    static let day: TimeInterval = 86400

    static func host(in snapshot: SideStoreWidgetApps, currentBundle: String?) -> SideStoreWidgetApp? {
        guard let currentBundle else { return nil }
        let active = snapshot.apps.filter { $0.isActive }
        if let exact = active.first(where: { $0.id == currentBundle }) { return exact }
        // The published ID is sometimes the original, not resigned, bundle ID.
        // Standalone SideStore/AltStore are not BloomBox.
        let candidates = active.filter {
            ["com.kdt.livecontainer", "com.bloombox", "org.bloombox"].contains($0.id.lowercased())
        }
        return candidates.count == 1 ? candidates.first : nil
    }

    static func deadline(creation: Date?, expiry: Date, now: Date = Date()) -> Date? {
        guard expiry.timeIntervalSinceReferenceDate.isFinite, expiry > now else { return nil }
        if let creation, creation.timeIntervalSinceReferenceDate.isFinite,
           creation <= now.addingTimeInterval(300), creation < expiry,
           expiry.timeIntervalSince(creation) <= 8 * day {
            // If an unusually short profile expires earlier, warn before then.
            return min(creation.addingTimeInterval(3 * day), expiry.addingTimeInterval(-day))
        }
        // For longer-lived profiles, avoid a misleading three-day nag. When
        // creation is unavailable the published expiry gives a conservative
        // four-day remaining milestone for the usual free seven-day profile.
        return expiry.addingTimeInterval(-4 * day)
    }

    static func shouldSchedule(deadline: Date, expiry: Date, scheduledExpiry: Date?, now: Date) -> Bool {
        expiry > now && (deadline > now || scheduledExpiry != expiry)
    }
}

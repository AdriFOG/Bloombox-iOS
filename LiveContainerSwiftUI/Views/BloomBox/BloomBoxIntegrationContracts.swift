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

 // BloomSign Alpha 2: read-only data from the embedded signer's published snapshot.
enum BloomSignAccountStatus: String, Equatable, Sendable {
    case unavailable, notLinked, incomplete, saved, unknown
}

struct BloomSignPublishedApp: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let expiration: Date
    let isActive: Bool
}

struct BloomSignPublishedApps: Equatable, Sendable {
    let apps: [BloomSignPublishedApp]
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
        var apps: [BloomSignPublishedApp] = []
        for app in source {
            guard !app.bundleIdentifier.isEmpty,
                  app.expirationDate.timeIntervalSinceReferenceDate.isFinite,
                  seen.insert(app.bundleIdentifier).inserted else { return nil }
            let name = app.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            apps.append(BloomSignPublishedApp(id: app.bundleIdentifier,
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

struct BloomSignSnapshot: Equatable, Sendable {
    let engineVersion: String?
    let account: BloomSignAccountStatus
    // A missing/invalid snapshot is not an empty app list or live verification.
    let publishedApps: BloomSignPublishedApps?
}

@MainActor
protocol BloomSignStatusProvider {
    func snapshot() -> BloomSignSnapshot
}

/// Alpha 3: validated URL construction for the existing embedded installation
/// entry point. A submitted request is not an installed application.
enum BloomSignNativeInstallRequest {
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

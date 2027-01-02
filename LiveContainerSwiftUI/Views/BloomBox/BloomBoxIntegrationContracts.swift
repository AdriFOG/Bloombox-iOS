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


/// A local receipt records the expiration dates seen before a user-requested
/// renewal. Opening the signer is not proof that the renewal ran.
struct BloomSignRenewalReceipt: Codable, Equatable, Sendable {
    enum Result: String, Equatable, Sendable {
        case unavailable, waiting, partial, verified, expired
    }
    let id: UUID
    let requestedAt: Date
    let baseline: [String: Date]
    static let lifetime: TimeInterval = 24 * 60 * 60

    init?(snapshot: BloomSignPublishedApps, now: Date = Date()) {
        guard snapshot.publishedAt <= now, !snapshot.apps.isEmpty,
              now.timeIntervalSince(snapshot.publishedAt) <= Self.lifetime else { return nil }
        let active = snapshot.apps.filter { $0.isActive }
        guard !active.isEmpty else { return nil }
        id = UUID()
        requestedAt = now
        baseline = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0.expiration) })
    }

    func result(snapshot: BloomSignPublishedApps?, now: Date = Date()) -> Result {
        guard !baseline.isEmpty, baseline.count <= 10_000,
              requestedAt <= now, now.timeIntervalSince(requestedAt) <= Self.lifetime else { return .expired }
        guard let snapshot else { return .unavailable }
        guard snapshot.publishedAt > requestedAt, snapshot.publishedAt <= now else { return .waiting }
        let renewed = verifiedIDs(snapshot: snapshot, now: now).count
        if renewed == baseline.count { return .verified }
        return renewed > 0 ? .partial : .waiting
    }

    func verifiedIDs(snapshot: BloomSignPublishedApps?, now: Date = Date()) -> Set<String> {
        guard !baseline.isEmpty, baseline.count <= 10_000, requestedAt <= now,
              now.timeIntervalSince(requestedAt) <= Self.lifetime,
              let snapshot, snapshot.publishedAt > requestedAt, snapshot.publishedAt <= now else { return [] }
        return Set(snapshot.apps.compactMap { app in
            guard app.isActive, let previous = baseline[app.id],
                  app.expiration > previous, app.expiration > now else { return nil }
            return app.id
        })
    }
}

enum BloomSignExpiryHealth: Equatable, Sendable {
    case expired, urgent, soon, healthy
    static func classify(_ expiration: Date, now: Date = Date()) -> Self {
        let remaining = expiration.timeIntervalSince(now)
        if remaining <= 0 { return .expired }
        if remaining <= 24 * 60 * 60 { return .urgent }
        if remaining <= 3 * 24 * 60 * 60 { return .soon }
        return .healthy
    }
}


/// The exact public preference names in pinned SideStore source 044bd72a.
/// Only these harmless boolean settings are allowed through the bridge.
enum BloomSignPreference: String, CaseIterable, Identifiable, Sendable {
    case backgroundRefresh = "isBackgroundRefreshEnabled"
    case cellularRefresh = "isCellularRefreshEnabled"
    case keepScreenAwake = "isIdleTimeoutDisableEnabled"
    case autoLaunch = "isAutoLaunchAppAfterInstallEnabled"
    case customizeAppID = "customizeAppId"
    case customizeProfile = "customizeProvisioningProfile"
    case customizeName = "customizeInfoPlist"
    case reviewEntitlements = "customizeEntitlements"
    case customizeIcon = "customizeAppIcon"
    case localVPN = "useLocalVPN"
    case localAnisette = "useOnDeviceAnisette"
    case disableAnisetteRotation = "disableAnisetteRotation"

    var id: String { rawValue }
    var defaultValue: Bool {
        switch self {
        case .backgroundRefresh, .keepScreenAwake, .localVPN, .localAnisette: return true
        case .cellularRefresh, .autoLaunch, .disableAnisetteRotation, .customizeAppID, .customizeProfile, .customizeName, .reviewEntitlements, .customizeIcon: return false
        }
    }
    var commandName: String { "BloomSign-pref-v1-" + rawValue + ".plist" }
    var receiptName: String { "BloomSign-applied-v1-" + rawValue + ".plist" }
}

struct BloomSignPreferenceCommand: Codable, Equatable, Sendable {
    let id: UUID
    let value: Bool
    init(value: Bool) { id = UUID(); self.value = value }
}

struct BloomSignPreferenceStatus: Equatable, Sendable {
    let value: Bool
    let pending: Bool
    let known: Bool
    static func resolve(saved: Bool?, command: BloomSignPreferenceCommand?, receipt: BloomSignPreferenceCommand?, fallback: Bool) -> Self {
        if let command, receipt != command {
            return Self(value: command.value, pending: true, known: true)
        }
        if let saved { return Self(value: saved, pending: false, known: true) }
        if let receipt, command == receipt { return Self(value: receipt.value, pending: false, known: true) }
        return Self(value: fallback, pending: false, known: false)
    }
}


/// Read-only inventory from the source engine, correlated to one explicit request.
struct BloomSignDeveloperInventory: Codable, Equatable, Sendable {
    let id: UUID
    let certificates: [String]
    let profiles: [String]
    let devices: [String]
    let appIDs: [String]
    let truncated: Bool

    static func decode(_ data: Data, expected: UUID) -> Self? {
        guard data.count <= 1_048_576,
              let result = try? JSONDecoder().decode(Self.self, from: data), result.id == expected,
              [result.certificates, result.profiles, result.devices, result.appIDs].allSatisfy({
                  $0.count <= 500 && $0.allSatisfy { $0.count <= 128 }
              }) else { return nil }
        return result
    }
}


/// Public HTTPS repository URLs only. Keep authentication tokens out of the
/// command channel; reject arbitrary protocols and credentials.
enum BloomSignSourceURLPolicy {
    static func parse(_ text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count <= 2048, let parts = URLComponents(string: value),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port == nil || parts.port == 443 else { return nil }
        return parts.url
    }
}

struct BloomSignSourceInventory: Codable, Equatable, Sendable {
    struct Row: Codable, Equatable, Sendable, Identifiable {
        let name: String
        let url: String
        let removable: Bool
        var id: String { url }
    }
    let id: UUID
    let sources: [Row]
    let omitted: Int

    static func decode(_ bytes: Data, expected: UUID) -> Self? {
        guard bytes.count <= 2_097_152, let reply = try? JSONDecoder().decode(Self.self, from: bytes),
              reply.id == expected, reply.sources.count <= 500, reply.omitted >= 0,
              Set(reply.sources.map(\.url)).count == reply.sources.count,
              reply.sources.allSatisfy({ $0.name.count <= 128 && BloomSignSourceURLPolicy.parse($0.url) != nil }) else { return nil }
        return reply
    }
}


struct BloomSignInstallPrompt: Codable, Equatable, Identifiable, Sendable {
    let requestID: UUID
    let id: UUID
    let kind: String
    let details: [String]
    var choices: [String] {
        switch kind {
        case "host-replace": return ["replace-host", "cancel"]
        case "permissions": return ["approve", "cancel"]
        case "extensions": return ["keep-main", "keep-separate", "cancel"]
        case "bundle-id": return ["original-team", "original-exact", "cancel"]
        case "app-group": return ["group-correct", "group-original", "cancel"]
        case "profile-auto": return ["profile-default", "cancel"]
        case "profile-assigned": return ["profile-default", "profile-use-assigned", "cancel"]
        case "icon": return ["original-icon", "custom-icon", "cancel"]
        case "display-name": return ["original-name", "cancel"]
        case "entitlement-review": return ["original-entitlements", "cancel"]
        default: return []
        }
    }
    func accepts(_ choice: String) -> Bool {
        if choices.contains(choice) { return true }
        if kind == "display-name", choice.hasPrefix("display-name:") {
            let value = String(choice.dropFirst("display-name:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return !value.isEmpty && value.utf8.count <= 128 && value.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
        }
        guard kind == "bundle-id" else { return false }
        for prefix in ["custom-team:", "custom-exact:"] where choice.hasPrefix(prefix) {
            let bundle = String(choice.dropFirst(prefix.count))
            return BloomSignAppAction.permits(bundle) && bundle.utf8.count <= 200 && bundle.contains(".") &&
                bundle.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty } &&
                bundle.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46 }
        }
        return false
    }
    var titleES: String {
        switch kind {
        case "host-replace": return "¿Reemplazar BloomBox?"
        case "permissions": return "Revisar permisos"
        case "extensions": return "Conservar extensiones"
        case "bundle-id": return "Identificador de la app"
        case "app-group": return "Grupo de aplicaciones: revisar discrepancia"
        case "profile-auto", "profile-assigned": return "Perfil de firma"
        case "icon": return "Icono de la app"
        case "display-name": return "Nombre de la app"
        case "entitlement-review": return "Revisar permisos solicitados"
        default: return "Confirmar"
        }
    }
    var titleEN: String {
        switch kind {
        case "host-replace": return "Replace BloomBox?"
        case "permissions": return "Review permissions"
        case "extensions": return "Keep extensions"
        case "bundle-id": return "App identifier"
        case "app-group": return "Review app group discrepancy"
        case "profile-auto", "profile-assigned": return "Signing profile"
        case "icon": return "App icon"
        case "display-name": return "App display name"
        case "entitlement-review": return "Review requested entitlements"
        default: return "Confirm"
        }
    }
    static func choiceLabel(_ choice: String, english: Bool) -> String {
        switch choice {
        case "replace-host": return english ? "Replace BloomBox" : "Reemplazar BloomBox"
        case "approve": return english ? "Approve permissions" : "Aprobar permisos"
        case "keep-main": return english ? "Keep with main profile" : "Conservar con perfil principal"
        case "keep-separate": return english ? "Keep separate App IDs" : "Conservar con App IDs separados"
        case "original-team": return english ? "Original identifier + team suffix" : "Identificador original + sufijo de equipo"
        case "original-exact": return english ? "Keep original identifier" : "Conservar identificador original"
        case "group-correct": return english ? "Apply corrected group" : "Aplicar grupo corregido"
        case "group-original": return english ? "Keep original group" : "Conservar grupo original"
        case "profile-default": return english ? "Automatic profile" : "Perfil automático"
        case "profile-use-assigned": return english ? "Use assigned profile" : "Usar perfil asignado"
        case "original-icon": return english ? "Keep original icon" : "Conservar icono original"
        case "custom-icon": return english ? "Choose icon file" : "Elegir archivo de icono"
        case "original-name": return english ? "Keep original name" : "Conservar nombre original"
        case "original-entitlements": return english ? "Keep requested entitlements" : "Conservar permisos solicitados"
        default: return english ? "Cancel" : "Cancelar"
        }
    }
    static func decode(_ bytes: Data, request: UUID) -> Self? {
        guard bytes.count <= 512_000,
              let prompt = try? JSONDecoder().decode(Self.self, from: bytes),
              prompt.requestID == request, !prompt.choices.isEmpty,
              prompt.details.count <= 200, prompt.details.allSatisfy({ $0.utf8.count <= 1024 }) else { return nil }
        return prompt
    }
}


enum BloomSignAppAction: String, CaseIterable, Identifiable, Sendable {
    case refresh = "app-refresh", activate = "app-activate", deactivate = "app-deactivate"
    case backup = "app-backup", restore = "app-restore", delete = "app-delete"
    var id: String { rawValue }
    var destructive: Bool { self == .deactivate || self == .restore || self == .delete }
    static func isHost(_ bundle: String) -> Bool {
        let lower = bundle.lowercased()
        return ["com.kdt.livecontainer", "com.bloombox", "org.bloombox", "com.sidestore", "com.rileytestut.altstore"].contains(lower)
    }

    static func permits(_ bundle: String, action: Self) -> Bool {
        permits(bundle) || (action == .refresh && isHost(bundle))
    }

    static func permits(_ bundle: String) -> Bool {
        let lower = bundle.lowercased()
        return !lower.isEmpty && lower.utf8.count <= 512 &&
            !["com.sidestore", "com.rileytestut.altstore", "com.kdt.livecontainer", "com.bloombox", "org.bloombox"].contains(where: { lower.hasPrefix($0) })
    }
}

struct BloomSignManagementReply: Codable, Equatable, Sendable {
    struct Row: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let active: Bool
    }
    let id: UUID
    let certificates: [Row]
    let servers: [Row]
    let profiles: [Row]?
    let remoteCertificates: [Row]?
    static func decode(_ data: Data, expected: UUID) -> Self? {
        guard data.count <= 1_048_576, let reply = try? JSONDecoder().decode(Self.self, from: data),
              reply.id == expected,
              [reply.certificates, reply.servers, reply.remoteCertificates ?? []].allSatisfy({ rows in
                  rows.count <= 500 && Set(rows.map(\.id)).count == rows.count &&
                  rows.allSatisfy { $0.id.count == 64 && $0.id.allSatisfy { $0.isHexDigit } && $0.name.count <= 256 }
              }),
              (reply.profiles ?? []).count <= 500,
              Set((reply.profiles ?? []).map(\.id)).count == (reply.profiles ?? []).count,
              (reply.profiles ?? []).allSatisfy({ UUID(uuidString: $0.id) != nil && $0.name.count <= 128 }) else { return nil }
        return reply
    }
}


// Account display data only. The original engine never exports credentials or full email.
struct BloomSignAccountProfile: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let maskedEmail: String
    let teamName: String?
    let teamID: String?
    let teamType: String?
    let localCertificates: Int
    let remoteCertificates: Int?
    let appIDCount: Int?
    let devices: [String]?
    let validatedAt: Date?

    static func decode(_ data: Data, expected: UUID, now: Date = Date()) -> Self? {
        guard !data.isEmpty, data.count <= 131_072,
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.id == expected, value.name.count <= 256,
              value.maskedEmail.count <= 320,
              value.localCertificates >= 0, value.localCertificates <= 10_000,
              [value.remoteCertificates, value.appIDCount].compactMap({ $0 }).allSatisfy({ (0...10_000).contains($0) }),
              [value.teamName, value.teamID].compactMap({ $0 }).allSatisfy({ $0.count <= 256 }),
              value.teamType.map({ ["free", "individual", "organization", "unknown"].contains($0) }) ?? true,
              value.devices.map({ $0.count <= 500 && $0.allSatisfy({ !$0.isEmpty && $0.count <= 128 }) }) ?? true else { return nil }
        let parts = value.maskedEmail.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty, parts[0].hasSuffix("•••"),
              parts[0].dropLast(3).count <= 2 else { return nil }
        if let date = value.validatedAt {
            guard date <= now.addingTimeInterval(300), date >= now.addingTimeInterval(-3600),
                  value.appIDCount != nil else { return nil }
        } else if value.devices != nil || value.appIDCount != nil || value.remoteCertificates != nil { return nil }
        return value
    }
}


enum BloomBoxAutomaticPolicy {
    static let renewalKey = "BloomBoxAutoRenewHost"
    static let installKey = "BloomBoxAutoInstallStable"
    static let cleanupKey = "BloomBoxAutoSafeCleanup"
    static let alertsKey = "BloomBoxImportantNotifications"
    static func enabled(_ key: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
    static func host(in snapshot: BloomSignPublishedApps, currentBundle: String?) -> BloomSignPublishedApp? {
        let active = snapshot.apps.filter { $0.isActive }
        if let currentBundle, let exact = active.first(where: { $0.id == currentBundle }),
           BloomSignAppAction.permits(exact.id, action: .refresh) { return exact }
        // Never choose between multiple possible host records or identify an app by display name.
        let candidates = active.filter { BloomSignAppAction.isHost($0.id) }
        return candidates.count == 1 ? candidates.first : nil
    }
    // Explicit device-local opt-in. The exact current host keeps its existing setting.
    static let appRenewalKey = "BloomBoxAutoRenewAppsV1"
    static func canAutomaticallyRenew(_ app: BloomSignPublishedApp, currentHostID: String?) -> Bool {
        app.isActive && app.id != currentHostID && BloomSignAppAction.permits(app.id)
    }
    static func selectedApps(defaults: UserDefaults = .standard) -> Set<String> {
        Set((defaults.stringArray(forKey: appRenewalKey) ?? []).prefix(500)
            .filter { BloomSignAppAction.permits($0) })
    }
    static func dueApps(in snapshot: BloomSignPublishedApps, selected: Set<String>,
                        currentHostID: String?, now: Date = Date()) -> [BloomSignPublishedApp] {
        snapshot.apps.filter {
            selected.contains($0.id) &&
            canAutomaticallyRenew($0, currentHostID: currentHostID) &&
            needsRenewal($0.expiration, now: now)
        }.sorted { $0.expiration != $1.expiration ? $0.expiration < $1.expiration : $0.id < $1.id }
    }
    static func needsRenewal(_ expiry: Date, now: Date = Date()) -> Bool {
        expiry > now && expiry.timeIntervalSince(now) <= 3 * 24 * 3600
    }
}


// A host-only local reminder. A seven-day provisioning profile reaches this
// milestone 72 hours after creation (four days before expiration).
enum BloomBoxHostRenewalReminderPolicy {
    static let realID = "BloomBoxHostRenewal72h"
    static let demoID = "BloomBoxHostRenewal72h.demo"
    static let day: TimeInterval = 86400

    static func host(in snapshot: BloomSignPublishedApps, currentBundle: String?) -> BloomSignPublishedApp? {
        guard let currentBundle else { return nil }
        let active = snapshot.apps.filter { $0.isActive }
        if let exact = active.first(where: { $0.id == currentBundle }),
           BloomSignAppAction.permits(exact.id, action: .refresh) { return exact }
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

import Foundation

let guest = BloomBoxGuestDescriptor(
    stableKey: "local:sample.ipa", bundleIdentifier: "org.example.sample",
    displayName: "Sample", isShared: false)
let launch = BloomBoxLaunchRequest(guestKey: guest.stableKey,
                                   mode: .game, jit: .requested)
let decodedLaunch = try JSONDecoder().decode(
    BloomBoxLaunchRequest.self, from: JSONEncoder().encode(launch))
precondition(decodedLaunch == launch)
precondition(launch.requiresFreshAttach)
precondition(!BloomBoxLaunchRequest(guestKey: guest.stableKey, mode: .normal,
                                   jit: .automatic).requiresFreshAttach)

let decodedGuest = try JSONDecoder().decode(
    BloomBoxGuestDescriptor.self, from: JSONEncoder().encode(guest))
precondition(decodedGuest == guest)

let refresh = BloomBoxRefreshRequest(bundleIdentifier: guest.bundleIdentifier,
                                     preserveExtensions: true)
let decodedRefresh = try JSONDecoder().decode(
    BloomBoxRefreshRequest.self, from: JSONEncoder().encode(refresh))
precondition(decodedRefresh == refresh && decodedRefresh.preserveExtensions)
precondition(BloomBoxIntegrationProtocol.majorVersion == 1)
let commands: [BloomBoxHomeGuestCommand] = [
    .open(key: guest.stableKey, jit: false),
    .open(key: guest.stableKey, jit: true),
    .manage(key: guest.stableKey),
    .uninstall(key: guest.stableKey)
]
for command in commands {
    let encoded = try JSONEncoder().encode(command)
    let decoded = try JSONDecoder().decode(BloomBoxHomeGuestCommand.self, from: encoded)
    precondition(decoded == command, "Home action commands must survive a host boundary")
}
precondition(Set(commands).count == 4, "Action cases must remain distinct")
let homeGuest = BloomBoxHomeGuestSnapshot(
    stableKey: guest.stableKey,
    bundleIdentifier: guest.bundleIdentifier,
    displayName: guest.displayName,
    isShared: false, isRunning: false, isSigning: true,
    isEmbeddedSigner: false, isNetworkBlocked: false
)
precondition(homeGuest.stableKey == guest.stableKey)
precondition(homeGuest.isSigning && !homeGuest.isRunning)
precondition(homeGuest != BloomBoxHomeGuestSnapshot(
    stableKey: guest.stableKey, bundleIdentifier: guest.bundleIdentifier,
    displayName: guest.displayName, isShared: false, isRunning: true,
    isSigning: true, isEmbeddedSigner: false, isNetworkBlocked: false
))
print("BloomBox integration contracts are portable, Codable and host-independent.")

 // BloomSign never treats missing or malformed metadata as zero apps.
let snapshotNow = Date(timeIntervalSinceReferenceDate: 800_000_000)
func widgetData(_ apps: [[String: Any]], time: Double = 800_000_000) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["activeApps": apps, "lastUpdated": time])
}
let recorded: [[String: Any]] = [
    ["bundleIdentifier": "org.example.a", "expirationDate": 800_000_500.0],
    ["bundleIdentifier": "org.example.b", "expirationDate": 800_000_100.0]
]
let published = BloomSignPublishedApps.decode(try widgetData(recorded), now: snapshotNow)
precondition(published?.count == 2)
precondition(published?.nearestExpiration == Date(timeIntervalSinceReferenceDate: 800_000_100))
precondition(published?.publishedAt == snapshotNow)
let empty = BloomSignPublishedApps.decode(try widgetData([]), now: snapshotNow)
precondition(empty?.count == 0 && empty?.nearestExpiration == nil)
let invalidDuplicate = BloomSignPublishedApps.decode(try widgetData([recorded[0], recorded[0]]), now: snapshotNow)
precondition(invalidDuplicate == nil)
let invalidFuture = BloomSignPublishedApps.decode(try widgetData([], time: 800_000_301), now: snapshotNow)
precondition(invalidFuture == nil)
precondition(BloomSignPublishedApps.decode(Data(), now: snapshotNow) == nil)
precondition(BloomSignPublishedApps.decode(Data("{}".utf8), now: snapshotNow) == nil)
precondition(BloomSignPublishedApps.decode(Data(repeating: 0, count: BloomSignPublishedApps.maximumBytes + 1), now: snapshotNow) == nil)
print("PASS: BloomSign published metadata, zero versus unavailable, date and size validation.")

let localIPA = URL(fileURLWithPath: "/tmp/with space #?.ipa")
let nativeLink = BloomSignNativeInstallRequest.link(for: localIPA)
precondition(nativeLink?.scheme == "sidestore" && nativeLink?.host == "install")
precondition(nativeLink.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first?.value } == localIPA.absoluteString)
precondition(BloomSignNativeInstallRequest.link(for: URL(string: "https://example.org/a.ipa")!) == nil)
precondition(BloomSignNativeInstallRequest.link(for: URL(fileURLWithPath: "/tmp/a.apk")) == nil)
precondition(BloomSignNativeInstallRequest.link(for: URL(string: "file://remote.example/a.ipa")!) == nil)
print("PASS: native installation URL round-trip and invalid destination rejection.")

let fullData = try JSONSerialization.data(withJSONObject: [
    "activeApps": [["name": "Active", "bundleIdentifier": "org.example.a", "expirationDate": 800_000_500.0]],
    "allApps": [
        ["name": "Inactive", "bundleIdentifier": "org.example.c", "expirationDate": 799_000_000.0],
        ["name": "Active", "bundleIdentifier": "org.example.a", "expirationDate": 800_000_500.0]
    ],
    "lastUpdated": 800_000_000.0
])
let full = BloomSignPublishedApps.decode(fullData, now: snapshotNow)
precondition(full?.includesInactiveApps == true && full?.count == 1 && full?.apps.count == 2)
precondition(full?.apps.first?.isActive == true && full?.apps.last?.isActive == false)
precondition(full?.apps.first?.name == "Active")
precondition(published?.includesInactiveApps == false)
let inconsistent = try JSONSerialization.data(withJSONObject: [
    "activeApps": recorded, "allApps": [], "lastUpdated": 800_000_000.0
])
precondition(BloomSignPublishedApps.decode(inconsistent, now: snapshotNow) == nil)
print("PASS: active/inactive native library snapshot and inconsistent inventory rejection.")

let renewalStart = snapshotNow.addingTimeInterval(1)
let renewal = BloomSignRenewalReceipt(snapshot: published!, now: renewalStart)!
let unchanged = BloomSignPublishedApps.decode(try widgetData(recorded, time: 800_000_002), now: snapshotNow.addingTimeInterval(2))
precondition(renewal.result(snapshot: unchanged, now: snapshotNow.addingTimeInterval(3)) == .waiting)
let oneRenewed: [[String: Any]] = [
    ["bundleIdentifier": "org.example.a", "expirationDate": 800_600_000.0],
    recorded[1]
]
let partialRenewal = BloomSignPublishedApps.decode(try widgetData(oneRenewed, time: 800_000_002), now: snapshotNow.addingTimeInterval(2))
precondition(renewal.result(snapshot: partialRenewal, now: snapshotNow.addingTimeInterval(3)) == .partial)
let bothRenewed: [[String: Any]] = [
    oneRenewed[0], ["bundleIdentifier": "org.example.b", "expirationDate": 800_600_000.0]
]
let verifiedRenewal = BloomSignPublishedApps.decode(try widgetData(bothRenewed, time: 800_000_002), now: snapshotNow.addingTimeInterval(2))
precondition(renewal.result(snapshot: verifiedRenewal, now: snapshotNow.addingTimeInterval(3)) == .verified)
precondition(renewal.result(snapshot: nil, now: renewalStart) == .unavailable)
precondition(renewal.result(snapshot: verifiedRenewal, now: renewalStart.addingTimeInterval(86401)) == .expired)
precondition(renewal.result(snapshot: published, now: renewalStart) == .waiting)
precondition(BloomSignRenewalReceipt(snapshot: empty!, now: renewalStart) == nil)
let restoredRenewal = try JSONDecoder().decode(BloomSignRenewalReceipt.self, from: JSONEncoder().encode(renewal))
precondition(restoredRenewal == renewal)
print("PASS: renewal baseline, stale, partial, verified, missing and expired status.")

precondition(BloomSignPreference.allCases.count == 12)
precondition(BloomSignPreference(rawValue: "isAppLimitDisabled") == nil)
precondition(BloomSignPreference(rawValue: "isInstallConfirmationEnabled") == nil)
let prefRequest = BloomSignPreferenceCommand(value: false)
let prefBytes = try PropertyListEncoder().encode(prefRequest)
let prefRoundtrip = try PropertyListDecoder().decode(BloomSignPreferenceCommand.self, from: prefBytes)
precondition(prefRoundtrip == prefRequest)
let prefPlist = try PropertyListSerialization.propertyList(from: prefBytes, format: nil) as! [String: Any]
precondition(prefPlist["id"] as? String == prefRequest.id.uuidString)
precondition(prefPlist["value"] as? Bool == false)
precondition(BloomSignPreferenceStatus.resolve(saved: true, command: prefRequest, receipt: nil, fallback: true).pending)
precondition(BloomSignPreferenceStatus.resolve(saved: false, command: prefRequest, receipt: prefRequest, fallback: true) == .init(value: false, pending: false, known: true))
precondition(!BloomSignPreferenceStatus.resolve(saved: nil, command: nil, receipt: nil, fallback: true).known)
precondition(BloomSignPreferenceStatus.resolve(saved: true, command: prefRequest, receipt: prefRequest, fallback: false).value)
print("PASS: native settings allowlist, property list interoperability and pending/acknowledged state.")

let inventoryID = UUID()
let inv = BloomSignDeveloperInventory(id: inventoryID, certificates: ["Dev certificate"], profiles: ["Profile"], devices: ["Test device"], appIDs: ["Sample"], truncated: false)
let invBytes = try JSONEncoder().encode(inv)
precondition(BloomSignDeveloperInventory.decode(invBytes, expected: inventoryID) == inv)
precondition(BloomSignDeveloperInventory.decode(invBytes, expected: UUID()) == nil)
precondition(BloomSignDeveloperInventory.decode(Data(), expected: inventoryID) == nil)
print("PASS: source developer inventory correlation and validation.")

let sourceID = UUID()
let sourceURL = "https://example.org/apps.json"
precondition(BloomSignSourceURLPolicy.parse(sourceURL)?.absoluteString == sourceURL)
for bad in ["http://example.org", "file:///tmp/source.json", "https://user:password@example.org", "https://example.org/?token=secret", "https://example.org/#secret", "https://example.org:1234"] {
    precondition(BloomSignSourceURLPolicy.parse(bad) == nil)
}
let sourceInventory = BloomSignSourceInventory(id: sourceID, sources: [.init(name: "Example", url: sourceURL, removable: true)], omitted: 0)
let sourceBytes = try JSONEncoder().encode(sourceInventory)
precondition(BloomSignSourceInventory.decode(sourceBytes, expected: sourceID) == sourceInventory)
precondition(BloomSignSourceInventory.decode(sourceBytes, expected: UUID()) == nil)
print("PASS: native source URL policy and correlated source inventory.")

let installID = UUID()
let nativePrompt = BloomSignInstallPrompt(requestID: installID, id: UUID(), kind: "extensions", details: ["org.example.extension"])
let promptBytes = try JSONEncoder().encode(nativePrompt)
precondition(BloomSignInstallPrompt.decode(promptBytes, request: installID) == nativePrompt)
precondition(BloomSignInstallPrompt.decode(promptBytes, request: UUID()) == nil)
precondition(nativePrompt.choices == ["keep-main", "keep-separate", "cancel"])
let unknownPrompt = BloomSignInstallPrompt(requestID: installID, id: UUID(), kind: "unknown", details: [])
let unknownPromptBytes = try JSONEncoder().encode(unknownPrompt)
precondition(BloomSignInstallPrompt.decode(unknownPromptBytes, request: installID) == nil)
print("PASS: native install prompt identity, bounds and explicit extension choices.")

precondition(BloomSignAppAction.permits("org.example.app"))
precondition(!BloomSignAppAction.permits("com.SideStore.SideStore"))
precondition(!BloomSignAppAction.permits("org.bloombox.app"))
precondition(BloomSignAppAction.delete.destructive)
let managementID = UUID()
let managementReply = BloomSignManagementReply(id: managementID, certificates: [.init(id: String(repeating: "a", count: 64), name: "Development", active: true)], servers: [], profiles: [], remoteCertificates: [])
let managementBytes = try JSONEncoder().encode(managementReply)
precondition(BloomSignManagementReply.decode(managementBytes, expected: managementID) == managementReply)
precondition(BloomSignManagementReply.decode(managementBytes, expected: UUID()) == nil)
print("PASS: protected signer app identities and bounded opaque management replies.")

let profileAssetID = UUID()
let profileAsset = BloomSignManagementReply(id: managementID, certificates: [], servers: [], profiles: [.init(id: profileAssetID.uuidString, name: "Profile", active: true)], remoteCertificates: [])
let profileAssetBytes = try JSONEncoder().encode(profileAsset)
precondition(BloomSignManagementReply.decode(profileAssetBytes, expected: managementID) == profileAsset)
let badProfileAsset = BloomSignManagementReply(id: managementID, certificates: [], servers: [], profiles: [.init(id: "invalid", name: "Profile", active: true)], remoteCertificates: [])
let badProfileAssetBytes = try JSONEncoder().encode(badProfileAsset)
precondition(BloomSignManagementReply.decode(badProfileAssetBytes, expected: managementID) == nil)
print("PASS: typed profile inventory and signing asset reply bounds.")

let bundlePrompt = BloomSignInstallPrompt(requestID: installID, id: UUID(), kind: "bundle-id", details: ["org.example.app"])
precondition(bundlePrompt.accepts("custom-team:org.example.app"))
precondition(bundlePrompt.accepts("custom-exact:org.example.app"))
precondition(!bundlePrompt.accepts("custom-team:com.SideStore.SideStore"))
precondition(!bundlePrompt.accepts("custom-team:org.example..app"))
precondition(!bundlePrompt.accepts("custom-team:org.example.app/"))
precondition(!nativePrompt.accepts("custom-team:org.example.app"))
print("PASS: bounded native signing identity selection.")

let displayNamePrompt = BloomSignInstallPrompt(requestID: installID, id: UUID(), kind: "display-name", details: ["Original"])
precondition(displayNamePrompt.accepts("display-name:Mi app"))
precondition(!displayNamePrompt.accepts("display-name:"))
precondition(!displayNamePrompt.accepts("display-name:bad\nname"))
precondition(!bundlePrompt.accepts("display-name:Mi app"))
let iconChoicePrompt = BloomSignInstallPrompt(requestID: installID, id: UUID(), kind: "icon", details: ["Example"])
precondition(iconChoicePrompt.accepts("custom-icon"))
precondition(!nativePrompt.accepts("custom-icon"))
print("PASS: limited cosmetic signing customizations and typed icon choice.")

let replacementPrompt = BloomSignInstallPrompt(requestID: installID, id: UUID(), kind: "host-replace", details: ["BloomBox", "com.kdt.livecontainer"])
let replacementBytes = try JSONEncoder().encode(replacementPrompt)
precondition(BloomSignInstallPrompt.decode(replacementBytes, request: installID) == replacementPrompt)
precondition(replacementPrompt.choices == ["replace-host", "cancel"])
precondition(!replacementPrompt.accepts("approve"))
precondition(!nativePrompt.accepts("replace-host"))
precondition(!BloomSignAppAction.permits("com.kdt.livecontainer"))
print("PASS: explicit host replacement is scoped to installation, not destructive app management.")

// Renewal per-app verification and expiration severity boundaries.
precondition(renewal.verifiedIDs(snapshot: partialRenewal, now: snapshotNow.addingTimeInterval(3)) == Set(["org.example.a"]))
precondition(renewal.verifiedIDs(snapshot: verifiedRenewal, now: snapshotNow.addingTimeInterval(3)).count == 2)
precondition(renewal.verifiedIDs(snapshot: published, now: renewalStart).isEmpty)
precondition(renewal.verifiedIDs(snapshot: verifiedRenewal, now: renewalStart.addingTimeInterval(86401)).isEmpty)
precondition(BloomSignExpiryHealth.classify(snapshotNow, now: snapshotNow) == .expired)
precondition(BloomSignExpiryHealth.classify(snapshotNow.addingTimeInterval(86400), now: snapshotNow) == .urgent)
precondition(BloomSignExpiryHealth.classify(snapshotNow.addingTimeInterval(86401), now: snapshotNow) == .soon)
precondition(BloomSignExpiryHealth.classify(snapshotNow.addingTimeInterval(259201), now: snapshotNow) == .healthy)
print("PASS: per-app renewal evidence and expiry severity boundaries.")


let profileID = UUID()
let accountProfile = BloomSignAccountProfile(id: profileID, name: "Test Account", maskedEmail: "te•••@example.org",
    teamName: "Development", teamID: "TESTTEAM", teamType: "free", localCertificates: 1,
    remoteCertificates: 2, appIDCount: 3, devices: ["Test iPhone"], validatedAt: snapshotNow)
let profileBytes = try JSONEncoder().encode(accountProfile)
precondition(BloomSignAccountProfile.decode(profileBytes, expected: profileID, now: snapshotNow) == accountProfile)
precondition(BloomSignAccountProfile.decode(profileBytes, expected: UUID(), now: snapshotNow) == nil)
precondition(BloomSignAccountProfile.decode(profileBytes, expected: profileID, now: snapshotNow.addingTimeInterval(3601)) == nil)
let unmasked = BloomSignAccountProfile(id: profileID, name: "Test Account", maskedEmail: "test@example.org",
    teamName: nil, teamID: nil, teamType: nil, localCertificates: 0,
    remoteCertificates: nil, appIDCount: nil, devices: nil, validatedAt: nil)
let unmaskedBytes = try JSONEncoder().encode(unmasked)
precondition(BloomSignAccountProfile.decode(unmaskedBytes, expected: profileID, now: snapshotNow) == nil)
print("PASS: masked account profile, request correlation and validation freshness.")


precondition(BloomSignAppAction.permits("com.kdt.livecontainer", action: .refresh))
precondition(!BloomSignAppAction.permits("com.kdt.livecontainer", action: .delete))
precondition(!BloomSignAppAction.permits("com.kdt.livecontainer.evil", action: .refresh))
precondition(BloomBoxAutomaticPolicy.needsRenewal(snapshotNow.addingTimeInterval(86400), now: snapshotNow))
precondition(!BloomBoxAutomaticPolicy.needsRenewal(snapshotNow.addingTimeInterval(4 * 86400), now: snapshotNow))
precondition(!BloomBoxAutomaticPolicy.needsRenewal(snapshotNow, now: snapshotNow))
print("PASS: auto-renewal window and host mutation protection.")

// Per-app automatic renewal is opt-in and never treats a guest/protected host as a companion.
let companion = BloomSignPublishedApp(id: "com.kdt.BloomBoxMedia", name: "MediaBloom",
    expiration: snapshotNow.addingTimeInterval(86400), isActive: true)
let nativeHost = BloomSignPublishedApp(id: "com.kdt.livecontainer", name: "BloomBox",
    expiration: snapshotNow.addingTimeInterval(86400), isActive: true)
let healthy = BloomSignPublishedApp(id: "org.example.healthy", name: "Healthy",
    expiration: snapshotNow.addingTimeInterval(4 * 86400), isActive: true)
let expired = BloomSignPublishedApp(id: "org.example.expired", name: "Expired",
    expiration: snapshotNow, isActive: true)
let inactive = BloomSignPublishedApp(id: "org.example.inactive", name: "Inactive",
    expiration: snapshotNow.addingTimeInterval(86400), isActive: false)
let earlier = BloomSignPublishedApp(id: "org.example.earlier", name: "Earlier",
    expiration: snapshotNow.addingTimeInterval(3600), isActive: true)
let nativeSnapshot = BloomSignPublishedApps(apps: [nativeHost, companion, healthy, expired, inactive, earlier],
    includesInactiveApps: true, count: 5, nearestExpiration: snapshotNow, publishedAt: snapshotNow)
let renewalPreferences = UserDefaults(suiteName: "BloomSign-Test-" + UUID().uuidString)!
precondition(BloomBoxAutomaticPolicy.selectedApps(defaults: renewalPreferences).isEmpty)
let chosen: Set<String> = Set(nativeSnapshot.apps.map(\.id))
renewalPreferences.set(Array(chosen), forKey: BloomBoxAutomaticPolicy.appRenewalKey)
let persisted = BloomBoxAutomaticPolicy.selectedApps(defaults: renewalPreferences)
precondition(!persisted.contains(nativeHost.id))
precondition(BloomBoxAutomaticPolicy.dueApps(in: nativeSnapshot, selected: persisted,
    currentHostID: nativeHost.id, now: snapshotNow).map(\.id) == [earlier.id, companion.id])
precondition(BloomBoxAutomaticPolicy.dueApps(in: nativeSnapshot, selected: [], currentHostID: nativeHost.id,
    now: snapshotNow).isEmpty)
precondition(!BloomBoxAutomaticPolicy.canAutomaticallyRenew(companion, currentHostID: companion.id))
renewalPreferences.removeObject(forKey: BloomBoxAutomaticPolicy.appRenewalKey)
print("PASS: exact opt-in companions, due window, inactive/expired exclusion and independent host policy.")

// The isolated reminder tracks BloomBox, not the nearest-expiring companion.
let reminderDay = BloomBoxHostRenewalReminderPolicy.day
let signedAt = snapshotNow
let normalExpiry = signedAt.addingTimeInterval(7 * reminderDay)
let deadline = signedAt.addingTimeInterval(3 * reminderDay)
precondition(BloomBoxHostRenewalReminderPolicy.deadline(creation: signedAt, expiry: normalExpiry, now: signedAt) == deadline)
precondition(BloomBoxHostRenewalReminderPolicy.deadline(creation: nil, expiry: normalExpiry, now: signedAt) == deadline)
precondition(BloomBoxHostRenewalReminderPolicy.deadline(creation: signedAt, expiry: normalExpiry, now: signedAt.addingTimeInterval(reminderDay)) == deadline)
precondition(BloomBoxHostRenewalReminderPolicy.deadline(creation: signedAt, expiry: signedAt.addingTimeInterval(365 * reminderDay), now: signedAt) == signedAt.addingTimeInterval(361 * reminderDay))
precondition(BloomBoxHostRenewalReminderPolicy.deadline(creation: signedAt, expiry: signedAt, now: signedAt) == nil)
precondition(BloomBoxHostRenewalReminderPolicy.shouldSchedule(deadline: deadline, expiry: normalExpiry, scheduledExpiry: nil, now: deadline))
precondition(!BloomBoxHostRenewalReminderPolicy.shouldSchedule(deadline: deadline, expiry: normalExpiry, scheduledExpiry: normalExpiry, now: deadline))
precondition(BloomBoxHostRenewalReminderPolicy.shouldSchedule(deadline: deadline, expiry: normalExpiry, scheduledExpiry: normalExpiry, now: signedAt))
precondition(BloomBoxHostRenewalReminderPolicy.host(in: nativeSnapshot, currentBundle: "com.kdt.livecontainer") == nativeHost)
let standaloneSigner = BloomSignPublishedApp(id: "com.sidestore", name: "SideStore", expiration: normalExpiry, isActive: true)
let onlySigner = BloomSignPublishedApps(apps: [standaloneSigner], includesInactiveApps: false, count: 1, nearestExpiration: normalExpiry, publishedAt: snapshotNow)
precondition(BloomBoxHostRenewalReminderPolicy.host(in: onlySigner, currentBundle: "com.kdt.livecontainer.SIGNED") == nil)
precondition(BloomBoxHostRenewalReminderPolicy.realID != BloomBoxHostRenewalReminderPolicy.demoID)
print("PASS: host-only reminder milestone, deduplication, paid-profile timing and isolated demo.")

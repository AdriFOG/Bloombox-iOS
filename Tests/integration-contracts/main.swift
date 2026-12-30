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

 // SideStore never treats missing or malformed metadata as zero apps.
let snapshotNow = Date(timeIntervalSinceReferenceDate: 800_000_000)
func widgetData(_ apps: [[String: Any]], time: Double = 800_000_000) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["activeApps": apps, "lastUpdated": time])
}
let recorded: [[String: Any]] = [
    ["bundleIdentifier": "org.example.a", "expirationDate": 800_000_500.0],
    ["bundleIdentifier": "org.example.b", "expirationDate": 800_000_100.0]
]
let published = SideStoreWidgetApps.decode(try widgetData(recorded), now: snapshotNow)
precondition(published?.count == 2)
precondition(published?.nearestExpiration == Date(timeIntervalSinceReferenceDate: 800_000_100))
precondition(published?.publishedAt == snapshotNow)
let empty = SideStoreWidgetApps.decode(try widgetData([]), now: snapshotNow)
precondition(empty?.count == 0 && empty?.nearestExpiration == nil)
let invalidDuplicate = SideStoreWidgetApps.decode(try widgetData([recorded[0], recorded[0]]), now: snapshotNow)
precondition(invalidDuplicate == nil)
let invalidFuture = SideStoreWidgetApps.decode(try widgetData([], time: 800_000_301), now: snapshotNow)
precondition(invalidFuture == nil)
precondition(SideStoreWidgetApps.decode(Data(), now: snapshotNow) == nil)
precondition(SideStoreWidgetApps.decode(Data("{}".utf8), now: snapshotNow) == nil)
precondition(SideStoreWidgetApps.decode(Data(repeating: 0, count: SideStoreWidgetApps.maximumBytes + 1), now: snapshotNow) == nil)
print("PASS: SideStore published metadata, zero versus unavailable, date and size validation.")

let localIPA = URL(fileURLWithPath: "/tmp/with space #?.ipa")
let nativeLink = SideStoreInstallLink.link(for: localIPA)
precondition(nativeLink?.scheme == "sidestore" && nativeLink?.host == "install")
precondition(nativeLink.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first?.value } == localIPA.absoluteString)
precondition(SideStoreInstallLink.link(for: URL(string: "https://example.org/a.ipa")!) == nil)
precondition(SideStoreInstallLink.link(for: URL(fileURLWithPath: "/tmp/a.apk")) == nil)
precondition(SideStoreInstallLink.link(for: URL(string: "file://remote.example/a.ipa")!) == nil)
print("PASS: native installation URL round-trip and invalid destination rejection.")

let fullData = try JSONSerialization.data(withJSONObject: [
    "activeApps": [["name": "Active", "bundleIdentifier": "org.example.a", "expirationDate": 800_000_500.0]],
    "allApps": [
        ["name": "Inactive", "bundleIdentifier": "org.example.c", "expirationDate": 799_000_000.0],
        ["name": "Active", "bundleIdentifier": "org.example.a", "expirationDate": 800_000_500.0]
    ],
    "lastUpdated": 800_000_000.0
])
let full = SideStoreWidgetApps.decode(fullData, now: snapshotNow)
precondition(full?.includesInactiveApps == true && full?.count == 1 && full?.apps.count == 2)
precondition(full?.apps.first?.isActive == true && full?.apps.last?.isActive == false)
precondition(full?.apps.first?.name == "Active")
precondition(published?.includesInactiveApps == false)
let inconsistent = try JSONSerialization.data(withJSONObject: [
    "activeApps": recorded, "allApps": [], "lastUpdated": 800_000_000.0
])
precondition(SideStoreWidgetApps.decode(inconsistent, now: snapshotNow) == nil)
print("PASS: active/inactive native library snapshot and inconsistent inventory rejection.")

let companion = SideStoreWidgetApp(id: "com.kdt.BloomBoxMedia", name: "MediaBloom",
    expiration: snapshotNow.addingTimeInterval(86400), isActive: true)
let nativeHost = SideStoreWidgetApp(id: "com.kdt.livecontainer", name: "BloomBox",
    expiration: snapshotNow.addingTimeInterval(86400), isActive: true)
let healthy = SideStoreWidgetApp(id: "org.example.healthy", name: "Healthy",
    expiration: snapshotNow.addingTimeInterval(4 * 86400), isActive: true)
let expired = SideStoreWidgetApp(id: "org.example.expired", name: "Expired",
    expiration: snapshotNow, isActive: true)
let inactive = SideStoreWidgetApp(id: "org.example.inactive", name: "Inactive",
    expiration: snapshotNow.addingTimeInterval(86400), isActive: false)
let earlier = SideStoreWidgetApp(id: "org.example.earlier", name: "Earlier",
    expiration: snapshotNow.addingTimeInterval(3600), isActive: true)
let nativeSnapshot = SideStoreWidgetApps(apps: [nativeHost, companion, healthy, expired, inactive, earlier],
    includesInactiveApps: true, count: 5, nearestExpiration: snapshotNow, publishedAt: snapshotNow)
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
let standaloneSigner = SideStoreWidgetApp(id: "com.sidestore", name: "SideStore", expiration: normalExpiry, isActive: true)
let onlySigner = SideStoreWidgetApps(apps: [standaloneSigner], includesInactiveApps: false, count: 1, nearestExpiration: normalExpiry, publishedAt: snapshotNow)
precondition(BloomBoxHostRenewalReminderPolicy.host(in: onlySigner, currentBundle: "com.kdt.livecontainer.SIGNED") == nil)
precondition(BloomBoxHostRenewalReminderPolicy.realID != BloomBoxHostRenewalReminderPolicy.demoID)
print("PASS: host-only reminder milestone, deduplication, paid-profile timing and isolated demo.")

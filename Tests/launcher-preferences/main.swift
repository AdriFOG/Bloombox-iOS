import Foundation

let suite = "BloomBox.ReservedLauncher." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }

precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults) == "ios")
defaults.set("keep-home-layout", forKey: "LiveBoardHomeLayout")
defaults.set("cinematic", forKey: BloomBoxLaunchPreferences.primaryKey)
defaults.set("cinematic", forKey: BloomBoxLaunchPreferences.sessionKey)
defaults.set(true, forKey: BloomBoxLaunchPreferences.pendingKey)
defaults.set("Game.app", forKey: BloomBoxLaunchPreferences.pendingAppKey)
precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.primaryKey) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "ios")
precondition(defaults.bool(forKey: BloomBoxLaunchPreferences.pendingKey) == false)
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.pendingAppKey) == nil)
precondition(defaults.string(forKey: "LiveBoardHomeLayout") == "keep-home-layout")

for oldMode in ["bigPicture", "reserved", "unknown", "cinematic"] {
    defaults.set(oldMode, forKey: BloomBoxLaunchPreferences.sessionKey)
    precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults) == "ios")
    precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "ios")
}
print("PASS: Retired launcher selections return to Home without removing user data.")

let firstProfile = "primary"
let gamesProfile = "second-" + UUID().uuidString
defaults.set([firstProfile: "hybrid"], forKey: BloomBoxLaunchPreferences.profileModesKey)
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: firstProfile) == "ios")
precondition(BloomBoxLaunchPreferences.autoGameBox(defaults: defaults, profileID: firstProfile))
precondition(BloomBoxLaunchPreferences.shouldAutoGameBox(defaults: defaults, profileID: firstProfile))
precondition(!BloomBoxLaunchPreferences.autoGameBox(defaults: defaults, profileID: gamesProfile))
precondition((defaults.dictionary(forKey: BloomBoxLaunchPreferences.profileModesKey) as? [String: String])?[firstProfile] == "ios")
BloomBoxLaunchPreferences.setAutoGameBox(false, profileID: firstProfile, defaults: defaults)
precondition(!BloomBoxLaunchPreferences.autoGameBox(defaults: defaults, profileID: firstProfile))
BloomBoxLaunchPreferences.setAutoGameBox(true, profileID: firstProfile, defaults: defaults)
BloomBoxLaunchPreferences.setPreferredMode("gamebox", profileID: gamesProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: firstProfile) == "ios")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: gamesProfile) == "gamebox")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: "new-profile") == "ios")
precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults, profileID: firstProfile) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "ios")
precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults, profileID: gamesProfile) == "gamebox")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "gamebox")
BloomBoxLaunchPreferences.setPreferredMode("reserved", profileID: firstProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: firstProfile) == "ios")
BloomBoxLaunchPreferences.rememberGame("Husk", profileID: firstProfile, defaults: defaults)
BloomBoxLaunchPreferences.rememberGame("Husk", profileID: firstProfile, defaults: defaults)
BloomBoxLaunchPreferences.rememberGame("MelonNX", profileID: firstProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.recentGames(profileID: firstProfile, defaults: defaults) == ["MelonNX", "Husk"])
precondition(BloomBoxLaunchPreferences.recentGames(profileID: gamesProfile, defaults: defaults).isEmpty)
precondition(defaults.string(forKey: "LiveBoardHomeLayout") == "keep-home-layout")
print("PASS: Migrated iOS/GameBox preferences persist independently for each profile; no stale game sessions.")


// Nova is a separate saved experience, sharing the existing Home guest runtime.
let novaProfile = "nova-" + UUID().uuidString
BloomBoxLaunchPreferences.setPreferredMode("nova", profileID: novaProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: novaProfile) == "nova")
precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults, profileID: novaProfile) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.primaryKey) == "nova")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "ios")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: firstProfile) == "ios")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: gamesProfile) == "gamebox")
precondition(defaults.string(forKey: "LiveBoardHomeLayout") == "keep-home-layout")
print("PASS: Nova persists per profile and preserves the existing iOS guest runtime.")

BloomBoxLaunchPreferences.setPreferredMode("nova", profileID: firstProfile, defaults: defaults)
precondition(!BloomBoxLaunchPreferences.shouldAutoGameBox(defaults: defaults, profileID: firstProfile))
BloomBoxLaunchPreferences.setPreferredMode("ios", profileID: firstProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.shouldAutoGameBox(defaults: defaults, profileID: firstProfile))
precondition(!BloomBoxLaunchPreferences.autoGameBox(defaults: defaults, profileID: novaProfile))
print("PASS: automatic GameBox is independent, profile-scoped and only applies to iOS Home.")

let legacyProfile = "legacy-" + UUID().uuidString
BloomBoxLaunchPreferences.setPreferredMode("legacy", profileID: legacyProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: legacyProfile) == "legacy")
precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults, profileID: legacyProfile) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.primaryKey) == "legacy")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "ios")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: novaProfile) == "nova")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: gamesProfile) == "gamebox")
precondition(defaults.string(forKey: "LiveBoardHomeLayout") == "keep-home-layout")
print("PASS: Legacy persists independently and preserves the shared guest runtime.")

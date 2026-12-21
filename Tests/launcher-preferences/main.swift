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


// Migrate Nova once while keeping the new styles independent per profile.
let novaProfile = "nova-" + UUID().uuidString
let customNovaProfile = "nova-custom"
let appearanceKey = BloomBoxLaunchPreferences.homeAppearanceKey
typealias HomeAppearance = BloomBoxLaunchPreferences.HomeAppearance
defaults.set(HomeAppearance.write([customNovaProfile: .init(novaDock: true, novaDrawer: false)])!, forKey: appearanceKey)
defaults.set([
    firstProfile: "ios", gamesProfile: "gamebox", "compact": "minimal",
    novaProfile: "nova", customNovaProfile: "nova", "old-hybrid": "hybrid"
], forKey: BloomBoxLaunchPreferences.profileModesKey)
precondition(BloomBoxLaunchPreferences.resetForNewProcess(defaults: defaults, profileID: novaProfile) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.primaryKey) == "ios")
precondition(defaults.string(forKey: BloomBoxLaunchPreferences.sessionKey) == "ios")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: gamesProfile) == "gamebox")
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: "compact") == "minimal")
precondition(BloomBoxLaunchPreferences.shouldAutoGameBox(defaults: defaults, profileID: "old-hybrid"))
precondition(!BloomBoxLaunchPreferences.shouldAutoGameBox(defaults: defaults, profileID: novaProfile))

var styles = HomeAppearance.read(defaults.data(forKey: appearanceKey)!)
precondition(styles[novaProfile] == HomeAppearance(novaDock: true, novaDrawer: true, novaTopBar: true))
precondition(styles[customNovaProfile] == HomeAppearance(novaDock: true, novaDrawer: false))
precondition(styles[firstProfile] == nil)
styles[novaProfile]?.novaDock = false
defaults.set(HomeAppearance.write(styles)!, forKey: appearanceKey)
BloomBoxLaunchPreferences.setPreferredMode("minimal", profileID: novaProfile, defaults: defaults)
BloomBoxLaunchPreferences.setPreferredMode("ios", profileID: novaProfile, defaults: defaults)
BloomBoxLaunchPreferences.setPreferredMode("nova", profileID: novaProfile, defaults: defaults)
precondition(BloomBoxLaunchPreferences.preferredMode(defaults: defaults, profileID: novaProfile) == "ios")
precondition(HomeAppearance.read(defaults.data(forKey: appearanceKey)!) == styles)
precondition(defaults.string(forKey: "LiveBoardHomeLayout") == "keep-home-layout")
print("PASS: Nova moves into independent iPhone styles without changing other launchers or layouts.")

let oldStyles = HomeAppearance.read(Data(#"{"legacy":{"novaDock":true,"novaDrawer":true}}"#.utf8))
precondition(oldStyles["legacy"] == HomeAppearance(novaDock: true, novaDrawer: true))

let searchLegacy = Data(#"{"before":{"novaDock":true,"novaDrawer":true,"novaTopBar":true}}"#.utf8)
var searchStyles = HomeAppearance.read(searchLegacy)
precondition(searchStyles["before"]?.novaSearchBar == false)
precondition(searchStyles["before"]?.novaSearchShortcut == nil)
searchStyles["before"]?.novaSearchBar = true
searchStyles["before"]?.novaSearchShortcut = "Test.app"
searchStyles["another"] = HomeAppearance(novaSearchBar: false, novaSearchShortcut: "Other.app")
let savedSearchStyles = HomeAppearance.read(HomeAppearance.write(searchStyles)!)
precondition(savedSearchStyles == searchStyles)
precondition(savedSearchStyles["before"]?.novaSearchShortcut == "Test.app")
precondition(savedSearchStyles["before"]?.novaDock == true)
precondition(savedSearchStyles["another"]?.novaSearchBar == false)
precondition(savedSearchStyles["another"]?.novaSearchShortcut == "Other.app")
print("PASS: Search bar defaults off and shortcuts stay per profile.")

let prototype = Data(#"{"before":{"showsPlayer":true,"showsGreeting":true,"greeting":"Olà","showsWeather":false,"showsDate":true}}"#.utf8)
var migratedStyles = HomeAppearance.read(searchLegacy, legacy: prototype)
precondition(migratedStyles["before"]?.bar == .media && migratedStyles["before"]?.widgets.greeting == "Olà")
let fresh = HomeAppearance()
precondition(fresh.bar == .none && fresh.barPosition == .bottom && !fresh.widgets.visible && fresh.city.isEmpty)
precondition(savedSearchStyles["before"]?.bar == .search)
for bar in BloomBoxLaunchPreferences.BarContent.allCases {
    for position in [BloomBoxLaunchPreferences.BarPosition.top, .bottom] {
        migratedStyles["before"]?.bar = bar
        migratedStyles["before"]?.barPosition = position
        migratedStyles["before"]?.widgets.showsDate = false
        migratedStyles["before"]?.widgets.showsWeather = true
        migratedStyles["before"]?.widgets.showsGreeting = false
        migratedStyles["before"]?.city = "Lima"
        let roundTrip = HomeAppearance.read(HomeAppearance.write(migratedStyles)!, legacy: prototype)
        precondition(roundTrip == migratedStyles && roundTrip["before"]?.bar == bar)
        precondition(roundTrip["before"]?.novaSearchBar == (bar == .search))
    }
}
print("PASS: all bar placements, prototype migration and independent Home widgets")

let stock = Data(#"{"before":{"showsPlayer":false,"showsGreeting":true,"greeting":"Ohayou !!","showsWeather":true,"showsDate":true}}"#.utf8)
precondition(HomeAppearance.read(searchLegacy, legacy: stock)["before"]?.widgets.visible == false)
for bar in BloomBoxLaunchPreferences.BarContent.allCases {
    for large in [true, false] {
        var style = HomeAppearance()
        style.bar = bar
        style.widgets = .init(showsWeather: true, showsDate: true, showsGreeting: true)
        let bottom = style.footerHeight(large: large) + style.topHeight
        style.barPosition = .top
        precondition(style.footerHeight(large: large) + style.topHeight == bottom)
        precondition(bottom == (large ? 178 : 164) + 104 + 52)
        precondition(style.scrollsGrid(height: 530, large: large, editing: false))
        precondition(!style.scrollsGrid(height: 900, large: large, editing: true))
    }
}
print("PASS: no prototype defaults, consistent page reservations and compact scroll routing")


var message = BloomBoxLaunchPreferences.HomeWidgets(showsGreeting: true, greeting: "Hola")
message.extraGreetings = [" ", "Otra frase"]
message.greetingInterval = 15
message.greetingPosition = .init(x: -1, y: 8)
precondition(message.phrases == ["Hola", "Otra frase"] && message.rotation == 15)
precondition(message.greetingPosition?.clamped == .init(x: 0, y: 1))
precondition(message.visible && !message.reservesSpace)
let messageData = try JSONEncoder().encode(message)
let roundtrip = try JSONDecoder().decode(BloomBoxLaunchPreferences.HomeWidgets.self, from: messageData)
precondition(roundtrip == message)
let oldMessage = Data(#"{"showsWeather":false,"showsDate":false,"showsGreeting":true,"greeting":"Original"}"#.utf8)
let decoded = try JSONDecoder().decode(BloomBoxLaunchPreferences.HomeWidgets.self, from: oldMessage)
precondition(decoded.phrases == ["Original"] && decoded.greetingPosition == nil && decoded.rotation == 0)
print("PASS: bounded rotating phrases, normalized free placement and migration")

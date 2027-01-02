import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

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

// Old profiles used mediaBar and barPosition as a mutually exclusive choice.
let legacyMusic = Data(#"{"left":{"mediaBar":true,"barPosition":"top","novaDock":true},"right":{"novaSearchBar":true,"barPosition":"bottom"}}"#.utf8)
let converted = HomeAppearance.read(legacyMusic)
precondition(converted["left"]?.mediaPosition == .top && converted["left"]?.dockStyle == .compact)
precondition(converted["left"]?.rows(at: .top) == [.media] && converted["right"]?.rows(at: .bottom) == [.search])
precondition(converted["right"]?.dockStyle == .glass)
let dualLegacy = HomeAppearance.read(Data(#"{"before":{"novaSearchBar":true,"barPosition":"top"}}"#.utf8), legacy: prototype)
precondition(dualLegacy["before"]?.rows(at: .top) == [.search, .media])
let malformed = HomeAppearance.read(Data(#"{"left":{"mediaPosition":"north","barPosition":"top","mediaBar":true,"translucentDock":"invalid"}}"#.utf8))
precondition(malformed["left"]?.mediaPosition == .top && malformed["left"]?.dockStyle == .glass)

precondition(malformed["left"]?.dockOpacity == HomeAppearance.defaultDockOpacity)
let opacityProfiles = Data(#"{"left":{"dockOpacity":-0.1},"right":{"dockOpacity":1.2},"center":{"dockOpacity":0.17},"old":{"dockOpacity":"bad"}}"#.utf8)
let opacities = HomeAppearance.read(opacityProfiles)
precondition(opacities["left"]?.dockOpacity == 0 && opacities["right"]?.dockOpacity == 1)
precondition(opacities["center"]?.dockOpacity == 0.17 && opacities["old"]?.dockOpacity == HomeAppearance.defaultDockOpacity)
precondition(HomeAppearance.read(HomeAppearance.write(opacities)!) == opacities)

let tints = HomeAppearance.read(Data(#"{"custom":{"dockTintRGB":65535},"invalid":{"dockTintRGB":16777216},"old":{}}"#.utf8))
precondition(tints["custom"]?.dockTintRGB == 0x00FFFF)
precondition(tints["invalid"]?.dockTintRGB == nil && tints["old"]?.dockTintRGB == nil)
precondition(HomeAppearance.read(HomeAppearance.write(tints)!) == tints)

let navProfiles = Data(#"{"glass":{},"simple":{"navigationStyle":"simple"},"hidden":{"navigationStyle":"hidden"},"unknown":{"navigationStyle":"future"}}"#.utf8)
let navStyles = HomeAppearance.read(navProfiles)
precondition(navStyles["glass"]?.navigationStyle == .glass)
precondition(navStyles["simple"]?.navigationStyle == .simple)
precondition(navStyles["hidden"]?.navigationHeight == 0)
precondition(navStyles["unknown"]?.navigationStyle == .glass)
precondition(HomeAppearance.read(HomeAppearance.write(navStyles)!) == navStyles)
for dock in BloomBoxLaunchPreferences.DockStyle.allCases {
    var shown = HomeAppearance()
    shown.dockStyle = dock
    var hidden = shown
    hidden.navigationStyle = .hidden
    for large in [false, true] {
        precondition(shown.footerHeight(large: large) - hidden.footerHeight(large: large) == 52)
        precondition(shown.stripHeight(large: large) == hidden.stripHeight(large: large))
    }
}

typealias Position = BloomBoxLaunchPreferences.BarPosition
let settings: [Position?] = [nil, .top, .bottom]
var checked = 0
for dock in BloomBoxLaunchPreferences.DockStyle.allCases {
    for search in settings {
        for player in settings {
            for date in [false, true] {
                for large in [false, true] {
                    var style = HomeAppearance(novaSearchBar: search != nil, novaSearchShortcut: "kept")
                    style.dockStyle = dock
                    style.barPosition = search ?? .top
                    style.mediaBar = player != nil
                    style.mediaPosition = player ?? .bottom
                    style.widgets.showsDate = date
                    let above = style.rows(at: .top)
                    let below = style.rows(at: .bottom)
                    let rows = above + below
                    precondition(Set(rows).count == rows.count)
                    precondition(above.contains(.search) == (search == .top))
                    precondition(below.contains(.search) == (search == .bottom))
                    precondition(above.contains(.media) == (player == .top))
                    precondition(below.contains(.media) == (player == .bottom))
                    if search == player && search != nil { precondition(rows == [.search, .media]) }
                    let dates = rows.filter { style.showsDate(in: $0) }
                    precondition(dates.count == (date ? 1 : 0))
                    if date && search != nil { precondition(dates == [.search]) }
                    if date && search == nil && player == nil { precondition(dates == [.date]) }
                    let height = style.footerHeight(large: large)
                    let icons = style.dockHeight(large: large)
                    let rowSpace = CGFloat(rows.count) * 52
                    precondition(height >= 52 + icons + 4 + rowSpace)
                    let strip = style.stripHeight(large: large)
                    if dock == .translucent || dock == .gaussian {
                        let beforeIcons = strip - icons - 4 - CGFloat(below.count) * 52
                        precondition(beforeIcons == CGFloat(above.filter { $0 != .date }.count) * 52)
                        precondition(strip <= height - 52)
                    } else { precondition(strip == 0) }
                    precondition(style.topHeight == 0)
                    for editing in [false, true] {
                        let limit = height + (editing ? 501 : 471)
                        precondition(style.scrollsGrid(height: limit - 1, large: large, editing: editing))
                        precondition(!style.scrollsGrid(height: limit, large: large, editing: editing))
                    }
                    style.widgets.showsWeather = true
                    precondition(style.topHeight == 104 && style.footerHeight(large: large) == height)
                    precondition(style.scrollsGrid(height: 320, large: large, editing: false))
                    precondition(!style.scrollsGrid(height: 920, large: large, editing: true))
                    let saved = ["one": style, "two": fresh]
                    precondition(HomeAppearance.read(HomeAppearance.write(saved)!) == saved)
                    checked += 1
                }
            }
        }
    }
}
precondition(checked == 144)
print("PASS: legacy migration and \(checked) Dock layouts, position, order, date, strip bounds and profiles")

let blurSamples = HomeAppearance.read(Data(#"{"a":{"dockBlur":-2,"translucentDock":true},"b":{"dockBlur":99,"gaussianDock":true,"translucentDock":true},"c":{"dockBlur":"bad","novaDock":true,"gaussianDock":true}}"#.utf8))
precondition(blurSamples["a"]?.dockBlur == 0 && blurSamples["a"]?.dockStyle == .translucent)
precondition(blurSamples["b"]?.dockBlur == 40 && blurSamples["b"]?.dockStyle == .gaussian)
precondition(blurSamples["c"]?.dockBlur == HomeAppearance.defaultDockBlur && blurSamples["c"]?.dockStyle == .compact)
precondition(HomeAppearance.clampedDockBlur(.nan) == HomeAppearance.defaultDockBlur)
var gaussian = HomeAppearance()
gaussian.dockStyle = .gaussian
gaussian.dockBlur = 26
gaussian.dockOpacity = 0
gaussian.dockTintRGB = 0xFFAA32
gaussian.navigationStyle = .hidden
let pair = ["a": gaussian, "b": HomeAppearance()]
precondition(HomeAppearance.read(HomeAppearance.write(pair)!) == pair)
gaussian.dockStyle = .translucent
precondition(gaussian.dockBlur == 26 && gaussian.dockStyle == .translucent)
gaussian.dockStyle = .glass
precondition(!gaussian.usesDockStrip)
for canvas in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390),
               CGSize(width: 200, height: 426)] {
    let w = canvas.width, h = canvas.height
    for gap: CGFloat in [0, 15, 19.5, 34, 49] {
        func strip(_ x: CGFloat) -> CGRect? {
            HomeAppearance.visibleStrip(CGRect(x: x, y: h - 180, width: w, height: 180 - gap), canvas: canvas)
        }
        precondition(strip(0) == CGRect(x: 0, y: h - 180, width: w, height: 180))
        precondition(strip(-w) == nil && strip(w) == nil)
        for progress: CGFloat in [0.25, 0.5, 0.75] {
            let left = strip(-w * progress)!, right = strip(w * (1 - progress))!
            precondition(left.maxY == h && right.maxY == h && left.maxX == right.minX)
            precondition(left.width + right.width == w && left.minX == 0 && right.maxX == w)
            precondition(left.width == w * (1 - progress) && right.width == w * progress)
        }
    }
    precondition(HomeAppearance.visibleStrip(CGRect(x: 0, y: h + 30, width: w, height: 80), canvas: canvas) == nil)
    precondition(HomeAppearance.visibleStrip(CGRect(x: 0, y: -100, width: w, height: 80), canvas: canvas) == nil)
}
print("PASS: Gaussian legacy, profiles, hidden selector, physical bottom, page transitions and offscreen anchors")

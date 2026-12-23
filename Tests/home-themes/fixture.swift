// Stand-ins for the image codecs only. The test exercises actual file I/O and preferences.
enum BloomBoxL10n { static func t(_ key: String) -> String { key } }
enum BloomBoxThemeMedia {
    // Linux does not have ImageIO or AVFoundation. Simulate a native GPS metadata hit.
    static func includesLocation(_ bytes: Data, url: URL) throws -> Bool { bytes == Data("tagged".utf8) }
}
typealias CFData = Data
func CGImageSourceCreateWithData(_ d: Data, _ options: Any?) -> Data? { d.isEmpty ? nil : d }
func CGImageSourceGetCount(_ d: Data) -> Int { 1 }
struct UIImage {
    var data: Data
    init?(data: Data) { self.data = data }
    func jpegData(compressionQuality: Double) -> Data? { data }
}
enum BloomBoxProfileStore { static let activeKey = "profileID" }
enum BloomBoxUserProfile { static let primaryID = "primary" }
enum BloomBoxWidgetMedia {
    static func url(for name: String) -> URL? {
        name.hasPrefix("widget-") && !name.contains("/") ? folder.appendingPathComponent(name) : nil
    }
    static func importData(_ data: Data) throws -> String {
        let name = "widget-in.jpg"
        try data.write(to: folder.appendingPathComponent(name))
        return name
    }
}
enum BloomBoxMotionMedia {
    static func url(_ name: String) -> URL? { nil }
    static func importFile(_ url: URL) throws -> String { "motion-test.gif" }
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let suite = "BloomTheme." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
typealias Style = BloomBoxLaunchPreferences.HomeAppearance
let key = BloomBoxLaunchPreferences.homeAppearanceKey
let wallpaper = folder.appendingPathComponent("wallpaper.jpg")
let bytes = Data([255,216,255,217])
try bytes.write(to: wallpaper)
var src = Style(novaDock: true, novaDrawer: true, novaTopBar: true, novaSearchShortcut: "privateShortcut")
src.barPosition = .top
src.bar = .media
src.widgets = .init(showsWeather: true, showsDate: true, showsGreeting: true, greeting: "privateHello")
src.widgets.extraGreetings = ["privateSecondPhrase"]
src.widgets.greetingPosition = .init(x: 0.3, y: 0.64)
src.widgets.greetingInterval = 60
src.city = "privateCity"
var receiver = Style(novaSearchShortcut: "local")
receiver.city = "localCity"
receiver.widgets.showsGreeting = false
receiver.widgets.greeting = "receiverPrivate"
receiver.widgets.extraGreetings = ["receiverSecond"]
receiver.widgets.greetingInterval = 300
defaults.set(Style.write(["from": src, "to": receiver]), forKey: key)
defaults.set("privateHistory", forKey: "ManzanaLibraryRecents")
defaults.set("photo", forKey: "LiveBoardWallpaperStyle")
defaults.set(true, forKey: "LiveBoardWallpaperFit")
defaults.set(0.5, forKey: "LiveBoardWallpaperDim")
var layout = LiveBoardHomeLayout()
layout.initialized = true
layout.dock = ["app"]
layout.hidden = ["privateHidden"]
layout.aliases = ["app": "privateAlias"]
defaults.set(layout.encoded, forKey: "LiveBoardHomeLayout")
let widget = BloomBoxPlacedWidget(kind: "clock", slot: 2, columns: 2, rows: 2, tapActionKey: "privateShortcut")
defaults.set(String(decoding: try JSONEncoder().encode([0: [widget]]), as: UTF8.self), forKey: "BloomBoxPlacedWidgetsV2")
func apply(_ data: Data) throws -> LiveBoardHomeLayout {
    try BloomBoxThemePackage.apply(data, defaults: defaults, currentLayout: layout,
        appKeys: ["app", "privateHidden"], favorites: [], wallpaperURL: wallpaper, profileID: "to")
}
let data = try BloomBoxThemePackage.capture(defaults: defaults, profileID: "from", wallpaperURL: wallpaper)
let file = folder.appendingPathComponent("test.bbtheme")
try data.write(to: file)
let encoded = String(decoding: data, as: UTF8.self)
for term in ["privateHello","privateSecondPhrase","privateShortcut","privateCity","privateHistory","privateHidden","privateAlias","localCity"] {
    precondition(!encoded.contains(term))
}
let optIn = try BloomBoxThemePackage.capture(defaults: defaults, profileID: "from", wallpaperURL: wallpaper, includeGreeting: true)
precondition(String(decoding: optIn, as: UTF8.self).contains("privateHello"))
precondition(String(decoding: optIn, as: UTF8.self).contains("privateSecondPhrase"))
defaults.set("black", forKey: "LiveBoardWallpaperStyle")
defaults.set("{}", forKey: "BloomBoxPlacedWidgetsV2")
try Data().write(to: wallpaper)
let applied = try apply(Data(contentsOf: file))
let restored = Style.load(defaults)["to"]!
let picture = try Data(contentsOf: wallpaper)
precondition(picture == bytes && defaults.string(forKey: "LiveBoardWallpaperStyle") == "photo")
precondition(applied.hidden == layout.hidden && applied.dock == layout.dock && restored.novaDrawer && restored.novaDock)
precondition(restored.bar == .media && restored.barPosition == .top && restored.widgets.showsWeather && restored.widgets.showsDate)
precondition(restored.widgets.greetingPosition == src.widgets.greetingPosition && restored.widgets.rotation == 300
    && !restored.widgets.showsGreeting && restored.widgets.extraGreetings == ["receiverSecond"])
precondition(restored.city == "localCity" && restored.novaSearchShortcut == "local" && restored.widgets.greeting == "receiverPrivate")
precondition(defaults.string(forKey: "BloomBoxPlacedWidgetsV2")!.contains(widget.id))
_ = try apply(optIn)
let optedIn = Style.load(defaults)["to"]?.widgets
precondition(optedIn?.greeting == "privateHello" && optedIn?.extraGreetings == ["privateSecondPhrase"]
    && optedIn?.showsGreeting == true && optedIn?.rotation == 60 && Style.load(defaults)["from"] == src)
for raw in [Data("tagged".utf8),Data("exif:GPSLatitude".utf8),Data("com.apple.quicktime.location.ISO6709".utf8),
            Data([0xa9,0x78,0x79,0x7a])] {
    try raw.write(to: wallpaper)
    let blocked = try? BloomBoxThemePackage.capture(defaults: defaults, profileID: "from", wallpaperURL: wallpaper)
    let original = try Data(contentsOf: wallpaper)
    precondition(blocked == nil && original == raw)
    let local = try BloomBoxThemePackage.capture(defaults: defaults, profileID: "from", wallpaperURL: wallpaper,
                                                 localRecovery: true)
    precondition(!local.isEmpty)
}
try bytes.write(to: wallpaper)
let invalidFlag = try JSONSerialization.data(withJSONObject: ["format":"bbtheme","version":2,
    "mediaBase64":[String:String](), "settings":["LiveBoardLargeIcons":NSNull()]])
precondition((try? apply(invalidFlag)) == nil && Style.load(defaults)["from"] == src)
print("PASS: location tags blocked for sharing, untouched originals, private recovery and invalid flag rejected")
print("PASS: capture → .bbtheme → store apply, two profiles, widgets, wallpaper, Dock, drawer and privacy")
let legacy = #"{"novaDock":true,"novaDrawer":false,"novaTopBar":true,"novaSearchBar":true,"cherryBloom":{"showsPlayer":false,"showsGreeting":true,"greeting":"legacy","showsWeather":false,"showsDate":true}}"#
func wrapped(_ text: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["format":"bbtheme", "version":2,
        "mediaBase64":[String:String](), "settings":["BloomBoxPortableHomeAppearanceV1":text]])
}
_ = try apply(wrapped(legacy))
let existing = Style.load(defaults)
precondition(existing["to"]!.bar == .search && existing["to"]!.barPosition == .bottom && existing["to"]!.widgets.greeting == "legacy")
precondition((try? apply(wrapped("not JSON"))) == nil && Style.load(defaults) == existing)
var carryover = src
carryover.navigationStyle = .hidden
carryover.novaSearchBar = true
carryover.dockStyle = .translucent
carryover.dockBlur = 37
carryover.dockTintRGB = 0x22AA77
carryover.dockOpacity = 0.49
for path in CommandLine.arguments.dropFirst(2) {
    defaults.set(Style.write(["from": src, "to": carryover]), forKey: key)
    _ = try apply(Data(contentsOf: URL(fileURLWithPath: path)))
    let profiles = Style.load(defaults)
    let result = profiles["to"]!
    precondition(!result.mediaBar && !result.novaSearchBar && result.dockStyle == .glass)
    precondition(result.navigationStyle == .glass && result.dockBlur == Style.defaultDockBlur)
    precondition(!result.widgets.showsWeather && !result.widgets.showsDate && !result.widgets.showsGreeting)
    precondition(result.widgets.phrases == carryover.widgets.phrases
                 && result.widgets.rotation == carryover.widgets.rotation
                 && result.widgets.greetingPosition == carryover.widgets.greetingPosition)
    precondition(result.city == carryover.city && result.novaSearchShortcut == carryover.novaSearchShortcut)
    precondition(result.dockTintRGB == carryover.dockTintRGB && result.dockOpacity == carryover.dockOpacity)
    precondition(profiles["from"] == src)
}

defaults.set(Style.write(["from": src, "to": carryover]), forKey: key)
let wallpaperOnly = try JSONSerialization.data(withJSONObject: ["format":"bbtheme","version":2,
    "mediaBase64":[String:String](), "settings":["LiveBoardWallpaperDim":0.25]])
_ = try apply(wallpaperOnly)
precondition(Style.load(defaults)["to"] == carryover)
_ = try apply(wrapped(legacy))
precondition(Style.load(defaults)["to"]?.navigationStyle == .glass)
defaults.set(Style.write(["from": src, "to": carryover]), forKey: key)
let unknownNavigation = #"{"novaDock":false,"novaDrawer":false,"novaTopBar":false,"novaSearchBar":false,"navigationStyle":"future-style"}"#
_ = try apply(wrapped(unknownNavigation))
precondition(Style.load(defaults)["to"]?.navigationStyle == .glass)
defaults.set(Style.write(["from": src, "to": carryover]), forKey: key)

_ = try apply(data) // Portable theme with opted-out greeting sharing.
let noGreeting = Style.load(defaults)["to"]!
precondition(!noGreeting.widgets.showsGreeting && noGreeting.widgets.phrases == carryover.widgets.phrases
             && noGreeting.widgets.rotation == carryover.widgets.rotation)
precondition(noGreeting.widgets.showsWeather && noGreeting.mediaBar)
let stockExample = #"{"novaDock":false,"novaDrawer":false,"novaTopBar":false,"novaSearchBar":false,"cherryBloom":{"showsPlayer":false,"showsGreeting":true,"greeting":"Ohayou !!","showsWeather":true,"showsDate":true}}"#
_ = try apply(optIn)
_ = try apply(wrapped(stockExample))
let stock = Style.load(defaults)["to"]!
precondition(!stock.widgets.showsWeather && !stock.widgets.showsDate && !stock.widgets.showsGreeting)
precondition(stock.widgets.greeting == "privateHello")
// Old single-media themes inherit the previous position. The extended theme
// must round-trip both controls without copying the sender's local fields.
let oldPlayer = #"{"novaDock":false,"novaDrawer":true,"novaTopBar":false,"novaSearchBar":false,"bar":"media","position":"top"}"#
_ = try apply(wrapped(oldPlayer))
let inherited = Style.load(defaults)["to"]!
precondition(inherited.rows(at: .top) == [.media] && inherited.dockStyle == .glass)
for dock in BloomBoxLaunchPreferences.DockStyle.allCases {
    var from = src
    from.dockStyle = dock
    from.navigationStyle = .simple
    from.dockBlur = 31
    from.dockTintRGB = 0x81A4BC
    from.dockOpacity = 0.21
    from.novaSearchBar = true
    from.barPosition = .top
    from.mediaBar = true
    from.mediaPosition = .bottom
    defaults.set(Style.write(["from": from, "to": receiver]), forKey: key)
    let transfer = try BloomBoxThemePackage.capture(defaults: defaults, profileID: "from", wallpaperURL: wallpaper)
    let payload = String(decoding: transfer, as: UTF8.self)
    for term in ["privateCity", "privateHello", "privateSecondPhrase", "privateHistory", "privateShortcut"] {
        precondition(!payload.contains(term))
    }
    _ = try apply(transfer)
    let result = Style.load(defaults)["to"]!
    precondition(result.dockStyle == dock && result.rows(at: .top) == [.search] && result.rows(at: .bottom) == [.media])
    precondition(result.navigationStyle == .simple)
    precondition(result.dockBlur == 31 && result.dockOpacity == 0.21 && result.dockTintRGB == 0x81A4BC)
    precondition(result.city == receiver.city && result.novaSearchShortcut == receiver.novaSearchShortcut)
    precondition(!result.widgets.showsGreeting && result.widgets.greeting == receiver.widgets.greeting)
}
print("PASS: single and dual controls, all four Dock styles and recipient privacy")
print("PASS: legacy prototype, malformed settings rejected, Kirby Pink and Yellow Bowser (media codecs stubbed)")

var gaussian = carryover
gaussian.dockStyle = .gaussian
defaults.set(Style.write(["from": gaussian, "to": receiver]), forKey: key)
let pack = try BloomBoxThemePackage.capture(defaults: defaults, profileID: "from", wallpaperURL: wallpaper)
_ = try apply(pack)
let imported = Style.load(defaults)["to"]!
precondition(imported.dockStyle == .gaussian && imported.navigationStyle == .hidden && imported.dockBlur == 37)
_ = try apply(wallpaperOnly)
precondition(Style.load(defaults)["to"] == imported)
_ = try apply(wrapped(#"{"novaDock":false,"novaDrawer":false,"novaTopBar":false,"novaSearchBar":false,"dockStyle":"translucent"}"#))
let replaced = Style.load(defaults)["to"]!
precondition(replaced.dockStyle == .translucent && replaced.navigationStyle == .glass)
precondition(replaced.dockTintRGB == nil && replaced.dockOpacity == Style.defaultDockOpacity && replaced.dockBlur == Style.defaultDockBlur)
_ = try apply(wrapped(#"{"novaDock":false,"novaDrawer":false,"novaTopBar":false,"novaSearchBar":false,"dockStyle":"translucent","gaussianDock":true,"dockBlur":900,"dockTintRGB":16777216,"dockOpacity":-1}"#))
let bounded = Style.load(defaults)["to"]!
precondition(bounded.dockStyle == .gaussian && bounded.dockBlur == 40 && bounded.dockOpacity == 0 && bounded.dockTintRGB == nil)
precondition(Style.load(defaults)["from"] == gaussian)
print("PASS: Gaussian theme, hidden navigation, wallpaper-only preservation, fallback and bounds")

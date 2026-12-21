// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 adri23rep-stack (original BloomBox material only).
// Additional author-attribution term under AGPLv3 section 7(b):
// see LICENSE-ADDITIONAL-TERMS.md.

import Foundation

/// Persist the preferred experience per BloomBox profile while keeping
/// LiveBoardMode as a transient on-screen destination (ios/gamebox).
/// Existing installations retain their historical iOS Home preference.
enum BloomBoxLaunchPreferences {
    static let primaryKey = "BloomBoxPrimaryLauncher"
    static let sessionKey = "LiveBoardMode"
    static let profileModesKey = "BloomBoxProfileLauncherModesV1"
    static let autoGameBoxKey = "BloomBoxAutoGameBoxByProfileV1"
    static let shortcutKey = "BloomBoxGameBoxShortcutEnabled"
    static let shortcutXKey = "BloomBoxGameBoxShortcutX"
    static let shortcutYKey = "BloomBoxGameBoxShortcutY"
    static let recentGamesKey = "BloomBoxGameBoxRecentTitlesByProfileV1"
    // Historical transitions only: clear stale pending launches, never guest data.
    static let pendingKey = "BloomBoxGamePendingEntry"
    static let pendingAppKey = "BloomBoxGamePendingApp"

    static let validModes: Set<String> = ["ios", "gamebox", "minimal"]
    static let homeAppearanceKey = "BloomBoxIOSHomeAppearanceByProfileV1"

    enum BarContent: String, Codable, CaseIterable { case search, media, none }
    enum BarPosition: String, Codable { case top, bottom }

    struct GreetingPosition: Codable, Equatable {
        var x: Double = 0
        var y: Double = 0.66

        var clamped: Self {
            Self(x: x.isFinite ? min(1, max(0, x)) : 0,
                 y: y.isFinite ? min(1, max(0, y)) : 0.66)
        }
    }

    struct HomeWidgets: Codable, Equatable {
        static let greetingLimit = 35
        static let extraGreetingLimit = 7
        static let rotationOptions = [0, 15, 30, 60, 300, 900, 3600]

        static func boundedGreeting(_ text: String) -> String {
            // Bound both visual length and storage (single composed characters can be large).
            let scalars = text.unicodeScalars.prefix(70).reduce(into: "") { $0.unicodeScalars.append($1) }
            return String(scalars.prefix(greetingLimit))
        }
        var showsWeather = false
        var showsDate = false
        var showsGreeting = false
        var greeting = ""
        var extraGreetings: [String]? = nil
        var greetingPosition: GreetingPosition? = nil
        var greetingInterval: Int? = nil

        var phrases: [String] {
            ([greeting] + Array((extraGreetings ?? []).prefix(Self.extraGreetingLimit)))
                .map { Self.boundedGreeting($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        var rotation: Int {
            guard let greetingInterval, Self.rotationOptions.contains(greetingInterval) else { return 0 }
            return greetingInterval
        }
        var visible: Bool { showsWeather || showsDate || showsGreeting }
        var reservesSpace: Bool { showsWeather || showsDate }
    }

    // Read only. A previous prototype wrote a separate dictionary by profile.
    struct LegacyWidgets: Codable {
        static let key = "BloomBoxCherryBloomPreferencesV1"
        let showsPlayer: Bool
        let showsGreeting: Bool
        let greeting: String
        let showsWeather: Bool
        let showsDate: Bool

        var isStockExample: Bool {
            !showsPlayer && showsGreeting && greeting == "Ohayou !!" && showsWeather && showsDate
        }

        var widgets: HomeWidgets {
            HomeWidgets(showsWeather: showsWeather, showsDate: showsDate,
                        showsGreeting: showsGreeting, greeting: String(greeting.prefix(HomeWidgets.greetingLimit)))
        }
    }

    struct HomeAppearance: Codable, Equatable {
        var barPosition: BarPosition = .bottom
        var widgets = HomeWidgets()
        var city = ""
        private var mediaBar = false
        var bar: BarContent {
            get { mediaBar ? .media : (novaSearchBar ? .search : .none) }
            set {
                novaSearchBar = newValue == .search
                mediaBar = newValue == .media
            }
        }

        var novaDock: Bool
        var novaDrawer: Bool
        var novaTopBar: Bool
        var novaSearchBar: Bool
        var novaSearchShortcut: String?

        init(novaDock: Bool = false, novaDrawer: Bool = false, novaTopBar: Bool = false,
             novaSearchBar: Bool = false, novaSearchShortcut: String? = nil) {
            self.novaDock = novaDock
            self.novaDrawer = novaDrawer
            self.novaTopBar = novaTopBar
            self.novaSearchBar = novaSearchBar
            self.novaSearchShortcut = novaSearchShortcut
        }

        private enum CodingKeys: String, CodingKey {
            case novaDock, novaDrawer, novaTopBar, novaSearchBar, novaSearchShortcut
            case barPosition, widgets, mediaBar, city
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            novaDock = try fields.decodeIfPresent(Bool.self, forKey: .novaDock) ?? false
            novaDrawer = try fields.decodeIfPresent(Bool.self, forKey: .novaDrawer) ?? false
            novaTopBar = try fields.decodeIfPresent(Bool.self, forKey: .novaTopBar) ?? false
            novaSearchBar = try fields.decodeIfPresent(Bool.self, forKey: .novaSearchBar) ?? false
            novaSearchShortcut = try fields.decodeIfPresent(String.self, forKey: .novaSearchShortcut)
            barPosition = (try? fields.decode(BarPosition.self, forKey: .barPosition)) ?? .bottom
            mediaBar = (try? fields.decode(Bool.self, forKey: .mediaBar)) ?? false
            widgets = (try? fields.decode(HomeWidgets.self, forKey: .widgets)) ?? .init()
            city = (try? fields.decode(String.self, forKey: .city)) ?? ""
        }

        static func read(_ data: Data, legacy: Data? = nil) -> [String: Self] {
            var profiles = (try? JSONDecoder().decode([String: Self].self, from: data)) ?? [:]
            guard let legacy, let old = try? JSONDecoder().decode([String: LegacyWidgets].self, from: legacy)
            else { return profiles }
            let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]]
            for (id, value) in old where raw?[id]?["widgets"] == nil && !value.isStockExample {
                var style = profiles[id] ?? .init()
                if value.showsPlayer { style.bar = .media }
                style.widgets = value.widgets
                profiles[id] = style
            }
            return profiles
        }

        static func load(_ defaults: UserDefaults) -> [String: Self] {
            read(defaults.data(forKey: homeAppearanceKey) ?? Data(),
                 legacy: defaults.data(forKey: LegacyWidgets.key))
        }

        var headerHeight: CGFloat { widgets.showsWeather ? 104 : 0 }
        var homeHeroHeight: CGFloat {
            bar != .none || widgets.showsDate ? 52 : 0
        }

        static func dockHeight(compact: Bool, large: Bool) -> CGFloat {
            compact ? (large ? 82 : 68) : (large ? 112 : 102)
        }

        func footerHeight(large: Bool) -> CGFloat {
            (large ? 178 : 164) + (barPosition == .bottom ? homeHeroHeight : 0)
        }

        var topHeight: CGFloat { headerHeight + (barPosition == .top ? homeHeroHeight : 0) }

        func scrollsGrid(height: CGFloat, large: Bool, editing: Bool) -> Bool {
            let minimum: CGFloat = editing ? 501 : 471
            return (widgets.reservesSpace || bar != .none) && height - topHeight - footerHeight(large: large) < minimum
        }

        static func write(_ styles: [String: Self]) -> Data? {
            try? JSONEncoder().encode(styles)
        }
    }

    /// Translate retired Hybrid and Nova once, without touching their saved layouts.
    static func savedModes(defaults: UserDefaults) -> [String: String] {
        let raw = defaults.dictionary(forKey: profileModesKey) as? [String: String] ?? [:]
        var modes = raw.filter { !$0.key.isEmpty && validModes.contains($0.value) }
        let legacy = raw.filter { !$0.key.isEmpty && $0.value == "hybrid" }
        if !legacy.isEmpty {
            var flags = defaults.dictionary(forKey: autoGameBoxKey) as? [String: Bool] ?? [:]
            for id in legacy.keys {
                modes[id] = "ios"
                if flags[id] == nil { flags[id] = true }
            }
            defaults.set(flags, forKey: autoGameBoxKey)
        }
        let novaProfiles = raw.filter { !$0.key.isEmpty && $0.value == "nova" }.keys
        if !novaProfiles.isEmpty {
            var styles = HomeAppearance.load(defaults)
            for id in novaProfiles {
                modes[id] = "ios"
                if styles[id] == nil { styles[id] = HomeAppearance(novaDock: true, novaDrawer: true, novaTopBar: true) }
            }
            if let data = HomeAppearance.write(styles) {
                defaults.set(data, forKey: homeAppearanceKey)
            }
        }
        if !legacy.isEmpty || !novaProfiles.isEmpty { defaults.set(modes, forKey: profileModesKey) }
        return modes
    }

    static func preferredMode(defaults: UserDefaults, profileID: String = "primary") -> String {
        savedModes(defaults: defaults)[profileID] ?? "ios"
    }

    static func autoGameBox(defaults: UserDefaults, profileID: String) -> Bool {
        _ = savedModes(defaults: defaults)
        return (defaults.dictionary(forKey: autoGameBoxKey) as? [String: Bool])?[profileID] ?? false
    }

    static func setAutoGameBox(_ enabled: Bool, profileID: String, defaults: UserDefaults) {
        guard !profileID.isEmpty else { return }
        _ = savedModes(defaults: defaults)
        var flags = defaults.dictionary(forKey: autoGameBoxKey) as? [String: Bool] ?? [:]
        flags[profileID] = enabled
        defaults.set(flags, forKey: autoGameBoxKey)
    }

    static func shouldAutoGameBox(defaults: UserDefaults, profileID: String) -> Bool {
        preferredMode(defaults: defaults, profileID: profileID) == "ios" &&
            autoGameBox(defaults: defaults, profileID: profileID)
    }

    static func runtimeMode(for preference: String) -> String {
        preference == "gamebox" ? "gamebox" : "ios"
    }

    static func setPreferredMode(_ preference: String, profileID: String,
                                 defaults: UserDefaults) {
        guard !profileID.isEmpty, validModes.contains(preference) else { return }
        var modes = savedModes(defaults: defaults)
        modes[profileID] = preference
        defaults.set(modes, forKey: profileModesKey)
        defaults.set(preference, forKey: primaryKey)
        // A mode switch never wipes guest settings or profile mappings.
    }

    static func rememberGame(_ name: String, profileID: String, defaults: UserDefaults) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        guard !title.isEmpty, !profileID.isEmpty else { return }
        var all = defaults.dictionary(forKey: recentGamesKey) as? [String: [String]] ?? [:]
        var recent = all[profileID] ?? []
        recent.removeAll { $0 == title }
        recent.insert(title, at: 0)
        all[profileID] = Array(recent.prefix(4))
        defaults.set(all, forKey: recentGamesKey)
        defaults.set(UUID().uuidString, forKey: "BloomBoxGameBoxRecentRevisionV1")
    }

    static func recentGames(profileID: String, defaults: UserDefaults) -> [String] {
        let all = defaults.dictionary(forKey: recentGamesKey) as? [String: [String]] ?? [:]
        return Array((all[profileID] ?? []).prefix(4))
    }

    @discardableResult
    static func resetForNewProcess(defaults: UserDefaults,
                                   profileID: String = "primary") -> String {
        let preference = preferredMode(defaults: defaults, profileID: profileID)
        defaults.set(preference, forKey: primaryKey)
        let runtime = runtimeMode(for: preference)
        defaults.set(runtime, forKey: sessionKey)
        defaults.set(false, forKey: pendingKey)
        defaults.removeObject(forKey: pendingAppKey)
        return runtime
    }
}

/// One-time rollout for people who already completed setup before this build.
struct BloomBoxMinimalUpdatePreview {
    static let offeredKey = "BloomBoxMinimalUpdatePreviewOfferedV1"

    let profileID: String
    let previousAppearance: String

    static func prepare(onboarding: UserDefaults, launchers: UserDefaults, profileID: String,
                        existingInstall: Bool, recovering: Bool) -> Self? {
        guard !onboarding.bool(forKey: offeredKey) else { return nil }
        // An interrupted preview restores the saved launcher on the next launch.
        onboarding.set(true, forKey: offeredKey)
        guard existingInstall, !recovering, !profileID.isEmpty else { return nil }
        let previous = BloomBoxLaunchPreferences.preferredMode(defaults: launchers, profileID: profileID)
        guard previous != "minimal" else { return nil }
        return Self(profileID: profileID, previousAppearance: previous)
    }
}

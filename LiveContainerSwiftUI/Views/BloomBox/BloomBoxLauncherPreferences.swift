// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 adri23rep-stack (original BloomBox material only).
// Additional author-attribution term under AGPLv3 section 7(b):
// see LICENSE-ADDITIONAL-TERMS.md.

import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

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
    enum DockStyle: String, Codable, CaseIterable { case glass, translucent, gaussian, compact }
    enum DockRow: Hashable { case search, media, date }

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

    enum HomeNavigationStyle: String, Codable, CaseIterable {
        case glass, simple, hidden
    }

    struct HomeAppearance: Codable, Equatable {
        var navigationStyle: HomeNavigationStyle = .glass
        var barPosition: BarPosition = .bottom
        var widgets = HomeWidgets()
        var city = ""
        // Keep the original keys so older profiles need no destructive migration.
        // barPosition belongs to Search. An old single bar supplies both positions.
        var mediaBar = false
        var mediaPosition: BarPosition = .bottom
        private var translucentDock = false
        private var gaussianDock = false
        static let defaultDockBlur = 18.0
        var dockBlur = HomeAppearance.defaultDockBlur

        static func clampedDockBlur(_ value: Double) -> Double {
            value.isFinite ? min(40, max(0, value)) : defaultDockBlur
        }

        var usesDockStrip: Bool { dockStyle == .translucent || dockStyle == .gaussian }

        // The page gives us the top and horizontal travel only. Its bottom
        // can be inset by the paging host. The wallpaper owns the lower edge.
        static func visibleStrip(_ anchor: CGRect, canvas: CGSize) -> CGRect? {
            let frame = CGRect(origin: .zero, size: canvas)
            guard anchor.width > 0, anchor.height > 0, anchor.intersects(frame) else { return nil }
            let x = max(0, anchor.minX)
            let right = min(canvas.width, anchor.maxX)
            let y = max(0, anchor.minY)
            guard right > x, canvas.height > y, anchor.maxY > 0 else { return nil }
            return CGRect(x: x, y: y, width: right - x, height: canvas.height - y)
        }
        static let defaultDockOpacity = 0.38
        var dockOpacity = HomeAppearance.defaultDockOpacity
        var dockTintRGB: UInt32?

        static func validatedDockTint(_ value: UInt32?) -> UInt32? {
            guard let value, value <= 0xFFFFFF else { return nil }
            return value
        }

        static func clampedDockOpacity(_ value: Double) -> Double {
            value.isFinite ? min(1, max(0, value)) : defaultDockOpacity
        }
        var dockStyle: DockStyle {
            get {
                if novaDock { return .compact }
                if gaussianDock { return .gaussian }
                return translucentDock ? .translucent : .glass
            }
            set {
                novaDock = newValue == .compact
                gaussianDock = newValue == .gaussian
                translucentDock = newValue == .translucent || gaussianDock
            }
        }

        // Single-bar projection for legacy themes. New UI edits the flags separately.
        var bar: BarContent {
            get { mediaBar ? .media : (novaSearchBar ? .search : .none) }
            set {
                novaSearchBar = newValue == .search
                mediaBar = newValue == .media
                mediaPosition = barPosition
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
            case gaussianDock, dockBlur
            case barPosition, widgets, mediaBar, city, mediaPosition, translucentDock, dockOpacity, dockTintRGB, navigationStyle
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
            mediaPosition = (try? fields.decode(BarPosition.self, forKey: .mediaPosition)) ?? barPosition
            translucentDock = !novaDock && ((try? fields.decode(Bool.self, forKey: .translucentDock)) ?? false)
            gaussianDock = !novaDock && ((try? fields.decode(Bool.self, forKey: .gaussianDock)) ?? false)
            dockBlur = Self.clampedDockBlur((try? fields.decode(Double.self, forKey: .dockBlur)) ?? Self.defaultDockBlur)
            dockOpacity = Self.clampedDockOpacity(
                (try? fields.decode(Double.self, forKey: .dockOpacity)) ?? Self.defaultDockOpacity)
            dockTintRGB = Self.validatedDockTint(try? fields.decode(UInt32.self, forKey: .dockTintRGB))
            widgets = (try? fields.decode(HomeWidgets.self, forKey: .widgets)) ?? .init()
            city = (try? fields.decode(String.self, forKey: .city)) ?? ""
            navigationStyle = (try? fields.decode(HomeNavigationStyle.self, forKey: .navigationStyle)) ?? .glass
        }

        static func read(_ data: Data, legacy: Data? = nil) -> [String: Self] {
            var profiles = (try? JSONDecoder().decode([String: Self].self, from: data)) ?? [:]
            guard let legacy, let old = try? JSONDecoder().decode([String: LegacyWidgets].self, from: legacy)
            else { return profiles }
            let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Any]]
            for (id, value) in old where raw?[id]?["widgets"] == nil && !value.isStockExample {
                var style = profiles[id] ?? .init()
                if value.showsPlayer { style.mediaBar = true }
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
        var topHeight: CGFloat { headerHeight }
        static let rowHeight: CGFloat = 52
        static let pageControlHeight: CGFloat = 52
        var navigationHeight: CGFloat { navigationStyle == .hidden ? 0 : Self.pageControlHeight }
        static let shortGridHeight: CGFloat = 136

        // The page controls sit outside the Dock. Within it, both positions
        // are relative to the four icons, never to the top of the screen.
        func rows(at position: BarPosition) -> [DockRow] {
            var result: [DockRow] = []
            if novaSearchBar && barPosition == position { result.append(.search) }
            if mediaBar && mediaPosition == position { result.append(.media) }
            if widgets.showsDate && !novaSearchBar && !mediaBar && position == .top {
                result.append(.date)
            }
            return result
        }

        func showsDate(in row: DockRow) -> Bool {
            widgets.showsDate && row == (novaSearchBar ? .search : (mediaBar ? .media : .date))
        }

        func dockHeight(large: Bool) -> CGFloat {
            switch dockStyle {
            case .glass: return large ? 112 : 102
            case .compact: return large ? 82 : 68
            case .translucent, .gaussian: return large ? 96 : 84
            }
        }

        func footerHeight(large: Bool) -> CGFloat {
            let count = rows(at: .top).count + rows(at: .bottom).count
            // Preserve the established desktop grid for glass and compact profiles.
            let base: CGFloat = usesDockStrip
                ? Self.pageControlHeight + dockHeight(large: large) + 4
                : (large ? 178 : 164)
            return base - (Self.pageControlHeight - navigationHeight) + CGFloat(count) * Self.rowHeight
        }

        // A standalone date never extends the tint above the icons.
        func stripHeight(large: Bool) -> CGFloat {
            guard usesDockStrip else { return 0 }
            let bars = (novaSearchBar ? 1 : 0) + (mediaBar ? 1 : 0)
            return dockHeight(large: large) + 4 + CGFloat(bars) * Self.rowHeight
        }

        static func minimumGridHeight(editing: Bool) -> CGFloat {
            // Match homePage's six rows with a minimum pitch of 72 points.
            6 * 72 + (editing ? 69 : 39)
        }

        func scrollsGrid(height: CGFloat, large: Bool, editing: Bool) -> Bool {
            height - topHeight - footerHeight(large: large) < Self.minimumGridHeight(editing: editing)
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

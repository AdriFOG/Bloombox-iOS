import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import AVFoundation
import CryptoKit

private struct BloomBoxThemeStoreShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Keep original files intact. Decline export of an asset with location tags.
private enum BloomBoxThemeMedia {
    static func includesLocation(_ bytes: Data, url: URL) throws -> Bool {
        if ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()) {
            let movie = AVURLAsset(url: url)
            return movie.commonMetadata.contains { $0.commonKey == .commonKeyLocation }
        }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw BloomBoxThemePackage.ThemeError.invalid("Invalid theme image.")
        }
        let tags = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        if tags?[kCGImagePropertyGPSDictionary as String] != nil { return true }
        if let iptc = tags?[kCGImagePropertyIPTCDictionary as String] as? [String: Any] {
            return ["City", "SubLocation", "CountryPrimaryLocationName", "ProvinceState"]
                .contains { iptc[$0] != nil }
        }
        return false
    }
}

/// Theme files contain presentation settings and user-supplied pictures only.
/// Never import apps, scripts, credentials, entitlements or executable files.
enum BloomBoxThemePackage {
    enum ThemeError: LocalizedError {
        case invalid(String)
        var errorDescription: String? {
            switch self { case .invalid(let reason): return reason }
        }
    }

    static let maxBytes = 90 * 1024 * 1024

    private static let portableHomeKey = "BloomBoxPortableHomeAppearanceV1"

    // An allowlist, deliberately separate from profile storage and its city and shortcut.
    private struct PortableHome: Codable {
        let novaDock: Bool
        let novaDrawer: Bool
        let novaTopBar: Bool
        let novaSearchBar: Bool
        var bar: BloomBoxLaunchPreferences.BarContent?
        var position: BloomBoxLaunchPreferences.BarPosition?
        var weather: Bool?
        var date: Bool?
        var message: Bool?
        var greeting: String?
        var greetingPosition: BloomBoxLaunchPreferences.GreetingPosition?
        var greetingInterval: Int?
        var extraGreetings: [String]?
        var dockStyle: BloomBoxLaunchPreferences.DockStyle?
        var gaussianDock: Bool?
        var dockBlur: Double?
        var dockOpacity: Double?
        var dockTintRGB: UInt32?
        var navigationStyle: String?
        var mediaBar: Bool?
        var mediaPosition: BloomBoxLaunchPreferences.BarPosition?
        var cherryBloom: BloomBoxLaunchPreferences.LegacyWidgets?
    }

    static func capture(defaults: UserDefaults, profileID: String, wallpaperURL: URL,
                        includeGreeting: Bool = false, localRecovery: Bool = false) throws -> Data {
        let style = BloomBoxLaunchPreferences.HomeAppearance.load(defaults)[profileID] ?? .init()
        let widgets = style.widgets
        let includePhrases = includeGreeting && widgets.showsGreeting
        let greeting = includePhrases ? BloomBoxLaunchPreferences.HomeWidgets.boundedGreeting(widgets.greeting) : nil
        let extras = includePhrases ? Array((widgets.extraGreetings ?? [])
            .prefix(BloomBoxLaunchPreferences.HomeWidgets.extraGreetingLimit))
            .map(BloomBoxLaunchPreferences.HomeWidgets.boundedGreeting) : nil
        let home = PortableHome(novaDock: style.novaDock, novaDrawer: style.novaDrawer,
                                novaTopBar: style.novaTopBar, novaSearchBar: style.novaSearchBar,
                                bar: style.bar, position: style.barPosition, weather: widgets.showsWeather,
                                date: widgets.showsDate, message: widgets.showsGreeting, greeting: greeting,
                                greetingPosition: widgets.greetingPosition?.clamped,
                                greetingInterval: widgets.greetingInterval == nil ? nil : widgets.rotation,
                                extraGreetings: extras,
                                // Previous readers understand the translucent backing.
                                dockStyle: style.dockStyle == .gaussian ? .translucent : style.dockStyle,
                                gaussianDock: style.dockStyle == .gaussian, dockBlur: style.dockBlur,
                                dockOpacity: style.dockOpacity,
                                dockTintRGB: style.dockTintRGB,
                                navigationStyle: style.navigationStyle.rawValue,
                                mediaBar: style.mediaBar, mediaPosition: style.mediaPosition)
        var settings: [String: Any] = [
            portableHomeKey: String(decoding: try JSONEncoder().encode(home), as: UTF8.self),
            "LiveBoardWallpaperStyle": defaults.string(forKey: "LiveBoardWallpaperStyle") ?? "black",
            "LiveBoardWallpaperFit": defaults.bool(forKey: "LiveBoardWallpaperFit"),
            "LiveBoardWallpaperDim": defaults.object(forKey: "LiveBoardWallpaperDim") as? Double ?? 0.1,
            "LiveBoardHiddenPages": defaults.string(forKey: "LiveBoardHiddenPages") ?? "[]",
            "LiveBoardLargeIcons": defaults.bool(forKey: "LiveBoardLargeIcons")
        ]
        for key in ["darkModeIcon", "ManzanaIconStyle", "BloomBoxAliveEnabled", "BloomBoxAliveIdleEnabled",
                    "BloomBoxWidgetMissingAppFallbacks", "BloomBoxLivingWidgetSettings"] {
            settings[key] = defaults.object(forKey: key)
        }
        if let raw = defaults.string(forKey: "LiveBoardHomeLayout"), !raw.isEmpty {
            var layout = try JSONDecoder().decode(LiveBoardHomeLayout.self, from: Data(raw.utf8))
            layout.hidden = []
            layout.aliases = [:]
            settings["LiveBoardHomeLayout"] = layout.encoded
        }
        let rawWidgets = defaults.string(forKey: "BloomBoxPlacedWidgetsV2") ?? "{}"
        let pages = try JSONDecoder().decode([Int: [BloomBoxPlacedWidget]].self, from: Data(rawWidgets.utf8))
        var media: [String: String] = [:]
        var total = 0
        func add(_ url: URL, as name: String) throws {
            guard media[name] == nil else { return }
            let properties = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard properties.isRegularFile == true, properties.isSymbolicLink != true,
                  let count = properties.fileSize, count > 0, count <= (maxBytes * 3 / 4) - total else {
                throw ThemeError.invalid("Unsupported theme media or theme too large.")
            }
            let bytes = try Data(contentsOf: url)
            guard bytes.count == count else { throw ThemeError.invalid("Theme media changed.") }
            if !localRecovery {
                // Also check embedded XMP and QuickTime keys before sharing the original bytes.
                let tagged = ["GPSLatitude", "GPSLongitude", "com.apple.quicktime.location", "location.ISO6709"]
                    .contains { bytes.range(of: Data($0.utf8)) != nil }
                let legacyLocation = bytes.range(of: Data([0xa9, 0x78, 0x79, 0x7a])) != nil
                guard !tagged, !legacyLocation, try !BloomBoxThemeMedia.includesLocation(bytes, url: url) else {
                    throw ThemeError.invalid(BloomBoxL10n.t("Una imagen o vídeo contiene datos de ubicación. Elige una copia sin ubicación antes de guardar o exportar el tema."))
                }
            }
            total += count
            media[name] = bytes.base64EncodedString()
        }
        let portablePages = try pages.mapValues { items in
            try items.map { original -> BloomBoxPlacedWidget in
                var item = original
                item.tapActionKey = nil
                if let name = item.mediaName, let file = BloomBoxWidgetMedia.url(for: name) {
                    try add(file, as: name)
                }
                return item
            }
        }
        settings["BloomBoxPlacedWidgetsV2"] = String(decoding: try JSONEncoder().encode(portablePages), as: UTF8.self)
        switch settings["LiveBoardWallpaperStyle"] as? String {
        case "photo": try add(wallpaperURL, as: "wallpaper.jpg")
        case "motion":
            guard let name = defaults.string(forKey: "ManzanaMotionWallpaper"),
                  let url = BloomBoxMotionMedia.url(name) else { throw ThemeError.invalid("Missing wallpaper.") }
            try add(url, as: "motion-wallpaper")
            settings["ManzanaMotionWallpaper"] = name
        default: break
        }
        let payload: [String: Any] = ["format": "bbtheme", "version": 2, "mediaBase64": media,
                                      "exportedAt": ISO8601DateFormatter().string(from: Date()), "settings": settings]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
        _ = try read(data)
        return data
    }

    private static func portableHome(in settings: [String: Any]) throws -> PortableHome? {
        guard let raw = settings[portableHomeKey] else { return nil }
        guard let text = raw as? String, text.utf8.count <= 4096,
              let home = try? JSONDecoder().decode(PortableHome.self, from: Data(text.utf8)) else {
            throw ThemeError.invalid("Invalid iPhone appearance settings in theme.")
        }
        return home
    }

    private static func profileAppearanceUpdate(_ home: PortableHome?, profileID: String,
                                                defaults: UserDefaults) throws -> Data {
        var styles = BloomBoxLaunchPreferences.HomeAppearance.load(defaults)
        var style = styles[profileID] ?? .init()
        // A new desktop must not inherit the previous theme's visible extras.
        // Keep local phrases, timing, city and shortcut saved while hidden.
        style.widgets.showsWeather = false
        style.widgets.showsDate = false
        style.widgets.showsGreeting = false
        // Full themes replace visible controls; old packages use the original glass bar.
        style.navigationStyle = home?.navigationStyle.flatMap {
            BloomBoxLaunchPreferences.HomeNavigationStyle(rawValue: $0)
        } ?? .glass
        style.dockBlur = BloomBoxLaunchPreferences.HomeAppearance.clampedDockBlur(
            home?.dockBlur ?? BloomBoxLaunchPreferences.HomeAppearance.defaultDockBlur)
        guard let home else {
            // Older full themes (including the bundled presets) have a
            // layout but no portable appearance block.
            style.mediaBar = false
            style.novaSearchBar = false
            if style.usesDockStrip { style.dockStyle = .glass }
            styles[profileID] = style
            return try JSONEncoder().encode(styles)
        }

        style.dockStyle = home.dockStyle ?? (home.novaDock ? .compact : .glass)
        if style.dockStyle == .translucent && home.gaussianDock == true { style.dockStyle = .gaussian }
        if style.usesDockStrip { style.dockOpacity = BloomBoxLaunchPreferences.HomeAppearance.defaultDockOpacity }
        if let opacity = home.dockOpacity {
            style.dockOpacity = BloomBoxLaunchPreferences.HomeAppearance.clampedDockOpacity(opacity)
        }
        if home.dockStyle != nil {
            style.dockTintRGB = BloomBoxLaunchPreferences.HomeAppearance.validatedDockTint(home.dockTintRGB)
        }
        style.novaDrawer = home.novaDrawer
        style.novaTopBar = home.novaTopBar
        style.barPosition = home.position ?? .bottom
        if let mediaBar = home.mediaBar {
            style.novaSearchBar = home.novaSearchBar
            style.mediaBar = mediaBar
            style.mediaPosition = home.mediaPosition ?? style.barPosition
        } else {
            style.bar = home.bar ?? (home.novaSearchBar ? .search : .none)
        }
        if let old = home.cherryBloom, home.bar == nil {
            // 5.0 wrote a stock illustration into every export, even when unused.
            if !old.isStockExample {
                let legacy = old.widgets
                style.widgets.showsWeather = legacy.showsWeather
                style.widgets.showsDate = legacy.showsDate
                if legacy.showsGreeting && !legacy.phrases.isEmpty {
                    style.widgets.showsGreeting = true
                    style.widgets.greeting = legacy.greeting
                    style.widgets.extraGreetings = nil
                    style.widgets.greetingInterval = nil
                }
                if old.showsPlayer { style.mediaBar = true }
            }
        } else {
            style.widgets.showsWeather = home.weather ?? false
            style.widgets.showsDate = home.date ?? false
            if let position = home.greetingPosition { style.widgets.greetingPosition = position.clamped }
            // An appearance-only theme cannot reveal or rotate saved local text.
            // Only apply visibility and timing together with actual shared phrases.
            if home.message == true {
                typealias Widgets = BloomBoxLaunchPreferences.HomeWidgets
                let text = Widgets.boundedGreeting(home.greeting ?? "")
                let extras = (home.extraGreetings ?? []).prefix(Widgets.extraGreetingLimit)
                    .map(Widgets.boundedGreeting)
                if ([text] + extras).contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    style.widgets.showsGreeting = true
                    style.widgets.greeting = text
                    style.widgets.extraGreetings = extras.isEmpty ? nil : extras
                    style.widgets.greetingInterval = home.greetingInterval.flatMap {
                        Widgets.rotationOptions.contains($0) ? $0 : nil
                    }
                }
            }
        }
        styles[profileID] = style
        return try JSONEncoder().encode(styles)
    }

    static func read(_ data: Data) throws -> (settings: [String: Any], media: [String: Data]) {
        guard data.count > 0, data.count <= maxBytes,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == "bbtheme",
              root["version"] as? Int == 2,
              let settings = root["settings"] as? [String: Any],
              let strings = root["mediaBase64"] as? [String: String],
              strings.count <= 150 else {
            throw ThemeError.invalid("Invalid BloomBox theme (v2) or file exceeds 90 MB.")
        }
        // Reject non-property-list values before any import, media write or recovery change.
        let textKeys = ["LiveBoardHiddenPages", "ManzanaPageWidgets", "LiveBoardWallpaperStyle",
                        "ManzanaIconStyle", "BloomBoxLivingWidgetSettings", "BloomBoxWidgetMissingAppFallbacks",
                        "LiveBoardHomeLayout", "BloomBoxPlacedWidgetsV2", "ManzanaMotionWallpaper"]
        let flagKeys = ["LiveBoardLargeIcons", "darkModeIcon", "LiveBoardWallpaperFit",
                        "BloomBoxAliveEnabled", "BloomBoxAliveIdleEnabled"]
        guard textKeys.allSatisfy({ settings[$0] == nil || settings[$0] is String }),
              flagKeys.allSatisfy({ settings[$0] == nil || settings[$0] is Bool }) else {
            throw ThemeError.invalid("Invalid theme settings.")
        }
        if let dim = settings["LiveBoardWallpaperDim"] {
            guard let number = dim as? NSNumber, (0...1).contains(number.doubleValue) else {
                throw ThemeError.invalid("Invalid wallpaper dimming.")
            }
        }
        let permittedKeys: Set<String> = [
            "wallpaper.jpg", "motion-wallpaper"
        ]
        var media: [String: Data] = [:]
        for (name, encoded) in strings {
            guard permittedKeys.contains(name) || BloomBoxWidgetMedia.url(for: name) != nil,
                  let bytes = Data(base64Encoded: encoded),
                  !bytes.isEmpty, bytes.count <= 80 * 1024 * 1024 else {
                throw ThemeError.invalid("The theme includes an invalid media file.")
            }
            media[name] = bytes
        }
        _ = try portableHome(in: settings)
        return (settings, media)
    }

    static func apply(_ data: Data, defaults: UserDefaults,
                      currentLayout: LiveBoardHomeLayout, appKeys: [String],
                      favorites: [String], wallpaperURL: URL, profileID: String? = nil) throws -> LiveBoardHomeLayout {
        let payload = try read(data)
        let settings = payload.settings
        let target = profileID ?? defaults.string(forKey: BloomBoxProfileStore.activeKey) ?? BloomBoxUserProfile.primaryID
        let home = try portableHome(in: settings)
        let replacesDesktop = home != nil || settings["LiveBoardHomeLayout"] != nil
        // A wallpaper-only package leaves the current Home controls alone.
        let appearance: Data? = replacesDesktop
            ? try profileAppearanceUpdate(home, profileID: target, defaults: defaults)
            : nil
        var mediaFiles: [String: String] = [:]
        var created: [URL] = []
        let fileManager = FileManager.default

        // Fully validate the saved layout before touching the current desktop.
        var newLayout = currentLayout
        if let raw = settings["LiveBoardHomeLayout"] as? String {
            guard let decoded = raw.data(using: .utf8),
                  let layout = try? JSONDecoder().decode(LiveBoardHomeLayout.self, from: decoded),
                  layout.pages.count <= 24, layout.folders.count <= 80 else {
                throw ThemeError.invalid("This theme has an invalid desktop layout.")
            }
            newLayout = layout
            // A theme cannot reveal hidden apps or replace local aliases.
            newLayout.hidden = currentLayout.hidden
            newLayout.aliases = currentLayout.aliases
        }
        newLayout.reconcile(appKeys, favorites: favorites)

        var newWidgets: String?
        if let raw = settings["BloomBoxPlacedWidgetsV2"] as? String {
            guard let bytes = raw.data(using: .utf8),
                  var pages = try? JSONDecoder().decode([Int: [BloomBoxPlacedWidget]].self, from: bytes),
                  pages.count <= 24, pages.values.reduce(0, { $0 + $1.count }) <= 160 else {
                throw ThemeError.invalid("This theme has invalid widget placements.")
            }
            for (page, widgets) in pages {
                guard page >= 0, page < newLayout.pages.count else {
                    throw ThemeError.invalid("A widget is outside the desktop pages.")
                }
                var ids = Set<String>()
                for widget in widgets {
                    guard ids.insert(widget.id).inserted,
                          BloomBoxWidgetGrid.cells(slot: widget.slot,
                            columns: widget.columns, rows: widget.rows) != nil else {
                        throw ThemeError.invalid("A widget has an invalid size or position.")
                    }
                }
            }
            // Import only media referenced by actual widgets (no unused assets).
            do {
                for (page, widgets) in pages {
                    pages[page] = try widgets.map { item in
                        var widget = item
                        widget.tapActionKey = nil // untrusted themes cannot launch apps on tap
                        if let name = item.mediaName {
                            guard let source = payload.media[name] else {
                                widget.mediaName = nil
                                return widget
                            }
                            if let imported = mediaFiles[name] {
                                widget.mediaName = imported
                            } else {
                                let imported = try BloomBoxWidgetMedia.importData(source)
                                mediaFiles[name] = imported
                                widget.mediaName = imported
                                if let file = BloomBoxWidgetMedia.url(for: imported) { created.append(file) }
                            }
                        }
                        return widget
                    }
                }
                let encoded = try JSONEncoder().encode(pages)
                newWidgets = String(data: encoded, encoding: .utf8)
            } catch {
                for url in created { try? fileManager.removeItem(at: url) }
                throw error
            }
        }

        var newWallpaper: Data?
        if let picture = payload.media["wallpaper.jpg"] {
            guard picture.count <= 30 * 1024 * 1024,
                  let source = CGImageSourceCreateWithData(picture as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  let image = UIImage(data: picture),
                  let jpg = image.jpegData(compressionQuality: 0.88) else {
                for url in created { try? fileManager.removeItem(at: url) }
                throw ThemeError.invalid("The theme wallpaper is invalid.")
            }
            newWallpaper = jpg
        }

        var newMotion = ""
        if let motion = payload.media["motion-wallpaper"] {
            let original = settings["ManzanaMotionWallpaper"] as? String ?? ""
            let ext = (original as NSString).pathExtension.lowercased()
            guard ["gif", "mp4", "mov", "m4v"].contains(ext) else {
                for url in created { try? fileManager.removeItem(at: url) }
                throw ThemeError.invalid("The animated wallpaper format is unsupported.")
            }
            let temp = fileManager.temporaryDirectory
                .appendingPathComponent("theme-motion-" + UUID().uuidString + "." + ext)
            do {
                try motion.write(to: temp, options: .atomic)
                newMotion = try BloomBoxMotionMedia.importFile(temp)
            } catch {
                for url in created { try? fileManager.removeItem(at: url) }
                throw error
            }
            try? fileManager.removeItem(at: temp)
        }

        do {
            if let newWallpaper {
                try fileManager.createDirectory(at: wallpaperURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
                try newWallpaper.write(to: wallpaperURL, options: .atomic)
            }
        } catch {
            for url in created { try? fileManager.removeItem(at: url) }
            if let url = BloomBoxMotionMedia.url(newMotion) { try? fileManager.removeItem(at: url) }
            throw error
        }

        // Whitelist visual preferences only. Do not import arbitrary UserDefaults.
        let simpleKeys: Set<String> = [
            "LiveBoardHiddenPages", "ManzanaPageWidgets", "LiveBoardLargeIcons",
            "darkModeIcon", "LiveBoardWallpaperStyle", "LiveBoardWallpaperFit",
            "LiveBoardWallpaperDim", "ManzanaIconStyle", "BloomBoxAliveEnabled",
            "BloomBoxAliveIdleEnabled", "BloomBoxLivingWidgetSettings",
            "BloomBoxWidgetMissingAppFallbacks"
        ]
        for (key, value) in settings where simpleKeys.contains(key) {
            defaults.set(value, forKey: key)
        }
        if let newWidgets { defaults.set(newWidgets, forKey: "BloomBoxPlacedWidgetsV2") }
        defaults.set(newLayout.encoded, forKey: "LiveBoardHomeLayout")
        defaults.set(newMotion, forKey: "ManzanaMotionWallpaper")
        if let appearance {
            defaults.set(appearance, forKey: BloomBoxLaunchPreferences.homeAppearanceKey)
        }
        return newLayout
    }
}

enum BloomBoxThemeLibrary {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BloomBox/ThemeLibrary", isDirectory: true)
    }

    static func save(_ data: Data, named name: String, recovery: Bool = false) throws -> URL {
        let payload = try BloomBoxThemePackage.read(data)
        let folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = String(name.prefix(45))
            .replacingOccurrences(of: "[^a-zA-Z0-9 _-]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A user-chosen name can never be swept up by automatic backup retention.
        let title = recovery ? "Recovery" : (safe.hasPrefix("Recovery") ? "My " + safe : safe)
        let file = folder.appendingPathComponent((title.isEmpty ? "Theme" : title)
             + "-" + String(UUID().uuidString.prefix(8)) + ".bbtheme")
        try data.write(to: file, options: .atomic)
        // Small still-image preview, never run or decode full animated GIF frames.
        let art = payload.media["wallpaper.jpg"]
            ?? payload.media.first(where: { $0.key.hasPrefix("widget-") })?.value
        if let art, let source = CGImageSourceCreateWithData(art as CFData, nil),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceThumbnailMaxPixelSize: 192,
               kCGImageSourceCreateThumbnailWithTransform: true
           ] as CFDictionary),
           let thumbnail = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.72) {
            try? thumbnail.write(to: file.deletingPathExtension().appendingPathExtension("jpg"),
                                 options: .atomic)
        }
        if recovery {
            // Keep only the three most recent recovery copies to avoid storage growth.
            let backups = all().filter {
                $0.deletingPathExtension().lastPathComponent.hasPrefix("Recovery-")
            }
            for old in backups.dropFirst(3) {
                try? FileManager.default.removeItem(at: old)
                try? FileManager.default.removeItem(at:
                    old.deletingPathExtension().appendingPathExtension("jpg"))
            }
        }
        return file
    }

    static func all() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.pathExtension.lowercased() == "bbtheme" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                return a > b
            }
    }

    static func readFile(_ url: URL) throws -> Data {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard url.pathExtension.lowercased() == "bbtheme",
              fileSize > 0, fileSize <= BloomBoxThemePackage.maxBytes else {
            throw BloomBoxThemePackage.ThemeError.invalid("Choose a .bbtheme file smaller than 90 MB.")
        }
        let data = try Data(contentsOf: url)
        _ = try BloomBoxThemePackage.read(data)
        return data
    }
}

/// Large animated themes are stored as verified plaintext chunks in BloomBox-Catalog.
private struct BloomBoxThemePartsManifest: Decodable {
    let format: String
    let version: Int
    let totalBytes: Int
    let sha256: String
    let parts: [String]
}

private struct BloomBoxOnlineThemeIndex: Decodable {
    let version: Int
    let themes: [BloomBoxOnlineTheme]
}

private struct BloomBoxOnlineTheme: Decodable, Identifiable {
    let id: String
    let name: String
    let author: String
    let description: String
    let downloadURL: String
    let previewURL: String?
}

struct BloomBoxThemeActions: View {
    var onSaved: () -> Void = {}
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var profileID = BloomBoxUserProfile.primaryID
    @State private var includeGreeting = false
    @State private var name = ""
    @State private var share: URL?
    @State private var notice: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(BloomBoxL10n.t("Nombre del tema"), text: $name).textFieldStyle(.roundedBorder)
            Toggle(BloomBoxL10n.t("Incluir mi mensaje personal esta vez"), isOn: $includeGreeting)
            Text(BloomBoxL10n.t("Incluye el fondo y las imágenes de widgets. No incluye la ciudad ni el historial."))
                .font(.caption).foregroundStyle(.secondary)
            Button { save(export: false) } label: {
                Label(BloomBoxL10n.t("Guardar como tema"), systemImage: "bookmark.fill")
            }.buttonStyle(.borderedProminent).accessibilityIdentifier("bloombox.theme.save")
            Button { save(export: true) } label: {
                Label(BloomBoxL10n.t("Exportar .bbtheme"), systemImage: "square.and.arrow.up")
            }.buttonStyle(.bordered).accessibilityIdentifier("bloombox.theme.export")
            if busy { ProgressView() }
        }
        .disabled(busy)
        .onChange(of: profileID) { _ in includeGreeting = false; name = "" }
        .sheet(isPresented: Binding(get: { share != nil }, set: { show in
            if !show, let file = share { try? FileManager.default.removeItem(at: file); share = nil }
        })) {
            if let share { BloomBoxThemeStoreShare(url: share) }
        }
        .alert("BloomBox", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK") { notice = nil }
        } message: { Text(notice ?? "") }
    }

    private func save(export: Bool) {
        let id = profileID
        let wallpaperURL = BloomBoxHomeWallpaper.url
        let include = includeGreeting
        let title = name.isEmpty ? "My Desktop" : String(name.prefix(45))
        includeGreeting = false
        busy = true
        Task {
            defer { busy = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    let data = try BloomBoxThemePackage.capture(defaults: LiveContainerPreferencesAdapter.defaults,
                        profileID: id, wallpaperURL: wallpaperURL, includeGreeting: include)
                    if !export {
                        return try BloomBoxThemeLibrary.save(data, named: title, recovery: false)
                    }
                    let file = FileManager.default.temporaryDirectory
                        .appendingPathComponent("BloomBox-" + UUID().uuidString + ".bbtheme")
                    try data.write(to: file, options: .atomic)
                    return file
                }.value
                guard profileID == id else {
                    if export { try? FileManager.default.removeItem(at: url) }
                    return
                }
                if export { share = url }
                else { onSaved(); notice = BloomBoxL10n.t("Guardado en Mis temas.") }
            } catch { notice = error.localizedDescription }
        }
    }
}

struct BloomBoxThemeStoreView: View {
    let onApply: (Data) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeProfileID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeProfilesData = Data()
    private var favoriteAccent: Color {
        BloomBoxProfileTheme.color(activeID: themeProfileID, profilesData: themeProfilesData)
    }
    private var englishUI: Bool {
        preferredLanguage == "en" ||
        (preferredLanguage == "system" &&
         (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en"))
    }
    private func t(_ english: String, _ spanish: String) -> String {
        BloomBoxL10n.pick(spanish, english, useEnglish: englishUI)
    }
    @State private var library: [URL] = []
    @State private var online: [BloomBoxOnlineTheme] = []
    @State private var importing = false
    @State private var loading = false
    @State private var downloading: String?
    @State private var starterParts = 0
    @State private var starterRequested = false
    @State private var selected: URL?
    @State private var confirming = false
    @State private var message: String?
    @State private var notice: String?
    @State private var search = ""

    private var shownLibrary: [URL] {
        library.filter { search.isEmpty ||
            $0.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveContains(search) }
    }
    private var shownOnline: [BloomBoxOnlineTheme] {
        online.filter { search.isEmpty ||
            $0.name.localizedCaseInsensitiveContains(search) ||
            $0.author.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(t("Theme Store", "Tienda de temas"), systemImage: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                        Text(t("Make your desktop your own. Import, preview, share and apply .bbtheme files.", "Personaliza tu escritorio. Importa, previsualiza, comparte y aplica temas .bbtheme."))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button(t("Import .bbtheme", "Importar .bbtheme"), systemImage: "square.and.arrow.down") { importing = true }
                            .buttonStyle(.borderedProminent)
                        BloomBoxThemeActions(onSaved: refresh)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22)
                            .strokeBorder(favoriteAccent.opacity(0.34), lineWidth: 1)
                    }

                    TextField(t("Search themes", "Buscar temas"), text: $search)
                        .textFieldStyle(.roundedBorder)
                        .padding(3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15)
                                .strokeBorder(favoriteAccent.opacity(0.25), lineWidth: 1)
                        }

                    VStack(alignment: .leading, spacing: 10) {
                        Label(t("Included Themes", "Temas incluidos"), systemImage: "sparkles.rectangle.stack")
                            .font(.headline)
                        Text(t("Ready to use offline. Kirby Pink is the default for new installations.",
                               "Listos para usar sin internet. Kirby Pink es el predeterminado en instalaciones nuevas."))
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(BloomBoxBundledThemes.presets.filter {
                            search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
                        }) { preset in
                            HStack(spacing: 12) {
                                if let url = BloomBoxBundledThemes.previewURL(for: preset.id),
                                   let image = UIImage(contentsOfFile: url.path) {
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: 59, height: 59)
                                        .clipShape(RoundedRectangle(cornerRadius: 15))
                                } else {
                                    themeArt
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.title).font(.subheadline.weight(.semibold))
                                    Text(preset.isDefault
                                         ? t("Default on first launch", "Predeterminado al iniciar por primera vez")
                                         : t("Alternative starter theme", "Tema inicial alternativo"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 5)
                                starterButton(preset)
                            }
                            .padding(12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 17))
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Label(t("My Themes", "Mis temas"), systemImage: "square.stack.3d.up")
                            .font(.headline)
                        if shownLibrary.isEmpty {
                            Text(t("No saved themes yet. Import a .bbtheme file or save your desktop above.", "Todavía no tienes temas guardados. Importa un .bbtheme o guarda tu escritorio."))
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(shownLibrary, id: \.path) { url in
                                HStack(spacing: 12) {
                                    savedArt(url)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(url.deletingPathExtension().lastPathComponent)
                                            .font(.subheadline.weight(.semibold)).lineLimit(2)
                                        Text(t("Saved locally · .bbtheme", "Guardado en el iPhone · .bbtheme"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 5)
                                    Button(t("Apply", "Aplicar")) { selected = url; confirming = true }
                                        .buttonStyle(.borderedProminent).controlSize(.small)
                                    Button(role: .destructive) {
                                        do {
                                            try FileManager.default.removeItem(at: url)
                                            try? FileManager.default.removeItem(at:
                                                url.deletingPathExtension().appendingPathExtension("jpg"))
                                            refresh()
                                        } catch { message = error.localizedDescription }
                                    } label: {
                                        Image(systemName: "trash")
                                    }.buttonStyle(.borderless)
                                        .accessibilityLabel(t("Delete saved theme", "Eliminar tema guardado"))
                                }
                                .padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 17))
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(t("Explore Online", "Explorar en línea"), systemImage: "globe")
                                .font(.headline)
                            Spacer()
                            if loading { ProgressView().controlSize(.small) }
                            Button(t("Refresh", "Actualizar"), systemImage: "arrow.clockwise") {
                                Task { await loadCatalog() }
                            }.font(.caption)
                        }
                        Text(t("Themes are downloaded from the official BloomBox-Catalog repository.", "Los temas se descargan del repositorio oficial BloomBox-Catalog."))
                            .font(.caption).foregroundStyle(.secondary)
                        if shownOnline.isEmpty && !loading {
                            Text(t("No community themes have been published yet. You can still import and share your own themes.", "Todavía no se publican temas de la comunidad. Puedes importar y compartir los tuyos."))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(shownOnline) { item in
                            HStack(spacing: 12) {
                                themeArt
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name).font(.headline)
                                    Text((englishUI ? "By " : "Por ") + item.author).font(.caption).foregroundStyle(.secondary)
                                    Text(item.description).font(.caption).lineLimit(3)
                                }
                                Spacer(minLength: 5)
                                Button(downloading == item.id ? t("Downloading", "Descargando") : t("Get", "Obtener")) {
                                    Task { await download(item) }
                                }
                                .disabled(downloading != nil)
                                .buttonStyle(.borderedProminent).controlSize(.small)
                            }
                            .padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 17))
                        }
                    }
                }
                .padding(18)
            }
            .background(BloomBoxProfileThemeBackdrop())
            .navigationTitle(t("Themes", "Temas"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("Done", "Listo")) { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .tint(favoriteAccent)
        .preferredColorScheme(.dark)
        .task(id: starterRequested) {
            guard starterRequested else { return }
            defer { starterRequested = false }
            do {
                let url = try await BloomStarterDownload.prepare { starterParts = $0 }
                try Task.checkCancellation()
                selected = url
                confirming = true
            } catch {
                if !Task.isCancelled {
                    message = t("Check your connection and retry the download.", "Revisa la conexión y reintenta la descarga.")
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                do {
                    let data = try BloomBoxThemeLibrary.readFile(url)
                    selected = try BloomBoxThemeLibrary.save(data, named: url.deletingPathExtension().lastPathComponent)
                    refresh()
                    confirming = true
                } catch { message = error.localizedDescription }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription }
            }
        }
        .alert(t("Apply Theme?", "¿Aplicar tema?"), isPresented: $confirming) {
            Button(t("Apply", "Aplicar"), role: .destructive) {
                guard let selected else { return }
                do {
                    if let preset = BloomBoxBundledThemes.preset(matching: selected) {
                        try onApply(BloomBoxBundledThemes.data(for: preset.id))
                        LCUtils.appGroupUserDefault.set(preset.id,
                                                        forKey: BloomBoxBundledThemes.chosenKey)
                    } else {
                        try onApply(BloomBoxThemeLibrary.readFile(selected))
                    }
                    notice = t("Theme applied! Your previous desktop was saved as a recovery copy.",
                               "¡Tema aplicado! Tu escritorio anterior quedó guardado como respaldo.")
                } catch { message = error.localizedDescription }
            }
            Button(t("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(t("Your desktop layout, widgets and wallpaper may change. Installed apps and their data will not be removed.", "Cambiarán el escritorio, los widgets y el fondo. Las apps instaladas y sus datos no se borrarán."))
        }
        .alert(t("Theme Store", "Tienda de temas"), isPresented: Binding(
            get: { message != nil || notice != nil },
            set: { if !$0 { message = nil; notice = nil } }
        )) {
            Button(t("OK", "Aceptar")) { message = nil; notice = nil }
        } message: { Text(message ?? notice ?? "") }
        .onAppear { refresh(); Task { await loadCatalog() } }
    }

    @ViewBuilder private func savedArt(_ url: URL) -> some View {
        let preview = url.deletingPathExtension().appendingPathExtension("jpg")
        if let image = UIImage(contentsOfFile: preview.path) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 59, height: 59)
                .clipShape(RoundedRectangle(cornerRadius: 15))
        } else {
            themeArt
        }
    }

    private var themeArt: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [
                    favoriteAccent,
                    favoriteAccent.opacity(0.58)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "sparkles.rectangle.stack.fill")
                .font(.system(size: 23)).foregroundStyle(.white)
        }.frame(width: 59, height: 59)
    }

    private func refresh() { library = BloomBoxThemeLibrary.all() }

    @MainActor private func loadCatalog() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let url = URL(string:
            "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/themes.json")
        else { return }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 512 * 1024
            else { throw BloomBoxThemePackage.ThemeError.invalid("The theme catalog is unavailable.") }
            let index = try JSONDecoder().decode(BloomBoxOnlineThemeIndex.self, from: data)
            guard index.version == 1, index.themes.count <= 100 else {
                throw BloomBoxThemePackage.ThemeError.invalid("Unsupported theme catalog.")
            }
            online = index.themes.filter { safeDownloadURL($0.downloadURL) != nil }
        } catch {
            online = []
            // The store is still usable offline. Don't interrupt import with errors.
        }
    }

    private func safeDownloadURL(_ path: String) -> URL? {
        guard let url = URL(string: path), url.scheme == "https",
              url.host == "raw.githubusercontent.com",
              url.path.hasPrefix("/AdriFOG/Bloombox-Remote-Systems/main/themes/"),
              url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              (url.pathExtension.lowercased() == "bbtheme" ||
               (url.lastPathComponent == "manifest.json" &&
                url.pathExtension.lowercased() == "json"))
        else { return nil }
        return url
    }

    /// Chunks remain on the official repository. Reassemble exactly the bytes
    /// declared by the index and reject truncation, corruption or path traversal.
    private func resolveThemeData(_ data: Data, from url: URL) async throws -> Data {
        guard url.lastPathComponent == "manifest.json" else { return data }
        let manifest = try JSONDecoder().decode(BloomBoxThemePartsManifest.self, from: data)
        guard manifest.format == "bbtheme-chunks", manifest.version == 1,
              (1...50).contains(manifest.parts.count),
              manifest.totalBytes > 0, manifest.totalBytes <= BloomBoxThemePackage.maxBytes,
              manifest.sha256.count == 64 else {
            throw BloomBoxThemePackage.ThemeError.invalid("Invalid chunked theme manifest.")
        }
        let root = url.deletingLastPathComponent()
        var assembled = Data()
        for (i, filename) in manifest.parts.enumerated() {
            guard filename == String(format: "part-%03d.txt", i) else {
                throw BloomBoxThemePackage.ThemeError.invalid("Unsafe theme chunk filename.")
            }
            let partURL = root.appendingPathComponent(filename)
            guard partURL.scheme == "https", partURL.host == "raw.githubusercontent.com",
                  partURL.path.hasPrefix("/AdriFOG/Bloombox-Remote-Systems/main/themes/") else {
                throw BloomBoxThemePackage.ThemeError.invalid("Invalid theme chunk location.")
            }
            var request = URLRequest(url: partURL)
            request.timeoutInterval = 30
            let (piece, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  !piece.isEmpty, piece.count <= 900_000,
                  assembled.count + piece.count <= manifest.totalBytes else {
                throw BloomBoxThemePackage.ThemeError.invalid("Theme chunk download failed.")
            }
            assembled.append(piece)
        }
        let digest = SHA256.hash(data: assembled)
            .map { String(format: "%02x", $0) }.joined()
        guard assembled.count == manifest.totalBytes,
              digest == manifest.sha256.lowercased() else {
            throw BloomBoxThemePackage.ThemeError.invalid("Theme verification failed (SHA-256).")
        }
        return assembled
    }

    private func starterButton(_ preset: BloomBoxStarterTheme) -> some View {
        let optional = preset.id == BloomStarterDownload.id
        let url = BloomBoxBundledThemes.url(for: preset.id)
        return Group {
            if optional && starterRequested {
                ProgressView(value: Double(starterParts), total: 9).frame(width: 78)
            } else {
                Button(optional && url == nil ? t("Get · 5.5 MB", "Descargar · 5,5 MB") : t("Apply", "Aplicar")) {
                    if optional {
                        starterParts = 0
                        starterRequested = true
                    } else if let url {
                        selected = url
                        confirming = true
                    }
                }.buttonStyle(.borderedProminent).controlSize(.small)
                    .disabled(starterRequested || downloading != nil)
            }
        }
    }

    @MainActor private func download(_ item: BloomBoxOnlineTheme) async {
        guard let url = safeDownloadURL(item.downloadURL), downloading == nil else { return }
        downloading = item.id
        defer { downloading = nil }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  !data.isEmpty, data.count <= BloomBoxThemePackage.maxBytes else {
                throw BloomBoxThemePackage.ThemeError.invalid("The theme download failed or is too large.")
            }
            let complete = try await resolveThemeData(data, from: url)
            selected = try BloomBoxThemeLibrary.save(complete, named: item.name)
            refresh()
            confirming = true
        } catch { message = error.localizedDescription }
    }
}

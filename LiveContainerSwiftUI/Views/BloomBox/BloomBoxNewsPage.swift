import SwiftUI
import CryptoKit

/// BloomBox's native News desktop. No guest execution or installer state lives
/// on this page. The old Manzana widget-page entry point is retained as an alias.
struct BloomBoxNewsPage: View {
    let openSettings: () -> Void
    var openGameBox: () -> Void = {}
    var openInstall: () -> Void = {}
    var openInterface: () -> Void = {}
    @ObservedObject private var updater = BloomBoxUpdater.shared
    var gameNames: [String: String] = [:]
    var singleWidget: String? = nil

    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"
    private var locale: Locale {
        Locale(identifier: preferredLanguage == "system"
               ? (Locale.preferredLanguages.first ?? "en") : preferredLanguage)
    }
    private var english: Bool { locale.languageCode == "en" }

    var openShortcut: (BloomBoxNewsShortcut) -> Void = { _ in }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("BloomBox")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.60)
                    }
                    Spacer(minLength: 4)
                    Button(action: openInstall) {
                        Image(systemName: "square.and.arrow.down.fill")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                    }
                    .accessibilityLabel(BloomBoxL10n.pick("Instalar APK, IPA o TIPA", "Install APK, IPA or TIPA", useEnglish: english))
                    .bloomBoxTourAnchor("manzana:install")
                    .accessibilityIdentifier("bloombox.news.install")
                    Button(action: openSettings) {
                        Image(systemName: "paintbrush.pointed.fill")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                    }
                    .accessibilityLabel(BloomBoxL10n.pick("Personalizar escritorio", "Customize Home", useEnglish: english))
                    .accessibilityIdentifier("bloombox.news.settings")
                    Button {
                        updater.panelReleaseTag = nil
                        updater.showPanel = true
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                            .overlay(alignment: .topTrailing) {
                                if updater.announcedRelease != nil {
                                    Circle().fill(Color.purple)
                                        .frame(width: 9, height: 9)
                                        .overlay(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 1))
                                        .offset(x: -2, y: 2)
                                }
                            }
                    }
                    .accessibilityLabel(BloomBoxL10n.pick("Actualizaciones", "Updates", useEnglish: english))
                    .accessibilityValue(updater.announcedRelease != nil ? (BloomBoxL10n.pick("Actualización disponible", "Update available", useEnglish: english)) : "")
                    .accessibilityIdentifier("bloombox.news.updater")
                    Button(action: openInterface) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                    }
                    .accessibilityLabel(BloomBoxL10n.pick("Interfaz", "Interface", useEnglish: english))
                    .accessibilityIdentifier("bloombox.news.interface")
                }
                BloomBoxProfileSwitcherWidget()
                    .bloomBoxTourAnchor("profiles")
                BloomBoxUpdateNewsCard()
                BloomBoxNewsQuickAccess(onOpen: openShortcut)
                BloomBoxGameBoxNewsWidget(onOpen: openGameBox, gameNames: gameNames)
                BloomBoxRemoteNewsSection()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("bloombox.news.home")
    }
}

// Temporary source-compatibility shim only; all new calls use BloomBoxNewsPage.
typealias ManzanaDesktopView = BloomBoxNewsPage

/// Stable IDs are used for saved order/visibility, independent of translated labels.
enum BloomBoxNewsShortcut: String, CaseIterable, Identifiable {
    case apkStore, appStore, tweakStore, myTweaks, themes, modules, sideStore, files, ramPlus, settings

    var id: String { rawValue }

    func title(english: Bool) -> String {
        switch self {
        case .apkStore: return "APK Store"
        case .appStore: return "App Store"
        case .tweakStore: return BloomBoxL10n.pick("Tienda de tweaks", "Tweak Store", useEnglish: english)
        case .myTweaks: return BloomBoxL10n.pick("Mis tweaks", "My tweaks", useEnglish: english)
        case .themes: return BloomBoxL10n.pick("Temas", "Themes", useEnglish: english)
        case .modules: return BloomBoxL10n.pick("Módulos", "Modules", useEnglish: english)
        case .sideStore: return "SideStore"
        case .files: return BloomBoxL10n.pick("Archivos", "Files", useEnglish: english)
        case .ramPlus: return "RAM+"
        case .settings: return BloomBoxL10n.pick("Ajustes", "Settings", useEnglish: english)
        }
    }

    var symbol: String {
        switch self {
        case .apkStore: return "cube"
        case .appStore: return "a"
        case .tweakStore: return "puzzlepiece.extension.fill"
        case .myTweaks: return "slider.horizontal.3"
        case .themes: return "paintpalette"
        case .modules: return "puzzlepiece"
        case .sideStore: return "square.and.arrow.down"
        case .files: return "folder"
        case .ramPlus: return "cpu"
        case .settings: return "gearshape"
        }
    }

    var tint: Color {
        switch self {
        case .apkStore: return Color(red: 0.51, green: 0.30, blue: 0.81)
        case .appStore: return Color(red: 0.19, green: 0.42, blue: 0.87)
        case .tweakStore: return Color(red: 0.59, green: 0.34, blue: 0.90)
        case .myTweaks: return Color(red: 0.33, green: 0.53, blue: 0.86)
        case .themes: return Color(red: 0.62, green: 0.26, blue: 0.88)
        case .modules: return Color(red: 0.91, green: 0.60, blue: 0.25)
        case .sideStore: return Color(red: 0.12, green: 0.66, blue: 0.82)
        case .files: return Color(red: 0.25, green: 0.67, blue: 0.45)
        case .ramPlus: return Color(red: 0.85, green: 0.29, blue: 0.48)
        case .settings: return Color(red: 0.39, green: 0.43, blue: 0.59)
        }
    }
}

/// News-page shortcuts never launch guests or touch JIT; the Home host
/// receives a typed destination and uses its existing navigation actions.
private struct BloomBoxNewsQuickAccess: View {
    let onOpen: (BloomBoxNewsShortcut) -> Void
    @AppStorage("BloomBoxNewsQuickAccessOrderV1", store: LCUtils.appGroupUserDefault)
    private var orderJSON = ""
    @AppStorage("BloomBoxNewsQuickAccessHiddenV1", store: LCUtils.appGroupUserDefault)
    private var hiddenJSON = "[]"
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var language = "system"
    @State private var showCustomize = false

    private var english: Bool {
        (language == "system" ? Locale.preferredLanguages.first ?? "en" : language)
            .lowercased().hasPrefix("en")
    }
    private var ordered: [BloomBoxNewsShortcut] {
        let stored = (try? JSONDecoder().decode([String].self, from: Data(orderJSON.utf8))) ?? []
        var result: [BloomBoxNewsShortcut] = []
        for key in stored {
            if let item = BloomBoxNewsShortcut(rawValue: key), !result.contains(item) {
                result.append(item)
            }
        }
        for item in BloomBoxNewsShortcut.allCases where !result.contains(item) {
            result.append(item)
        }
        return result
    }
    private var hidden: Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: Data(hiddenJSON.utf8))) ?? [])
    }
    private var visible: [BloomBoxNewsShortcut] {
        let excluded = hidden
        return ordered.filter { !excluded.contains($0.rawValue) }
    }
    private func persistOrder(_ items: [BloomBoxNewsShortcut]) {
        guard let data = try? JSONEncoder().encode(items.map(\.rawValue)),
              let value = String(data: data, encoding: .utf8) else { return }
        orderJSON = value
    }
    private func setVisible(_ item: BloomBoxNewsShortcut, _ enabled: Bool) {
        var updated = hidden
        if enabled { updated.remove(item.rawValue) }
        else { updated.insert(item.rawValue) }
        guard let data = try? JSONEncoder().encode(updated.sorted()),
              let value = String(data: data, encoding: .utf8) else { return }
        hiddenJSON = value
    }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 9), count: 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "square.on.square")
                Text(BloomBoxL10n.pick("Aplicaciones de BloomBox", "BloomBox Apps", useEnglish: english))
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Button { showCustomize = true } label: {
                    HStack(spacing: 4) {
                        Text(BloomBoxL10n.pick("Personalizar", "Customize", useEnglish: english))
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.purple)
                }
                .accessibilityIdentifier("bloombox.news.shortcuts.customize")
            }
            if !visible.isEmpty {
                LazyVGrid(columns: columns, spacing: 11) {
                    ForEach(visible) { item in
                        Button { onOpen(item) } label: {
                            VStack(spacing: 5) {
                                BloomBoxNewsAppIcon(shortcut: item)
                                    .frame(width: 60, height: 60)
                                    .bloomBoxTourAnchor("news:" + item.id)
                                Text(item.title(english: english))
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bloombox.news.shortcut." + item.id)
                        .accessibilityLabel(item.title(english: english))
                    }
                }
                .padding(11)
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            }
        }
        .sheet(isPresented: $showCustomize) {
            NavigationView {
                List {
                    Section {
                        ForEach(ordered) { item in
                            Toggle(isOn: Binding(
                                get: { !hidden.contains(item.rawValue) },
                                set: { setVisible(item, $0) }
                            )) {
                                Label(item.title(english: english), systemImage: item.symbol)
                            }
                        }
                        .onMove { from, to in
                            var items = ordered
                            items.move(fromOffsets: from, toOffset: to)
                            persistOrder(items)
                        }
                    } header: {
                        Text(BloomBoxL10n.pick("Accesos · arrastra para ordenar", "Shortcuts · drag to reorder", useEnglish: english))
                    } footer: {
                        Text(BloomBoxL10n.pick("Los cambios solo afectan al inicio de novedades.", "Changes only affect the News desktop.", useEnglish: english))
                    }
                    Section {
                        Button(BloomBoxL10n.pick("Restablecer accesos", "Restore defaults", useEnglish: english)) {
                            orderJSON = ""
                            hiddenJSON = "[]"
                        }
                    }
                }
                .environment(\.editMode, .constant(.active))
                .navigationTitle(BloomBoxL10n.pick("Accesos rápidos", "Quick Access", useEnglish: english))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: english)) { showCustomize = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
    }
}

/// Store brand artwork is bundled locally for offline display.
/// SideStore is loaded from its actual embedded app bundle, not a guessed logo.
private struct BloomBoxNewsAppIcon: View {
    let shortcut: BloomBoxNewsShortcut
    private let radius: CGFloat = 15

    var body: some View {
        Group {
            switch shortcut {
            case .apkStore:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white)
                    .overlay {
                        if let icon = BloomBoxNewsBrandIcons.googlePlay {
                            Image(uiImage: icon)
                                .resizable()
                                .scaledToFit()
                                .padding(8)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 29))
                                .foregroundStyle(.green)
                        }
                    }
            case .appStore:
                if let icon = BloomBoxNewsBrandIcons.appleAppStore {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(shortcut.tint)
                        .overlay {
                            Image(systemName: "a")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                }
            case .sideStore:
                if let icon = LiveContainerHomeAdapter.builtInSignerIcon(dark: false) {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(shortcut.tint)
                        .overlay {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 26, weight: .regular))
                                .foregroundStyle(.white)
                        }
                }
            default:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(shortcut.tint)
                    .overlay {
                        Image(systemName: shortcut.symbol)
                            .font(.system(size: 27, weight: .regular))
                            .foregroundStyle(.white)
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.11), radius: 2, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}

/// News shortcut stays on iOS Home and makes GameBox visible even when
/// the optional floating control has been hidden. Only reads saved titles.
private struct BloomBoxGameBoxNewsWidget: View {
    let onOpen: () -> Void
    let gameNames: [String: String]

    @AppStorage(BloomBoxProfileStore.activeKey,
                store: LiveContainerPreferencesAdapter.defaults)
    private var activeProfileID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey,
                store: LiveContainerPreferencesAdapter.defaults)
    private var profiles = Data()
    @AppStorage("BloomBoxPreferredLanguage",
                store: LiveContainerPreferencesAdapter.defaults)
    private var language = "system"
    @AppStorage("BloomBoxGameBoxV2Favorites",
                store: LiveContainerPreferencesAdapter.defaults)
    private var favoritesJSON = "[]"
    @AppStorage("BloomBoxGameBoxRecentRevisionV1",
                store: LiveContainerPreferencesAdapter.defaults)
    private var recentRevision = ""

    private var english: Bool {
        language == "en" || (language == "system" &&
            (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en"))
    }
    private var tint: Color {
        BloomBoxProfileTheme.color(activeID: activeProfileID, profilesData: profiles)
    }
    private var favorites: [String] {
        BloomBoxHomeAppPolicy.favorites(from: favoritesJSON)
            .compactMap { gameNames[$0] }
    }
    private var recentlyPlayed: [String] {
        _ = recentRevision // refresh when the game list changes
        return BloomBoxLaunchPreferences.recentGames(
            profileID: activeProfileID, defaults: LiveContainerPreferencesAdapter.defaults)
    }

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(tint)
                        .frame(width: 42, height: 42)
                        .background(tint.opacity(0.13),
                                    in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GameBox").font(.headline)
                        Text(BloomBoxL10n.pick("Tus juegos, a un toque", "Your games, one tap away", useEnglish: english))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right.circle.fill")
                        .font(.title2)
                        .foregroundStyle(tint)
                }
                if recentlyPlayed.first != nil || !favorites.isEmpty {
                    HStack(spacing: 12) {
                        if let last = recentlyPlayed.first {
                            Label(last, systemImage: "clock.arrow.circlepath")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel((BloomBoxL10n.pick("Último juego: ", "Recently played: ", useEnglish: english)) + last)
                        }
                        if let first = favorites.first {
                            Label(first, systemImage: "star.fill")
                                .lineLimit(1)
                                .foregroundStyle(tint)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel((BloomBoxL10n.pick("Favorito: ", "Favorite: ", useEnglish: english)) + first)
                        }
                    }
                    .font(.caption2)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .strokeBorder(tint.opacity(0.24), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bloombox.news.gamebox")
        .accessibilityLabel(BloomBoxL10n.pick("Abrir GameBox", "Open GameBox", useEnglish: english))
    }
}

// MARK: - Read-only remote news. No HTML, scripts, or execution paths.
private struct BloomBoxNewsFeed: Decodable {
    let posts: [BloomBoxNewsPost]
}
private struct BloomBoxNewsPost: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let text: String
    let media: String?
}

struct BloomBoxGameBoxNewsView: View {
    var cacheFirst = false
    var body: some View {
        VStack(spacing: 12) {
            BloomBoxUpdateNewsCard()
            BloomBoxRemoteNewsSection(cacheFirst: cacheFirst)
        }
    }
}

private struct BloomBoxRemoteNewsSection: View {
    let cacheFirst: Bool
    init(cacheFirst: Bool = false) { self.cacheFirst = cacheFirst }
    @Environment(\.minimalTabVisible) private var tabVisible
    @Environment(\.scenePhase) private var scenePhase
    private var feedVisible: Bool { !cacheFirst || (tabVisible && scenePhase == .active) }
    private var hasDisplayedSource: Bool { !cacheFirst || displayedSource == activeFeed }
    @AppStorage("BloomBox.Minimal.News.SelectedSource", store: LCUtils.appGroupUserDefault)
    private var savedSelectionSource = ""
    @AppStorage("BloomBox.Minimal.News.SelectedID", store: LCUtils.appGroupUserDefault)
    private var savedSelectionID = ""
    @AppStorage("BloomBoxNewsFeedURL", store: LCUtils.appGroupUserDefault)
    private var feedAddress = ""
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"
    private var feedLanguage: String {
        BloomBoxNewsCachePolicy.feedLanguage(preferred: preferredLanguage, system: Locale.preferredLanguages.first ?? "en")
    }
    private static func officialFeed(_ language: String) -> String {
        "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/news/\(language).json"
    }
    private var defaultFeed: String { Self.officialFeed(feedLanguage) }

    private func newsText(_ spanish: String, _ english: String, _ brazilian: String) -> String {
        switch feedLanguage {
        case "pt-BR": return brazilian
        case "en": return english
        default: return spanish
        }
    }
    // Earlier builds persisted the old built-in feed URL. Treat that legacy
    // default as automatic so upgrades use the AdriFOG remote catalog and its locale feeds.
    // Preserve any genuinely custom HTTPS news source selected by the user.
    private var activeFeed: String {
        let saved = feedAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldCatalogDefault = "https://raw.githubusercontent.com/adri23rep-stack/BloomBox-Catalog/main/news/"
        if saved.isEmpty || saved == "https://raw.githubusercontent.com/adri23rep-stack/BloomBox/feature/bloombox-2-ui-foundation-20261031/remote/news.json" || saved == "https://raw.githubusercontent.com/adri23rep-stack/BloomBox/main/remote/news.json" || saved == oldCatalogDefault + "es.json" || saved == oldCatalogDefault + "en.json" {
            return defaultFeed
        }
        return saved
    }
    @State private var posts: [BloomBoxNewsPost] = []
    @State private var displayedSource: String?
    @State private var loading = false
    @State private var error: String?
    @State private var editingFeed = false
    @State private var feedDraft = ""

    @State private var refreshRevision = 0
    @State private var lastCheckedRevision: Int?
    @State private var handledManualRevision = 0
    @State private var loadID: UUID?
    @State private var currentPostIndex = 0
    @State private var expandedPost: BloomBoxNewsPost?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Label(newsText("Novedades de BloomBox", "BloomBox News", "Novidades do BloomBox"),
                      systemImage: "newspaper.fill")
                    .font(.headline)
                Spacer(minLength: 4)
                if hasDisplayedSource && posts.count > 1 {
                    Button {
                        currentPostIndex = (currentPostIndex + posts.count - 1) % posts.count
                        rememberSelection()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .modifier(MinimalOptionalPress(systemTint: true))
                    .accessibilityLabel(newsText("Noticia anterior", "Previous news", "Notícia anterior"))
                    Button {
                        currentPostIndex = (currentPostIndex + 1) % posts.count
                        rememberSelection()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .modifier(MinimalOptionalPress(systemTint: true))
                    .accessibilityLabel(newsText("Siguiente noticia", "Next news", "Próxima notícia"))
                }
                Button { refreshRevision &+= 1 } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(hasDisplayedSource && loading)
                .accessibilityLabel(newsText("Actualizar novedades", "Refresh news", "Atualizar notícias"))
                Button { feedDraft = activeFeed; editingFeed = true } label: {
                    Image(systemName: "link")
                }
                .accessibilityLabel(newsText("Cambiar fuente de noticias", "Change news source", "Alterar fonte de notícias"))
            }
            if hasDisplayedSource && loading && posts.isEmpty { ProgressView(newsText("Cargando novedades…", "Loading news…", "Carregando notícias…")) }
            if hasDisplayedSource, let error, posts.isEmpty {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
            if hasDisplayedSource && !posts.isEmpty {
                let post = posts[min(currentPostIndex, posts.count - 1)]
                Button { expandedPost = post } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(post.title)
                            .font(.headline)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(post.text)
                            .font(.subheadline)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let media = post.media, let url = URL(string: media),
                           url.scheme?.lowercased() == "https" {
                            // Constrain the image to the actual card width. A wide
                            // banner must not define the width of the entire news card.
                            GeometryReader { imageGeometry in
                                BloomBoxRemoteNewsImage(url: url, cacheFirst: cacheFirst)
                                    .frame(width: imageGeometry.size.width, height: 118)
                                    .clipped()
                            }
                            .frame(height: 118)
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                        }
                        if posts.count > 1 {
                            HStack(spacing: 5) {
                                ForEach(0..<min(posts.count, 8), id: \.self) { index in
                                    Capsule()
                                        .fill(index == currentPostIndex ? Color.purple : Color.white.opacity(0.20))
                                        .frame(width: index == currentPostIndex ? 17 : 8, height: 4)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(newsText("Noticia \(currentPostIndex + 1) de \(posts.count)",
                                "News \(currentPostIndex + 1) of \(posts.count)",
                                "Notícia \(currentPostIndex + 1) de \(posts.count)"))
                        }
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.ultraThinMaterial,
                                in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bloombox.news.article.preview")
                .accessibilityHint(newsText("Abrir noticia completa", "Open full article", "Abrir notícia completa"))
            }
        }
        .task(id: "\(refreshRevision)|\(activeFeed)|\(feedVisible)") {
            guard feedVisible else { return }
            await refresh()
        }
        .sheet(item: $expandedPost) { post in
            NavigationView {
                GeometryReader { sheetGeometry in
                    // ScrollView must be measured against the sheet's real width.
                    // Otherwise a wide remote image can expand the whole VStack,
                    // causing the headline and body to be clipped horizontally.
                    let contentWidth = max(CGFloat.zero, sheetGeometry.size.width - 32)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(post.title)
                                .font(.title2.bold())
                                .fixedSize(horizontal: false, vertical: true)
                            Text(post.text)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                            if let media = post.media, let url = URL(string: media),
                               url.scheme?.lowercased() == "https" {
                                // Show complete landscape banners without cropping.
                                // Animated GIFs retain an explicit playback height.
                                BloomBoxRemoteNewsImage(url: url, fit: true)
                                    .frame(width: contentWidth,
                                           height: url.pathExtension.lowercased() == "gif" ? 230 : nil)
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                            }
                        }
                        .frame(width: contentWidth, alignment: .leading)
                        .padding(16)
                    }
                }
                .navigationTitle(newsText("Novedades", "News", "Novidades"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(newsText("Listo", "Done", "Concluído")) { expandedPost = nil }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .alert(newsText("Fuente de novedades", "News source", "Fonte de notícias"), isPresented: $editingFeed) {
            TextField(newsText("Enlace HTTPS a JSON", "HTTPS link to JSON", "Link HTTPS para o JSON"), text: $feedDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(newsText("Guardar", "Save", "Salvar")) {
                let input = feedDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = URL(string: input),
                      url.scheme?.lowercased() == "https" else {
                    error = newsText("Usa un enlace HTTPS válido.", "Use a valid HTTPS link.", "Use um link HTTPS válido.")
                    return
                }
                feedAddress = url.absoluteString
            }
            Button(newsText("Cancelar", "Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(newsText("Puedes modificar las noticias desde cualquier archivo JSON remoto, sin reinstalar BloomBox.",
                          "You can change the news source without reinstalling BloomBox.",
                          "Você pode alterar a fonte de notícias sem reinstalar o BloomBox."))
        }
        .accessibilityIdentifier("bloombox.news.remote")
    }

    private func rememberSelection() {
        guard cacheFirst, posts.indices.contains(currentPostIndex) else { return }
        savedSelectionSource = activeFeed
        savedSelectionID = posts[currentPostIndex].id
    }

    @MainActor private func refresh() async {
        let source = activeFeed
        let revision = refreshRevision
        guard !Task.isCancelled else { return }
        let manual = revision != handledManualRevision
        handledManualRevision = revision
        let loader = MinimalNewsLoader.shared
        let changedSource = displayedSource != source
        if changedSource {
            lastCheckedRevision = nil
            posts = []
            currentPostIndex = 0
            expandedPost = nil
            error = nil
            displayedSource = nil
        }
        guard let url = URL(string: source), BloomBoxNewsCachePolicy.isHTTPS(url) else {
            displayedSource = source
            error = newsText("La fuente debe ser HTTPS.", "The source must use HTTPS.", "A fonte deve usar HTTPS.")
            return
        }
        if changedSource {
            if cacheFirst {
                let cached = await loader.cachedPosts(source: source)
                guard !Task.isCancelled, revision == refreshRevision, source == activeFeed else { return }
                if let cached {
                    posts = cached
                    if savedSelectionSource == source, let index = cached.firstIndex(where: { $0.id == savedSelectionID }) {
                        currentPostIndex = index
                    }
                }
            }
            displayedSource = source
        }
        // Only deduplicate a successful check of the currently displayed feed.
        guard !cacheFirst || lastCheckedRevision != revision else { return }
        if cacheFirst && !posts.isEmpty && !manual {
            do { try await Task.sleep(nanoseconds: 3_000_000_000) }
            catch { return }
        }
        guard !Task.isCancelled, revision == refreshRevision, source == activeFeed else { return }
        let thisLoad = UUID()
        loadID = thisLoad
        loading = true
        defer {
            if loadID == thisLoad {
                loadID = nil
                loading = false
            }
        }
        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            var (data, response) = try await URLSession.shared.data(for: request)
            // Keep the existing fallback, but never replace cached pt-BR with
            // fallback English on a transient 404.
            var usedFallback = false
            if (response as? HTTPURLResponse)?.statusCode == 404,
               source == Self.officialFeed("pt-BR"), let fallback = URL(string: Self.officialFeed("en")) {
                guard !Task.isCancelled, revision == refreshRevision, source == activeFeed else { return }
                if cacheFirst && !posts.isEmpty { return }
                try Task.checkCancellation()
                var fallbackRequest = request
                fallbackRequest.url = fallback
                (data, response) = try await URLSession.shared.data(for: fallbackRequest)
                usedFallback = true
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  data.count <= BloomBoxNewsCachePolicy.maxFeedBytes else {
                throw BloomBoxMotionMedia.failure("La lista de noticias no está disponible.")
            }
            let next = try await loader.posts(data)
            guard !Task.isCancelled, revision == refreshRevision, source == activeFeed else { return }
            if cacheFirst {
                guard !next.isEmpty else { return }
                if !usedFallback { lastCheckedRevision = revision }
                if next != posts {
                    let currentID = currentPostIndex > 0 && posts.indices.contains(currentPostIndex)
                        ? posts[currentPostIndex].id : nil
                    posts = next
                    currentPostIndex = currentID.flatMap { id in next.firstIndex { $0.id == id } } ?? 0
                    rememberSelection()
                }
                error = nil
                if !usedFallback { await loader.storePosts(data, source: source) }
            } else {
                posts = next
                currentPostIndex = min(currentPostIndex, max(0, posts.count - 1))
                error = nil
            }
        } catch {
            guard !Task.isCancelled, revision == refreshRevision, source == activeFeed else { return }
            if posts.isEmpty {
                self.error = newsText("No se pudieron cargar las noticias. Desliza o toca actualizar para intentar otra vez.", "Could not load news. Tap refresh to try again.", "Não foi possível carregar as notícias. Toque em atualizar para tentar novamente.")
            }
        }
    }
}

private struct BloomBoxRemoteNewsImage: View {
    let url: URL
    var fit: Bool = false
    var cacheFirst = false
    @State private var prepared: BloomBoxPreparedGIF?
    @State private var staticMedia: StaticMedia?
    private struct StaticMedia {
        let url: URL
        let image: Image
    }
    @Environment(\.minimalTabVisible) private var tabVisible
    @Environment(\.scenePhase) private var scenePhase
    private var mediaVisible: Bool { !cacheFirst || (tabVisible && scenePhase == .active) }
    var body: some View {
        Group {
            if url.pathExtension.lowercased() == "gif" {
                if let prepared, prepared.source == url {
                    BloomBoxAnimatedWallpaper(url: prepared.file, fit: fit,
                                             paused: scenePhase != .active || !tabVisible,
                                             clearBackground: true, preparedGIF: prepared)
                } else {
                    Group {
                        if cacheFirst { Color.clear }
                        else { ProgressView() }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if cacheFirst {
                if let staticMedia, staticMedia.url == url {
                    staticMedia.image.resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                } else if mediaVisible {
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                            .onAppear { staticMedia = StaticMedia(url: url, image: image) }
                    } placeholder: { Color.clear }
                    .id(url)
                } else {
                    Color.clear
                }
            } else {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                } placeholder: {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .frame(height: fit ? 150 : nil)
                }
            }
        }
        .task(id: mediaVisible ? url : nil) {
            guard mediaVisible else { return }
            if prepared?.source != url { prepared = nil }
            guard url.pathExtension.lowercased() == "gif",
                  BloomBoxNewsCachePolicy.isHTTPS(url) else { return }
            let loader = MinimalNewsLoader.shared
            if let cached = await loader.cached(url), !Task.isCancelled {
                prepared = cached
                if cacheFirst { return }
            }
            guard !Task.isCancelled else { return }
            if let updated = try? await loader.refresh(url), !Task.isCancelled, prepared !== updated {
                prepared = updated
            }
        }
    }
}

// Serialize GIF validation, publication and cache pruning away from the UI.
// A weak slot shares preview/detail pixels without keeping an unused player alive.
private actor MinimalNewsLoader {
    static let shared = MinimalNewsLoader()
    private weak var last: BloomBoxPreparedGIF?
    private let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BloomBoxNewsGIF", isDirectory: true)

    private let feedDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BloomBoxNewsFeeds", isDirectory: true)

    func cachedPosts(source: String) -> [BloomBoxNewsPost]? {
        guard !Task.isCancelled,
              let data = try? BloomBoxNewsCachePolicy.readFeed(in: feedDirectory, key: feedKey(source)) else { return nil }
        return try? posts(data)
    }

    func storePosts(_ data: Data, source: String) {
        guard !Task.isCancelled else { return }
        try? BloomBoxNewsCachePolicy.storeFeed(data, in: feedDirectory, key: feedKey(source))
    }

    private func feedKey(_ source: String) -> String {
        SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func posts(_ data: Data) throws -> [BloomBoxNewsPost] {
        try Task.checkCancellation()
        let feed = try JSONDecoder().decode(BloomBoxNewsFeed.self, from: data)
        return Array(feed.posts.prefix(12))
    }

    private func file(_ url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8))
            .map { String(format: "%02x", $0) }.joined() + ".gif"
        return directory.appendingPathComponent(name)
    }

    private func decode(_ input: URL, source: URL, target: URL) throws -> BloomBoxPreparedGIF {
        let interval = BloomPerformance.begin("GIFDecode")
        defer { BloomPerformance.end("GIFDecode", interval) }
        let frames = try BloomBoxMotionMedia.gifFrames(input, cancelled: { Task.isCancelled })
        try Task.checkCancellation()
        return BloomBoxPreparedGIF(source: source, file: target, frames: frames)
    }

    func cached(_ url: URL) -> BloomBoxPreparedGIF? {
        guard !Task.isCancelled else { return nil }
        if let last, last.source == url { return last }
        let target = file(url)
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        guard let image = try? decode(target, source: url, target: target) else {
            if !Task.isCancelled { try? FileManager.default.removeItem(at: target) }
            return nil
        }
        last = image
        return image
    }

    func refresh(_ url: URL) async throws -> BloomBoxPreparedGIF? {
        try Task.checkCancellation()
        let (temp, response) = try await URLSession.shared.download(from: url)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: temp) }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let bytes = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1...10 * 1_024 * 1_024).contains(bytes) else { return nil }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = file(url)
        if let last, last.source == url, fm.contentsEqual(atPath: target.path, andPath: temp.path) {
            return last
        }
        let image = try decode(temp, source: url, target: target)
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: target)
        }
        last = image
        _ = try? BloomBoxNewsCachePolicy.prune(in: directory, keeping: target)
        return image
    }
}

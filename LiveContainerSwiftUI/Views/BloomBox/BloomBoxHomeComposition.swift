import SwiftUI

/// Both the inert settings preview and each live Home page use this layout.
/// Only the icon data, page controls and actions are supplied by the caller.
struct BloomBoxHomeComposition<Grid: View, Footer: View, Shortcut: View>: View {
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let profile: String
    let height: CGFloat
    var largeIcons = false
    var editing = false
    var active = true
    var preview = false
    let search: () -> Void
    @ViewBuilder var grid: (CGFloat) -> Grid
    @ViewBuilder var footer: () -> Footer
    @ViewBuilder var shortcut: () -> Shortcut

    private var top: Bool { style.bar != .none && style.barPosition == .top }
    private var hasBar: Bool { style.bar != .none }
    var body: some View {
        let footerHeight = style.footerHeight(large: largeIcons)
        let space = height - style.topHeight - footerHeight
        let minimum: CGFloat = editing ? 501 : 471
        if space < 136 && (style.widgets.visible || hasBar) {
            // A short landscape viewport cannot fit a fixed footer plus even two rows.
            ScrollView(.vertical, showsIndicators: false) {
                page(space: minimum, minimum: minimum, scroll: false)
            }
        } else {
            page(space: space, minimum: minimum,
                 scroll: style.scrollsGrid(height: height, large: largeIcons, editing: editing))
                .frame(height: height)
        }
    }

    private func page(space: CGFloat, minimum: CGFloat, scroll: Bool) -> some View {
        VStack(spacing: 0) {
            if top { bar.padding(.vertical, 4) }
            if style.widgets.visible {
                BloomBoxHomeWidgets(style: style, profile: profile, active: active)
                    .frame(height: style.headerHeight)
                    .padding(.horizontal, 16)
                    .disabled(editing)
            }
            if scroll {
                ScrollView(.vertical, showsIndicators: false) {
                    grid(minimum).frame(height: minimum)
                }
            } else {
                grid(max(400, space)).frame(height: max(0, space))
            }
            VStack(spacing: 0) {
                footer()
                if hasBar && !top { bar.padding(.top, 8) }
            }
            .padding(.bottom, 4)
            .frame(height: style.footerHeight(large: largeIcons), alignment: .bottom)
        }
    }

    private var bar: some View {
        Group {
            switch style.bar {
            case .search:
                HStack(spacing: 0) {
                    Button(action: search) {
                        Label(BloomBoxL10n.t("Buscar"), systemImage: "magnifyingglass")
                            .font(.system(size: 17, weight: .medium))
                            .padding(.leading, 15)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(BloomBoxL10n.t("Buscar apps"))
                    .accessibilityIdentifier("bloombox.ios.dockSearch.search")
                    shortcut()
                }
                .accessibilityIdentifier("bloombox.ios.dockSearch")
            case .media:
                BloomBoxHomePlayer(active: active, preview: preview)
            case .none:
                EmptyView()
            }
        }
        .frame(height: 44)
        .foregroundStyle(Color.black)
        .background(Color.white, in: Capsule())
        .padding(.horizontal, 16)
        .disabled(editing)
    }
}

struct BloomBoxHomeDrawerGrid<Content: View>: View {
    let style: BloomBoxLaunchPreferences.HomeAppearance
    var scale: CGFloat = 1
    @ViewBuilder var content: () -> Content

    var body: some View {
        let nova = style.novaDrawer
        let item = GridItem(.flexible(), spacing: (nova ? 6 : 18) * scale)
        LazyVGrid(columns: Array(repeating: item, count: nova ? 5 : 2),
                  alignment: .center, spacing: (nova ? 20 : 26) * scale, content: content)
    }
}

struct BloomBoxHomeDockSurface<Content: View>: View {
    let compact: Bool
    let large: Bool
    let width: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        let icons = content().padding(.horizontal, 8)
            .frame(width: width, height: BloomBoxLaunchPreferences.HomeAppearance.dockHeight(compact: compact, large: large))
        if compact { icons }
        else { icons.bloomBoxHomeDockGlass(radius: 33) }
    }
}

private struct BloomBoxHomeWidgets: View {
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let profile: String
    let active: Bool
    @Environment(\.scenePhase) private var scene
    @State private var forecast: BloomBoxHomeWeather?
    @State private var retry = 0
    @State private var loading = false

    private var weatherLabel: String {
        guard !style.city.isEmpty else { return BloomBoxL10n.t("Elige una ciudad") }
        guard let forecast, forecast.usable(for: style.city, at: Date()) else {
            return loading ? BloomBoxL10n.t("Actualizando…") : BloomBoxL10n.t("Sin datos")
        }
        let cached = Date() >= forecast.expires || Date().timeIntervalSince(forecast.forecastTime) >= 3600
        let age = cached ? " · " + BloomBoxL10n.t("En caché") : ""
        return "\(style.city) · \(Int(forecast.temperature.rounded())) °C" + age
    }

    var body: some View {
        VStack(spacing: 0) {
            if style.widgets.showsGreeting {
                Text(verbatim: style.widgets.greeting.isEmpty ? BloomBoxL10n.t("Mensaje personal") : style.widgets.greeting)
                    .font(.system(.title3, design: .rounded).bold())
                    .frame(height: 32)
            }
            if style.widgets.showsDate || style.widgets.showsWeather {
                HStack(spacing: 8) {
                    if style.widgets.showsDate {
                        TimelineView(.periodic(from: Date(), by: 60)) { tick in
                            Text(tick.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)
                                .locale(Locale(identifier: BloomBoxL10n.language)))
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    if style.widgets.showsWeather {
                        Button { retry += 1 } label: {
                            VStack(spacing: 1) {
                                Label(weatherLabel, systemImage: "thermometer")
                                    .font(.subheadline.weight(.semibold))
                                Text("MET Norway · CC BY 4.0").font(.caption2)
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(BloomBoxL10n.t("Actualizar clima"))
                        .disabled(style.city.isEmpty || loading)
                    }
                }
                .padding(.horizontal, 14)
                .background(.ultraThinMaterial, in: Capsule())
                .frame(height: 48)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
        .task(id: [profile, style.city, "\(retry)", "\(active && style.widgets.showsWeather && scene == .active)"]) {
            loading = false
            forecast = BloomBoxWeatherService.cached(style.city, profile: profile)
            guard active, style.widgets.showsWeather, scene == .active, !style.city.isEmpty else { return }
            while !Task.isCancelled {
                loading = true
                let value = try? await BloomBoxWeatherService.refresh(style.city, profile: profile)
                guard !Task.isCancelled else { return }
                forecast = value ?? BloomBoxWeatherService.cached(style.city, profile: profile)
                loading = false
                do { try await Task.sleep(nanoseconds: 900_000_000_000) } catch { return }
            }
        }
    }
}

struct BloomBoxHomeWallpaper: View {
    let style: String
    let motion: String
    let image: UIImage?
    let fit: Bool
    let dim: Double
    let paused: Bool

    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LiveBoard", isDirectory: true).appendingPathComponent("wallpaper.jpg")
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if style == "motion", let url = BloomBoxMotionMedia.url(motion) {
                    BloomBoxAnimatedWallpaper(url: url, fit: fit, paused: paused)
                        .id(motion)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                } else if style == "photo", let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                }
                Color.black.opacity(dim)
            }
        }
    }
}

struct BloomBoxHomePlayer: View {
    let active: Bool
    let preview: Bool
    @Environment(\.scenePhase) private var scene
    @State private var song: BloomBoxMediaBridgeSnapshot?
    @State private var open = false
    @State private var now = Date()
    @State private var bridge: GameBoxMusicBridge?
    @State private var command: GameBoxMusicCommand?
    @State private var failed = false

    private var subtitle: String {
        guard let song else { return BloomBoxL10n.t("Sin sesión") }
        guard song.isFresh(at: now) else { return BloomBoxL10n.t("Última canción") }
        if failed { return BloomBoxL10n.t("Control no disponible") }
        if let command, now.timeIntervalSince(command.issuedAt) < 12 {
            switch command.status(song, at: now) {
            case .pending: return BloomBoxL10n.t("Esperando al reproductor…")
            case .expired, .unsupported: return BloomBoxL10n.t("Control no disponible")
            case .confirmed: break
            }
        }
        if song.action(at: now) == nil && !song.supports("next", at: now) {
            return BloomBoxL10n.t("Controles no disponibles")
        }
        return song.artist
    }

    private func control(_ verb: String, icon: String, name: String, song: BloomBoxMediaBridgeSnapshot) -> some View {
        Button {
            do { failed = try bridge?.submit(verb, displayed: song, at: Date()) != true }
            catch { failed = true }
            command = bridge?.command
        } label: {
            Image(systemName: icon).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(BloomBoxL10n.t(name))
        .accessibilityIdentifier("bloombox.home.media." + verb)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { open = true } label: {
                HStack {
                    Image(systemName: "music.note")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: song?.title ?? "MediaBloom").font(.subheadline.bold())
                        Text(verbatim: subtitle).font(.caption)
                        if let duration = song?.duration, duration.isFinite, duration > 0,
                           let position = song?.reportedPosition(at: now) {
                            ProgressView(value: position, total: duration).tint(.black)
                        }
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16).frame(height: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("bloombox.home.media")
            if let song {
                if let verb = song.action(at: now), song.allows(verb, after: command, at: now) {
                    control(verb, icon: verb == "pause" ? "pause.fill" : "play.fill",
                            name: verb == "pause" ? "Pausar" : "Reanudar", song: song)
                }
                if song.allows("next", after: command, at: now) {
                    control("next", icon: "forward.end.fill", name: "Siguiente", song: song)
                }
            }
        }
        .padding(.trailing, 8)
        .buttonStyle(.plain)
        .sheet(isPresented: $open) {
            if #available(iOS 16.0, *) {
                GameBoxMusicCard(folders: [:], controllerInput: 0, controllerConnected: false) { open = false }
            } else {
                Link("MediaBloom", destination: GameBoxCompanionLink.home)
            }
        }
        .task(id: active && scene == .active) {
            guard active, scene == .active, let id = LCSharedUtils.appGroupID(), id != "Unknown", !id.isEmpty,
                  let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) else { return }
            bridge = GameBoxMusicBridge(root: root)
            while !Task.isCancelled {
                now = Date()
                let latest = bridge?.snapshot
                if latest?.ticket != song?.ticket { failed = false }
                song = latest
                command = bridge?.command
                if preview { return }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
    }
}

import SwiftUI

/// Both the inert settings preview and each live Home page use this layout.
/// Only the icon data, page controls and actions are supplied by the caller.
struct BloomBoxHomeComposition<Grid: View, Navigation: View, Dock: View, Shortcut: View>: View {
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let profile: String
    let height: CGFloat
    var dockInsets = EdgeInsets()
    var largeIcons = false
    var editing = false
    var active = true
    var preview = false
    var moveGreeting: ((BloomBoxLaunchPreferences.GreetingPosition) -> Void)? = nil
    var movePinnedWeather: (() -> Void)? = nil
    let search: () -> Void
    @ViewBuilder var grid: (CGFloat) -> Grid
    @ViewBuilder var navigation: () -> Navigation
    @ViewBuilder var dock: () -> Dock
    @ViewBuilder var shortcut: () -> Shortcut

    private typealias Style = BloomBoxLaunchPreferences.HomeAppearance
    private var sides: EdgeInsets {
        EdgeInsets(top: 0, leading: dockInsets.leading, bottom: 0, trailing: dockInsets.trailing)
    }

    var body: some View {
        let footerHeight = style.footerHeight(large: largeIcons)
        let space = height - style.topHeight - footerHeight
        let minimum = Style.minimumGridHeight(editing: editing)
        pageContent(space: space, minimum: minimum)
            .allowsHitTesting(!preview)
            .background {
                if style.widgets.showsGreeting && !preview {
                    BloomBoxGreetingLayer(widgets: style.widgets, active: active, move: nil)
                        .id(profile)
                        .padding(dockInsets)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if style.widgets.showsGreeting && preview, let moveGreeting {
                    BloomBoxGreetingLayer(widgets: style.widgets, active: false, move: moveGreeting)
                        .id(profile)
                        .padding(dockInsets)
                }
            }
    }

    @ViewBuilder
    private func pageContent(space: CGFloat, minimum: CGFloat) -> some View {
        if space < Style.shortGridHeight {
            // A short landscape viewport cannot fit a fixed footer plus even two rows.
            ScrollView(.vertical, showsIndicators: false) {
                page(space: minimum, minimum: minimum, scroll: false)
            }
        } else {
            page(space: space, minimum: minimum,
                 scroll: style.scrollsGrid(height: height, large: largeIcons, editing: editing))
                .frame(height: height + dockInsets.bottom)
        }
    }

    private func page(space: CGFloat, minimum: CGFloat, scroll: Bool) -> some View {
        VStack(spacing: 0) {
            if style.widgets.showsWeather {
                Group {
                    if editing, let movePinnedWeather {
                        Button(action: movePinnedWeather) {
                            Label(BloomBoxL10n.homePhraseUI("Mover clima a la cuadrícula",
                                "Move weather to the grid", "Mover clima para a grade"),
                                systemImage: "arrow.down.right.square")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home.weather.movePinnedToGrid")
                    } else {
                        BloomBoxHomeWeatherBadge(style: style, profile: profile, active: active, preview: preview)
                            .disabled(editing)
                    }
                }
                .frame(height: style.headerHeight)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 18)
                .padding(sides)
            }
            if scroll {
                ScrollView(.vertical, showsIndicators: false) {
                    grid(minimum).frame(height: minimum).padding(sides)
                }
            } else {
                grid(space).frame(height: space).padding(sides)
            }
            VStack(spacing: 0) {
                if style.navigationStyle != .hidden {
                    navigation()
                        .bloomBoxHomeNavigationSurface(style.navigationStyle)
                        .frame(height: style.navigationHeight, alignment: .top)
                        .padding(sides)
                }
                dockStack
            }
            .frame(height: style.footerHeight(large: largeIcons) + dockInsets.bottom, alignment: .bottom)
        }
    }

    private var dockStack: some View {
        VStack(spacing: 0) {
            rows(.top)
            dock()
            rows(.bottom)
        }
        .frame(maxWidth: .infinity)
        .padding(sides)
        .padding(.bottom, 4 + dockInsets.bottom)
        .background(alignment: .bottom) {
            if style.usesDockStrip {
                // Both hosts resolve this in the wallpaper's coordinate space.
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: style.stripHeight(large: largeIcons) + dockInsets.bottom)
                    .anchorPreference(key: BloomBoxDockStripBounds.self, value: .bounds) { [$0] }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func rows(_ position: BloomBoxLaunchPreferences.BarPosition) -> some View {
        ForEach(style.rows(at: position), id: \.self) { row in
            HStack(spacing: 10) {
                switch row {
                case .search: searchBar
                case .media: player
                case .date: Spacer(minLength: 0)
                }
                if style.showsDate(in: row) { date }
            }
            .padding(.horizontal, 18)
            .frame(height: Style.rowHeight)
            .disabled(editing)
        }
    }

    private var date: some View {
        TimelineView(.periodic(from: Date(), by: 60)) { tick in
            Text(tick.date, format: .dateTime.weekday(.abbreviated).day()
                .locale(Locale(identifier: BloomBoxL10n.language)))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.58)).frame(height: 1) }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
        .layoutPriority(1)
    }

    private var searchBar: some View {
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
        .foregroundStyle(.black)
        .background(.white, in: Capsule())
        .accessibilityIdentifier("bloombox.ios.dockSearch")
        .frame(height: 44)
    }

    private var player: some View {
        BloomBoxHomePlayer(active: active, preview: preview)
            .foregroundStyle(.white)
            .frame(height: 44)
            .background(Color(red: 0.094, green: 0.063, blue: 0.102).opacity(0.92), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.22)).allowsHitTesting(false) }
    }
}

extension View {
    @ViewBuilder
    func bloomBoxHomeNavigationSurface(_ style: BloomBoxLaunchPreferences.HomeNavigationStyle) -> some View {
        if style == .glass {
            liveBoardGlass(radius: 16, interactive: false)
        } else {
            // Keep the same controls and hit areas; remove only the capsule.
            shadow(color: .black.opacity(0.85), radius: 2, y: 1)
        }
    }
}

struct BloomBoxDockStripBounds: PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value.append(contentsOf: nextValue())
    }
}

/// Resolve all visible pages in a single wallpaper-sized canvas. Only the mask
/// travels horizontally. A static image is sampled in the original fit/fill
/// coordinates, before masking, never resized to the strip or to an individual page.
struct BloomBoxDockBackdrop: View {
    let wallpaper: BloomBoxHomeWallpaper
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let bounds: [Anchor<CGRect>]
    var scale: CGFloat = 1
    var wallpaperBlur: CGFloat = 0
    var libraryVisible = false
    var animate = false

    var body: some View {
        ZStack {
            wallpaper
                .blur(radius: wallpaperBlur)
                .animation(animate ? .easeInOut(duration: 0.38) : nil, value: libraryVisible)
            if style.usesDockStrip && !bounds.isEmpty {
                GeometryReader { canvas in
                    let regions = bounds.compactMap { bound in
                        BloomBoxLaunchPreferences.HomeAppearance.visibleStrip(canvas[bound], canvas: canvas.size)
                    }
                    // TabView may retain adjacent pages. Avoid rendering their
                    // full-screen blur while News or the library fills the canvas.
                    if !regions.isEmpty {
                        BloomBoxDockStrip(style: style, wallpaper: wallpaper, scale: scale)
                            .mask {
                                Path { path in
                                    for visible in regions { path.addRect(visible) }
                                }
                            }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Uniform coverage with an independent tint for Gaussian mode.
struct BloomBoxDockStrip: View {
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let wallpaper: BloomBoxHomeWallpaper
    let scale: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let strength = BloomBoxLaunchPreferences.HomeAppearance.clampedDockOpacity(style.dockOpacity)
        let tintRGB = style.dockTintRGB
        let radius = BloomBoxLaunchPreferences.HomeAppearance.clampedDockBlur(style.dockBlur)
        if reduceTransparency {
            Rectangle().fill(tintRGB.map { Color.bloomBoxDockTint($0, scheme: scheme) }
                ?? Color(red: 0.12, green: 0.12, blue: 0.16))
        } else if style.dockStyle == .gaussian {
            ZStack {
                if radius > 0 {
                    if wallpaper.style == "motion" {
                        // iOS 15 has no public continuous backdrop radius.
                        Rectangle().fill(motionMaterial(radius))
                    } else if wallpaper.style == "photo", wallpaper.image != nil {
                        wallpaper.staticLayer.blur(radius: CGFloat(radius) * scale, opaque: true)
                    }
                }
                Color.bloomBoxDockTint(tintRGB, scheme: scheme).opacity(strength)
            }
        } else {
            Rectangle()
                .fill(.regularMaterial)
                .environment(\.colorScheme, .dark)
                .overlay {
                    if let tintRGB {
                        Color.bloomBoxDockTint(tintRGB, scheme: scheme).opacity(0.40)
                    }
                }
                .opacity(strength)
        }
    }

    private func motionMaterial(_ radius: Double) -> Material {
        switch radius {
        case ...8: return .ultraThin
        case ...16: return .thin
        case ...24: return .regular
        case ...32: return .thick
        default: return .ultraThick
        }
    }
}

extension Color {
    static func bloomBoxDockTint(_ rgb: UInt32?, scheme: ColorScheme) -> Color {
        guard let rgb else {
            return scheme == .dark
                ? Color(red: 0.12, green: 0.12, blue: 0.16)
                : Color(red: 0.85, green: 0.87, blue: 0.93)
        }
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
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
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let large: Bool
    let width: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        let icons = content().padding(.horizontal, 8)
            .frame(width: width, height: style.dockHeight(large: large))
        if style.dockStyle == .glass { icons.bloomBoxHomeDockGlass(radius: 33) }
        else { icons }
    }
}

private struct BloomBoxGreetingLayer: View {
    typealias Position = BloomBoxLaunchPreferences.GreetingPosition
    let widgets: BloomBoxLaunchPreferences.HomeWidgets
    let active: Bool
    let move: ((Position) -> Void)?
    @Environment(\.scenePhase) private var scene
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 28
    @GestureState private var drag: CGSize = .zero
    @State private var index = 0

    private var request: RotationRequest {
        RotationRequest(phrases: widgets.phrases, interval: widgets.rotation,
                        running: active && scene == .active && move == nil)
    }

    private struct RotationRequest: Equatable {
        let phrases: [String]
        let interval: Int
        let running: Bool
    }

    var body: some View {
        let rotation = request
        let phrases = rotation.phrases
        let text = phrases.isEmpty ? BloomBoxL10n.t("Mensaje personal") : phrases[rotation.interval > 0 ? index % phrases.count : 0]
        let position = (widgets.greetingPosition ?? .init()).clamped
        GeometryReader { geometry in
            // The drag and the real launcher share this normalized coordinate system.
            let padding: CGFloat = 14
            let fontSize = min(size, 56)
            let measured = (text as NSString).size(withAttributes: [.font: UIFont.boldSystemFont(ofSize: fontSize)]).width + 10
            let width = max(1, min(geometry.size.width - 2 * padding, max(54, measured)))
            let height = max(44, fontSize * 1.4)
            let xRange = max(1, geometry.size.width - width - 2 * padding)
            let yRange = max(1, geometry.size.height - height - 2 * padding)
            let placed = offset(position, by: drag, xRange: xRange, yRange: yRange)
            let label = Text(verbatim: text)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.55)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.75), radius: 5, y: 2)
                .frame(width: width, height: height, alignment: .leading)
            Group {
                if let move {
                    label
                        .contentShape(Rectangle())
                        .overlay {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                                .allowsHitTesting(false)
                        }
                        .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named("bloombox.greeting.preview"))
                            .updating($drag) { value, state, transaction in
                                transaction.animation = nil
                                transaction.disablesAnimations = true
                                state = value.translation
                            }
                            .onEnded { value in move(offset(position, by: value.translation, xRange: xRange, yRange: yRange)) })
                        .accessibilityAdjustableAction { direction in
                            let delta = direction == .increment ? 0.1 : -0.1
                            move(Position(x: position.x + delta, y: position.y).clamped)
                        }
                        .accessibilityAction(named: Text(BloomBoxL10n.homePhraseUI("Mover arriba", "Move up", "Mover para cima"))) {
                            move(Position(x: position.x, y: position.y - 0.1).clamped)
                        }
                        .accessibilityAction(named: Text(BloomBoxL10n.homePhraseUI("Mover abajo", "Move down", "Mover para baixo"))) {
                            move(Position(x: position.x, y: position.y + 0.1).clamped)
                        }
                } else { label }
            }
            .position(x: padding + width / 2 + CGFloat(placed.x) * xRange,
                      y: padding + height / 2 + CGFloat(placed.y) * yRange)
        }
        .coordinateSpace(name: "bloombox.greeting.preview")
        .onChange(of: phrases) { _ in index = 0 }
        .task(id: rotation) {
            guard rotation.running, phrases.count > 1, rotation.interval > 0 else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: UInt64(rotation.interval) * 1_000_000_000) } catch { return }
                guard !Task.isCancelled else { return }
                index = (index + 1) % phrases.count
            }
        }
    }

    private func offset(_ position: Position, by size: CGSize, xRange: CGFloat, yRange: CGFloat) -> Position {
        Position(x: position.x + Double(size.width / xRange),
                 y: position.y + Double(size.height / yRange)).clamped
    }
}

extension BloomBoxL10n {
    static func homePhraseUI(_ es: String, _ en: String, _ pt: String) -> String {
        isBrazilianPortuguese ? pt : (isEnglish ? en : es)
    }
}

struct BloomBoxHomeWeatherBadge: View {
    let style: BloomBoxLaunchPreferences.HomeAppearance
    let profile: String
    let active: Bool
    let preview: Bool
    var placed = false
    @Environment(\.scenePhase) private var scene
    @State private var forecast: BloomBoxHomeWeather?
    @State private var retry = 0
    @State private var loading = false

    private var current: BloomBoxHomeWeather? {
        guard let forecast, forecast.usable(for: style.city, at: Date()) else { return nil }
        return forecast
    }
    private var icon: BloomBoxWeatherIcon? {
        if preview { return .cloudy }
        return current.flatMap { BloomBoxWeatherIcon.resolve($0.symbolCode, windSpeed: $0.windSpeed) }
    }
    private var description: String {
        if let icon { return icon.title }
        if current != nil { return style.city }
        if style.city.isEmpty { return BloomBoxL10n.t("Elige una ciudad") }
        return loading ? BloomBoxL10n.t("Actualizando…") : BloomBoxL10n.t("Sin datos")
    }
    private var temperature: String? {
        if preview { return "22 °C" }
        return current.map { "\(Int($0.temperature.rounded())) °C" }
    }
    private var cached: Bool {
        guard !preview, let current else { return false }
        return Date() >= current.expires || Date().timeIntervalSince(current.forecastTime) >= 3600
    }

    var body: some View {
        Button { retry += 1 } label: {
            VStack(spacing: 1) {
                if let icon, let artwork = icon.image {
                    Image(uiImage: artwork).resizable().scaledToFit()
                        .frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                } else if loading {
                    ProgressView().tint(.white)
                        .frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: style.city.isEmpty ? "location.slash" : "minus.circle")
                        .font(.title2)
                        .frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                }
                Text(verbatim: description).font(.caption.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.72)
                if let temperature {
                    Text(verbatim: temperature).font(.system(size: 18, weight: .medium, design: .rounded))
                        .monospacedDigit()
                }
                if current != nil || preview {
                    HStack(spacing: 3) {
                        Text("MET Norway · CC BY 4.0")
                        if cached { Image(systemName: "clock").accessibilityLabel(BloomBoxL10n.t("En caché")) }
                    }
                    .font(.system(size: 9, weight: .medium)).lineLimit(1)
                }
            }
            .frame(maxWidth: placed ? .infinity : 128)
            .frame(height: placed ? nil : 100)
            .frame(maxHeight: placed ? .infinity : nil)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.70), radius: 3, y: 1)
            .background {
                if !placed {
                    RadialGradient(colors: [.black.opacity(0.42), .clear], center: .center,
                                   startRadius: 2, endRadius: 65)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(BloomBoxL10n.t("Actualizar clima"))
        .disabled(preview || style.city.isEmpty || loading)
        .task(id: [profile, style.city, "\(retry)", "\(active && !preview && scene == .active)"]) {
            loading = false
            forecast = BloomBoxWeatherService.cached(style.city, profile: profile)
            guard active, !preview, scene == .active, !style.city.isEmpty else { return }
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

    // Reuse the decoded UIImage. This branch cannot instantiate a video player.
    var staticLayer: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if style == "photo", let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                }
                Color.black.opacity(dim)
            }
        }
    }

    var body: some View {
        if style == "motion", let url = BloomBoxMotionMedia.url(motion) {
            GeometryReader { geometry in
                ZStack {
                    Color.black
                    BloomBoxAnimatedWallpaper(url: url, fit: fit, paused: paused)
                        .id(motion)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    Color.black.opacity(dim)
                }
            }
        } else {
            staticLayer
        }
    }
}

struct BloomBoxHomePlayer: View {
    let active: Bool
    let preview: Bool
    @Environment(\.scenePhase) private var scene
    @State private var song: BloomBoxMediaBridgeSnapshot?
    @State private var cover: UIImage?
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
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.12), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(BloomBoxL10n.t(name))
        .accessibilityIdentifier("bloombox.home.media." + verb)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { open = true } label: {
                HStack(spacing: 7) {
                    ZStack {
                        AngularGradient(colors: [Color(red: 0.79, green: 0.27, blue: 0.41),
                                                 Color(red: 0.24, green: 0.10, blue: 0.25),
                                                 Color(red: 0.97, green: 0.67, blue: 0.53)],
                                        center: .center)
                        if let cover {
                            Image(uiImage: cover).resizable().scaledToFill()
                        } else if !preview {
                            Image(systemName: "music.note").font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .frame(width: 32, height: 32)
                    .clipShape(Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: preview ? "Red Lanterns" : (song?.title ?? "MediaBloom"))
                            .font(.subheadline.weight(.semibold))
                        Text(verbatim: preview ? "MediaBloom · Demo" : subtitle)
                            .font(.caption2)
                            .foregroundStyle(Color(red: 0.93, green: 0.80, blue: 0.85))
                        if !preview, let song, song.isFresh(at: now),
                           let duration = song.duration, duration.isFinite, duration > 0,
                           let position = song.reportedPosition(at: now) {
                            ProgressView(value: position, total: duration)
                                .tint(Color(red: 0.93, green: 0.80, blue: 0.85))
                                .scaleEffect(x: 1, y: 0.60, anchor: .leading)
                                .accessibilityLabel(BloomBoxL10n.t("Progreso"))
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 6)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("bloombox.home.media")
            if let song, let verb = song.action(at: now), song.allows(verb, after: command, at: now) {
                control(verb, icon: verb == "pause" ? "pause.fill" : "play.fill",
                        name: verb == "pause" ? "Pausar" : "Reanudar", song: song)
            } else if let song, song.allows("next", after: command, at: now) {
                control("next", icon: "forward.end.fill", name: "Siguiente", song: song)
            } else {
                Button { open = true } label: {
                    Image(systemName: preview ? "play.fill" : "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.12), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(BloomBoxL10n.t("Abrir MediaBloom"))
            }
        }
        .padding(.trailing, 2)
        .buttonStyle(.plain)
        .disabled(preview)
        .onChange(of: song?.artwork) { artwork in
            cover = artwork.flatMap { UIImage(data: $0) }
        }
        .sheet(isPresented: $open) {
            if #available(iOS 16.0, *) {
                GameBoxMusicCard(folders: [:], controllerInput: 0, controllerConnected: false) { open = false }
            } else {
                Link("MediaBloom", destination: GameBoxCompanionLink.home)
            }
        }
        .task(id: active && scene == .active) {
            guard active, !preview, scene == .active, let id = LCSharedUtils.appGroupID(), id != "Unknown", !id.isEmpty,
                  let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) else { return }
            bridge = GameBoxMusicBridge(root: root)
            while !Task.isCancelled {
                now = Date()
                let latest = bridge?.snapshot
                if latest?.ticket != song?.ticket { failed = false }
                song = latest
                command = bridge?.command
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
    }
}

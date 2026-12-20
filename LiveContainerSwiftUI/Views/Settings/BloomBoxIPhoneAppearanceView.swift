import SwiftUI
import Foundation

// Legacy .bbtheme payload.
struct BloomBoxCherryBloomPreferences: Codable, Equatable {
    static let storageKey = "BloomBoxCherryBloomPreferencesV1"
    static let greetingLimit = 35

    var showsPlayer = false
    var showsGreeting = true
    var greeting = "Ohayou !!"
    var showsWeather = true
    var showsDate = true

    static func profiles(in data: Data) -> [String: BloomBoxCherryBloomPreferences] {
        (try? JSONDecoder().decode([String: BloomBoxCherryBloomPreferences].self, from: data)) ?? [:]
    }

    static func forProfile(_ profileID: String, defaults: UserDefaults) -> Self {
        profiles(in: defaults.data(forKey: storageKey) ?? Data())[profileID] ?? .init()
    }
}

/// An inert preview of the profile. Only its icons and system status are examples.
struct BloomBoxIPhoneAppearanceView: View {
    @AppStorage(BloomBoxLaunchPreferences.homeAppearanceKey, store: LiveContainerPreferencesAdapter.defaults)
    private var stylesData = Data()
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var profileID = BloomBoxUserProfile.primaryID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingDrawer = false

    private var en: Bool { BloomBoxL10n.isEnglish }
    @State private var draftCity = ""
    @State private var wallpaper: UIImage?
    @AppStorage("LiveBoardWallpaperStyle", store: LiveContainerPreferencesAdapter.defaults) private var wallpaperStyle = "black"
    @AppStorage("LiveBoardWallpaperDim", store: LiveContainerPreferencesAdapter.defaults) private var dim = 0.1
    @AppStorage("LiveBoardWallpaperFit", store: LiveContainerPreferencesAdapter.defaults) private var fit = false
    @AppStorage("ManzanaMotionWallpaper", store: LiveContainerPreferencesAdapter.defaults) private var motion = ""

    private typealias Style = BloomBoxLaunchPreferences.HomeAppearance
    private var profiles: [String: Style] {
        Style.read(stylesData, legacy: LiveContainerPreferencesAdapter.defaults.data(forKey: BloomBoxLaunchPreferences.LegacyWidgets.key))
    }
    private var style: Style { profiles[profileID] ?? .init() }

    private func binding<T>(_ path: WritableKeyPath<Style, T>) -> Binding<T> {
        Binding {
            style[keyPath: path]
        } set: { value in
            var values = profiles
            var updated = values[profileID] ?? .init()
            updated[keyPath: path] = value
            values[profileID] = updated
            if let encoded = Style.write(values) {
                stylesData = encoded
                showingDrawer = (path as AnyKeyPath) == \Style.novaDrawer
            }
        }
    }

    private func saveCity() {
        let city = String(draftCity.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        if city != style.city {
            UserDefaults.standard.removeObject(forKey: BloomBoxHomeWeather.key(profileID))
            binding(\.city).wrappedValue = city
        }
        draftCity = city
    }

    private var widgets: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(BloomBoxL10n.t("Barra blanca"), systemImage: "capsule").font(.headline)
            Picker(BloomBoxL10n.t("Contenido"), selection: binding(\.bar)) {
                Text(BloomBoxL10n.t("Buscar")).tag(BloomBoxLaunchPreferences.BarContent.search)
                Text("MediaBloom").tag(BloomBoxLaunchPreferences.BarContent.media)
                Text(BloomBoxL10n.t("Nada")).tag(BloomBoxLaunchPreferences.BarContent.none)
            }.pickerStyle(.segmented).accessibilityIdentifier("bloombox.appearance.ios.bar")
            if style.bar != .none {
                Picker(BloomBoxL10n.t("Posición"), selection: binding(\.barPosition)) {
                    Text(BloomBoxL10n.t("Arriba")).tag(BloomBoxLaunchPreferences.BarPosition.top)
                    Text(BloomBoxL10n.t("Abajo")).tag(BloomBoxLaunchPreferences.BarPosition.bottom)
                }.pickerStyle(.segmented).accessibilityIdentifier("bloombox.appearance.ios.position")
            }
            Divider()
            Toggle(BloomBoxL10n.t("Fecha"), isOn: binding(\.widgets.showsDate))
            Toggle(BloomBoxL10n.t("Mensaje personal"), isOn: binding(\.widgets.showsGreeting))
            if style.widgets.showsGreeting {
                TextField(BloomBoxL10n.t("Mensaje personal"), text: Binding(
                    get: { style.widgets.greeting },
                    set: { binding(\.widgets.greeting).wrappedValue = String($0.prefix(BloomBoxLaunchPreferences.HomeWidgets.greetingLimit)) }
                )).textFieldStyle(.roundedBorder)
                Text("\(style.widgets.greeting.count) / \(BloomBoxLaunchPreferences.HomeWidgets.greetingLimit)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle(BloomBoxL10n.t("Clima"), isOn: binding(\.widgets.showsWeather))
            if style.widgets.showsWeather {
                Text(BloomBoxL10n.t("Apple busca la ciudad escrita. MET Norway recibe sus coordenadas aproximadas y tu IP. No se usa el GPS."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField(BloomBoxL10n.t("Ciudad y país"), text: $draftCity)
                        .textFieldStyle(.roundedBorder).onSubmit(saveCity)
                    Button(BloomBoxL10n.t("Guardar"), action: saveCity)
                        .disabled(draftCity == style.city)
                }
                if !style.city.isEmpty {
                    Button(BloomBoxL10n.t("Borrar ciudad"), role: .destructive) { draftCity = ""; saveCity() }
                }
                HStack {
                    Link("MET Norway", destination: URL(string: "https://api.met.no/weatherapi/locationforecast/2.0/documentation")!)
                    Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                }.font(.caption)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                previewCard
                VStack(alignment: .leading, spacing: 4) {
                    Text(en ? "Make it yours" : "A tu estilo")
                        .font(.title3.bold())
                    Text(en ? "Changes save automatically for this profile. They affect only the iPhone launcher."
                         : "Los cambios se guardan en este perfil. Solo afectan al launcher iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                widgets
                VStack(spacing: 0) {
                    option(en ? "Compact Dock" : "Dock compacto",
                           detail: en ? "Icons without a glass background" : "Iconos sin fondo de vidrio",
                           icon: "dock.rectangle", path: \.novaDock, identifier: "novaDock")
                    Divider().padding(.leading, 54)
                    option(en ? "Nova-style drawer" : "Cajón estilo Nova",
                           detail: en ? "Five-column grid with search" : "Cuadrícula de cinco columnas y buscador",
                           icon: "square.grid.3x3", path: \.novaDrawer, identifier: "novaDrawer")
                    Divider().padding(.leading, 54)
                    option(en ? "Custom top bar" : "Barra superior personalizada",
                           detail: en ? "Nova clock and battery style" : "Hora y batería con el estilo de Nova",
                           icon: "clock", path: \.novaTopBar, identifier: "novaTopBar")
                    if style.novaTopBar {
                        Divider().padding(.leading, 54)
                        NavigationLink {
                            BloomBoxTopBarSettings(launcher: "nova")
                        } label: {
                            HStack {
                                Label(en ? "Customize clock and battery" : "Personalizar hora y batería",
                                      systemImage: "slider.horizontal.3")
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            }
                            .font(.subheadline)
                            .padding(16)
                        }
                        .accessibilityIdentifier("bloombox.appearance.ios.clock-settings")
                    }
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .padding(16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(en ? "iPhone appearance" : "Apariencia del iPhone")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            draftCity = style.city
            wallpaper = UIImage(contentsOfFile: BloomBoxHomeWallpaper.url.path)
        }
        .onChange(of: profileID) { _ in showingDrawer = false; draftCity = style.city }
    }

    private var previewCard: some View {
        VStack(spacing: 12) {
            HStack {
                Label(en ? "Live preview" : "Vista previa", systemImage: "eye")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(en ? "Example" : "Ejemplo")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.primary.opacity(0.07), in: Capsule())
            }
            Picker(en ? "Preview screen" : "Pantalla de ejemplo", selection: $showingDrawer) {
                Text(en ? "Home" : "Inicio").tag(false)
                Text(en ? "App drawer" : "Cajón").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bloombox.appearance.ios.preview-page")

            phonePreview
                .frame(maxWidth: 280)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(en ? "Illustration of the selected launcher appearance"
                                    : "Ilustración de la apariencia seleccionada")
                .accessibilityValue(previewSummary)
            Text(en ? "Preview with sample icons, clock and battery."
                 : "Vista previa con iconos, hora y batería de ejemplo.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var previewSummary: String {
        let values = [
            style.novaDock ? (en ? "Compact Dock" : "Dock compacto") : (en ? "Glass Dock" : "Dock de vidrio"),
            style.bar == .media ? "MediaBloom" : (style.novaSearchBar ? BloomBoxL10n.t("Buscar") : BloomBoxL10n.t("Nada")),
            style.barPosition == .top ? BloomBoxL10n.t("Arriba") : BloomBoxL10n.t("Abajo"),
            style.novaDrawer ? (en ? "Grid drawer" : "Cajón en cuadrícula") : (en ? "Grouped library" : "Biblioteca por grupos"),
            style.novaTopBar ? (en ? "Custom top bar" : "Barra superior personalizada") : (en ? "iOS top bar" : "Barra de iOS")
        ]
        return values.joined(separator: ", ")
    }

    private func option(_ title: String, detail: String, icon: String,
                        path: WritableKeyPath<BloomBoxLaunchPreferences.HomeAppearance, Bool>,
                        identifier: String) -> some View {
        Toggle(isOn: binding(path)) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .accessibilityIdentifier("bloombox.appearance.ios." + identifier)
    }

    private var phonePreview: some View {
        VStack(spacing: 14) {
            statusPreview
            if showingDrawer { drawerPreview }
            else { homePreview }
            Capsule().fill(.white.opacity(0.8)).frame(width: 72, height: 3)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .frame(height: 390)
        .background {
            BloomBoxHomeWallpaper(style: wallpaperStyle, motion: motion, image: wallpaper, fit: fit,
                                  dim: dim, paused: true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(.medium)
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: style)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: showingDrawer)
    }

    private var statusPreview: some View {
        HStack {
            Text(style.novaTopBar ? "09:41" : "9:41")
                .font(.system(size: 13, weight: style.novaTopBar ? .regular : .semibold,
                              design: style.novaTopBar ? .rounded : .default))
            Spacer()
            Capsule().fill(.black).frame(width: 58, height: 17)
            Spacer()
            if style.novaTopBar {
                Text("84%").font(.system(size: 10, weight: .medium))
                Image(systemName: "battery.75percent").font(.system(size: 12))
            } else {
                Image(systemName: "wifi").font(.system(size: 10))
                Image(systemName: "battery.100percent").font(.system(size: 12))
            }
        }
    }

    private var homePreview: some View {
        GeometryReader { frame in
            let scale = min(frame.size.width / 390, frame.size.height / 710)
            BloomBoxHomeComposition(style: style, profile: profileID, height: 710,
                                    preview: true, search: {}) { _ in
                VStack {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 22) {
                        ForEach(0..<8) { index in tile(index, size: 60, label: true) }
                    }.padding(.top, 20)
                    Spacer(minLength: 0)
                }
            } footer: {
                HStack {
                    Image(systemName: "house.fill")
                    Image(systemName: "magnifyingglass")
                    Circle().frame(width: 6, height: 6)
                    Image(systemName: "square.grid.2x2.fill")
                }.font(.footnote).padding(.bottom, 12)
                let icons = HStack(spacing: 0) {
                    ForEach(0..<4) { index in
                        tile(index + 8, size: 60, label: false).frame(maxWidth: .infinity)
                    }
                }.frame(width: 366, height: style.novaDock ? 68 : 102)
                if style.novaDock { icons }
                else { icons.bloomBoxHomeDockGlass(radius: 33) }
            } shortcut: {
                Image(systemName: "star.fill").font(.title3).frame(width: 52, height: 44)
            }
            .frame(width: 390, height: 710)
            .scaleEffect(scale)
            .position(x: frame.size.width / 2, y: frame.size.height / 2)
        }
    }

    private var drawerPreview: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text(en ? "Search apps" : "Buscar apps")
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(10)
            .background(.white.opacity(0.12), in: Capsule())
            if style.novaDrawer {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 14) {
                    ForEach(0..<15) { index in tile(index, size: 28, label: true) }
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 12) {
                    ForEach(0..<4) { group in
                        VStack(spacing: 6) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 2), spacing: 5) {
                                ForEach(0..<4) { index in tile(group * 4 + index, size: 26, label: false) }
                            }
                            .padding(8)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                            Text(group % 2 == 0 ? "Apps" : (en ? "Tools" : "Herramientas"))
                                .font(.system(size: 8))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func tile(_ index: Int, size: CGFloat, label: Bool) -> some View {
        let symbols = ["music.note", "play.fill", "folder.fill", "gamecontroller.fill", "camera.fill", "map.fill"]
        let colors: [Color] = [.green, .red, .blue, .purple, .orange, .teal]
        return VStack(spacing: 4) {
            Image(systemName: symbols[index % symbols.count])
                .font(.system(size: size * 0.46, weight: .medium))
                .frame(width: size, height: size)
                .background(colors[index % colors.count], in: RoundedRectangle(cornerRadius: size * 0.25))
            if label { Text("App").font(.system(size: 8)).lineLimit(1) }
        }
    }
}

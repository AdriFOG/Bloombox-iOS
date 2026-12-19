import SwiftUI
import Foundation

/// Configuration for CherryBloom only. The launcher can read these settings
/// when rendering the theme without changing Nova or other iPhone appearances.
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

/// An inert illustration, never a second running launcher. All controls use the
/// same per-profile preferences as Home; opening this page doesn't change them.
struct BloomBoxIPhoneAppearanceView: View {
    @AppStorage(BloomBoxLaunchPreferences.homeAppearanceKey, store: LCUtils.appGroupUserDefault)
    private var stylesData = Data()
    @AppStorage(BloomBoxProfileStore.activeKey, store: LCUtils.appGroupUserDefault)
    private var profileID = BloomBoxUserProfile.primaryID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingDrawer = false

    @AppStorage(BloomBoxCherryBloomPreferences.storageKey, store: LCUtils.appGroupUserDefault)
    private var cherryBloomData = Data()

    private var cherryBloom: BloomBoxCherryBloomPreferences {
        BloomBoxCherryBloomPreferences.profiles(in: cherryBloomData)[profileID] ?? .init()
    }

    private func cherryBloomBinding<Value>(
        _ path: WritableKeyPath<BloomBoxCherryBloomPreferences, Value>,
        normalize: @escaping (Value) -> Value = { $0 }
    ) -> Binding<Value> {
        Binding {
            cherryBloom[keyPath: path]
        } set: { value in
            var profiles = BloomBoxCherryBloomPreferences.profiles(in: cherryBloomData)
            var updated = profiles[profileID] ?? .init()
            updated[keyPath: path] = normalize(value)
            profiles[profileID] = updated
            if let encoded = try? JSONEncoder().encode(profiles) {
                cherryBloomData = encoded
            }
        }
    }

    private var en: Bool { BloomBoxL10n.isEnglish }
    private var style: BloomBoxLaunchPreferences.HomeAppearance {
        BloomBoxLaunchPreferences.HomeAppearance.read(stylesData)[profileID] ?? .init()
    }

    private func flag(_ path: WritableKeyPath<BloomBoxLaunchPreferences.HomeAppearance, Bool>) -> Binding<Bool> {
        Binding {
            style[keyPath: path]
        } set: { enabled in
            // Read-modify-write: preserve shortcut choice and other profiles.
            var profiles = BloomBoxLaunchPreferences.HomeAppearance.read(stylesData)
            var updated = profiles[profileID] ?? .init()
            updated[keyPath: path] = enabled
            profiles[profileID] = updated
            if let encoded = BloomBoxLaunchPreferences.HomeAppearance.write(profiles) {
                stylesData = encoded
                // Bring the affected part into view when a switch changes.
                if path == \.novaDrawer { showingDrawer = true }
                else if path == \.novaDock || path == \.novaSearchBar { showingDrawer = false }
            }
        }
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

                VStack(spacing: 0) {
                    option(en ? "Compact Dock" : "Dock compacto",
                           detail: en ? "Icons without a glass background" : "Iconos sin fondo de vidrio",
                           icon: "dock.rectangle", path: \.novaDock, identifier: "novaDock")
                    Divider().padding(.leading, 54)
                    option(en ? "Search bar" : "Barra de búsqueda",
                           detail: en ? "White pill and shortcut below the Dock" : "Píldora blanca y acceso rápido bajo el Dock",
                           icon: "magnifyingglass", path: \.novaSearchBar, identifier: "novaSearchBar")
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
                cherryBloomOptions
            }
            .padding(16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(en ? "iPhone appearance" : "Apariencia del iPhone")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: profileID) { _ in showingDrawer = false }
    }

    private var cherryBloomOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("CherryBloom", systemImage: "sparkles")
                .font(.headline)
            Text(en ? "Saved for this profile. These options are used only by the CherryBloom theme."
                 : "Se guardan en este perfil. Estos ajustes son solo para el tema CherryBloom.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Toggle(en ? "MediaBloom player" : "Reproductor de MediaBloom",
                       isOn: cherryBloomBinding(\.showsPlayer))
                    .accessibilityIdentifier("bloombox.appearance.cherrybloom.player")
                Text(en ? "Replaces Search without removing search from the app drawer."
                     : "Sustituye a Buscar. La búsqueda sigue en el cajón de apps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            Toggle(en ? "Greeting widget" : "Widget de bienvenida",
                   isOn: cherryBloomBinding(\.showsGreeting))
                .accessibilityIdentifier("bloombox.appearance.cherrybloom.greeting")
            if cherryBloom.showsGreeting {
                TextField(en ? "Welcome message" : "Mensaje de bienvenida",
                          text: cherryBloomBinding(\.greeting) {
                              String($0.prefix(BloomBoxCherryBloomPreferences.greetingLimit))
                          })
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("bloombox.appearance.cherrybloom.message")
            }
            Divider()
            Toggle(en ? "Weather widget" : "Widget de clima",
                   isOn: cherryBloomBinding(\.showsWeather))
                .accessibilityIdentifier("bloombox.appearance.cherrybloom.weather")
            Divider()
            Toggle(en ? "Show date" : "Mostrar fecha",
                   isOn: cherryBloomBinding(\.showsDate))
                .accessibilityIdentifier("bloombox.appearance.cherrybloom.date")
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
            Text(en ? "Illustration with sample icons and wallpaper. Clock and battery are examples; use their settings for the detailed preview."
                 : "Ilustración con iconos y fondo de ejemplo. Hora y batería orientativas; abre sus ajustes para la vista detallada.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var previewSummary: String {
        let values = [
            style.novaDock ? (en ? "Compact Dock" : "Dock compacto") : (en ? "Glass Dock" : "Dock de vidrio"),
            style.novaSearchBar ? (en ? "Search bar visible" : "Barra de búsqueda visible") : (en ? "Search bar hidden" : "Barra de búsqueda oculta"),
            style.novaDrawer ? (en ? "Grid drawer" : "Cajón en cuadrícula") : (en ? "Grouped library" : "Biblioteca por grupos"),
            style.novaTopBar ? (en ? "Custom top bar" : "Barra superior personalizada") : (en ? "iOS top bar" : "Barra de iOS")
        ]
        return values.joined(separator: ", ")
    }

    private func option(_ title: String, detail: String, icon: String,
                        path: WritableKeyPath<BloomBoxLaunchPreferences.HomeAppearance, Bool>,
                        identifier: String) -> some View {
        Toggle(isOn: flag(path)) {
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
            LinearGradient(colors: [Color(red: 0.15, green: 0.23, blue: 0.36),
                                    Color(red: 0.11, green: 0.12, blue: 0.25), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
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
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                ForEach(0..<8) { index in tile(index, size: 34, label: true) }
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Image(systemName: "house.fill")
                Image(systemName: "magnifyingglass")
                Circle().frame(width: 4, height: 4)
                Circle().fill(.white.opacity(0.4)).frame(width: 4, height: 4)
                Image(systemName: "square.grid.2x2.fill")
            }.font(.system(size: 8)).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 0) {
                ForEach(0..<4) { index in
                    tile(index + 8, size: 35, label: false).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, style.novaDock ? 2 : 12)
            .background {
                if !style.novaDock {
                    RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.18))
                }
            }
            if style.novaSearchBar {
                HStack {
                    Image(systemName: "magnifyingglass")
                    Spacer()
                    Image(systemName: "star.fill")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 12).frame(height: 30)
                .background(.white, in: Capsule())
            }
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

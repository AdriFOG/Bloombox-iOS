import SwiftUI
import Foundation
import UIKit

/// An inert preview of the profile. Only its icons and system status are examples.
struct BloomBoxIPhoneAppearanceView: View {
    @AppStorage(BloomBoxLaunchPreferences.homeAppearanceKey, store: LiveContainerPreferencesAdapter.defaults)
    private var stylesData = Data()
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var profileID = BloomBoxUserProfile.primaryID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingDrawer = false

    private func t(_ spanish: String, _ english: String) -> String {
        BloomBoxL10n.pick(spanish, english, useEnglish: BloomBoxL10n.isEnglish)
    }

    @AppStorage("LiveBoardLargeIcons", store: LiveContainerPreferencesAdapter.defaults) private var largeIcons = false
    @State private var draftCity = ""
    @State private var showWeatherCitySettings = true
    @State private var wallpaper: UIImage?
    @AppStorage("LiveBoardWallpaperStyle", store: LiveContainerPreferencesAdapter.defaults) private var wallpaperStyle = "black"
    @AppStorage("LiveBoardWallpaperDim", store: LiveContainerPreferencesAdapter.defaults) private var dim = 0.1
    @AppStorage("LiveBoardWallpaperFit", store: LiveContainerPreferencesAdapter.defaults) private var fit = false
    @AppStorage("ManzanaMotionWallpaper", store: LiveContainerPreferencesAdapter.defaults) private var motion = ""

    private typealias Style = BloomBoxLaunchPreferences.HomeAppearance
    private typealias Widgets = BloomBoxLaunchPreferences.HomeWidgets

    private var extras: [String] {
        Array((style.widgets.extraGreetings ?? []).prefix(Widgets.extraGreetingLimit))
    }

    private func phrase(_ es: String, _ en: String, _ pt: String) -> String {
        BloomBoxL10n.homePhraseUI(es, en, pt)
    }

    private func intervalLabel(_ seconds: Int) -> String {
        guard seconds > 0 else { return phrase("Sin rotación", "No rotation", "Sem rotação") }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds < 60 ? [.second] : (seconds < 3600 ? [.minute] : [.hour])
        formatter.unitsStyle = .short
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: BloomBoxL10n.language)
        formatter.calendar = calendar
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds) s"
    }

    private func setExtras(_ phrases: [String]) {
        binding(\.widgets.extraGreetings).wrappedValue = phrases
    }

    private func extraPhrase(at index: Int) -> Binding<String> {
        Binding {
            extras.indices.contains(index) ? extras[index] : ""
        } set: { text in
            var values = extras
            guard values.indices.contains(index) else { return }
            values[index] = Widgets.boundedGreeting(text)
            setExtras(values)
        }
    }

    @ViewBuilder private var greetingSettings: some View {
        TextField(BloomBoxL10n.t("Mensaje personal"), text: Binding(
            get: { style.widgets.greeting },
            set: { binding(\.widgets.greeting).wrappedValue = Widgets.boundedGreeting($0) }
        )).textFieldStyle(.roundedBorder)
        ForEach(extras.indices, id: \.self) { index in
            HStack {
                let label = phrase("Frase adicional", "Extra phrase", "Frase adicional")
                TextField("\(label) \(index + 1)", text: extraPhrase(at: index))
                    .textFieldStyle(.roundedBorder)
                Button(role: .destructive) {
                    var values = extras
                    guard values.indices.contains(index) else { return }
                    values.remove(at: index)
                    setExtras(values)
                } label: {
                    Image(systemName: "minus.circle")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(phrase("Eliminar frase", "Remove phrase", "Remover frase"))
            }
        }
        Button(phrase("Añadir frase", "Add phrase", "Adicionar frase")) { setExtras(extras + [""]) }
            .disabled(extras.count >= Widgets.extraGreetingLimit)
        if !extras.isEmpty {
            Picker(phrase("Cambiar frase cada", "Change phrase every", "Trocar frase a cada"),
                   selection: Binding(get: { style.widgets.rotation },
                                      set: { binding(\.widgets.greetingInterval).wrappedValue = $0 })) {
                ForEach(Widgets.rotationOptions, id: \.self) { seconds in
                    Text(verbatim: intervalLabel(seconds)).tag(seconds)
                }
            }
        }
        Button(phrase("Restablecer posición del texto", "Reset text position", "Redefinir posição do texto")) {
            binding(\.widgets.greetingPosition).wrappedValue = nil
            showingDrawer = false
        }
    }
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

    private var dockTitle: String {
        phrase("Estilo del Dock", "Dock style", "Estilo do Dock")
    }

    private func dockName(_ choice: BloomBoxLaunchPreferences.DockStyle) -> String {
        switch choice {
        case .glass: return "Liquid Glass"
        case .translucent: return phrase("Translúcido", "Translucent", "Translúcido")
        case .gaussian: return phrase("Gaussiano", "Gaussian", "Gaussiano")
        case .compact: return phrase("Compacto", "Compact", "Compacto")
        }
    }

    private func dockPosition(_ position: BloomBoxLaunchPreferences.BarPosition) -> String {
        position == .top
            ? phrase("Encima del Dock", "Above Dock", "Acima do Dock")
            : phrase("Debajo del Dock", "Below Dock", "Abaixo do Dock")
    }

    private func dockControl(_ title: String, enabled: WritableKeyPath<Style, Bool>,
                             position: WritableKeyPath<Style, BloomBoxLaunchPreferences.BarPosition>,
                             identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: binding(enabled))
                .accessibilityIdentifier("bloombox.appearance.ios." + identifier)
            if style[keyPath: enabled] {
                Picker(title + " · " + BloomBoxL10n.t("Posición"), selection: binding(position)) {
                    Text(dockPosition(.top)).tag(BloomBoxLaunchPreferences.BarPosition.top)
                    Text(dockPosition(.bottom)).tag(BloomBoxLaunchPreferences.BarPosition.bottom)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bloombox.appearance.ios." + identifier + ".position")
            }
        }
    }

    private var dockTintSelection: Binding<Color> {
        Binding {
            Color.bloomBoxDockTint(style.dockTintRGB, scheme: colorScheme)
        } set: { color in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha),
                  red.isFinite, green.isFinite, blue.isFinite else { return }
            func channel(_ value: CGFloat) -> UInt32 {
                UInt32((255 * min(1, max(0, value))).rounded())
            }
            binding(\.dockTintRGB).wrappedValue = (channel(red) << 16) | (channel(green) << 8) | channel(blue)
        }
    }

    private var pageSelector: some View {
        let title = phrase("Selector de páginas", "Page selector", "Seletor de páginas")
        return VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "ellipsis.circle").font(.headline)
            Picker(title, selection: binding(\.navigationStyle)) {
                Text("Liquid Glass").tag(BloomBoxLaunchPreferences.HomeNavigationStyle.glass)
                Text(phrase("Minimalista", "Minimalist", "Minimalista")).tag(BloomBoxLaunchPreferences.HomeNavigationStyle.simple)
                Text(phrase("Oculto", "Hidden", "Oculto")).tag(BloomBoxLaunchPreferences.HomeNavigationStyle.hidden)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bloombox.appearance.ios.navigationStyle")
            Text(style.navigationStyle == .hidden
                 ? phrase("Desliza para cambiar de página y acceder a la Biblioteca de apps.",
                          "Swipe to switch pages and access the App Library.",
                          "Deslize para mudar de página e acessar a Biblioteca de Apps.")
                 : phrase("Controla los iconos y puntos que aparecen sobre el Dock.",
                          "Choose how the icons and dots above the Dock appear.",
                          "Escolha como exibir os ícones e pontos acima do Dock."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private var gaussianControl: some View {
        let title = phrase("Intensidad del desenfoque", "Blur strength", "Intensidade do desfoque")
        let value = style.dockBlur.formatted(.number.precision(.fractionLength(0))) + " pt"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: value).monospacedDigit().foregroundStyle(.secondary)
            }.accessibilityHidden(true)
            Slider(value: binding(\.dockBlur), in: 0...40, step: 1) { Text(title) }
                .accessibilityValue(Text(verbatim: value))
                .accessibilityIdentifier("bloombox.appearance.ios.dockBlur")
            if wallpaperStyle == "motion" {
                Text(phrase("Los fondos animados usan niveles de material de iOS.",
                            "Animated wallpapers use iOS material levels.",
                            "Fundos animados usam níveis de material do iOS."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var widgets: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(dockTitle, systemImage: "dock.rectangle").font(.headline)
                Spacer(minLength: 4)
                Picker(dockTitle, selection: binding(\.dockStyle)) {
                    ForEach(BloomBoxLaunchPreferences.DockStyle.allCases, id: \.self) { choice in
                        Text(dockName(choice)).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("bloombox.appearance.ios.dockStyle")
            }
            if style.usesDockStrip {
                if style.dockStyle == .gaussian { gaussianControl }
                let title = style.dockStyle == .gaussian
                    ? phrase("Opacidad del color", "Tint opacity", "Opacidade da cor")
                    : phrase("Opacidad del Dock", "Dock opacity", "Opacidade do Dock")
                let percent = style.dockOpacity.formatted(.percent.precision(.fractionLength(0)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(title)
                        Spacer()
                        Text(verbatim: percent).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityHidden(true)
                    Slider(value: binding(\.dockOpacity), in: 0...1, step: 0.01) { Text(title) }
                        .accessibilityValue(Text(verbatim: percent))
                        .accessibilityIdentifier("bloombox.appearance.ios.dockOpacity")
                }
                ColorPicker(phrase("Color del Dock", "Dock color", "Cor do Dock"),
                            selection: dockTintSelection, supportsOpacity: false)
                    .accessibilityIdentifier("bloombox.appearance.ios.dockTint")
                if style.dockTintRGB != nil {
                    Button(phrase("Usar color automático", "Use automatic color", "Usar cor automática")) {
                        binding(\.dockTintRGB).wrappedValue = nil
                    }
                }
            }
            dockControl(BloomBoxL10n.t("Buscar"), enabled: \.novaSearchBar,
                        position: \.barPosition, identifier: "search")
            dockControl("MediaBloom", enabled: \.mediaBar,
                        position: \.mediaPosition, identifier: "media")
            Divider()
            Toggle(BloomBoxL10n.t("Fecha"), isOn: binding(\.widgets.showsDate))
            Toggle(BloomBoxL10n.t("Mensaje personal"), isOn: binding(\.widgets.showsGreeting))
            if style.widgets.showsGreeting {
                greetingSettings
            }
            Toggle(phrase("Indicador fijo de clima", "Pinned weather indicator", "Indicador fixo de clima"),
                   isOn: binding(\.widgets.showsWeather))
            Text(phrase("Para moverlo, entra en edición en el inicio y toca «Mover clima a la cuadrícula».",
                        "To move it, enter Edit on Home and tap “Move weather to the grid”.",
                        "Para movê-lo, edite a tela de início e toque em “Mover clima para a grade”."))
                .font(.caption).foregroundStyle(.secondary)
            DisclosureGroup(phrase("Ciudad para los widgets de clima", "City for weather widgets", "Cidade para os widgets de clima"),
                            isExpanded: $showWeatherCitySettings) {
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
                    Text(t("A tu estilo", "Make it yours"))
                        .font(.title3.bold())
                    Text(t("Los cambios se guardan en este perfil. Solo afectan al launcher iPhone.", "Changes save automatically for this profile. They affect only the iPhone launcher."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                pageSelector
                widgets
                BloomBoxThemeActions()
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
                VStack(spacing: 0) {
                    option(t("Cajón estilo Nova", "Nova-style drawer"),
                           detail: t("Cuadrícula de cinco columnas y buscador", "Five-column grid with search"),
                           icon: "square.grid.3x3", path: \.novaDrawer, identifier: "novaDrawer")
                    Divider().padding(.leading, 54)
                    option(t("Barra superior personalizada", "Custom top bar"),
                           detail: t("Hora y batería con el estilo de Nova", "Nova clock and battery style"),
                           icon: "clock", path: \.novaTopBar, identifier: "novaTopBar")
                    if style.novaTopBar {
                        Divider().padding(.leading, 54)
                        NavigationLink {
                            BloomBoxTopBarSettings(launcher: "nova")
                        } label: {
                            HStack {
                                Label(t("Personalizar hora y batería", "Customize clock and battery"),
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
        .navigationTitle(t("Apariencia del iPhone", "iPhone appearance"))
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
                Label(t("Vista previa", "Live preview"), systemImage: "eye")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(t("Ejemplo", "Example"))
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.primary.opacity(0.07), in: Capsule())
            }
            Picker(t("Pantalla de ejemplo", "Preview screen"), selection: $showingDrawer) {
                Text(t("Inicio", "Home")).tag(false)
                Text(t("Cajón", "App drawer")).tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bloombox.appearance.ios.preview-page")

            phonePreview
                .frame(maxWidth: 280)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: style.widgets.showsGreeting && !showingDrawer ? .contain : .ignore)
                .accessibilityLabel(t("Ilustración de la apariencia seleccionada", "Illustration of the selected launcher appearance"))
                .accessibilityValue(previewSummary)
            if style.widgets.showsGreeting && !showingDrawer {
                Text(phrase("Arrastra el saludo para acomodarlo sobre el fondo.",
                            "Drag the greeting to place it on the wallpaper.",
                            "Arraste a saudação para posicioná-la sobre o fundo."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(t("Vista previa con iconos, hora y batería de ejemplo.", "Preview with sample icons, clock and battery."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var previewSummary: String {
        let values = [
            dockName(style.dockStyle),
            style.novaSearchBar ? BloomBoxL10n.t("Buscar") + " · " + dockPosition(style.barPosition) : "",
            style.mediaBar ? "MediaBloom · " + dockPosition(style.mediaPosition) : "",
            style.novaDrawer ? (t("Cajón en cuadrícula", "Grid drawer")) : (t("Biblioteca por grupos", "Grouped library")),
            style.novaTopBar ? (t("Barra superior personalizada", "Custom top bar")) : (t("Barra de iOS", "iOS top bar"))
        ]
        return values.filter { !$0.isEmpty }.joined(separator: ", ")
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
        // The outer glass and wallpaper meet the exact scaled page edges.
        // Simulate a 34-point home indicator inset, including on the preview.
        VStack(spacing: 0) {
            statusPreview.padding(.horizontal, 12).frame(height: 44).allowsHitTesting(false)
            if showingDrawer { drawerPreview.padding(.horizontal, 16).padding(.bottom, 22).allowsHitTesting(false) }
            else { homePreview }
        }
        .frame(width: 200, height: 44 + 744 * (200.0 / 390.0))
        .overlay(alignment: .bottom) {
            Capsule().fill(.white.opacity(0.8)).frame(width: 72, height: 3)
                .padding(.bottom, 6).allowsHitTesting(false)
        }
        .backgroundPreferenceValue(BloomBoxDockStripBounds.self) { bounds in
            BloomBoxDockBackdrop(wallpaper: BloomBoxHomeWallpaper(style: wallpaperStyle,
                motion: motion, image: wallpaper, fit: fit, dim: dim, paused: true),
                style: style, bounds: showingDrawer ? [] : bounds, scale: 200.0 / 390.0)
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(.medium)
        .allowsHitTesting(style.widgets.showsGreeting && !showingDrawer)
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
            let scale = min(frame.size.width / 390, frame.size.height / 744)
            BloomBoxHomeComposition(style: style, profile: profileID, height: 710,
                                    dockInsets: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0),
                                    largeIcons: largeIcons, preview: true, moveGreeting: { position in
                binding(\.widgets.greetingPosition).wrappedValue = position
            }, search: {}) { _ in
                VStack {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 22) {
                        ForEach(0..<8) { index in tile(index, size: largeIcons ? 76 : 64, label: !largeIcons) }
                    }.padding(.top, 20)
                    Spacer(minLength: 0)
                }
            } navigation: {
                let simple = style.navigationStyle == .simple
                HStack(spacing: simple ? 0 : 5) {
                    Image(systemName: simple ? "house" : "house.fill").frame(width: simple ? 44 : 32)
                    if !style.novaSearchBar { Image(systemName: "magnifyingglass").frame(width: simple ? 44 : 28) }
                    if !simple { Rectangle().fill(.white.opacity(0.22)).frame(width: 0.5, height: 12) }
                    ForEach(0..<2) { i in
                        Circle().fill(.white.opacity(i == 1 ? 1 : 0.35))
                            .frame(width: 6, height: 6).frame(width: simple ? 44 : 27)
                    }
                    Image(systemName: simple ? "square.grid.2x2" : "square.grid.2x2.fill")
                        .frame(width: simple ? 44 : 21)
                }.font(.footnote).padding(.horizontal, 8).frame(height: simple ? 44 : 40)
            } dock: {
                BloomBoxHomeDockSurface(style: style, large: largeIcons, width: 366) {
                    HStack(spacing: 0) {
                        ForEach(0..<4) { index in
                            tile(index + 8, size: largeIcons ? 76 : 64, label: false).frame(maxWidth: .infinity)
                        }
                    }
                }
            } shortcut: {
                Image(systemName: "star.fill").font(.title3).frame(width: 52, height: 44)
            }
            .frame(width: 390, height: 744)
            .scaleEffect(scale)
            .position(x: frame.size.width / 2, y: frame.size.height / 2)
        }
    }

    private var drawerPreview: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text(t("Buscar apps", "Search apps"))
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(10)
            .background(.white.opacity(0.12), in: Capsule())
            if style.novaDrawer {
                BloomBoxHomeDrawerGrid(style: style, scale: 0.55) {
                    ForEach(0..<15) { index in tile(index, size: 28, label: true) }
                }
            } else {
                BloomBoxHomeDrawerGrid(style: style, scale: 0.55) {
                    ForEach(0..<4) { group in
                        VStack(spacing: 6) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 2), spacing: 5) {
                                ForEach(0..<4) { index in tile(group * 4 + index, size: 26, label: false) }
                            }
                            .padding(8)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                            Text(group % 2 == 0 ? "Apps" : (t("Herramientas", "Tools")))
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

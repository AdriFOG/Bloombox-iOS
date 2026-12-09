// SPDX-License-Identifier: AGPL-3.0-only
// Nikaido XMB Studio: presentational SwiftUI only.
// Hardware and persistence always travel through NikaidoStudioBridge.
import SwiftUI

@MainActor
public struct NikaidoStudioView: View {
    @StateObject private var bridge: NikaidoStudioBridge
    @StateObject private var renderer = NikaidoSceneController()
    @State private var page: NikaidoStudioSection = .lights
    @State private var profile: NikaidoStudioProfile
    @State private var savedProfiles: [NikaidoSavedProfile]
    @State private var editingLeft = false
    @State private var applyToBoth = false
    @State private var showSaveAlert = false
    @State private var newProfileName = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(bridge: NikaidoStudioBridge) {
        _bridge = StateObject(wrappedValue: bridge)
        _profile = State(initialValue: bridge.initialProfile)
        _savedProfiles = State(initialValue: bridge.loadProfiles())
    }

    public var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width >= 690
            ZStack {
                PSPWaves(active: page, reducedMotion: reduceMotion)
                if landscape {
                    landscapeLayout(width: geometry.size.width)
                } else {
                    portraitLayout
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            bridge.start()
            renderer.apply(profile)
            renderer.focus(page, reducedMotion: reduceMotion)
        }
        .onDisappear { bridge.stop() }
        .onChange(of: profile) { _, value in
            if bridge.usesDemoStorage { value.save() }
            renderer.apply(value)
            bridge.apply(value)
        }
        .onChange(of: page) { _, value in
            renderer.focus(value, reducedMotion: reduceMotion)
        }
        .onChange(of: reduceMotion) { _, value in
            renderer.focus(page, reducedMotion: value)
        }
        .alert("Guardar perfil", isPresented: $showSaveAlert) {
            TextField("Nombre", text: $newProfileName)
            Button("Guardar") { storeCurrentProfile() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Guarda los colores, efectos RGB y la configuración de L2/R2.")
        }
    }

    private func landscapeLayout(width: CGFloat) -> some View {
        VStack(spacing: 8) {
            studioHeader
                .frame(height: 57)
            HStack(alignment: .top, spacing: 12) {
                navigationRail
                    .frame(width: max(133, min(185, width * 0.205)))
                VStack(spacing: 7) {
                    if page == .triggers { triggerEffectsStrip }
                    controllerStage
                        .frame(maxHeight: .infinity)
                    if page == .lights { pageIndicator }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if page != .triggers {
                    optionsRail
                        .frame(width: max(180, min(229, width * 0.267)))
                }
            }
            .frame(maxHeight: .infinity)
            bottomControls
                .frame(height: page == .triggers ? 82 : 89)
            if page == .triggers {
                HStack(spacing: 18) {
                    Label("Seleccionar", systemImage: "xmark.circle")
                    Label("Regresar", systemImage: "circle")
                    Label("Vista previa del control", systemImage: "triangle")
                    Spacer()
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.64))
                .frame(height: 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 5)
    }

    private var portraitLayout: some View {
        VStack(spacing: 8) {
            studioHeader.frame(height: 62)
            ScrollView(.vertical) {
                VStack(spacing: 12) {
                    compactNavigation
                    if page == .triggers { triggerEffectsStrip }
                    controllerStage
                        .frame(height: 286)
                    if page == .lights { pageIndicator }
                    if page != .triggers { optionsRail }
                    bottomControls
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 12)
        .padding(.top, 5)
    }

    private var studioHeader: some View {
        HStack(spacing: 9) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44)
            Rectangle()
                .fill(.white.opacity(0.53))
                .frame(width: 1, height: 37)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Nikaido")
                        .foregroundStyle(.white)
                    Text("Studio")
                        .foregroundStyle(LinearGradient(colors: [
                            NikaidoPalette.cyan, NikaidoPalette.blue,
                            NikaidoPalette.pink], startPoint: .leading, endPoint: .trailing))
                }
                .font(.system(size: 25, weight: .black, design: .rounded))
                .italic()
                .minimumScaleFactor(0.65)
                .lineLimit(1)
                Text("Personaliza tu DualSense")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            Spacer(minLength: 4)
            Button {
                if bridge.hasActivationButton { bridge.toggleActive() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gamecontroller")
                    Circle()
                        .fill(bridge.device.connected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(bridge.device.connected
                         ? (bridge.device.effectsActive ? "DualSense activo" : "DualSense conectado")
                         : "Sin DualSense")
                        .lineLimit(1)
                    Rectangle()
                        .fill(.white.opacity(0.34))
                        .frame(width: 1, height: 18)
                    Image(systemName: batterySymbol)
                        .foregroundStyle(bridge.device.connected ? .green : .white.opacity(0.62))
                    Text(bridge.device.connected ? bridge.device.battery : "—")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .nikaidoGlass(radius: 18)
            }
            .disabled(!bridge.hasActivationButton || !bridge.device.connected)
            .buttonStyle(.plain)
            .accessibilityIdentifier("nikaido.hardware.toggle")
        }
    }

    private var batterySymbol: String {
        if !bridge.device.connected { return "battery.0percent" }
        return "battery.100percent"
    }

    private var menuSections: [NikaidoStudioSection] {
        [.lights, .triggers, .vibration, .profiles, .advanced]
    }

    private var navigationRail: some View {
        ScrollView(.vertical) {
            VStack(spacing: 8) {
                ForEach(menuSections) { section in
                    menuButton(section, compact: false)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 3)
        }
        .scrollIndicators(.hidden)
    }

    private var compactNavigation: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(menuSections) { section in
                    menuButton(section, compact: true)
                        .frame(width: 104)
                }
            }
            .padding(4)
        }
        .scrollIndicators(.hidden)
    }

    private func menuButton(_ section: NikaidoStudioSection, compact: Bool) -> some View {
        let selected = page == section
        let tint = NikaidoPalette.accent(for: section)
        return Button {
            withAnimation(.easeInOut(duration: reduceMotion ? 0 : 0.32)) {
                page = section
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: section.symbol)
                    .font(.system(size: compact ? 17 : 19, weight: .semibold))
                    .frame(width: compact ? 22 : 29)
                    .foregroundStyle(selected ? tint : .white.opacity(0.78))
                Text(section.title)
                    .font(.system(size: compact ? 11 : 14, weight: selected ? .bold : .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !compact {
                    Spacer(minLength: 1)
                    if selected {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                    }
                }
            }
            .padding(.horizontal, compact ? 9 : 14)
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 47 : 49)
            .nikaidoGlass(tint: tint, selected: selected, radius: 15)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nikaido.section.\(section.rawValue)")
    }

    private var controllerStage: some View {
        GeometryReader { geo in
            ZStack {
                NikaidoModelView(renderer: renderer) { selected in
                    guard selected == .lights || selected == .triggers else { return }
                    withAnimation(.easeInOut(duration: 0.35)) { page = selected }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(true)
                if page == .triggers {
                    VStack {
                        HStack {
                            triggerGlow("L2")
                            Spacer(minLength: 20)
                            triggerGlow("R2")
                        }
                        .padding(.horizontal, max(9, geo.size.width * 0.10))
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
                VStack {
                    Spacer()
                    if page == .vibration || page == .advanced {
                        Text(page == .vibration
                             ? "Vibración: por integrar al motor"
                             : bridge.device.message)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.83))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.45), in: Capsule())
                    }
                }
            }
        }
        .accessibilityIdentifier("nikaido.stage.dualsense")
    }

    private func triggerGlow(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .black, design: .rounded))
            .foregroundStyle(NikaidoPalette.orange)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .nikaidoGlass(tint: NikaidoPalette.orange, selected: true, radius: 11)
            .shadow(color: NikaidoPalette.orange.opacity(0.45), radius: 11)
    }

    private var pageIndicator: some View {
        HStack(spacing: 7) {
            ForEach(0..<4) { index in
                Circle()
                    .fill(index == 0 ? NikaidoPalette.cyan : .white.opacity(0.35))
                    .frame(width: index == 0 ? 7 : 6, height: index == 0 ? 7 : 6)
            }
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var optionsRail: some View {
        switch page {
        case .lights:
            lightingOptions
        case .profiles:
            profilesOptions
        case .vibration:
            informationalPanel(title: "Vibración", systemName: "waveform",
                               body: "El motor actual mantiene luces y gatillos. No activaremos efectos de vibración hasta tener el puente físico probado.")
        case .advanced:
            advancedOptions
        case .home:
            informationalPanel(title: "Nikaido Studio", systemName: "gamecontroller",
                               body: "Selecciona Luces o Gatillos para personalizar tu DualSense.")
        case .triggers:
            EmptyView()
        }
    }

    private var lightingOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Efecto de luces", systemImage: "bolt.fill")
                .font(.system(size: 14, weight: .bold))
                .padding(.horizontal, 4)
            ScrollView(.vertical) {
                VStack(spacing: 7) {
                    ForEach(NikaidoLightEffect.allCases) { effect in
                        Button {
                            profile.lightStyle = effect
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: lightSymbol(effect))
                                    .font(.system(size: 14))
                                    .foregroundStyle(effect == .fire ? NikaidoPalette.orange
                                                     : NikaidoPalette.cyan)
                                    .frame(width: 24)
                                Text(effect.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                Spacer(minLength: 0)
                                if profile.lightStyle == effect {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(NikaidoPalette.cyan)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .nikaidoGlass(tint: NikaidoPalette.cyan,
                                          selected: profile.lightStyle == effect, radius: 12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nikaido.light.\(effect.rawValue)")
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
        }
        .padding(12)
        .nikaidoGlass(tint: NikaidoPalette.violet, radius: 20)
    }

    private func lightSymbol(_ effect: NikaidoLightEffect) -> String {
        switch effect {
        case .fixed: return "circle"
        case .breathe: return "waveform"
        case .rainbow: return "rainbow"
        case .pulse: return "bolt.fill"
        case .heartbeat: return "heart.fill"
        case .wave: return "water.waves"
        case .comet: return "sparkle"
        case .aurora: return "sparkles"
        case .fire: return "flame.fill"
        case .police: return "light.beacon.max.fill"
        case .sparkle: return "star.fill"
        case .sunset: return "sunset.fill"
        }
    }

    private var triggerEffectsStrip: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "gamecontroller")
                    .foregroundStyle(NikaidoPalette.orange)
                Text("Configuración de Gatillos")
                    .font(.system(size: 14, weight: .bold))
                Spacer(minLength: 4)
                Text("L2 / R2")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
            }
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(NikaidoTriggerEffect.allCases) { effect in
                        Button {
                            setTriggerEffect(effect)
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: triggerSymbol(effect))
                                    .font(.system(size: 18, weight: .semibold))
                                    .frame(height: 22)
                                Text(effect.title)
                                    .font(.system(size: 10, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .frame(width: 77, height: 49)
                            .nikaidoGlass(tint: NikaidoPalette.orange,
                                          selected: currentTriggerEffect == effect,
                                          radius: 10)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nikaido.trigger.\(effect.rawValue)")
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func triggerSymbol(_ effect: NikaidoTriggerEffect) -> String {
        switch effect {
        case .off: "nosign"
        case .soft: "feather.fill"
        case .heavy: "square.3.layers.3d"
        case .weapon: "scope"
        case .bow: "arrow.up.forward"
        case .vibration: "waveform"
        case .recoil: "bolt.fill"
        case .sniper: "scope"
        case .rapid: "bolt.horizontal.fill"
        case .ramp: "chart.line.uptrend.xyaxis"
        case .resistance: "hand.raised.fill"
        }
    }

    private var profilesOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Mis perfiles", systemImage: "square.stack.3d.up.fill")
                .font(.system(size: 14, weight: .bold))
            Button {
                showSaveAlert = true
            } label: {
                Label("Guardar configuración", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.vertical, 10)
            }
            .nikaidoGlass(tint: NikaidoPalette.cyan, selected: true, radius: 12)
            .buttonStyle(.plain)
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(savedProfiles) { item in
                        HStack(spacing: 5) {
                            Button {
                                profile = item.profile
                            } label: {
                                HStack {
                                    Image(systemName: "square.stack.fill")
                                    Text(item.name).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                            }
                            .buttonStyle(.plain)
                            Button(role: .destructive) {
                                savedProfiles.removeAll { $0.id == item.id }
                                bridge.saveProfiles(savedProfiles)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 30, height: 35)
                            }
                            .buttonStyle(.plain)
                        }
                        .font(.system(size: 11))
                        .nikaidoGlass(radius: 10)
                    }
                    if savedProfiles.isEmpty {
                        Text("Aún no tienes perfiles guardados.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.64))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(12)
        .nikaidoGlass(tint: NikaidoPalette.violet, radius: 20)
    }

    private func informationalPanel(title: String, systemName: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemName)
                .font(.system(size: 15, weight: .bold))
            Text(body)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .nikaidoGlass(tint: NikaidoPalette.blue, radius: 20)
    }

    private var advancedOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Diagnóstico", systemImage: "gearshape.fill")
                .font(.system(size: 15, weight: .bold))
            Text(bridge.device.message)
                .foregroundStyle(.white.opacity(0.75))
                .font(.system(size: 11))
            detail("Conexión", bridge.device.connected ? "Conectado" : "Sin control")
            detail("Batería", bridge.device.battery)
            detail("Luz", bridge.device.supportsLight ? "Disponible" : "No detectada")
            detail("Efectos", bridge.device.effectsActive ? "Activos" : "Inactivos")
            if bridge.hasActivationButton {
                Button {
                    bridge.toggleActive()
                } label: {
                    Text(bridge.device.effectsActive ? "Desactivar efectos" : "Activar efectos")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(10)
                }
                .buttonStyle(.plain)
                .nikaidoGlass(selected: bridge.device.effectsActive)
                .disabled(!bridge.device.connected)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .nikaidoGlass(radius: 18)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 0)
            Text(value).fontWeight(.semibold)
        }
        .font(.system(size: 11))
    }

    @ViewBuilder
    private var bottomControls: some View {
        switch page {
        case .triggers:
            triggerControlBar
        case .lights, .home:
            lightingControlBar
        case .profiles:
            profileControlBar
        case .vibration, .advanced:
            HStack {
                Text(bridge.device.message)
                    .font(.system(size: 12))
                Spacer()
                Button("Volver a luces") { page = .lights }
                    .font(.system(size: 12, weight: .bold))
            }
            .padding(18)
            .nikaidoGlass(radius: 20)
        }
    }

    private var lightingControlBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 11) {
                brightnessControl
                    .frame(maxWidth: 150)
                separator
                speedControl
                    .frame(maxWidth: 150)
                separator
                colorControl(isSecondary: false, compact: true)
                separator
                colorControl(isSecondary: true, compact: true)
                separator
                lightingActions
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 89)
            .nikaidoGlass(tint: NikaidoPalette.blue, radius: 19)
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    brightnessControl
                    speedControl
                }
                HStack(spacing: 16) {
                    colorControl(isSecondary: false, compact: true)
                    colorControl(isSecondary: true, compact: true)
                }
                lightingActions
            }
            .padding(12)
            .nikaidoGlass(radius: 19)
        }
    }

    private var brightnessControl: some View {
        percentSlider("Brillo", icon: "sun.max.fill", value: $profile.lightBrightness,
                      range: 0...1, tint: NikaidoPalette.cyan)
    }

    private var speedControl: some View {
        percentSlider("Velocidad", icon: "speedometer", value: $profile.lightSpeed,
                      range: 0.25...3, tint: NikaidoPalette.violet)
            .disabled(!profile.lightStyle.isAnimated)
    }

    private func colorControl(isSecondary: Bool, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isSecondary ? "Color secundario" : "Color primario")
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
            HStack(spacing: 5) {
                Circle()
                    .fill(isSecondary
                          ? Color(red: profile.secondaryRed, green: profile.secondaryGreen, blue: profile.secondaryBlue)
                          : Color(red: profile.red, green: profile.green, blue: profile.blue))
                    .frame(width: 13, height: 13)
                    .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                NikaidoColorSwatches(selection: isSecondary
                    ? Color(red: profile.secondaryRed, green: profile.secondaryGreen, blue: profile.secondaryBlue)
                    : Color(red: profile.red, green: profile.green, blue: profile.blue),
                    compact: compact) { r, g, b in
                    if isSecondary {
                        profile.secondaryRed = r
                        profile.secondaryGreen = g
                        profile.secondaryBlue = b
                    } else {
                        profile.red = r
                        profile.green = g
                        profile.blue = b
                    }
                }
            }
        }
        .frame(maxWidth: 160, alignment: .leading)
    }

    private var lightingActions: some View {
        HStack(spacing: 7) {
            Button {
                profile = NikaidoStudioProfile()
            } label: {
                Label("Restablecer", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 8)
                    .frame(height: 35)
            }
            .buttonStyle(.plain)
            .nikaidoGlass(radius: 12)
            Button {
                showSaveAlert = true
            } label: {
                Label("Guardar perfil", systemImage: "square.and.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 8)
                    .frame(height: 35)
            }
            .buttonStyle(.plain)
            .nikaidoGlass(tint: NikaidoPalette.cyan, selected: true, radius: 12)
        }
    }

    private var triggerControlBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                percentSlider("Fuerza", icon: "bolt.fill", value: triggerStrength,
                              range: 0...1, tint: NikaidoPalette.orange)
                    .frame(maxWidth: 168)
                separator
                percentSlider("Inicio", icon: "play.circle", value: triggerStart,
                              range: 0.05...0.65, tint: NikaidoPalette.cyan)
                    .frame(maxWidth: 168)
                separator
                triggerSides
                separator
                bothControl
            }
            .padding(.horizontal, 15)
            .frame(maxWidth: .infinity)
            .frame(height: 82)
            .nikaidoGlass(tint: NikaidoPalette.blue, radius: 19)
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    percentSlider("Fuerza", icon: "bolt.fill", value: triggerStrength,
                                  range: 0...1, tint: NikaidoPalette.orange)
                    percentSlider("Inicio", icon: "play.circle", value: triggerStart,
                                  range: 0.05...0.65, tint: NikaidoPalette.cyan)
                }
                HStack {
                    triggerSides
                    Spacer()
                    bothControl
                }
            }
            .padding(13)
            .nikaidoGlass(radius: 19)
        }
    }

    private var triggerSides: some View {
        HStack(spacing: 6) {
            ForEach([true, false], id: \.self) { left in
                Button {
                    editingLeft = left
                } label: {
                    Text(left ? "L2" : "R2")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 38, height: 32)
                        .nikaidoGlass(tint: NikaidoPalette.cyan,
                                      selected: editingLeft == left, radius: 10)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(left ? "nikaido.side.L2" : "nikaido.side.R2")
            }
        }
    }

    private var bothControl: some View {
        Toggle("Ambos", isOn: $applyToBoth)
            .toggleStyle(.switch)
            .tint(NikaidoPalette.cyan)
            .font(.system(size: 11, weight: .semibold))
            .fixedSize(horizontal: true, vertical: false)
            .onChange(of: applyToBoth) { _, enabled in
                if enabled {
                    // Mirror the selected trigger now; then maintain sync on changes.
                    if editingLeft {
                        profile.rightTriggerStyle = profile.leftTriggerStyle
                        profile.rightStrength = profile.leftStrength
                        profile.rightStart = profile.leftStart
                    } else {
                        profile.leftTriggerStyle = profile.rightTriggerStyle
                        profile.leftStrength = profile.rightStrength
                        profile.leftStart = profile.rightStart
                    }
                }
            }
            .accessibilityIdentifier("nikaido.trigger.both")
    }

    private var currentTriggerEffect: NikaidoTriggerEffect {
        editingLeft ? profile.leftTriggerStyle : profile.rightTriggerStyle
    }

    private func setTriggerEffect(_ effect: NikaidoTriggerEffect) {
        if editingLeft || applyToBoth { profile.leftTriggerStyle = effect }
        if !editingLeft || applyToBoth { profile.rightTriggerStyle = effect }
    }

    private var triggerStrength: Binding<Double> {
        Binding(get: { editingLeft ? profile.leftStrength : profile.rightStrength },
                set: { amount in
            if editingLeft || applyToBoth { profile.leftStrength = amount }
            if !editingLeft || applyToBoth { profile.rightStrength = amount }
        })
    }

    private var triggerStart: Binding<Double> {
        Binding(get: { editingLeft ? profile.leftStart : profile.rightStart },
                set: { amount in
            if editingLeft || applyToBoth { profile.leftStart = amount }
            if !editingLeft || applyToBoth { profile.rightStart = amount }
        })
    }

    private func percentSlider(_ title: String, icon: String, value: Binding<Double>,
                               range: ClosedRange<Double>, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 1)
                Text("\(Int((value.wrappedValue / range.upperBound) * 100)) %")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(tint)
            }
            Slider(value: value, in: range)
                .tint(tint)
        }
    }

    private var profileControlBar: some View {
        HStack(spacing: 12) {
            Label("\(savedProfiles.count) perfiles guardados", systemImage: "square.stack.fill")
            Spacer(minLength: 4)
            Button("Restablecer") { profile = NikaidoStudioProfile() }
            Button("Guardar perfil") { showSaveAlert = true }
                .fontWeight(.bold)
                .foregroundStyle(NikaidoPalette.cyan)
        }
        .font(.system(size: 12))
        .padding(18)
        .nikaidoGlass(tint: NikaidoPalette.violet, radius: 19)
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.24)).frame(width: 1, height: 43)
    }

    private func storeCurrentProfile() {
        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "Perfil \(savedProfiles.count + 1)" : String(trimmed.prefix(40))
        savedProfiles.insert(NikaidoSavedProfile(name: title, profile: profile), at: 0)
        savedProfiles = Array(savedProfiles.prefix(20))
        bridge.saveProfiles(savedProfiles)
        newProfileName = ""
    }
}

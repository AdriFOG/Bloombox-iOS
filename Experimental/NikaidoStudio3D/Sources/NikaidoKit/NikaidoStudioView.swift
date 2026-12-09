// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI

private struct PSPWaves: View {
    let active: NikaidoStudioSection

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.035, green: 0.070, blue: 0.18),
                        Color(red: 0.035, green: 0.11, blue: 0.29),
                        Color(red: 0.016, green: 0.025, blue: 0.08)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [accent.opacity(0.25), .clear],
                    center: .init(x: 0.70, y: 0.60),
                    startRadius: 25, endRadius: max(geo.size.width, geo.size.height) * 0.9
                )
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                    Canvas { context, size in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        for index in 0..<4 {
                            var path = Path()
                            let shift = Double(index) * 0.57
                            let base = size.height * (0.53 + CGFloat(index) * 0.09)
                            for x in stride(from: CGFloat.zero, through: size.width, by: CGFloat(9)) {
                                let ratio = Double(x / max(size.width, 1))
                                let y = base
                                    + CGFloat(sin(ratio * 7.8 - t * 0.22 + shift) * 23.0)
                                    + CGFloat(sin(ratio * 3.4 + t * 0.13 + shift) * 17.0)
                                if x == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                else { path.addLine(to: CGPoint(x: x, y: y)) }
                            }
                            context.stroke(path,
                                           with: .color(accent.opacity(0.19 - Double(index) * 0.035)),
                                           style: StrokeStyle(lineWidth: CGFloat(15 - index * 3),
                                                              lineCap: .round))
                        }
                    }
                    .blur(radius: 8)
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
    }

    private var accent: Color {
        switch active {
        case .home: .cyan
        case .lights: .purple
        case .triggers: .orange
        case .profiles: .blue
        }
    }
}

@MainActor
public struct NikaidoStudioView: View {
    @StateObject private var renderer = NikaidoSceneController()
    @StateObject private var bridge: NikaidoStudioBridge
    @State private var savedProfiles: [NikaidoSavedProfile]
    @State private var newProfileName = ""
    @State private var page: NikaidoStudioSection = .home
    @State private var profile: NikaidoStudioProfile
    @State private var editingLeft = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // BloomBox passes its own bridge here; the UI doesn't know which engine
    // is underneath. The default initializer keeps our standalone demo.
    public init(bridge: NikaidoStudioBridge) {
        _bridge = StateObject(wrappedValue: bridge)
        _profile = State(initialValue: bridge.initialProfile)
        _savedProfiles = State(initialValue: bridge.loadProfiles())
    }

    public init() {
        self.init(bridge: .demo())
    }

    public var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width >= 690
            ZStack {
                PSPWaves(active: page)
                VStack(spacing: landscape ? 8 : 10) {
                    header
                    if landscape {
                        HStack(spacing: 11) {
                            navigationRail
                                .frame(width: 122)
                            controllerStage
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            options
                                .frame(width: min(244, geometry.size.width * 0.31))
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(spacing: 12) {
                                compactNavigation
                                controllerStage
                                    .frame(height: min(275, geometry.size.height * 0.38))
                                options
                            }
                            .padding(.bottom, 16)
                        }
                        .scrollIndicators(.hidden)
                    }
                    footer
                }
                .padding(.horizontal, landscape ? 11 : 17)
                .padding(.vertical, landscape ? 6 : 12)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            bridge.start()
            renderer.apply(profile)
            renderer.focus(page, reducedMotion: reduceMotion)
        }
        .onDisappear {
            bridge.stop()
        }
        .onChange(of: page) { _, value in
            renderer.focus(value, reducedMotion: reduceMotion)
        }
        .onChange(of: profile) { _, value in
            if bridge.usesDemoStorage { value.save() }
            renderer.apply(value)
            bridge.apply(value)
        }
        .onChange(of: reduceMotion) { _, value in
            renderer.focus(page, reducedMotion: value)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.cyan)
                .frame(width: 34, height: 34)
                .background(.cyan.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 2) {
                Text("NIKAIDO STUDIO")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .tracking(1.5)
                Text("XMB LAB  ·  LOW POLY")
                    .font(.system(size: 9, weight: .medium))
                    .tracking(1.3)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 2)
            Button {
                bridge.toggleActive()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(bridge.device.effectsActive && bridge.device.connected ? .green : .orange)
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bridge.hasActivationButton
                             ? (bridge.device.effectsActive ? "Desactivar" : (bridge.device.connected ? "Activar" : "Sin control"))
                             : (bridge.device.connected ? "Conectado" : "Sin control"))
                            .font(.system(size: 11, weight: .semibold))
                        if bridge.device.connected {
                            Text("DualSense · \(bridge.device.battery)")
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.67))
                        }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(bridge.device.effectsActive && bridge.device.connected
                            ? Color.green.opacity(0.15) : Color.white.opacity(0.095),
                            in: Capsule())
            }
            .disabled(!bridge.hasActivationButton || !bridge.device.connected)
            .buttonStyle(.plain)
            .accessibilityIdentifier("nikaido.hardware.toggle")
        }
        .accessibilityElement(children: .combine)
    }

    private var navigationRail: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("CATEGORÍAS")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(.white.opacity(0.44))
                .padding(.leading, 8)
                .padding(.bottom, 4)
            ForEach(NikaidoStudioSection.allCases) { section in
                categoryButton(section, compact: false)
            }
            Spacer(minLength: 0)
            Text("PSP / PS1\nConcepto v0.1")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.36))
                .padding(.leading, 7)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 17)
    }

    private var compactNavigation: some View {
        HStack(spacing: 6) {
            ForEach(NikaidoStudioSection.allCases) { section in
                categoryButton(section, compact: true)
            }
        }
    }

    private func categoryButton(_ section: NikaidoStudioSection, compact: Bool) -> some View {
        Button {
            page = section
        } label: {
            Group {
                if compact {
                    VStack(spacing: 5) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 18, weight: .medium))
                        Text(section.title).font(.system(size: 11, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 61)
                } else {
                    HStack(spacing: 9) {
                        Image(systemName: section.symbol).frame(width: 22)
                        Text(section.title)
                            .font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 45)
                }
            }
            .foregroundStyle(page == section ? .white : .white.opacity(0.63))
            .background(page == section ? Color.cyan.opacity(0.20) : Color.white.opacity(0.065),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .strokeBorder(page == section ? Color.cyan.opacity(0.55) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nikaido.section.\(section.rawValue)")
    }

    private var controllerStage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(.white.opacity(0.025))
                .overlay(RoundedRectangle(cornerRadius: 23)
                    .strokeBorder(.white.opacity(0.07), lineWidth: 1))
            NikaidoModelView(renderer: renderer) { selected in
                page = selected
            }
            .padding(.horizontal, 2)
            VStack {
                HStack {
                    Label("DUALSENSE · PS1", systemImage: "cube.transparent")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.66))
                    Spacer()
                    Image(systemName: "rotate.3d")
                        .foregroundStyle(.white.opacity(0.4))
                }
                Spacer()
                Text(stageTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.77))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.29), in: Capsule())
            }
            .padding(12)
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .accessibilityIdentifier("nikaido.stage.dualsense")
    }

    private var stageTitle: String {
        switch page {
        case .home: "Toca las luces o gatillos"
        case .lights: "Enfoque suave · Barra LED"
        case .triggers: "Enfoque superior · L2 / R2"
        case .profiles: "Vista completa"
        }
    }

    private var options: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Image(systemName: page.symbol)
                        .foregroundStyle(page == .triggers ? .orange : .cyan)
                    Text(page.title.uppercased())
                        .font(.system(size: 12, weight: .heavy))
                        .tracking(1.3)
                    Spacer()
                }
                .padding(.bottom, 3)
                switch page {
                case .home: homePanel
                case .lights: lightsPanel
                case .triggers: triggersPanel
                case .profiles: profilesPanel
                }
            }
            .padding(14)
        }
        .scrollIndicators(.hidden)
        .background(.ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21)
            .strokeBorder(.white.opacity(0.13), lineWidth: 1))
    }

    private var homePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(bridge.device.message, systemImage: bridge.device.effectsActive && bridge.device.connected
                  ? "checkmark.circle.fill" : "gamecontroller")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(bridge.device.effectsActive && bridge.device.connected ? .green : .orange)
                .fixedSize(horizontal: false, vertical: true)
            Text("TU CONTROL, TU ESTILO")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("El DualSense blanco de la era PS1. Selecciona una categoría para acercar la cámara sin cortes.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            infoTile("Luces", detail: profile.lightStyle.title, icon: "lightspectrum.horizontal",
                     tint: .cyan) { page = .lights }
            infoTile("L2 / R2", detail: "Resistencia", icon: "hand.point.up.left.fill",
                     tint: .orange) { page = .triggers }
            infoTile("Perfiles", detail: "Guardado en la demo", icon: "square.stack.3d.up.fill",
                     tint: .purple) { page = .profiles }
        }
    }

    private func infoTile(_ title: String, detail: String, icon: String,
                          tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.60))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(11)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private var lightsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(bridge.hasActivationButton
                 ? (bridge.device.effectsActive && bridge.device.connected
                    ? "CONTROL REAL: LUCES ACTIVAS" : "Pulsa Activar arriba para enviar luces")
                 : "LUCES CONTROLADAS POR BLOOMBOX")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(bridge.device.effectsActive && bridge.device.connected ? .green : .orange)
                .fixedSize(horizontal: false, vertical: true)
            Text("EFECTOS RGB")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.55))
            ForEach(NikaidoLightEffect.allCases) { effect in
                Button {
                    profile.lightStyle = effect
                } label: {
                    HStack(spacing: 9) {
                        Circle()
                            .fill(effect == .rainbow ? .purple : .cyan)
                            .frame(width: 9, height: 9)
                        Text(effect.title).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if profile.lightStyle == effect {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.cyan)
                        }
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 38)
                    .background(profile.lightStyle == effect
                                ? Color.cyan.opacity(0.18) : Color.white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
            }
            parameterSlider("Brillo", value: $profile.lightBrightness,
                            range: 0...1, suffix: "\(Int(profile.lightBrightness * 100))%")
            parameterSlider("Velocidad", value: $profile.lightSpeed,
                            range: 0.25...3, suffix: String(format: "%.1fx", profile.lightSpeed))
                .disabled(!profile.lightStyle.isAnimated)
            ColorPicker("Color principal", selection: primaryColor, supportsOpacity: false)
                .font(.system(size: 12, weight: .semibold))
            ColorPicker("Color secundario", selection: secondaryColor, supportsOpacity: false)
                .font(.system(size: 12, weight: .semibold))
        }
    }

    private var triggersPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                triggerSideButton("L2", isLeft: true)
                triggerSideButton("R2", isLeft: false)
            }
            Text("SENSACIONES")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.55))
            ForEach(NikaidoTriggerEffect.allCases) { effect in
                Button {
                    if editingLeft { profile.leftTriggerStyle = effect }
                    else { profile.rightTriggerStyle = effect }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "bolt.horizontal.circle")
                            .foregroundStyle(.orange.opacity(0.8))
                        Text(effect.title).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if selectedTriggerEffect == effect {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 38)
                    .background(selectedTriggerEffect == effect
                                ? Color.orange.opacity(0.20) : Color.white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
            }
            parameterSlider("Resistencia", value: selectedTriggerStrength,
                            range: 0...1, suffix: "\(Int(selectedStrengthValue * 100))%")
            parameterSlider("Inicio", value: selectedTriggerStart,
                            range: 0.05...0.65, suffix: "\(Int(selectedStartValue * 100))%")
            Text(bridge.hasActivationButton
                 ? (bridge.device.effectsActive && bridge.device.connected
                    ? "L2 y R2 se aplican al control conectado."
                    : "Pulsa Activar arriba para probar L2/R2 en el control.")
                 : "L2 y R2 se aplican mediante el motor de BloomBox.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func triggerSideButton(_ title: String, isLeft: Bool) -> some View {
        Button {
            editingLeft = isLeft
        } label: {
            Text(title)
                .font(.system(size: 16, weight: .black, design: .rounded))
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(editingLeft == isLeft ? Color.orange.opacity(0.28) : .white.opacity(0.075),
                            in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(editingLeft == isLeft ? Color.orange.opacity(0.65) : .clear))
        }
        .buttonStyle(.plain)
    }

    private var profilesPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("ESTILOS RÁPIDOS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
            infoTile("Retro clásico", detail: "Azul frío y resistencia ligera",
                     icon: "square.grid.2x2.fill", tint: .cyan) {
                profile = NikaidoStudioProfile()
                profile.lightStyle = .fixed
            }
            infoTile("Neón", detail: "Arcoíris y gatillos táctiles",
                     icon: "sparkles", tint: .purple) {
                profile = NikaidoStudioProfile()
                profile.lightStyle = .rainbow
            }
            infoTile("Acción", detail: "Fuego y gatillos intensos",
                     icon: "flame.fill", tint: .orange) {
                profile = NikaidoStudioProfile()
                profile.lightStyle = .fire
                profile.leftTriggerStyle = .heavy
                profile.rightTriggerStyle = .weapon
                profile.leftStrength = 0.75
                profile.rightStrength = 0.75
            }
            Divider().overlay(.white.opacity(0.12))
            Text("MIS PERFILES")
                .font(.system(size: 12, weight: .heavy))
            HStack(spacing: 7) {
                TextField("Nombre del perfil", text: $newProfileName)
                    .font(.system(size: 12))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 9)
                    .frame(height: 38)
                    .background(.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("nikaido.profile.name")
                Button {
                    let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let title = trimmed.isEmpty ? "Perfil \(savedProfiles.count + 1)" : String(trimmed.prefix(40))
                    savedProfiles.insert(NikaidoSavedProfile(name: title, profile: profile), at: 0)
                    savedProfiles = Array(savedProfiles.prefix(20))
                    bridge.saveProfiles(savedProfiles)
                    newProfileName = ""
                } label: {
                    Image(systemName: "square.and.arrow.down.fill")
                        .font(.system(size: 15))
                        .frame(width: 40, height: 38)
                        .background(.cyan.opacity(0.20), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nikaido.profile.save")
            }
            ForEach(savedProfiles) { stored in
                HStack(spacing: 8) {
                    Button {
                        profile = stored.profile
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "square.stack.fill")
                                .foregroundStyle(.cyan)
                            Text(stored.name)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.down.to.line.compact")
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .padding(10)
                        .background(.white.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    Button(role: .destructive) {
                        savedProfiles.removeAll { $0.id == stored.id }
                        bridge.saveProfiles(savedProfiles)
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 30, height: 38)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(bridge.usesDemoStorage
                 ? "Los perfiles se guardan en esta demo. BloomBox permanece intacto."
                 : "Los perfiles se guardan mediante BloomBox.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func parameterSlider(_ label: String, value: Binding<Double>,
                                 range: ClosedRange<Double>, suffix: String) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(label).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(suffix).font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
            Slider(value: value, in: range).tint(page == .triggers ? .orange : .cyan)
        }
        .padding(.top, 6)
    }

    private var selectedTriggerEffect: NikaidoTriggerEffect {
        editingLeft ? profile.leftTriggerStyle : profile.rightTriggerStyle
    }
    private var selectedStrengthValue: Double {
        editingLeft ? profile.leftStrength : profile.rightStrength
    }
    private var selectedStartValue: Double {
        editingLeft ? profile.leftStart : profile.rightStart
    }
    private var selectedTriggerStrength: Binding<Double> {
        Binding(get: { selectedStrengthValue }, set: {
            if editingLeft { profile.leftStrength = $0 } else { profile.rightStrength = $0 }
        })
    }
    private var selectedTriggerStart: Binding<Double> {
        Binding(get: { selectedStartValue }, set: {
            if editingLeft { profile.leftStart = $0 } else { profile.rightStart = $0 }
        })
    }

    private var primaryColor: Binding<Color> {
        Binding(get: { Color(red: profile.red, green: profile.green, blue: profile.blue) },
                set: { chosen in
            let ui = UIColor(chosen)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
                profile.red = Double(r); profile.green = Double(g); profile.blue = Double(b)
            }
        })
    }
    private var secondaryColor: Binding<Color> {
        Binding(get: { Color(red: profile.secondaryRed, green: profile.secondaryGreen, blue: profile.secondaryBlue) },
                set: { chosen in
            let ui = UIColor(chosen)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
                profile.secondaryRed = Double(r)
                profile.secondaryGreen = Double(g)
                profile.secondaryBlue = Double(b)
            }
        })
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 10))
                .foregroundStyle(.green)
            Text(bridge.hasActivationButton
                 ? (bridge.device.effectsActive && bridge.device.connected
                    ? "DualSense activo · Ajustes enviados al mando real"
                    : "Modo seguro · Sin efectos físicos hasta activar")
                 : "Interfaz compartida · Motor original de BloomBox")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text("v0.2")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
        }
    }
}

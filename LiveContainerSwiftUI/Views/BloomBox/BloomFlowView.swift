import SwiftUI
import Foundation

struct BloomFlowSettingsState: DynamicProperty {
    @AppStorage("BloomBox.Minimal.BloomFlow.Enabled", store: LiveContainerPreferencesAdapter.defaults)
    var enabled = BloomFlowPreferences.enabledDefault
    @AppStorage("BloomBox.Minimal.BloomFlow.Theme", store: LiveContainerPreferencesAdapter.defaults)
    var theme = BloomFlowPreferences.themeDefault.rawValue
    @AppStorage("BloomBox.Minimal.BloomFlow.Intensity", store: LiveContainerPreferencesAdapter.defaults)
    var intensity = BloomFlowPreferences.intensityDefault
    @AppStorage("BloomBox.Minimal.BloomFlow.Speed", store: LiveContainerPreferencesAdapter.defaults)
    var speed = BloomFlowPreferences.speedDefault

    var value: BloomFlowPreferences {
        BloomFlowPreferences(enabled: enabled, theme: BloomFlowTheme(rawValue: theme) ?? .aurora,
                             intensity: BloomFlowMath.unit(intensity), speed: BloomFlowMath.unit(speed))
    }
}

struct BloomFlowMinimalBackground: View {
    let drawer: MinimalDrawerMotionState
    @Environment(\.minimalInstallVisible) private var installing
    @Environment(\.minimalLauncherCovered) private var covered
    private var settings = BloomFlowSettingsState()
    let homeVisible: Bool

    init(drawer: MinimalDrawerMotionState, homeVisible: Bool) {
        self.drawer = drawer
        self.homeVisible = homeVisible
    }

    var body: some View {
        let prefs = settings.value
        return BloomFlowView(theme: prefs.homeTheme, intensity: prefs.intensity, speed: prefs.speed,
                             visible: homeVisible && !installing, drawer: drawer, suspended: covered)
            .opacity(homeVisible ? 1 : 0)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A dormant timeline does not tick when this layer is hidden, paused for
/// accessibility or energy, showing Original, or set to zero speed/intensity.
struct BloomFlowView: View {
    let theme: BloomFlowTheme
    let intensity: Double
    let speed: Double
    let visible: Bool
    var drawer: MinimalDrawerMotionState? = nil
    var suspended = false

    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var clock = BloomFlowClock()

    private var currentRate: Double {
        BloomFlowMath.targetRate(theme: theme, speed: speed, intensity: intensity,
                                 visible: visible && !suspended, sceneActive: scene == .active,
                                 reduceMotion: reduceMotion, lowPower: lowPower)
    }

    var body: some View {
        GeometryReader { geometry in
            if visible {
                let artwork = TimelineView(.animation(minimumInterval: 1 / BloomFlowMath.framesPerSecond, paused: currentRate == 0)) { _ in
                    let elapsed = clock.phase(at: ProcessInfo.processInfo.systemUptime)
                    ZStack {
                        if let palette = theme.palette, intensity > 0 {
                            BloomFlowRaster(palette: palette, size: geometry.size, phase: elapsed,
                                            intensity: BloomFlowMath.unit(intensity), dark: scheme == .dark)
                                .id(theme)
                                .transition(.opacity)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .animation(visible && !reduceMotion && !lowPower ? .easeInOut(duration: 0.44) : nil, value: theme)
                }
                // Parallax uses the drawer's existing drag and spring transaction;
                // it only moves the composited layer, never its artwork or controls.
                .scaleEffect(!reduceMotion && !lowPower ? 1.045 : 1)
                Group {
                    if let drawer, currentRate > 0 {
                        artwork.modifier(BloomFlowParallax(drawer: drawer, size: geometry.size))
                    } else {
                        artwork
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
        }
        .onAppear {
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            clock.setRate(currentRate, at: ProcessInfo.processInfo.systemUptime)
        }
        .onChange(of: currentRate) { next in
            clock.setRate(next, at: ProcessInfo.processInfo.systemUptime)
        }
        .onDisappear {
            clock.setRate(0, at: ProcessInfo.processInfo.systemUptime)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

/// Drag samples only invalidate this transform, not the timeline or its Canvas.
private struct BloomFlowParallax: ViewModifier {
    @ObservedObject var drawer: MinimalDrawerMotionState
    let size: CGSize

    func body(content: Content) -> some View {
        let shift = CGFloat(BloomFlowMath.unit(Double(drawer.progress)))
        content.offset(x: shift * min(5, size.width * 0.014),
                       y: shift * min(10, size.height * 0.015))
    }
}

private struct BloomFlowRaster: View {
    let palette: BloomFlowPalette
    let size: CGSize
    let phase: TimeInterval
    let intensity: Double
    let dark: Bool

    var body: some View {
        let raster = BloomFlowMath.raster(for: size)
        if raster.width > 0 && raster.height > 0 {
            // Draw directly at the reduced layout size. Avoid a second offscreen
            // drawing group around the time-dependent Canvas.
            Canvas(opaque: true, colorMode: .linear, rendersAsynchronously: false) { context, surface in
                render(context, size: surface)
            }
            .frame(width: raster.width, height: raster.height)
            .scaleEffect(x: size.width / raster.width, y: size.height / raster.height)
            .frame(width: size.width, height: size.height)
        }
    }

    private func render(_ context: GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let paper = FlowRGB(dark ? 0x0B0B0D : 0xF2F2F4)
        let base = paper.blended(with: FlowRGB(palette.shadow), amount: intensity * (dark ? 0.52 : 0.13))
        let baseGradient = Gradient(colors: [base.color, paper.color])
        context.fill(Path(rect), with: .linearGradient(baseGradient, startPoint: .zero,
                                                        endPoint: CGPoint(x: size.width / 2, y: size.height)))

        for index in palette.lights.indices {
            let light = BloomFlowMath.light(index, phase: phase)
            let primary = FlowRGB(palette.lights[index])
            let neighbor = FlowRGB(palette.lights[(index + 1) % palette.lights.count])
            let mixed = primary.blended(with: neighbor, amount: light.blend)
            let tint = paper.blended(with: mixed, amount: dark ? 0.58 : 0.49)
            let alpha = intensity * light.strength * (dark ? 0.65 : 0.67)
            let edge = Gradient(stops: [
                .init(color: tint.color.opacity(alpha), location: 0),
                .init(color: tint.color.opacity(alpha * 0.66), location: 0.33),
                .init(color: tint.color.opacity(alpha * 0.21), location: 0.72),
                .init(color: tint.color.opacity(0), location: 1)
            ])
            var layer = context
            layer.translateBy(x: CGFloat(light.x) * size.width, y: CGFloat(light.y) * size.height)
            layer.rotate(by: .radians(light.angle))
            let wide = max(1, CGFloat(light.width) * size.width)
            let high = max(1, CGFloat(light.height) * size.height)
            layer.scaleBy(x: wide, y: high)
            let disc = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
            layer.fill(disc, with: .radialGradient(edge, center: .zero, startRadius: 0, endRadius: 1))
        }
    }
}

private struct FlowRGB {
    let r: Double
    let g: Double
    let b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 255) / 255
        g = Double((hex >> 8) & 255) / 255
        b = Double(hex & 255) / 255
    }

    private init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func blended(with other: Self, amount: Double) -> Self {
        Self(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
}

struct BloomFlowSettingsView: View {
    @Environment(\.colorScheme) private var scheme
    private var settings = BloomFlowSettingsState()
    private var english: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        let prefs = settings.value
        BloomSettingsForm {
            Section {
                Toggle(english ? "Enable BloomFlow" : "Activar BloomFlow",
                       isOn: Binding(get: { settings.enabled }, set: { settings.enabled = $0 }))
                    .accessibilityIdentifier("bloombox.bloomflow.enabled")
                Picker(english ? "Background" : "Fondo",
                       selection: Binding(get: { prefs.theme.rawValue }, set: { settings.theme = $0 })) {
                    ForEach(BloomFlowTheme.allCases) { theme in
                        Text(theme.title(english: english)).tag(theme.rawValue)
                    }
                }
                .accessibilityIdentifier("bloombox.bloomflow.theme")
            } footer: {
                Text(english ? "Only changes Minimal’s home screen." : "Solo cambia el fondo de Inicio en Minimal.")
            }
            Section {
                preview(prefs)
            } header: {
                Text(english ? "Preview" : "Vista previa")
            }
            Section {
                adjustment(english ? "Intensity" : "Intensidad",
                           value: Binding(get: { settings.intensity }, set: { settings.intensity = $0 }))
                    .accessibilityIdentifier("bloombox.bloomflow.intensity")
                adjustment(english ? "Speed" : "Velocidad",
                           value: Binding(get: { settings.speed }, set: { settings.speed = $0 }))
                    .accessibilityIdentifier("bloombox.bloomflow.speed")
            } footer: {
                Text(english ? "0% speed keeps the background still. Motion also pauses in Low Power Mode or with Reduce Motion."
                             : "Al 0 % el fondo queda fijo. También se pausa con Ahorrar batería o Reducir movimiento.")
            }
            .disabled(prefs.theme == .original)
        }
        .navigationTitle("BloomFlow")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func preview(_ prefs: BloomFlowPreferences) -> some View {
        let dark = scheme == .dark
        let panel = FlowRGB(dark ? 0x1D1D20 : 0xE3E3E7).color
        let background = FlowRGB(dark ? 0x0B0B0D : 0xF2F2F4).color
        let surface = FlowRGB(dark ? 0x1C1C1F : 0xFFFFFF).color
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [panel, background, background, surface], startPoint: .top, endPoint: .bottom)
            BloomFlowView(theme: prefs.intensity > 0 ? prefs.theme : .original,
                          intensity: prefs.intensity, speed: prefs.speed, visible: true)
                .allowsHitTesting(false)
            Label(prefs.theme.title(english: english), systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .padding(12)
        }
        .frame(height: 176)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((english ? "Preview: " : "Vista previa: ") + prefs.theme.title(english: english))
    }

    private func adjustment(_ title: String, value: Binding<Double>) -> some View {
        let amount = Binding(get: { BloomFlowMath.unit(value.wrappedValue) },
                             set: { value.wrappedValue = BloomFlowMath.unit($0) })
        let percent = Int((amount.wrappedValue * 100).rounded())
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(percent.formatted() + " %")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: amount, in: 0...1, step: 0.01) { Text(title) }
                .accessibilityValue(percent.formatted() + " %")
        }
    }
}

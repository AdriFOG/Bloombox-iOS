import SwiftUI
import UIKit

extension Color {
    static var bbBackground: Color { bbRGB(0x120D1C) }
    static var bbBackgroundGlow: Color { bbRGB(0x2A1A4A) }
    static var bbSurface: Color { bbRGB(0x241A3A) }
    static var bbRowSurface: Color { bbRGB(0x1E1730) }
    static var bbChipSurface: Color { bbRGB(0x3F2D58) }
    static var bbAccent: Color { bbRGB(0xC084FC) }
    static var bbOnAccent: Color { bbRGB(0x1A0F2B) }
    static var bbPrimaryText: Color { bbRGB(0xF4EEFC) }
    static var bbSecondaryText: Color { bbRGB(0xB9AED0) }
    static var bbPreviewLabel: Color { bbRGB(0xCFC4E6) }

    fileprivate static func bbRGB(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
              green: Double((rgb >> 8) & 255) / 255,
              blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

enum BloomBoxAppearance: String, Identifiable {
    case ios, minimal, gamebox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ios: return "iOS Home"
        case .minimal: return "Minimal"
        case .gamebox: return "GameBox"
        }
    }

    var icon: String {
        switch self {
        case .ios: return "square.grid.3x3.fill"
        case .minimal: return "rectangle.grid.1x2"
        case .gamebox: return "gamecontroller.fill"
        }
    }

    func detail(english: Bool) -> String {
        switch self {
        case .ios: return english ? "Home screen, apps and widgets." : "Escritorio, apps y widgets."
        case .minimal: return BloomBoxL10n.pick("Escritorio compacto con tus apps, noticias y recomendaciones.", "Compact home screen with apps, news and recommendations.", useEnglish: english)
        case .gamebox: return english ? "Console interface with cover art and glass."
            : "Interfaz de consola con carátulas y cristal."
        }
    }

    func chips(english: Bool) -> [String] {
        switch self {
        case .ios: return ["Apps", "Widgets", "Dock"]
        case .minimal: return english ? ["Apps", "News", "Recommendations"] : ["Apps", "Noticias", "Recomendaciones"]
        case .gamebox: return english ? ["Games", "Cover art", "Controller"] : ["Juegos", "Carátulas", "Mando"]
        }
    }
}

struct BloomBoxInterfaceView<ContextSettings: View, MoreSettings: View>: View {
    let selection: String
    @Binding var autoGameBox: Bool
    let english: Bool
    let onSelect: (String) -> Void
    let onDone: () -> Void
    @ViewBuilder let context: () -> ContextSettings
    @ViewBuilder let more: () -> MoreSettings

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var entered = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34.0
    @ScaledMetric(relativeTo: .title3) private var detailTitleSize = 20.0
    @ScaledMetric(relativeTo: .subheadline) private var bodySize = 15.0
    @ScaledMetric(relativeTo: .footnote) private var labelSize = 14.0

    private var appearances: [BloomBoxAppearance] {
        if #available(iOS 16.0, *) { return [.ios, .minimal, .gamebox] }
        return [.ios, .minimal]
    }

    private var active: BloomBoxAppearance {
        guard let current = BloomBoxAppearance(rawValue: selection), appearances.contains(current) else { return .ios }
        return current
    }

    private func t(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: english) }

    var body: some View {
        GeometryReader { geometry in
            let width = min(600, max(0, geometry.size.width - 40))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header.modifier(InterfaceEntrance(visible: entered, delay: 0))
                    Text(t("Elige cómo se ve tu Bloombox al abrirlo.", "Choose how BloomBox looks when it opens."))
                        .font(.system(size: bodySize))
                        .foregroundStyle(Color.bbSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .modifier(InterfaceEntrance(visible: entered, delay: 0.04))
                    previews(width: width).padding(.top, 2)
                    ZStack(alignment: .topLeading) {
                        InterfaceDetailEntrance {
                            detail(width: width)
                        }
                        .id(active)
                        .transition(reduceMotion ? .identity : .opacity)
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: active)
                    .padding(.top, 4)
                    gameBoxToggle.modifier(InterfaceEntrance(visible: entered, delay: 0.5))
                    NavigationLink(destination: context().navigationBarHidden(false)) {
                        HStack(spacing: 12) {
                            rowLabel(t("Menú contextual", "Context menu"), icon: "list.bullet.rectangle")
                            Spacer(minLength: 8)
                            InterfaceContextChevron()
                        }
                        .modifier(InterfaceRowSurface())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(InterfaceContextPressStyle())
                    .modifier(InterfaceEntrance(visible: entered, delay: 0.6))
                    DisclosureGroup(t("Más ajustes", "More settings")) { more().padding(.top, 12) }
                        .font(.subheadline.weight(.semibold))
                        .tint(.bbAccent)
                        .foregroundStyle(Color.bbPreviewLabel)
                        .padding(.top, 6)
                    Text(t("Tu selección se guarda por perfil.", "Your choice is saved per profile."))
                        .font(.footnote)
                        .foregroundStyle(Color.bbSecondaryText)
                }
                .frame(width: width)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .foregroundStyle(Color.bbPrimaryText)
            }
        }
        .background { InterfaceBackdrop() }
        .onAppear { entered = true }
        .onDisappear { entered = false }
        .transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .navigationBarHidden(true)
    }

    private var heading: some View {
        Text(t("Interfaz", "Interface"))
            .font(.system(size: titleSize, weight: .bold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var done: some View {
        Button(action: onDone) {
            Text(t("Listo", "Done"))
                .font(.system(size: bodySize, weight: .bold))
                .foregroundStyle(Color.bbOnAccent)
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(Color.bbAccent, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var header: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) { heading; done }
        } else {
            HStack(alignment: .center) { heading; Spacer(minLength: 8); done }
        }
    }

    @ViewBuilder private func previews(width: CGFloat) -> some View {
        let available = (width - 10 * CGFloat(appearances.count - 1)) / CGFloat(appearances.count)
        if available < 96 || typeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: true) {
                previewRow(width: typeSize.isAccessibilitySize ? 146 : 110)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 5)
            }
        } else {
            previewRow(width: min(110, available))
                .frame(maxWidth: .infinity)
        }
    }

    private func previewRow(width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(appearances.indices, id: \.self) { index in
                let appearance = appearances[index]
                let selected = appearance == active
                Button {
                    if selected {
                        onSelect(appearance.rawValue)
                    } else {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSelect(appearance.rawValue)
                    }
                } label: {
                    VStack(spacing: 8) {
                        AppearancePreview(appearance: appearance, english: english, selected: selected)
                            .frame(width: width, height: width * 190 / 110)
                            .offset(y: selected && !reduceMotion ? -6 : 0)
                            .accessibilityHidden(true)
                        Text(appearance.title)
                            .font(.system(size: labelSize, weight: .semibold))
                            .foregroundStyle(selected ? Color.bbPrimaryText : Color.bbPreviewLabel)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: width)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(appearance.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .modifier(InterfaceEntrance(visible: entered, delay: 0.1 * Double(index + 1)))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.29, dampingFraction: 0.8), value: active)
    }

    private var gameBoxToggle: some View {
        Toggle(isOn: $autoGameBox) {
            rowLabel(t("Abrir juegos compatibles en GameBox", "Open compatible games in GameBox"),
                     icon: "gamecontroller")
        }
        .toggleStyle(InterfaceSpringToggleStyle())
        .modifier(InterfaceRowSurface())
        .accessibilityHint(Text(gameBoxAvailabilityHint))
    }

    private var gameBoxAvailabilityHint: String {
        if #available(iOS 16.0, *) { return "" }
        return t("GameBox requiere iOS 16 o posterior.", "GameBox requires iOS 16 or later.")
    }

    private func rowLabel(_ title: String, icon: String) -> some View {
        Label {
            Text(title)
                .font(.system(size: bodySize, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.bbPreviewLabel)
                .accessibilityHidden(true)
        }
    }

    private func detail(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) { detailHeading; chip(t("En uso", "In use")) }
            } else {
                HStack(spacing: 10) { detailHeading; Spacer(minLength: 4); chip(t("En uso", "In use")) }
            }
            Text(active.detail(english: english))
                .font(.system(size: bodySize))
                .foregroundStyle(Color.bbSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if #available(iOS 16.0, *) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { chips }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 6) { chips }
                }
            } else if width >= 340 && typeSize <= .large {
                HStack(spacing: 6) { chips }
            } else {
                VStack(alignment: .leading, spacing: 6) { chips }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.bbSurface, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.bbAccent.opacity(0.45)))
    }

    private var detailHeading: some View {
        HStack(spacing: 12) {
            Image(systemName: active.icon)
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(Color.bbPreviewLabel)
                .background(Color.bbChipSurface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(active.title)
                .font(.system(size: detailTitleSize, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var chips: some View {
        let labels = active.chips(english: english)
        return InterfaceChipCascade(labels: labels, content: chip)
    }

    private func chip(_ value: String) -> some View {
        Text(value)
            .font(.footnote.weight(.semibold))
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .foregroundStyle(Color.bbPreviewLabel)
            .background(Color.bbChipSurface, in: Capsule())
    }
}

private struct InterfaceRowSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Color.bbRowSurface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.08)))
    }
}

/// Decorative vector-only artwork on a 110 × 190 reference canvas.
struct AppearancePreview: View {
    let appearance: BloomBoxAppearance
    let english: Bool
    let selected: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            if selected && !reduceMotion && scenePhase == .active {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    artwork(in: geometry.size, time: timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                artwork(in: geometry.size, time: nil)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(selected ? Color.bbAccent : Color.white.opacity(0.14),
                              lineWidth: selected ? 2 : 1)
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.bbOnAccent)
                .frame(width: 20, height: 20)
                .background(Color.bbAccent, in: Circle())
                .scaleEffect(selected || reduceMotion ? 1 : 0.3)
                .opacity(selected ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.56),
                           value: selected)
                .padding(7)
        }
        .environment(\.dynamicTypeSize, .large)
    }

    private func artwork(in size: CGSize, time: TimeInterval?) -> some View {
        let scale = size.width / 110
        let glow = time.map { interfaceWave($0, period: 3.6) } ?? 0.5
        return ZStack {
            switch appearance {
            case .ios: iOSHome(time: time)
            case .minimal: minimal(time: time)
            case .gamebox: gameBox(time: time)
            }
        }
            .frame(width: 110, height: 190)
            .scaleEffect(scale)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(color: selected ? Color.bbAccent.opacity(0.25 + 0.30 * glow) : .clear,
                    radius: CGFloat(14 + 18 * glow))
    }

    private func iOSHome(time: TimeInterval?) -> some View {
        ZStack {
            LinearGradient(colors: [.bbRGB(0xF9A8D4), .bbRGB(0xEC4899), .bbRGB(0xBE185D)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 0) {
                Text(verbatim: "11:21").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.bbOnAccent)
                    .padding(.bottom, 17)
                VStack(alignment: .leading, spacing: 7) {
                    squares([0xFFF1F8, 0xFEF08A, 0xFFF1F8, 0xA7F3D0], size: 16, spacing: 6, time: time)
                    squares([0xBAE6FD, 0xFFF1F8, 0xFECACA, 0xFFF1F8], size: 16, spacing: 6, time: time, firstIndex: 4)
                    squares([0xE9D5FF, 0xFFF1F8], size: 16, spacing: 6, time: time, firstIndex: 8)
                }
                Spacer(minLength: 0)
                squares([0xFE4444, 0xDC2626, 0x171020, 0x22C55E], size: 16, spacing: 4, time: time, firstIndex: 10)
                    .frame(width: 92, height: 28)
                    .background(.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.top, 16).padding(.bottom, 9)
        }
    }

    private func minimal(time: TimeInterval?) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [.bbRGB(0x2B1A4D), .bbRGB(0x17102A)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 7) {
                Text(english ? "Hello" : "Hola")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.bbPreviewLabel)
                squares([0x8B5CF6, 0xC084FC, 0xF0ABFC, 0x6366F1, 0xA78BFA], size: 13, spacing: 5)
                newsCard(time: time)
                    .padding(.top, 4)
                RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08)).frame(height: 25)
                squares([0x67498C, 0x50396E, 0x3E2C56], size: 19, spacing: 6)
            }
            .padding(13)
        }
    }

    private func gameBox(time: TimeInterval?) -> some View {
        ZStack {
            Color.bbRGB(0x0A0A12)
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(.white.opacity(0.15)).frame(height: 6)
                HStack(spacing: 5) {
                    cover(0xF59E0B, 0xA64208, width: 31, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 2))
                    cover(0xF04444, 0x7F1D1D, width: 24, height: 34)
                    cover(0x60A5FA, 0x4338CA, width: 24, height: 34)
                }
                .offset(x: CGFloat(time.map { -10 * interfaceWave($0, period: 3) } ?? 0))
                .padding(.top, 12)
                Text(verbatim: "Minecraft").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 10)
                Text(english ? "Play" : "Jugar")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.bbOnAccent)
                    .frame(width: 44, height: 18)
                    .background(.white, in: Capsule())
                    .scaleEffect(CGFloat(time.map { 1 + 0.12 * interfaceWave($0, period: 1.4) } ?? 1))
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach(0..<3) { index in
                        Circle().fill(.white.opacity(index == 0 ? 1 : 0.32)).frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(10)
        }
    }

    private func newsCard(time: TimeInterval?) -> some View {
        RoundedRectangle(cornerRadius: 11)
            .fill(.white.opacity(0.13))
            .frame(height: 46)
            .overlay {
                if let time {
                    GeometryReader { geometry in
                        let progress = time.truncatingRemainder(dividingBy: 2) / 2
                        let x = (geometry.size.width + 60) * CGFloat(progress) - 60
                        Rectangle()
                            .fill(LinearGradient(colors: [.clear, .white.opacity(0.23), .clear],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: 42, height: geometry.size.height + 16)
                            .rotationEffect(.degrees(18))
                            .offset(x: x, y: -8)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private func squares(_ colors: [UInt32], size: CGFloat, spacing: CGFloat,
                         time: TimeInterval? = nil, firstIndex: Int = 0) -> some View {
        HStack(spacing: spacing) {
            ForEach(colors.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 4).fill(Color.bbRGB(colors[index]))
                    .frame(width: size, height: size)
                    .offset(y: CGFloat(time.map { -3 * interfaceWave($0 - 0.10 * Double(firstIndex + index), period: 1.6) } ?? 0))
            }
        }
    }

    private func cover(_ top: UInt32, _ bottom: UInt32, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(LinearGradient(colors: [.bbRGB(top), .bbRGB(bottom)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: width, height: height)
    }
}

private func interfaceWave(_ time: TimeInterval, period: TimeInterval) -> Double {
    (1 - cos(2 * .pi * time.truncatingRemainder(dividingBy: period) / period)) / 2
}

private struct InterfaceEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let visible: Bool
    let delay: Double
    var distance: CGFloat = 22
    var duration = 0.6

    func body(content: Content) -> some View {
        let shown = reduceMotion || visible
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : distance)
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: duration).delay(delay),
                       value: visible)
    }
}

private struct InterfaceDetailEntrance<Content: View>: View {
    @State private var entered = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .modifier(InterfaceEntrance(visible: entered, delay: 0, distance: 14, duration: 0.45))
            .onAppear { entered = true }
    }
}

private struct InterfaceChipCascade<Content: View>: View {
    @State private var entered = false
    let labels: [String]
    let content: (String) -> Content

    var body: some View {
        ForEach(labels.indices, id: \.self) { index in
            content(labels[index])
                .modifier(InterfaceEntrance(visible: entered, delay: Double(index) * 0.08,
                                            distance: 10, duration: 0.45))
        }
        .onAppear { entered = true }
    }
}

private struct InterfaceBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            RadialGradient(colors: [.bbBackgroundGlow, .bbBackground], center: .top,
                           startRadius: 0, endRadius: 440)
            if !reduceMotion && scenePhase == .active {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                    lights(time: timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                lights(time: nil)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func lights(time: TimeInterval?) -> some View {
        let top = CGFloat(time.map { interfaceWave($0, period: 9) } ?? 0)
        let bottom = CGFloat(time.map { 1 - interfaceWave($0, period: 12) } ?? 0)
        return ZStack {
            spot(.bbAccent, size: 280)
                .offset(x: -115 + 24 * top, y: -245 + 18 * top)
            spot(.bbRGB(0x6366F1), size: 320)
                .offset(x: 135 - 24 * bottom, y: 218 - 18 * bottom)
        }
    }

    private func spot(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(0.18), .clear], center: .center,
                                 startRadius: 4, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

private struct InterfaceSpringToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 4)
                ZStack(alignment: .leading) {
                    Capsule().fill(configuration.isOn ? Color.bbAccent : Color.bbRGB(0x4A3A6A))
                    Circle().fill(.white)
                        .frame(width: 26, height: 26)
                        .offset(x: configuration.isOn ? 23 : 3)
                }
                .frame(width: 52, height: 32)
                .frame(minHeight: 44)
                .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.6),
                           value: configuration.isOn)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

private struct InterfaceContextPressed: EnvironmentKey {
    static let defaultValue = false
}

private struct InterfaceContextPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.interfaceContextPressed, configuration.isPressed)
    }
}

private extension EnvironmentValues {
    var interfaceContextPressed: Bool {
        get { self[InterfaceContextPressed.self] }
        set { self[InterfaceContextPressed.self] = newValue }
    }
}

private struct InterfaceContextChevron: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceContextPressed) private var pressed
    @State private var hovered = false

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.bbSecondaryText)
            .offset(x: !reduceMotion && (pressed || hovered) ? 4 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: pressed || hovered)
            .accessibilityHidden(true)
            .onHover { hovered = $0 }
    }
}

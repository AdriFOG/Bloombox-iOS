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
        case .minimal: return english ? "Compact home screen with apps, news and recommendations."
            : "Escritorio compacto con tus apps, noticias y recomendaciones."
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

    private func t(_ es: String, _ en: String) -> String { english ? en : es }

    var body: some View {
        GeometryReader { geometry in
            let width = min(600, max(0, geometry.size.width - 40))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    Text(t("Elige cómo se ve tu Bloombox al abrirlo.", "Choose how BloomBox looks when it opens."))
                        .font(.system(size: bodySize))
                        .foregroundStyle(Color.bbSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    previews(width: width).padding(.top, 2)
                    ZStack(alignment: .topLeading) {
                        detail(width: width)
                            .id(active)
                            .transition(reduceMotion ? .identity : .opacity)
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: active)
                    .padding(.top, 4)
                    gameBoxToggle
                    NavigationLink(destination: context().navigationBarHidden(false)) {
                        HStack(spacing: 12) {
                            rowLabel(t("Menú contextual", "Context menu"), icon: "list.bullet.rectangle")
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.bbSecondaryText)
                                .accessibilityHidden(true)
                        }
                        .modifier(InterfaceRowSurface())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
        .background {
            RadialGradient(colors: [.bbBackgroundGlow, .bbBackground], center: .top,
                           startRadius: 0, endRadius: 440)
                .ignoresSafeArea()
                .accessibilityHidden(true)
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
            ForEach(appearances) { appearance in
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
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.29, dampingFraction: 0.8), value: active)
    }

    private var gameBoxToggle: some View {
        Toggle(isOn: $autoGameBox) {
            rowLabel(t("Abrir juegos compatibles en GameBox", "Open compatible games in GameBox"),
                     icon: "gamecontroller")
        }
        .tint(.bbAccent)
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
        ForEach(active.chips(english: english), id: \.self) { chip($0) }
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

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / 110
            ZStack {
                switch appearance {
                case .ios: iOSHome
                case .minimal: minimal
                case .gamebox: gameBox
                }
            }
            .frame(width: 110, height: 190)
            .scaleEffect(scale)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(selected ? Color.bbAccent : Color.white.opacity(0.14),
                                  lineWidth: selected ? 2 : 1)
            }
            .shadow(color: selected ? Color.bbAccent.opacity(0.4) : .clear, radius: 26)
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.bbOnAccent)
                        .frame(width: 20, height: 20)
                        .background(Color.bbAccent, in: Circle())
                        .padding(7)
                }
            }
        }
        .environment(\.dynamicTypeSize, .large)
    }

    private var iOSHome: some View {
        ZStack {
            LinearGradient(colors: [.bbRGB(0xF9A8D4), .bbRGB(0xEC4899), .bbRGB(0xBE185D)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 0) {
                Text(verbatim: "11:21").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.bbOnAccent)
                    .padding(.bottom, 17)
                VStack(alignment: .leading, spacing: 7) {
                    squares([0xFFF1F8, 0xFEF08A, 0xFFF1F8, 0xA7F3D0], size: 16, spacing: 6)
                    squares([0xBAE6FD, 0xFFF1F8, 0xFECACA, 0xFFF1F8], size: 16, spacing: 6)
                    squares([0xE9D5FF, 0xFFF1F8], size: 16, spacing: 6)
                }
                Spacer(minLength: 0)
                squares([0xFE4444, 0xDC2626, 0x171020, 0x22C55E], size: 16, spacing: 4)
                    .frame(width: 92, height: 28)
                    .background(.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.top, 16).padding(.bottom, 9)
        }
    }

    private var minimal: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [.bbRGB(0x2B1A4D), .bbRGB(0x17102A)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 7) {
                Text(english ? "Hello" : "Hola")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.bbPreviewLabel)
                squares([0x8B5CF6, 0xC084FC, 0xF0ABFC, 0x6366F1, 0xA78BFA], size: 13, spacing: 5)
                RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.13)).frame(height: 46)
                    .padding(.top, 4)
                RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08)).frame(height: 25)
                squares([0x67498C, 0x50396E, 0x3E2C56], size: 19, spacing: 6)
            }
            .padding(13)
        }
    }

    private var gameBox: some View {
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
                .padding(.top, 12)
                Text(verbatim: "Minecraft").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 10)
                Text(english ? "Play" : "Jugar")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.bbOnAccent)
                    .frame(width: 44, height: 18)
                    .background(.white, in: Capsule())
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

    private func squares(_ colors: [UInt32], size: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(colors.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 4).fill(Color.bbRGB(colors[index]))
                    .frame(width: size, height: size)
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

// SPDX-License-Identifier: AGPL-3.0-only
// Animated PSP/XMB-inspired visuals. Kept in NikaidoKit (UI-only).
import SwiftUI

enum NikaidoPalette {
    static let cyan = Color(red: 0.05, green: 0.90, blue: 0.99)
    static let blue = Color(red: 0.16, green: 0.50, blue: 1)
    static let violet = Color(red: 0.59, green: 0.20, blue: 1)
    static let pink = Color(red: 0.95, green: 0.20, blue: 0.92)
    static let orange = Color(red: 1, green: 0.47, blue: 0.09)
    static let ink = Color(red: 0.005, green: 0.021, blue: 0.087)

    static func accent(for section: NikaidoStudioSection) -> Color {
        switch section {
        case .triggers: return orange
        case .profiles: return violet
        case .vibration: return blue
        case .advanced: return cyan
        case .home, .lights: return cyan
        }
    }
}

struct PSPWaves: View {
    let active: NikaidoStudioSection
    let reducedMotion: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [NikaidoPalette.ink,
                             Color(red: 0.02, green: 0.07, blue: 0.23),
                             Color(red: 0.02, green: 0.02, blue: 0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [NikaidoPalette.blue.opacity(0.28), .clear],
                    center: .init(x: 0.43, y: 0.56), startRadius: 10,
                    endRadius: max(geo.size.width, geo.size.height) * 0.85
                )
                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reducedMotion)) { timeline in
                    Canvas { context, size in
                        let t = reducedMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                        for index in 0..<5 {
                            var path = Path()
                            let phase = Double(index) * 0.52
                            let base = Double(size.height) * (0.24 + Double(index) * 0.15)
                            for step in 0...90 {
                                let x = Double(step) * Double(size.width) / 90.0
                                let ratio = x / max(Double(size.width), 1.0)
                                let y = base + sin(ratio * 8.8 - t * 0.22 + phase) * 35.0
                                    + sin(ratio * 3.2 + t * 0.13 + phase * 2) * 25.0
                                if step == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                            let colors = [NikaidoPalette.cyan, NikaidoPalette.blue,
                                          NikaidoPalette.violet, NikaidoPalette.pink,
                                          NikaidoPalette.cyan]
                            let stroke = colors[index].opacity(index == 0 ? 0.37 : 0.21)
                            context.stroke(path, with: .color(stroke),
                                           style: StrokeStyle(lineWidth: CGFloat(10 + (4 - index) * 2),
                                                              lineCap: .round))
                            context.stroke(path, with: .color(colors[index].opacity(0.30)),
                                           style: StrokeStyle(lineWidth: CGFloat(1.4),
                                                              lineCap: .round))
                        }
                    }
                    .blur(radius: 7)
                }
                .allowsHitTesting(false)
                LinearGradient(colors: [.clear, .black.opacity(0.23)],
                               startPoint: .center, endPoint: .bottom)
            }
            .animation(.easeInOut(duration: 0.45), value: active)
        }
        .ignoresSafeArea()
    }
}

struct NikaidoGlass: ViewModifier {
    var tint: Color = NikaidoPalette.blue
    var selected: Bool = false
    var radius: CGFloat = 17

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(red: 0.025, green: 0.075, blue: 0.20).opacity(0.91))
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(LinearGradient(colors: [tint.opacity(selected ? 0.19 : 0.085),
                                                          .white.opacity(0.025), .clear],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [
                            tint.opacity(selected ? 0.95 : 0.48),
                            (selected ? NikaidoPalette.pink : tint).opacity(selected ? 0.85 : 0.18),
                            NikaidoPalette.blue.opacity(selected ? 0.86 : 0.3)],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: selected ? 1.6 : 0.75
                    )
            }
            .shadow(color: selected ? tint.opacity(0.30) : .clear, radius: 11)
    }
}

extension View {
    func nikaidoGlass(tint: Color = NikaidoPalette.blue,
                      selected: Bool = false,
                      radius: CGFloat = 17) -> some View {
        modifier(NikaidoGlass(tint: tint, selected: selected, radius: radius))
    }
}

struct NikaidoColorSwatches: View {
    let selection: Color
    var compact: Bool = false
    let onSelect: (Double, Double, Double) -> Void

    private let palette: [(Double, Double, Double)] = [
        (0.03, 0.88, 0.98), (0.56, 0.23, 0.99),
        (0.98, 0.16, 0.71), (1, 0.29, 0.20),
        (1, 0.63, 0.10), (1, 0.93, 0.24),
        (0.10, 0.45, 1), (0.12, 0.95, 0.47),
        (1, 1, 1)
    ]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(compact ? [0, 1, 2, 4, 6] : Array(palette.indices), id: \.self) { index in
                let value = palette[index]
                let c = Color(red: value.0, green: value.1, blue: value.2)
                Button {
                    onSelect(value.0, value.1, value.2)
                } label: {
                    Circle()
                        .fill(c)
                        .frame(width: compact ? 16 : 21, height: compact ? 16 : 21)
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.50), lineWidth: 0.6)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Color " + String(index + 1))
            }
        }
    }
}

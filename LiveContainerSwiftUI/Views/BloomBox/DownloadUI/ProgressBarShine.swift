import SwiftUI

struct DownloadProgressBarShine: View {
    let fraction: Double?
    let color: Color
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let known = fraction.map { min(max($0, 0), 1) }
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                if let known {
                    if moving && !reduceMotion && scene == .active && known > 0 {
                        TimelineView(.animation(minimumInterval: 1.0 / 24)) { frame in
                            let p = frame.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 1.65) / 1.65
                            Capsule().fill(color)
                                .overlay(alignment: .leading) {
                                    shine(width: width * 0.20).offset(x: width * CGFloat(known) * CGFloat(p) - width * 0.20)
                                }
                                .clipShape(Capsule())
                        }
                        .frame(width: width * CGFloat(known))
                    } else {
                        Capsule().fill(color).frame(width: width * CGFloat(known))
                    }
                } else if moving && !reduceMotion && scene == .active {
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { frame in
                        let p = frame.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 1.4) / 1.4
                        Capsule().fill(color).frame(width: width * 0.28)
                            .offset(x: width * (1.28 * CGFloat(p) - 0.28))
                            .frame(width: width, alignment: .leading)
                            .clipped()
                    }
                } else {
                    Capsule().fill(color.opacity(0.45)).frame(width: width * 0.28)
                }
            }
        }
        .frame(height: 8)
        .accessibilityLabel(downloadText("Progreso", "Progress"))
        .accessibilityValue(fraction.map {
            downloadText("\(Int(($0 * 100).rounded())) por ciento", "\(Int(($0 * 100).rounded())) percent")
        } ?? downloadText("Tamaño desconocido", "Unknown size"))
    }

    private func shine(width: CGFloat) -> some View {
        LinearGradient(colors: [.clear, .white.opacity(0.53), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: width)
    }
}

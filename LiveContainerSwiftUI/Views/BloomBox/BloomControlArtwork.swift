import SwiftUI
import Foundation

enum BloomControlArt: Equatable { case ram, jit, wifi, privacy, special }

/// Time is supplied by the leaf TimelineView, never by a service check.
enum BloomControlMotion {
    static let fps = 20.0
    static let specialPeriod = 7.0

    static func unit(_ value: Double) -> Double { min(1, max(0, value)) }
    static func eased(_ value: Double) -> Double {
        let t = unit(value)
        return t * t * (3 - 2 * t)
    }
    static func cycle(_ time: Double, period: Double) -> Double {
        max(0, time).truncatingRemainder(dividingBy: period)
    }
    static func wifi(_ index: Int, at time: Double) -> Double {
        let phase = cycle(time, period: 3.8) - Double(index) * 0.23
        let amount = eased(phase / 0.36) * (1 - eased((phase - 1.42) / 0.85))
        return 0.20 + 0.72 * amount
    }
    static func spark(_ index: Int, at time: Double) -> Double {
        let rate = [1.63, 2.03, 1.37, 1.81][index]
        let strength = max(0, sin(time * rate + Double(index) * 1.9))
        return pow(strength, 7) * 0.68
    }
    static func shield(at time: Double) -> (scale: Double, ring: Double, opacity: Double) {
        let phase = cycle(time, period: 4.2)
        let travel = max(0, phase - 0.61)
        let spring = phase < 0.61 ? 0 : sin(travel * 10.4) * exp(-3.8 * travel)
        let progress = eased((phase - 0.68) / 1.35)
        let alpha = eased((phase - 0.66) / 0.21) * (1 - eased((phase - 0.97) / 1.14)) * 0.38
        return (1 + spring * 0.19, 0.77 + progress * 0.67, alpha)
    }
    static func symbols(at time: Double) -> Double {
        let phase = cycle(time, period: specialPeriod)
        return eased((phase - 1.83) / 0.82) * (1 - eased((phase - 4.95) / 0.83))
    }
    static func wave(x: Double, line: Int, at time: Double) -> Double {
        let envelope = sin(.pi * unit(x))
        let primary = sin(x * 12.9 - time * 1.9 + Double(line) * 0.9)
        let secondary = sin(x * 7.8 + time * 0.91 - Double(line) * 0.72)
        return (primary * 0.21 + secondary * 0.13) * envelope
    }
}

struct BloomControlArtwork: View {
    let kind: BloomControlArt
    let tint: Color
    let active: Bool
    let motion: Bool

    var body: some View {
        Group {
            if active && motion {
                TimelineView(.animation(minimumInterval: 1 / BloomControlMotion.fps)) { frame in
                    graphic(time: frame.date.timeIntervalSinceReferenceDate, moving: true)
                }
            } else {
                graphic(time: 0, moving: false)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func graphic(time: Double, moving: Bool) -> some View {
        Canvas(rendersAsynchronously: true) { context, size in
            switch kind {
            case .ram: drawRAM(context, size, time: time, moving: moving)
            case .jit: drawJIT(context, size, time: time, moving: moving)
            case .wifi: drawWiFi(context, size, time: time, moving: moving)
            case .privacy: drawPrivacy(context, size, time: time, moving: moving)
            case .special: drawSpecial(context, size, time: time, moving: moving)
            }
        }
    }

    private func stroke(_ path: Path, in context: GraphicsContext, opacity: Double, width: CGFloat = 1.8) {
        context.stroke(path, with: .color(tint.opacity(opacity)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func drawRAM(_ context: GraphicsContext, _ size: CGSize, time: Double, moving: Bool) {
        let middle = size.height * 0.57
        for step in [-1.0, 0, 1] {
            let y = middle + CGFloat(step) * size.height * 0.21
            let rule = Path { p in
                p.move(to: CGPoint(x: 1, y: y))
                p.addLine(to: CGPoint(x: max(1, size.width - 1), y: y))
            }
            context.stroke(rule, with: .color(tint.opacity(0.16)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 5]))
        }
        for index in (active ? [0, 1] : [0]) {
            let points = (0...44).map { step -> CGPoint in
                let x = Double(step) / 44
                let delta = active ? BloomControlMotion.wave(x: x, line: index, at: moving ? time : 0.4) : 0
                return CGPoint(x: CGFloat(x) * size.width, y: middle + CGFloat(delta) * size.height)
            }
            let curve = Path { p in
                guard let first = points.first else { return }
                p.move(to: first)
                for point in points.dropFirst() { p.addLine(to: point) }
            }
            if active && index == 0 {
                let band = Path { p in
                    guard let first = points.first, let last = points.last else { return }
                    p.move(to: first)
                    for point in points.dropFirst() { p.addLine(to: point) }
                    p.addLine(to: CGPoint(x: last.x, y: size.height))
                    p.addLine(to: CGPoint(x: first.x, y: size.height))
                    p.closeSubpath()
                }
                context.fill(band, with: .linearGradient(
                    Gradient(colors: [tint.opacity(0.32), tint.opacity(0)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            stroke(curve, in: context, opacity: active ? (index == 0 ? 0.91 : 0.36) : 0.34,
                   width: index == 0 ? 2.2 : 1.2)
        }
    }

    private func drawJIT(_ context: GraphicsContext, _ size: CGSize, time: Double, moving: Bool) {
        let r = min(30, max(1, min(size.height, size.width) * 0.40))
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        if active {
            let glow = Path(ellipseIn: CGRect(x: c.x - r * 1.45, y: c.y - r * 1.22,
                                               width: r * 2.9, height: r * 2.44))
            context.fill(glow, with: .radialGradient(Gradient(colors: [tint.opacity(0.26), tint.opacity(0)]),
                                                    center: c, startRadius: 0, endRadius: r * 1.47))
        }
        let bolt = Path { p in
            p.move(to: CGPoint(x: c.x + r * 0.25, y: c.y - r * 0.94))
            p.addLine(to: CGPoint(x: c.x - r * 0.62, y: c.y + r * 0.01))
            p.addLine(to: CGPoint(x: c.x - r * 0.06, y: c.y + r * 0.01))
            p.addLine(to: CGPoint(x: c.x - r * 0.24, y: c.y + r * 0.91))
            p.addLine(to: CGPoint(x: c.x + r * 0.66, y: c.y - r * 0.22))
            p.addLine(to: CGPoint(x: c.x + r * 0.11, y: c.y - r * 0.22))
            p.closeSubpath()
        }
        context.fill(bolt, with: .color(tint.opacity(active ? 0.98 : 0.43)))
        guard active && moving else { return }
        for index in 0..<4 {
            let a = Double(index) * .pi / 2 + 0.44
            let alpha = BloomControlMotion.spark(index, at: time)
            let arc = Path { p in
                for point in 0..<4 {
                    let radius = r * (0.74 + CGFloat(point) * 0.18)
                    let tremble = Double(point) * 0.46
                    let direction = a + (point.isMultiple(of: 2) ? 0 : 0.27) +
                        sin(time * 9.2 + tremble + Double(index)) * 0.13
                    let target = CGPoint(x: c.x + radius * CGFloat(cos(direction)),
                                         y: c.y + radius * CGFloat(sin(direction)))
                    if point == 0 { p.move(to: target) } else { p.addLine(to: target) }
                }
            }
            stroke(arc, in: context, opacity: alpha, width: 1.6)
        }
    }

    private func drawWiFi(_ context: GraphicsContext, _ size: CGSize, time: Double, moving: Bool) {
        let c = CGPoint(x: size.width / 2, y: size.height * 0.81)
        let radius = min(15, size.height * 0.29)
        let dot = Path(ellipseIn: CGRect(x: c.x - 2.3, y: c.y - 2.3, width: 4.6, height: 4.6))
        func alpha(_ n: Int) -> Double {
            if !active { return 0.23 }
            return moving ? BloomControlMotion.wifi(n, at: time) : 0.91 - Double(n) * 0.12
        }
        context.fill(dot, with: .color(tint.opacity(alpha(0))))
        for band in 1...3 {
            let spacing = CGFloat(band) * radius * 0.69
            let span = CGFloat(band) * radius * 0.66
            let signal = Path { p in
                p.move(to: CGPoint(x: c.x - span, y: c.y - spacing + 4))
                p.addQuadCurve(to: CGPoint(x: c.x + span, y: c.y - spacing + 4),
                               control: CGPoint(x: c.x, y: c.y - spacing - span * 0.65))
            }
            stroke(signal, in: context, opacity: alpha(band), width: 2.7)
        }
    }

    private func drawPrivacy(_ context: GraphicsContext, _ size: CGSize, time: Double, moving: Bool) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let s = min(16, size.height * 0.30)
        let pulse = moving && active ? BloomControlMotion.shield(at: time) : (scale: 1.0, ring: 1.0, opacity: 0.0)
        let radius = s * CGFloat(pulse.ring)
        if pulse.opacity > 0 {
            let ring = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius,
                                               width: radius * 2, height: radius * 2))
            stroke(ring, in: context, opacity: pulse.opacity, width: 1.4)
        }
        let k = s * CGFloat(pulse.scale)
        let shield = Path { p in
            p.move(to: CGPoint(x: c.x, y: c.y - k))
            p.addQuadCurve(to: CGPoint(x: c.x + k * 0.83, y: c.y - k * 0.62),
                           control: CGPoint(x: c.x + k * 0.52, y: c.y - k * 0.75))
            p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + k),
                           control: CGPoint(x: c.x + k, y: c.y + k * 0.49))
            p.addQuadCurve(to: CGPoint(x: c.x - k * 0.83, y: c.y - k * 0.62),
                           control: CGPoint(x: c.x - k, y: c.y + k * 0.49))
            p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - k),
                           control: CGPoint(x: c.x - k * 0.52, y: c.y - k * 0.75))
            p.closeSubpath()
        }
        context.fill(shield, with: .color(tint.opacity(active ? 0.23 : 0.07)))
        stroke(shield, in: context, opacity: active ? 0.93 : 0.35, width: 2)
        if active {
            let check = Path { p in
                p.move(to: CGPoint(x: c.x - k * 0.34, y: c.y))
                p.addLine(to: CGPoint(x: c.x - k * 0.08, y: c.y + k * 0.27))
                p.addLine(to: CGPoint(x: c.x + k * 0.37, y: c.y - k * 0.27))
            }
            stroke(check, in: context, opacity: 1, width: 2.1)
        }
    }

    private func drawSpecial(_ context: GraphicsContext, _ size: CGSize, time: Double, moving: Bool) {
        let blend = moving ? BloomControlMotion.symbols(at: time) : 0
        var diamonds = context
        diamonds.translateBy(x: size.width / 2, y: size.height / 2)
        diamonds.rotate(by: .degrees(blend * 45))
        diamonds.scaleBy(x: 1 - CGFloat(blend) * 0.53, y: 1 - CGFloat(blend) * 0.53)
        for row in [-1, 0, 1] {
            let y = CGFloat(row * 7)
            let gem = Path { p in
                p.move(to: CGPoint(x: 0, y: y - 10))
                p.addLine(to: CGPoint(x: 18, y: y))
                p.addLine(to: CGPoint(x: 0, y: y + 10))
                p.addLine(to: CGPoint(x: -18, y: y))
                p.closeSubpath()
            }
            stroke(gem, in: diamonds, opacity: (1 - blend) * 0.82)
        }

        var symbols = context
        symbols.translateBy(x: size.width / 2, y: size.height / 2)
        symbols.rotate(by: .degrees((blend - 1) * 42))
        symbols.scaleBy(x: 0.49 + CGFloat(blend) * 0.51, y: 0.49 + CGFloat(blend) * 0.51)
        let paths = [
            Path { p in
                p.move(to: CGPoint(x: -12, y: -19))
                p.addLine(to: CGPoint(x: -6, y: -8))
                p.addLine(to: CGPoint(x: -18, y: -8))
                p.closeSubpath()
            },
            Path(ellipseIn: CGRect(x: 6, y: -20, width: 12, height: 12)),
            Path { p in
                p.move(to: CGPoint(x: -17, y: 7)); p.addLine(to: CGPoint(x: -7, y: 17))
                p.move(to: CGPoint(x: -7, y: 7)); p.addLine(to: CGPoint(x: -17, y: 17))
            },
            Path(CGRect(x: 7, y: 7, width: 10, height: 10))
        ]
        for path in paths { stroke(path, in: symbols, opacity: blend * 0.92, width: 2.1) }
    }
}

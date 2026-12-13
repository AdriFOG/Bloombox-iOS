import SwiftUI

struct MinimalFlask: View {
    let progress: Double
    let hex: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scene
    @State private var visible = false
    @State private var start = Date()
    @State private var elapsed = 0.0
    @State private var from = 0.0
    @State private var target = 0.0
    @State private var changed = Date.distantPast

    private var value: Double { progress.isFinite ? min(1, max(0, progress)) : 0 }
    private var label: String { BloomBoxL10n.isEnglish ? "Installing" : "Instalando" }
    private var active: Bool { visible && scene == .active && !reduce }

    private func interpolated(_ date: Date) -> Double {
        let u = min(1, max(0, date.timeIntervalSince(changed) / 0.25))
        return from + (target - from) * u
    }

    // Keep the favorite color in the halo and keep the rim readable even
    // for white swatches. This layer stays outside the per-frame timeline.
    private func backdrop(_ ink: FlaskInk) -> some View {
        ZStack {
            LinearGradient(colors: [
                Color(red: 0.15, green: 0.16, blue: 0.24),
                Color(red: 0.09, green: 0.10, blue: 0.16),
                Color(red: 0.07, green: 0.08, blue: 0.13)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [ink.front.opacity(0.23), ink.front.opacity(0)],
                           center: UnitPoint(x: 0.5, y: 0.46), startRadius: 10, endRadius: 330)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    var body: some View {
        let ink = FlaskInk(hex)
        GeometryReader { geo in
            let scale = min(CGFloat(2), geo.size.width * 0.82 / 200, geo.size.height / 224)
            ZStack {
                backdrop(ink)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { frame in
                    let t = elapsed + (active ? max(0, frame.date.timeIntervalSince(start)) : 0)
                    let amount = active ? interpolated(frame.date) : value
                    ZStack(alignment: .top) {
                        Canvas { context, _ in
                            FlaskArt.flask(&context, t, ink, moving: active, low: value == 0)
                        }.frame(width: 140, height: 200)
                        ZStack {
                            Canvas { context, _ in
                                FlaskArt.bar(&context, t, ink, amount: amount, moving: active)
                            }.frame(width: 200, height: 46)
                            HStack(spacing: 0) {
                                Text(label).tracking(0.9)
                                Text(" ")
                                ForEach(0..<3, id: \.self) { index in
                                    Text(".").opacity(!active || t.truncatingRemainder(dividingBy: 0.96) / 0.96 >= FlaskArt.thresholds[index] ? 1 : 0)
                                }
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color.black.opacity(0.62), in: Capsule())
                        }.offset(y: 168)
                    }
                    .frame(width: 200, height: 224, alignment: .top)
                    .scaleEffect(scale)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value > 0 ? value.formatted(.percent.precision(.fractionLength(0))) : "")
        .accessibilityAddTraits(.isModal)
        .onAppear { visible = true; start = Date(); target = value; from = value }
        .onDisappear { visible = false }
        .onChange(of: active) { running in
            if running { start = Date() }
            else { elapsed += max(0, Date().timeIntervalSince(start)) }
        }
        .onChange(of: value) { next in
            let now = Date()
            from = next == 0 ? 0 : interpolated(now)
            target = next
            changed = now
        }
    }
}

private struct FlaskInk {
    let front: Color
    let back: Color
    let drop: Color
    init(_ hex: String) {
        let code = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let rgb: UInt32 = code.utf8.count == 6 && code.allSatisfy({ $0.isHexDigit }) ? (UInt32(code, radix: 16) ?? 0xF02E5A) : 0xF02E5A
        let r = Double(rgb >> 16) / 255
        let g = Double((rgb >> 8) & 255) / 255
        let b = Double(rgb & 255) / 255
        // Lift only near-black swatches so the surface stays visible.
        let lift = max(0, 0.36 - (0.2126*r + 0.7152*g + 0.0722*b))
        func color(_ factor: Double) -> Color {
            Color(red: min(1, r+lift)*factor, green: min(1, g+lift)*factor, blue: min(1, b+lift)*factor)
        }
        front = color(1)
        back = color(0.60).opacity(0.9)
        drop = color(0.92)
    }
}

private enum FlaskArt {
    static let thresholds = [0.10, 0.35, 0.62]
    static let tau = Double.pi * 2
    static let drops: [(Double, Double, Double, Double, Double)] = [
        (0.10,62,6,-58,1.6),(0.30,78,-8,-70,2.1),(0.52,52,10,-52,1.3),(0.75,86,-6,-64,1.9),
        (1.00,68,4,-76,2.2),(1.22,58,-5,-60,1.4),(1.46,80,7,-68,1.8),(1.70,72,-9,-56,1.5)
    ]
    static let rim: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 24))
        p.addCurve(to: CGPoint(x: 55, y: 32), control1: CGPoint(x: 55, y: 24), control2: CGPoint(x: 55, y: 27))
        p.addLine(to: CGPoint(x: 55, y: 74.7))
        let half = asin(15.0 / 43)
        p.addArc(center: CGPoint(x: 70, y: 74.7 + sqrt(43.0*43 - 225)), radius: 43,
                 startAngle: .radians(-Double.pi/2 - half), endAngle: .radians(-Double.pi/2 + half), clockwise: true)
        p.addLine(to: CGPoint(x: 85, y: 32))
        p.addCurve(to: CGPoint(x: 90, y: 24), control1: CGPoint(x: 85, y: 27), control2: CGPoint(x: 85, y: 24))
        return p
    }()
    static let interior: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 55, y: 24))
        p.addLine(to: CGPoint(x: 55, y: 74.7))
        let half = asin(15.0 / 43)
        p.addArc(center: CGPoint(x: 70, y: 74.7 + sqrt(43.0*43 - 225)), radius: 43,
                 startAngle: .radians(-Double.pi/2 - half), endAngle: .radians(-Double.pi/2 + half), clockwise: true)
        p.addLine(to: CGPoint(x: 85, y: 24))
        p.closeSubpath()
        return p
    }()
    static let capsule = Path(roundedRect: CGRect(x: 10, y: 176, width: 180, height: 30), cornerRadius: 15)
    struct Sample {
        let axis: Double
        let delta: Double
        let primary: Double
        let secondary: Double
    }
    static func samples(_ vertical: Bool, _ length: Double) -> [Sample] {
        stride(from: vertical ? 170 : 20, through: vertical ? 212 : 120, by: vertical ? 2 : 3).map { (n: Int) in
            let dx = Double(n) - (vertical ? 189 : 70)
            let k = tau * dx / length
            return Sample(axis: Double(n), delta: dx, primary: k, secondary: k / (vertical ? 0.45 : 0.43))
        }
    }
    static let near = samples(false, 58), far = samples(false, 46)
    static let edge = samples(true, 17), rear = samples(true, 13)

    static func flask(_ ctx: inout GraphicsContext, _ time: Double, _ ink: FlaskInk, moving: Bool, low: Bool) {
        var liquid = ctx
        liquid.clip(to: interior)
        let t = time.truncatingRemainder(dividingBy: 1.92)
        let a = tau * t / 1.92
        let strength = moving ? (low ? 0.4 : 1.0) : 0
        func wave(_ samples: [Sample], _ base: Double, _ tilt: Double, _ amp: Double, _ ph: Double, _ bob: Double) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 20, y: 200))
            for s in samples {
                let y = bob + tilt * s.delta + amp * sin(s.primary + ph) + amp * 0.35 * sin(s.secondary - ph*1.5)
                p.addLine(to: CGPoint(x: s.axis, y: base + strength*y))
            }
            p.addLine(to: CGPoint(x: 120, y: 200))
            p.closeSubpath()
            return p
        }
        liquid.fill(wave(far, low ? 130 : 108, 0.22*sin(a+1.4), 4.4, 2*a+1.3, 2.5*sin(a+2.4)), with: .color(ink.back))
        liquid.fill(wave(near, low ? 134 : 112, 0.17*sin(a+0.6), 3.2, -2*a, 3*sin(a+1.2)), with: .color(ink.front))
        if moving && !low {
            for (offset, x, vx, vy, radius) in drops {
                let s = (t - offset + 1.92).truncatingRemainder(dividingBy: 1.92)
                if s > 0.5 { continue }
                let r = radius * (1 - 0.8*s)
                let rect = CGRect(x: x + vx*s - r, y: 108 + vy*s + 95*s*s - r, width: 2*r, height: 2*r)
                liquid.opacity = 0.9 * (1 - 2*s)
                liquid.fill(Path(ellipseIn: rect), with: .color(ink.drop))
            }
        }
        ctx.stroke(rim, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    static func bar(_ ctx: inout GraphicsContext, _ time: Double, _ ink: FlaskInk, amount: Double, moving: Bool) {
        ctx.translateBy(x: 0, y: -168)
        ctx.fill(capsule, with: .color(Color(white: 13.0 / 255)))
        var liquid = ctx
        liquid.clip(to: capsule)
        let ps: Double = moving && amount > 0 && amount < 1 ? sqrt(sin(Double.pi * amount)) : 0
        let ph = tau * time / 0.96
        func layer(_ points: [Sample], _ offset: Double, _ amplitude: Double, _ phase: Double) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: 170))
            for s in points {
                let dx = sin(s.primary + phase) + 0.4*sin(s.secondary - phase*1.4)
                p.addLine(to: CGPoint(x: 4 + amount*192 + ps*(offset + amplitude*dx), y: s.axis))
            }
            p.addLine(to: CGPoint(x: 0, y: 212))
            p.closeSubpath()
            return p
        }
        liquid.fill(layer(rear, 5, 3.6, -ph+1.3), with: .color(ink.back))
        liquid.fill(layer(edge, 0, 2.6, ph), with: .color(ink.front))
        ctx.stroke(capsule, with: .color(.white), lineWidth: 2.5)
    }
}

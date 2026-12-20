import Foundation

enum BloomFlowTheme: String, CaseIterable, Identifiable {
    case aurora, nebula, ocean, sunset, original

    var id: String { rawValue }

    func title(english: Bool) -> String {
        switch self {
        case .aurora: return "Aurora"
        case .nebula: return english ? "Nebula" : "Nebulosa"
        case .ocean: return english ? "Ocean" : "Océano"
        case .sunset: return english ? "Sunset" : "Atardecer"
        case .original: return "Original"
        }
    }

    var palette: BloomFlowPalette? {
        switch self {
        case .aurora:
            return BloomFlowPalette(shadow: 0x191631, lights: [0x8351DF, 0x466FE7, 0xD864BD, 0x7653C9])
        case .nebula:
            return BloomFlowPalette(shadow: 0x23152D, lights: [0x803EC6, 0xA63A95, 0xE65BBA, 0x654DCC])
        case .ocean:
            return BloomFlowPalette(shadow: 0x0E2032, lights: [0x1E62C6, 0x1795AB, 0x42CCBA, 0x3C59B3])
        case .sunset:
            return BloomFlowPalette(shadow: 0x281A26, lights: [0x6144A7, 0xD04E5F, 0xED8B4D, 0xA74590])
        case .original:
            return nil
        }
    }
}

struct BloomFlowPalette {
    let shadow: UInt32
    let lights: [UInt32]
}

struct BloomFlowPreferences: Equatable {
    static let enabledDefault = true
    static let themeDefault = BloomFlowTheme.aurora
    static let intensityDefault = 0.65
    static let speedDefault = 0.25

    var enabled = enabledDefault
    var theme = themeDefault
    var intensity = intensityDefault
    var speed = speedDefault

    var homeTheme: BloomFlowTheme {
        enabled && BloomFlowMath.unit(intensity) > 0 ? theme : .original
    }
}

struct BloomFlowClock {
    private var elapsed: TimeInterval = 0
    private var anchor: TimeInterval = 0
    private(set) var rate: Double = 0

    func phase(at time: TimeInterval) -> TimeInterval {
        elapsed + max(0, time - anchor) * rate
    }

    mutating func setRate(_ next: Double, at time: TimeInterval) {
        guard next != rate else { return }
        elapsed = phase(at: time)
        anchor = time
        rate = next
    }
}

enum BloomFlowMath {
    static let framesPerSecond = 20.0
    static let canvasLimit: CGFloat = 216

    static func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }

    static func targetRate(theme: BloomFlowTheme, speed: Double, intensity: Double,
                           visible: Bool, sceneActive: Bool, reduceMotion: Bool, lowPower: Bool) -> Double {
        let speed = unit(speed)
        guard theme != .original, visible, sceneActive, !reduceMotion, !lowPower,
              speed > 0, unit(intensity) > 0 else { return 0 }
        return 0.35 + 2.4 * speed
    }

    static func raster(for size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return .zero }
        let scale = min(1, canvasLimit / max(size.width, size.height))
        return CGSize(width: max(1, (size.width * scale).rounded()),
                      height: max(1, (size.height * scale).rounded()))
    }

    struct Light {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
        let angle: Double
        let blend: Double
        let strength: Double
    }

    static func light(_ index: Int, phase: TimeInterval) -> Light {
        let bias = Double(index) * 1.76
        let places: [(Double, Double)] = [(0.16, 0.17), (0.86, 0.36), (0.27, 0.69), (0.76, 0.91)]
        let center = places[index]
        let x = center.0 + 0.16 * sin(phase * 0.205 + bias) + 0.061 * cos(phase * 0.31 - bias)
        let y = center.1 + 0.098 * cos(phase * 0.174 - bias) + 0.045 * sin(phase * 0.259 + bias)
        return Light(x: x, y: y,
                     width: 0.77 + 0.17 * sin(phase * 0.158 + bias),
                     height: 0.49 + 0.10 * cos(phase * 0.133 + bias),
                     angle: 0.40 * sin(phase * 0.116 - bias),
                     blend: 0.16 + 0.15 * sin(phase * 0.147 + bias),
                     strength: 0.83 + 0.14 * cos(phase * 0.121 + bias))
    }
}

import Foundation

/// Fixed-camera test card. Three parallel planes in a perspective frustum.
/// Samples are independent of wall time. No screen capture or game clock.
struct BloomMetalScene {
    static let near: Float = 0.1
    static let far: Float = 20
    static let verticalFOV: Float = 60
    static let step: Float = 1 / 60
    let width: Int
    let height: Int
    let jitter: SIMD2<Float>
    let color: [SIMD4<UInt8>]
    let depth: [Float]
    let motion: [SIMD2<UInt16>]

    // World-space disc translates by eight projected pixels per step at z = 3.
    // Inverse perspective uses the same vertical FOV and aspect as the interpolator.
    init(portrait: Bool, time: Float, jitter: SIMD2<Float> = .zero, aa: Bool = true) {
        let w = portrait ? 192 : 320
        let h = portrait ? 320 : 192
        width = w
        height = h
        self.jitter = jitter
        let focal = Float(h) * 0.5 / tan(Self.verticalFOV * .pi / 360)
        let center = (time - 0.5) * 8
        let radius = Float(min(w, h)) * 0.265 * 3 / focal
        let dx: Float = 3 / focal
        let offsets: [SIMD2<Float>] = aa
            ? [SIMD2(-0.25,-0.25), SIMD2(0.25,-0.25), SIMD2(-0.25,0.25), SIMD2(0.25,0.25)]
            : [.zero]
        let planeDepth = [Float(8), 3, 2].map { z in
            Self.far / (Self.far - Self.near) * (1 - Self.near / z)
        }
        func layer(_ p: SIMD2<Float>) -> Int {
            if abs(p.x - 23) < 2 && abs(p.y) < 75 { return 2 }
            let x = (p.x - center) * dx
            let y = p.y * dx
            return x*x + y*y < radius*radius ? 1 : 0
        }
        func shade(_ p: SIMD2<Float>) -> SIMD3<Float> {
            switch layer(p) {
            case 2: return SIMD3(249, 210, 122)
            case 1:
                let x = ((p.x - center) * dx) / radius
                let y = p.y * dx / radius
                if abs(x + y * 0.45) < 0.055 || x*x + y*y > 0.88 {
                    return SIMD3(212, 252, 248)
                }
                return SIMD3(43, 180 - 46*y, 191 + 45*x)
            default:
                let a = Int(floor(p.x / 12)) + Int(floor(p.y / 12))
                return a.isMultiple(of: 2) ? SIMD3(21, 29, 54) : SIMD3(48, 56, 87)
            }
        }
        var pixels = [SIMD4<UInt8>]()
        var z = [Float]()
        var vectors = [SIMD2<UInt16>]()
        pixels.reserveCapacity(w*h)
        z.reserveCapacity(w*h)
        vectors.reserveCapacity(w*h)
        for y in 0..<h {
            for x in 0..<w {
                let p = SIMD2(Float(x-w/2) + 0.5, Float(y-h/2) + 0.5) + jitter
                let surface = layer(p)
                var rgb = SIMD3<Float>.zero
                for offset in offsets { rgb += shade(p + offset) }
                rgb /= Float(offsets.count)
                pixels.append(SIMD4(UInt8(rgb.x), UInt8(rgb.y), UInt8(rgb.z), 255))
                z.append(planeDepth[surface])
                // RG16Float binary16 encoding for (-8,0) px, current -> previous.
                // Background and foreground occluder are stationary. Exclude jitter.
                vectors.append(SIMD2(surface == 1 ? 0xc800 : 0, 0))
            }
        }
        color = pixels
        depth = z
        motion = vectors
    }
}

// Offline image comparison only. Compare equal-size RGB planes in display space,
// skipping alpha. A lower value can still hide local errors around an occlusion.
enum BloomMetalComparison {
    static func meanRGBError(_ image: Data, _ reference: Data) -> Double? {
        guard image.count == reference.count, image.count > 0, image.count % 4 == 0,
              image.count <= 640 * 384 * 4 else { return nil }
        var sum = 0
        for (offset, pair) in zip(image, reference).enumerated() where offset % 4 != 3 {
            sum += abs(Int(pair.0) - Int(pair.1))
        }
        return Double(sum) / Double(image.count / 4 * 3)
    }
}

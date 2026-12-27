#if os(macOS)
import Foundation
import Metal

/// Explicitly invoked on Apple silicon only. This is not an iPhone benchmark.
@main struct AppleSmoke {
    static func main() throws {
        guard let gpu = MTLCreateSystemDefaultDevice() else {
            print("SKIP: no Metal device")
            return
        }
        let caps = BloomMetal.Device.probe(gpu)
        for mode in BloomMetal.Effect.allCases where mode != .off {
            guard caps.supports(mode) && BloomMetal.Budget.current.allows(mode) else {
                print("SKIP \(mode): API or resource policy")
                continue
            }
            for portrait in [false, true] {
                try autoreleasepool {
                    let renderer = try BloomMetalRenderer(mode, portrait: portrait, cancelled: { false })
                    let sample = try renderer.run()
                    let scale = mode == .interpolation ? 1 : 2
                    precondition(sample.width == sample.referenceWidth * scale)
                    precondition(sample.height == sample.referenceHeight * scale)
                    precondition(sample.rgba.count == sample.width * sample.height * 4)
                    precondition(sample.real == (mode == .temporal ? 4 : (mode == .interpolation ? 2 : 1)))
                    precondition(sample.generated == (mode == .interpolation ? 1 : 0))
                    precondition((sample.midpointError != nil) == (mode == .interpolation))
                    if mode == .nearest {
                        for y in 0..<sample.height {
                            for x in 0..<sample.width {
                                let src = ((y/2) * sample.referenceWidth + (x/2)) * 4
                                let dst = (y * sample.width + x) * 4
                                for c in 0..<3 {
                                    precondition(sample.rgba[dst+c] == sample.reference[src+c])
                                }
                            }
                        }
                    }
                    print("Completed \(mode) \(sample.width)×\(sample.height) · inspect quality on iPhone")
                }
            }
        }
    }
}
#endif

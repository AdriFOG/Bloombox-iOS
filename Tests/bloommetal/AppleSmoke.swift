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
        // Exercise the live renderer offscreen. Only the real MTKView adapter
        // can measure presentation. Never publish an FPS value from this test.
        if BloomMetal.Budget.current.allows(.interpolation) {
            for mode in BloomMetalPacer.Mode.allCases where !mode.paired || caps.interpolation {
                let engine = try BloomMetalLiveGPU(mode: mode)
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                    width: 320, height: 192, mipmapped: false)
                d.usage = .renderTarget
                d.storageMode = .shared
                guard let output = engine.device.makeTexture(descriptor: d) else {
                    throw BloomMetalLiveGPU.Failure.allocation
                }
                var pacer = BloomMetalPacer(mode)
                var previous: [UInt8]?
                var kinds: [BloomMetalFPS.Kind] = []
                for index in 0..<9 {
                    let time = Double(index) / Double(mode.requested)
                    let action = pacer.next(time)
                    if action == .idle { continue }
                    let work = try engine.encode(action, at: time, destination: output)
                    work.command.commit()
                    work.command.waitUntilCompleted()
                    precondition(work.command.status == .completed)
                    guard let kind = work.kind else { continue }
                    var pixels = [UInt8](repeating: 0, count: 320*192*4)
                    pixels.withUnsafeMutableBytes { bytes in
                        output.getBytes(bytes.baseAddress!, bytesPerRow: 320*4,
                                        from: MTLRegionMake2D(0, 0, 320, 192), mipmapLevel: 0)
                    }
                    precondition(pixels[0] != pixels[(96*320+183)*4])
                    if kind == .repeated { precondition(previous == pixels) }
                    kinds.append(kind)
                    previous = pixels
                }
                precondition(kinds.contains(.native))
                precondition(kinds.contains(.generated) == mode.paired)
                precondition(kinds.contains(.repeated) == (mode == .repeat30))
                print("Completed offline renderer test", mode)
            }
        }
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

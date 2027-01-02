import Foundation

@main struct SceneTests {
    static func main() {
        let base = Data([0, 32, 50, 255, 60, 70, 80, 255])
        assert(BloomMetalComparison.meanRGBError(base, base) == 0)
        assert(BloomMetalComparison.meanRGBError(base, Data([6, 32, 50, 0, 60, 70, 80, 0])) == 1)
        assert(BloomMetalComparison.meanRGBError(base, Data()) == nil)
        assert(BloomMetalComparison.meanRGBError(Data(), Data()) == nil)
        for portrait in [false, true] {
            let a = BloomMetalScene(portrait: portrait, time: 0)
            let b = BloomMetalScene(portrait: portrait, time: 1)
            let mid = BloomMetalScene(portrait: portrait, time: 0.5)
            let j = BloomMetalScene(portrait: portrait, time: 1, jitter: SIMD2(0.25, -0.25), aa: false)
            assert(a.width == (portrait ? 192 : 320) && a.width * a.height == 61440)
            assert(b.color.count == b.depth.count && b.depth.count == b.motion.count)
            assert(a.color != b.color && mid.color != a.color && mid.color != b.color)
            assert(j.color != b.color && b.depth.allSatisfy { $0 >= 0 && $0 <= 1 })
            let midpoint = mid.color.withUnsafeBytes { Data($0) }
            let prior = a.color.withUnsafeBytes { Data($0) }
            let next = b.color.withUnsafeBytes { Data($0) }
            assert(BloomMetalComparison.meanRGBError(midpoint, prior)! > 0)
            assert(BloomMetalComparison.meanRGBError(midpoint, next)! > 0)
            let c = b.height / 2 * b.width + b.width / 2
            assert(b.depth[c+23] < b.depth[c] && b.depth[c] < b.depth[c+85])
            assert(b.motion[c+23] == .zero && b.motion[c+85] == .zero)
            assert(b.motion[c] == SIMD2<UInt16>(0xc800, 0))
            var count = 0
            for i in b.motion.indices where b.motion[i].x != 0 {
                assert(i % b.width >= 8)
                if a.motion[i-8].x != 0 && [-1, 1, -b.width, b.width].allSatisfy({ b.motion[i+$0].x != 0 }) {
                    // Compare interiors away from the static post.
                    assert(a.color[i-8] == b.color[i])
                    count += 1
                }
            }
            assert(count > 6000)
        }
        print("BloomMetal perspective, motion, disocclusion and orientation OK")
    }
}

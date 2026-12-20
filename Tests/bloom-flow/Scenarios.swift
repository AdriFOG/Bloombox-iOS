import Foundation

func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.000001 }

let defaults = BloomFlowPreferences()
assert(defaults.enabled && defaults.theme == .aurora && defaults.homeTheme == .aurora)
assert(close(defaults.intensity, 0.65) && close(defaults.speed, 0.25))
var preferences = defaults
preferences.enabled = false
assert(preferences.homeTheme == .original && preferences.theme == .aurora)
preferences.enabled = true
preferences.theme = .ocean
preferences.intensity = 0
assert(preferences.homeTheme == .original && preferences.theme == .ocean)
assert(BloomFlowTheme.allCases.count == 5 && BloomFlowTheme.original.palette == nil)
assert(Set(BloomFlowTheme.allCases.compactMap { $0.palette?.shadow }).count == 4)
assert(BloomFlowTheme.allCases.compactMap(\.palette).allSatisfy { Set($0.lights).count == 4 })

func rate(_ theme: BloomFlowTheme = .aurora, _ speed: Double = 0.25, _ intensity: Double = 0.65,
          visible: Bool = true, scene: Bool = true, reduce: Bool = false, low: Bool = false) -> Double {
    BloomFlowMath.targetRate(theme: theme, speed: speed, intensity: intensity, visible: visible,
                             sceneActive: scene, reduceMotion: reduce, lowPower: low)
}
assert(close(rate(), 0.95))
let firstLight = BloomFlowMath.light(0, phase: 0)
let movedLight = BloomFlowMath.light(0, phase: rate() * 2)
assert(abs(firstLight.x - movedLight.x) > 0.04)
assert(rate(.original) == 0 && rate(.aurora, 0) == 0 && rate(.aurora, 0.25, 0) == 0)
assert(rate(visible: false) == 0 && rate(scene: false) == 0 && rate(reduce: true) == 0 && rate(low: true) == 0)
assert(rate(.aurora, .nan) == 0 && rate(.aurora, .infinity) == 0)
assert(rate(.aurora, 1) > rate() && rate(.aurora, 1.1) == rate(.aurora, 1))

var clock = BloomFlowClock()
clock.setRate(rate(), at: 100)
assert(close(clock.phase(at: 110), 9.5))
clock.setRate(rate(.aurora, 1), at: 110)
assert(close(clock.phase(at: 110), 9.5))
assert(close(clock.phase(at: 120), 37))
clock.setRate(0, at: 120)
assert(close(clock.phase(at: 990), 37))
clock.setRate(rate(), at: 990)
assert(close(clock.phase(at: 990), 37) && close(clock.phase(at: 1000), 46.5))
clock.setRate(rate(), at: 1000)
assert(close(clock.phase(at: 1001), 47.45))

assert(BloomFlowMath.framesPerSecond <= 24)
assert(BloomFlowMath.raster(for: .zero) == .zero)
for surface in [CGSize(width: 320, height: 548), CGSize(width: 430, height: 932),
                CGSize(width: 1024, height: 1366), CGSize(width: 120, height: 80), CGSize(width: 932, height: 430)] {
    let raster = BloomFlowMath.raster(for: surface)
    assert(max(raster.width, raster.height) <= BloomFlowMath.canvasLimit)
    assert(raster.width <= surface.width && raster.height <= surface.height)
    assert(abs(raster.width / raster.height - surface.width / surface.height) < 0.015)
}
for index in 0..<4 {
    for time in stride(from: 0.0, through: 200.0, by: 0.125) {
        let a = BloomFlowMath.light(index, phase: time)
        let b = BloomFlowMath.light(index, phase: time + 1.0 / BloomFlowMath.framesPerSecond)
        assert(a.width > 0 && a.height > 0)
        assert(a.blend >= 0 && a.blend <= 1)
        assert(a.strength > 0 && a.strength < 1)
        assert(abs(a.x - b.x) < 0.004 && abs(a.y - b.y) < 0.003 && abs(a.blend - b.blend) < 0.003)
    }
}
print("PASS: BloomFlow defaults, disable/Original, clock continuity, pause rules, resolution and smooth light curves")

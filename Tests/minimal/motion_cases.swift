// Run against the platform-independent curve functions in BloomBoxMinimalMotion.
import Foundation

func close(_ left: CGFloat, _ right: CGFloat) -> Bool { abs(left - right) < 0.0001 }
assert(close(CGFloat(MinimalMotion.iconStagger) * 1000, 65))
for range: CGFloat in [62, 137, 310, 680] {
    assert(MinimalMotion.flickDestination(range: range, translation: 20, predicted: 115) == true)
    assert(MinimalMotion.flickDestination(range: range, translation: -20, predicted: -115) == false)
    assert(MinimalMotion.flickDestination(range: range, translation: 6, predicted: 115) == nil)
    assert(MinimalMotion.flickDestination(range: range, translation: 20, predicted: 26) == nil)
    assert(MinimalMotion.flickDestination(range: range, translation: 20, predicted: -115) == nil)
    assert(MinimalMotion.resistedTravel(0, range: range) == 0)
    assert(MinimalMotion.resistedTravel(range, range: range) == range)
    assert(MinimalMotion.resistedTravel(-0.01, range: range) > -0.01)
    assert(MinimalMotion.resistedTravel(range + 0.01, range: range) < range + 0.01)
    assert(MinimalMotion.resistedTravel(-100_000, range: range) > -8)
    assert(MinimalMotion.resistedTravel(range + 100_000, range: range) < range + 16)
    assert(MinimalMotion.boundedTravel(-100, range: range) == -8)
    assert(MinimalMotion.boundedTravel(range + 100, range: range) == range + 16)
    let input = stride(from: -200, through: Int(range) + 200, by: 2)
    let output = input.map { MinimalMotion.resistedTravel(CGFloat($0), range: range) }
    assert(output == output.sorted())
    assert(!MinimalMotion.shouldOpen(wasOpen: false, start: 0, range: range, translation: range * 0.24, predicted: range * 0.24))
    assert(MinimalMotion.shouldOpen(wasOpen: false, start: 0, range: range, translation: range * 0.26, predicted: range * 0.26))
    assert(!MinimalMotion.shouldOpen(wasOpen: true, start: 1, range: range, translation: -range * 0.26, predicted: -range * 0.26))
    assert(MinimalMotion.shouldOpen(wasOpen: false, start: 0.2, range: range, translation: 0, predicted: range * 0.3))
    assert(!MinimalMotion.shouldOpen(wasOpen: true, start: 0.8, range: range, translation: 0, predicted: -range * 0.3))
}
assert(MinimalMotion.boundedTravel(90, range: 0) == 0)

// Last direction wins even before crossing the original touch position.
assert(MinimalMotion.flickDestination(range: 500, translation: 85, predicted: -270, velocity: -720) == false)
assert(MinimalMotion.flickDestination(range: 500, translation: -85, predicted: 270, velocity: 720) == true)
assert(MinimalMotion.flickDestination(range: 500, translation: 0, predicted: -300, velocity: -610) == false)
assert(MinimalMotion.flickDestination(range: 500, translation: 30, predicted: 32, velocity: 4) == nil)
assert(MinimalMotion.initialVelocity(pointsPerSecond: 1500, remaining: 300) == 5)
assert(MinimalMotion.initialVelocity(pointsPerSecond: -1500, remaining: -300) == 5)
assert(MinimalMotion.initialVelocity(pointsPerSecond: 3000, remaining: 300) == 10)
assert(MinimalMotion.initialVelocity(pointsPerSecond: 1500, remaining: 2) == 24)
assert(MinimalMotion.initialVelocity(pointsPerSecond: -1500, remaining: 10) == 0)
assert(MinimalMotion.initialVelocity(pointsPerSecond: 1500, remaining: 0) == 0)
assert(MinimalMotion.initialVelocity(pointsPerSecond: .infinity, remaining: 100) == 0)

for height: CGFloat in [135, 260, 430, 630] {
    func alpha(_ index: Int, _ progress: CGFloat) -> CGFloat {
        MinimalMotion.iconReveal(index: index, panelProgress: progress,
                                 gridHeight: 77 + (height - 77) * progress,
                                 tileHeight: 76, rowSpacing: 14, topInset: 1)
    }
    for index in 0..<32 {
        let samples = (0...100).map { alpha(index, CGFloat($0) / 100) }
        assert(samples == samples.sorted())
        assert(samples[0] == (index < 4 ? 1 : 0))
        assert(samples.last == 1)
    }
    for step in 1..<100 {
        let p = CGFloat(step) / 100
        assert(alpha(4, p) >= alpha(5, p) && alpha(5, p) >= alpha(6, p) && alpha(6, p) >= alpha(7, p))
    }
}
print("PASS: exact drag, bounded resistance, release thresholds, and ordered icon reveals")

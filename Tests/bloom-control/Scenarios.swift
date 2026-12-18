import Foundation

assert(BloomControlMotion.fps <= 24)
assert(BloomControlMotion.specialPeriod == 7)
assert(BloomControlMotion.symbols(at: 0) == 0)
assert(BloomControlMotion.symbols(at: 3) == 1)
assert(BloomControlMotion.symbols(at: 7) == 0)
assert(BloomControlMotion.symbols(at: 10) == 1)

for i in 0..<4 {
    assert(abs(BloomControlMotion.wifi(i, at: 0) - 0.2) < 0.0001)
    assert(abs(BloomControlMotion.wifi(i, at: 3.8) - 0.2) < 0.0001)
}
assert(BloomControlMotion.wifi(0, at: 0.24) > BloomControlMotion.wifi(1, at: 0.24))
assert(BloomControlMotion.wifi(1, at: 0.50) > BloomControlMotion.wifi(2, at: 0.50))
assert(BloomControlMotion.wifi(2, at: 0.75) > BloomControlMotion.wifi(3, at: 0.75))
assert(BloomControlMotion.wifi(3, at: 1.2) > 0.8)

for t in stride(from: 0.0, through: 28, by: 0.02) {
    let pulse = BloomControlMotion.shield(at: t)
    assert((0.92...1.15).contains(pulse.scale))
    assert((0...0.38).contains(pulse.opacity))
    for i in 0..<4 { assert((0...0.68).contains(BloomControlMotion.spark(i, at: t))) }
}
assert(BloomControlMotion.shield(at: 0).opacity == 0)
assert(BloomControlMotion.shield(at: 0.85).scale > 1.03)
assert(BloomControlMotion.shield(at: 0.95).opacity > 0.1)
assert(BloomControlMotion.shield(at: 4).opacity == 0)
assert(BloomControlMotion.wave(x: 0, line: 0, at: 1) == 0)
assert(abs(BloomControlMotion.wave(x: 1, line: 0, at: 1)) < 0.001)
print("PASS: gated artwork curves, ascending Wi-Fi, irregular sparks, shield rebound and seven-second morph")

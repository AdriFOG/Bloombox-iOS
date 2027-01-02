import Foundation

@main struct FPSTests {
    typealias Meter = BloomMetalFPS
    typealias Pacer = BloomMetalPacer
    static func test(_ frequency: Int) {
        var meter = Meter()
        let session = meter.connect(at: 10)
        for i in 0..<frequency {
            let t = 10 + Double(i) / Double(frequency)
            meter.simulate(at: t)
            meter.completed(session, at: t + 0.001, generated: true)
            let a = meter.submit(.native, at: t+0.002, simulated: t)!
            let b = meter.submit(.generated, at: t+0.003)!
            assert(b.number > a.number)
            let mid = t + 0.004 + 0.5 / Double(frequency)
            meter.presented(b, time: mid, received: mid+0.01)
            meter.presented(a, time: t+0.004, received: mid+0.012)
            meter.presented(a, time: t+0.004, received: mid+0.013)
        }
        assert(meter.read(at: 10.8) == nil)
        let result = meter.read(at: 11.1)!
        assert(result.simulated == frequency && result.rendered == frequency && result.produced == frequency)
        assert(result.native == frequency && result.generated == frequency && result.total == frequency * 2)
        assert(abs(result.nativeLatencyMS! - 4) < 0.0001)
        assert(abs(result.intervalMS! - 500 / Double(frequency)) < 0.0001)
        assert(meter.read(at: 12.2)!.total == 0)
    }

    static func schedule(_ mode: Pacer.Mode, hz: Int) -> (Int, Int, Int) {
        var pacer = Pacer(mode)
        var real = 0, generated = 0, missed = 0
        for i in 0..<(hz*2) {
            let action = pacer.next(Double(i)/Double(hz))
            guard i >= hz else { continue }
            switch action {
            case .native(let skip): real += 1; if skip { missed += 1 }
            case .repeatFrame: assertionFailure("Unexpected repeat")
            case .midpoint: generated += 1
            default: break
            }
        }
        return (real, generated, missed)
    }

    // Integrate the live pacer with the event ledger. All synthetic submits
    // below receive an explicit callback, except deliberately omitted slots.
    static func playback(_ mode: Pacer.Mode, _ hz: Int) -> Meter.Reading {
        var pacer = Pacer(mode), meter = Meter()
        let id = meter.connect(at: 0)
        for i in 0..<(hz * 2) {
            let time = Double(i) / Double(hz)
            let kind: Meter.Kind
            switch pacer.next(time) {
            case .idle: continue
            case .prime:
                meter.simulate(at: time)
                meter.completed(id, at: time + 0.001, generated: false)
                continue
            case .native(let skip):
                if skip { meter.skipped(at: time) }
                meter.simulate(at: time)
                meter.completed(id, at: time + 0.001, generated: mode.paired)
                kind = .native
            case .midpoint: kind = .generated
            case .repeatFrame: kind = .repeated
            }
            let ticket = meter.submit(kind, at: time + 0.0005)!
            meter.presented(ticket, time: time + 0.003, received: time + 0.004)
        }
        return meter.read(at: 2.1)!
    }

    static func main() {
        let suite = "FPS." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        assert(!BloomMetalHUDPreference.enabled("a", in: defaults))
        BloomMetalHUDPreference.set(true, for: "a", in: defaults)
        assert(BloomMetalHUDPreference.enabled("a", in: defaults))
        assert(!BloomMetalHUDPreference.enabled("b", in: defaults))
        BloomMetalHUDPreference.set(false, for: "a", in: defaults)
        assert(!BloomMetalHUDPreference.enabled("a", in: defaults))
        let limited = playback(.pair60, 60)
        assert(limited.native == 60 && limited.produced == 60 && limited.generated == 0)
        assert(limited.total == 60 && limited.skipped == 60 && limited.discarded == 0)
        let full = playback(.pair60, 120)
        assert(full.native == 60 && full.generated == 60 && full.total == 120)
        let repeatTest = playback(.repeat30, 60)
        assert(repeatTest.native == 30 && repeatTest.generated == 0 && repeatTest.repeated == 30)
        assert(repeatTest.total == 60 && repeatTest.rendered == 30 && repeatTest.produced == 0)
        test(30)
        test(60)
        assert(schedule(.pair60, hz: 120) == (60, 60, 0))
        assert(schedule(.pair60, hz: 60) == (60, 0, 60))
        assert(schedule(.pair30, hz: 60) == (30, 30, 0))
        assert(schedule(.native60, hz: 120) == (60, 0, 0))
        var meter = Meter()
        let first = meter.connect(at: 0)
        let native = meter.submit(.native, at: 0.05)!
        let repeated = meter.submit(.repeated, at: 0.07)!
        let lost = meter.submit(.generated, at: 0.1)!
        let pending = meter.submit(.native, at: 0.15)!
        let duplicate = meter.submit(.generated, at: 0.08)!
        meter.presented(native, time: 0.06, received: 0.065)
        meter.presented(repeated, time: 0.09, received: 0.1)
        meter.presented(duplicate, time: 0.09, received: 0.11)
        meter.presented(lost, time: 0, received: 0.13)
        meter.skipped(at: 0.14)
        let sample = meter.read(at: 1.1)!
        assert(sample.total == 2 && sample.native == 1 && sample.generated == 0 && sample.repeated == 1)
        assert(sample.discarded == 1 && sample.unconfirmed == 1 && sample.skipped == 1)
        assert(sample.nativeLatencyMS == nil)
        _ = meter.read(at: 1.8)
        meter.presented(pending, time: 1.7, received: 1.9)
        assert(meter.read(at: 2.1)!.unconfirmed == 1 && meter.read(at: 2.1)!.total == 0)
        let old = meter.submit(.generated, at: 2.2)!
        meter.disconnect()
        assert(meter.read(at: 4) == nil && meter.submit(.native, at: 4) == nil)
        let second = meter.connect(at: 5)
        assert(second != first)
        meter.completed(first, at: 5.1, generated: true)
        meter.presented(old, time: 5.1, received: 5.2)
        let after = meter.submit(.native, at: 5.1)!
        assert(after.number > old.number)
        meter.presented(after, time: .nan, received: 5.2)
        let fresh = meter.read(at: 6.2)!
        assert(fresh.total == 0 && fresh.rendered == 0 && fresh.intervalMS == nil)
        // Exercise all combinations of user opt-in, activity, accessibility and system limits.
        for mask in 0..<64 {
            let ok = Pacer.allowed(enabled: mask & 1 != 0, active: mask & 2 != 0,
                                   reduceMotion: mask & 4 != 0, lowPower: mask & 8 != 0,
                                   hot: mask & 16 != 0, memoryWarning: mask & 32 != 0)
            assert(ok == (mask == 3))
        }
        print("FPS: 30+30, 60+60, 60 Hz limit, repeats, drops, late callbacks, reconnect and power gates OK")
    }
}

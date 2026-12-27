import Foundation

@main struct Tests {
    @MainActor static func main() {
        typealias BM = BloomMetal
        let suite = "BloomMetal.Tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func scope(_ id: String = "u", _ folder: String = "c", _ version: String = "1",
                   _ path: String = "private/a", _ stamp: Double = 0) -> BM.Scope {
            .init(profile: id, installation: path, bundle: "org.example", version: version,
                  container: folder, installed: Date(timeIntervalSinceReferenceDate: stamp))
        }
        let original = BM.Profile()
        let selected = BM.Profile(preview: .interpolation, preset: .integer)
        assert(BM.Profile.read(scope(), in: defaults) == original)
        selected.save(scope(), in: defaults)
        assert(BM.Profile.read(scope(), in: defaults) == selected)
        for other in [scope("v"), scope("u","d"), scope("u","c","2"),
                      scope("u","c","1","shared/a"), scope("u","c","1","private/a",1)] {
            assert(BM.Profile.read(other, in: defaults) == original)
        }
        assert(scope("").key == nil && scope("u", "").key == nil)
        assert(scope("x.y","z").key != scope("x","y.z").key)
        defaults.set(Data("bad".utf8), forKey: scope().key!)
        assert(BM.Profile.read(scope(), in: defaults) == original)
        original.save(scope(), in: defaults)
        assert(defaults.object(forKey: scope().key!) == nil)
        let id = "com.libretro.RetroArchiOS11"
        assert(BM.Adapter.guest(bundleID: id, schemes: ["retroarch"], visible: true) == .retroArchGuide)
        assert(BM.Adapter.guest(bundleID: id, schemes: [], visible: true) == .none)
        assert(BM.Adapter.guest(bundleID: id, schemes: ["retroarch"], visible: false) == .none)
        assert(BM.Adapter.guest(bundleID: id + ".fake", schemes: ["retroarch"], visible: true) == .none)

        let gpu = BM.Device(metal: true, spatial: true, temporal: true, interpolation: true)
        func plan(_ adapter: BM.Adapter, _ profile: BM.Profile, _ device: BM.Device,
                  hot: Bool = false, low: Bool = false, memory: Bool = false, recovering: Bool = false) -> BM.Plan {
            .resolve(adapter: adapter, profile: profile, device: device,
                     budget: .init(hot: hot, lowPower: low, memoryPressure: memory), recovering: recovering)
        }
        for effect in BM.Effect.allCases {
            let profile = BM.Profile(preview: effect)
            assert(plan(.none, profile, gpu) == .bypass)
            assert(plan(.retroArchGuide, profile, gpu) == .bypass)
            assert(plan(.ownScene, profile, .init()) == .bypass)
            assert(plan(.ownScene, profile, gpu, recovering: true) == .bypass)
            assert(plan(.ownScene, profile, gpu, hot: true) == .bypass)
            assert(plan(.ownScene, profile, gpu, memory: true) == .bypass)
            assert(plan(.ownScene, profile, gpu) == (effect == .off ? .bypass : .render(effect)))
        }
        assert(plan(.ownScene, selected, .init(metal: true, temporal: true)) == .bypass)
        assert(plan(.ownScene, selected, gpu, low: true) == .bypass)
        assert(plan(.retroArchGuide, selected, gpu) == .guide(.integer))
        let gate = BM.Guard(defaults: defaults)
        let token = gate.begin()!
        gate.rearm()
        gate.finish(UUID(), success: true)
        assert(gate.busy && gate.begin() == nil)
        gate.finish(token, success: false)
        let restarted = BM.Guard(defaults: defaults)
        assert(restarted.blocked && restarted.begin() == nil)
        restarted.rearm()
        restarted.finish(restarted.begin()!, success: true)
        assert(!restarted.blocked && !restarted.busy)
        print("BloomMetal policy, isolation and recovery OK")
    }
}

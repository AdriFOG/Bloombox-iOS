import Foundation

@main
struct EngineChecks {
    @MainActor static func main() async throws {
        typealias Budget = BloomPerformanceBudget
        let gib: UInt64 = 1 << 30
        let suite = "BloomPerformanceTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = NotificationCenter()
        var thermal = ProcessInfo.ThermalState.nominal
        var savingPower = false
        var applied = [Budget]()
        func engine() -> BloomPerformanceEngine {
            BloomPerformanceEngine(defaults: defaults, center: center, resolve: {
                Budget.resolve(mode: $0, memoryBytes: 6 * gib, thermal: thermal, lowPower: savingPower)
            }, apply: { applied.append($0) })
        }
        let instance = engine()
        precondition(instance.mode == .smart && instance.budget == Budget(cacheMiB: 64, neighbors: 2, focusDelayMs: 180))
        instance.select(.maximum)
        precondition(instance.budget.focusDelayMs == 120)
        instance.select(.balanced)
        precondition(instance.budget == Budget(cacheMiB: 40, neighbors: 1, focusDelayMs: 320))
        instance.select(.saving)
        precondition(instance.budget.neighbors == 0 && engine().mode == .saving)
        instance.select(.maximum)

        func expect(_ notice: Notification.Name, _ expected: Budget) async throws {
            center.post(name: notice, object: nil)
            for _ in 0..<100 where instance.budget != expected {
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            precondition(instance.budget == expected && applied.last == expected)
        }
        let off = Budget(cacheMiB: 16, neighbors: 0, focusDelayMs: 0)
        thermal = .fair
        try await expect(ProcessInfo.thermalStateDidChangeNotification, Budget(cacheMiB: 40, neighbors: 1, focusDelayMs: 320))
        thermal = .serious
        try await expect(ProcessInfo.thermalStateDidChangeNotification, off)
        thermal = .critical
        try await expect(ProcessInfo.thermalStateDidChangeNotification, Budget(cacheMiB: 8, neighbors: 0, focusDelayMs: 0))
        thermal = .nominal
        savingPower = true
        try await expect(.NSProcessInfoPowerStateDidChange, off)
        instance.select(.smart)
        precondition(instance.budget == off)
        savingPower = false
        try await expect(.NSProcessInfoPowerStateDidChange, Budget(cacheMiB: 64, neighbors: 2, focusDelayMs: 180))
        for mode in BloomPerformanceMode.allCases {
            let small = Budget.resolve(mode: mode, memoryBytes: 4 * gib, thermal: .nominal, lowPower: false)
            precondition(small.cacheMiB <= 40)
            if mode == .smart { precondition(small == Budget(cacheMiB: 32, neighbors: 1, focusDelayMs: 320)) }
            let hot = Budget.resolve(mode: mode, memoryBytes: 8 * gib, thermal: .serious, lowPower: false)
            precondition(hot == off)
        }
        defaults.set("obsolete-value", forKey: "BloomPerformanceModeV1")
        precondition(engine().mode == .smart)
        print("PASS: profiles, persistence, live selection, thermal and power notifications, memory tiers and recovery")
    }
}

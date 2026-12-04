import Combine
import Foundation

enum BloomPerformanceMode: String, CaseIterable {
    case smart, maximum, balanced, saving
}

struct BloomPerformanceBudget: Equatable {
    let cacheMiB: Int
    let neighbors: Int
    let focusDelayMs: Int

    static func resolve(mode: BloomPerformanceMode, memoryBytes: UInt64,
                        thermal: ProcessInfo.ThermalState, lowPower: Bool) -> Self {
        if thermal == .critical { return Self(cacheMiB: 8, neighbors: 0, focusDelayMs: 0) }
        guard thermal == .nominal || thermal == .fair, !lowPower, mode != .saving else {
            return Self(cacheMiB: 16, neighbors: 0, focusDelayMs: 0)
        }
        let larger = memoryBytes >= 5 * 1024 * 1024 * 1024
        if thermal == .fair || mode == .balanced || (mode == .smart && !larger) {
            return Self(cacheMiB: larger ? 40 : 32, neighbors: 1, focusDelayMs: 320)
        }
        return Self(cacheMiB: larger ? 64 : 40, neighbors: 2,
                    focusDelayMs: mode == .maximum ? 120 : 180)
    }
}

@MainActor
final class BloomPerformanceEngine: ObservableObject {
    private static let modeKey = "BloomPerformanceModeV1"
    @Published private(set) var mode: BloomPerformanceMode
    @Published private(set) var budget: BloomPerformanceBudget
    private let defaults: UserDefaults
    private let resolve: (BloomPerformanceMode) -> BloomPerformanceBudget
    private let apply: (BloomPerformanceBudget) -> Void
    private var changes: AnyCancellable?

    init(defaults: UserDefaults, center: NotificationCenter,
         resolve: @escaping (BloomPerformanceMode) -> BloomPerformanceBudget,
         apply: @escaping (BloomPerformanceBudget) -> Void) {
        self.defaults = defaults
        self.resolve = resolve
        self.apply = apply
        let saved = BloomPerformanceMode(rawValue: defaults.string(forKey: Self.modeKey) ?? "") ?? .smart
        mode = saved
        let initial = resolve(saved)
        budget = initial
        apply(initial)
        changes = center.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .merge(with: center.publisher(for: .NSProcessInfoPowerStateDidChange))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    func select(_ value: BloomPerformanceMode) {
        guard mode != value else { return }
        defaults.set(value.rawValue, forKey: Self.modeKey)
        mode = value
        refresh()
    }

    func refresh() {
        let next = resolve(mode)
        guard next != budget else { return }
        apply(next)
        budget = next
    }
}

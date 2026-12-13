import Foundation
import CoreGraphics

struct MinimalFade {
    let start: CGFloat
    let end: CGFloat
    let topStop: CGFloat
    let bottomStop: CGFloat

    init(content: CGRect, height: CGFloat, enabled: Bool) {
        let scrolls = enabled && height > 0 && content.height > height + 0.5
        start = scrolls ? min(1, max(0, -content.minY / 28)) : 0
        end = scrolls ? min(1, max(0, (content.maxY - height) / 44)) : 0
        let scale = min(1, max(0, height) / 100)
        topStop = 28 * scale / max(1, height)
        bottomStop = 1 - 44 * scale / max(1, height)
    }
}

struct MinimalUsage: Codable {
    var counts = [String: Int]()
    var pins = ["", "", "", ""]

    static func read(_ profile: String) -> Self {
        guard let bytes = UserDefaults.standard.data(forKey: "Minimal.Usage.v1." + profile),
              let value = try? JSONDecoder().decode(Self.self, from: bytes), value.pins.count == 4 else { return Self() }
        return value
    }

    func save(_ profile: String) {
        if let bytes = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(bytes, forKey: "Minimal.Usage.v1." + profile)
        }
    }

    @MainActor static func record(_ key: String, profile: String) {
        guard !key.isEmpty, !key.hasPrefix("builtin:") else { return }
        var usage = read(profile)
        usage.counts[key] = min(1_000_000_000, usage.counts[key, default: 0]) + 1
        usage.save(profile)
    }

    func ordered(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        let unique = keys.filter { !$0.isEmpty && seen.insert($0).inserted }
        let ranked = unique.enumerated().sorted { a, b in
            let left = counts[a.element, default: 0], right = counts[b.element, default: 0]
            return left == right ? a.offset < b.offset : left > right
        }.map(\.element)
        var first = pins.map { seen.remove($0) == nil ? "" : $0 }
        var available = ranked.filter { seen.contains($0) }.makeIterator()
        for n in first.indices where first[n].isEmpty { first[n] = available.next() ?? "" }
        return first.filter { !$0.isEmpty } + unique.filter { !first.contains($0) }
    }

    mutating func place(_ key: String, at index: Int, order: [String]) {
        guard pins.indices.contains(index), order.contains(key) else { return }
        if let old = order.prefix(4).firstIndex(of: key), old != index {
            pins[old] = index < order.count ? order[index] : ""
        }
        for i in pins.indices where pins[i] == key { pins[i] = "" }
        pins[index] = key
    }
}

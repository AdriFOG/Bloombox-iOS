import Foundation
import CoreGraphics

struct MinimalFade: Equatable {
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

struct MinimalUsage: Codable, Equatable {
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
        var first = pins.map { seen.remove($0) == nil ? "" : $0 }
        let slots = first.filter { $0.isEmpty }.count
        // Only the unpinned home slots are ranked. Equal scores keep library order.
        var best: [(key: String, score: Int)] = []
        if slots > 0 {
            for key in unique where seen.contains(key) {
                let score = counts[key, default: 0]
                if best.count == slots, let last = best.last, score <= last.score { continue }
                let position = best.firstIndex { $0.score < score } ?? best.count
                best.insert((key, score), at: position)
                if best.count > slots { best.removeLast() }
            }
        }
        var available = best.makeIterator()
        for n in first.indices where first[n].isEmpty { first[n] = available.next()?.key ?? "" }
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

// Immutable search input. No guest model, UIKit object or action crosses actors.
struct MinimalGridEntry: Equatable, Sendable {
    enum Source: Equatable, Sendable { case guest(Int), android(Int), rom(Int) }
    let key: String
    let title: String
    let source: Source
}

struct MinimalGridRow: Identifiable, Sendable {
    let index: Int
    let entry: MinimalGridEntry
    var id: String { entry.key }
}

struct MinimalGridSnapshot: Sendable {
    let revision = UUID()
    let order: [String]
    let rows: [MinimalGridRow]

    func matching(_ query: String) async throws -> [MinimalGridRow] {
        var result: [MinimalGridRow] = []
        for row in rows {
            if row.index.isMultiple(of: 32) { try Task.checkCancellation() }
            if row.entry.title.localizedCaseInsensitiveContains(query) {
                result.append(MinimalGridRow(index: result.count, entry: row.entry))
            }
        }
        return result
    }
}

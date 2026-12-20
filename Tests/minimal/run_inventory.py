"""Run the actual ordering, matching and edge-fade math without an iOS app build."""
from pathlib import Path
import subprocess
import tempfile

tests = Path(__file__).resolve().parent
bloom = tests.parents[1] / 'LiveContainerSwiftUI/Views/BloomBox'
layout = (bloom / 'BloomBoxMinimalLayout.swift').read_text().replace('import CoreGraphics', '')
cases = r'''
// Reference implementation of the original full ranking.
func reference(_ usage: MinimalUsage, _ keys: [String]) -> [String] {
    var seen = Set<String>()
    let unique = keys.filter { !$0.isEmpty && seen.insert($0).inserted }
    let sorted = unique.enumerated().sorted { a, b in
        let l = usage.counts[a.element, default: 0], r = usage.counts[b.element, default: 0]
        return l == r ? a.offset < b.offset : l > r
    }.map(\.element)
    var first = usage.pins.map { seen.remove($0) == nil ? "" : $0 }
    var rest = sorted.filter { seen.contains($0) }.makeIterator()
    for i in first.indices where first[i].isEmpty { first[i] = rest.next() ?? "" }
    return first.filter { !$0.isEmpty } + unique.filter { !first.contains($0) }
}
var seed: UInt64 = 2431
@MainActor func next(_ upper: Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1
    return Int((seed >> 32) % UInt64(upper))
}
for i in 0..<2000 {
    let size = i % 73
    let keys = (0..<size).map { _ in next(15) == 0 ? "" : String(next(size + 1)) }
    var usage = MinimalUsage()
    for key in keys { usage.counts[key] = next(7) }
    usage.pins = (0..<4).map { _ in next(2) == 0 ? "" : String(next(size + 5)) }
    precondition(reference(usage, keys) == usage.ordered(keys))
}
let titles = ["Sol", "SOL de México", "Luna", "consola", "ナビ", "Árbol"]
let entries = titles.enumerated().map { i, title in
    MinimalGridEntry(key: String(i), title: title,
                     source: i % 3 == 0 ? .guest(i) : (i % 3 == 1 ? .android(i) : .rom(i)))
}
let snapshot = MinimalGridSnapshot(order: entries.map(\.key),
    rows: entries.enumerated().map { MinimalGridRow(index: $0.offset, entry: $0.element) })
for text in ["sol", "ÁR", "é", "Na", "ナ", "una", "xyz"] {
    let results = try await snapshot.matching(text)
    let expected = entries.filter { $0.title.localizedCaseInsensitiveContains(text) }
    precondition(results.map(\.entry) == expected)
    precondition(results.map(\.index) == Array(expected.indices))
}
let cancelled = Task { () -> Bool in
    withUnsafeCurrentTask { $0?.cancel() }
    do { _ = try await snapshot.matching("sol"); return false }
    catch { return error is CancellationError }
}
let didCancel = await cancelled.value
precondition(didCancel)
for h: CGFloat in [77, 200, 480] {
    let middle = MinimalFade(content: CGRect(x: 0, y: -90, width: 10, height: 1000), height: h, enabled: true)
    let next = MinimalFade(content: CGRect(x: 0, y: -91, width: 10, height: 1000), height: h, enabled: true)
    let edge = MinimalFade(content: CGRect(x: 0, y: -12, width: 10, height: 1000), height: h, enabled: true)
    precondition(middle == next && edge != next)
}
print("PASS: 2000 order/pin comparisons, mixed inventory search, cancellation, and fade plateaus")
'''
with tempfile.TemporaryDirectory() as folder:
    source = Path(folder) / 'cases.swift'
    source.write_text(layout + '\n' + cases)
    subprocess.run(['swift', str(source)], check=True)

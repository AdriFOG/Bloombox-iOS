import Foundation

func check(_ condition: @autoclosure () -> Bool, _ failure: String) {
    if !condition() { fatalError(failure) }
}

struct App {
    let key: String
    let title: String
    let bundleID: String
}
let apps = [
    App(key: "k1", title: "MeloNX", bundleID: "org.example.emulator"),
    App(key: "k2", title: "Cámara", bundleID: "mx.example.photo"),
    App(key: "k3", title: "SideStore", bundleID: "com.example.signer"),
]
func search(_ query: String) -> [String] {
    BloomBoxHomeAppPolicy.matching(apps, query: query,
                                  title: { $0.title },
                                  bundleID: { $0.bundleID }).map(\.key)
}
check(search("") == ["k1", "k2", "k3"], "Blank search must preserve installed order")
check(search("  ") == ["k1", "k2", "k3"], "Whitespace search must show all")
check(search("melon") == ["k1"], "Case-insensitive name search failed")
check(search("MX.EXAMPLE") == ["k2"], "Bundle ID search failed")
check(search("CÁM") == ["k2"], "Localized name search failed")
check(search("missing").isEmpty, "Unknown query should return empty")

let favorite0 = "[\"k2\"]"
let favorite1 = BloomBoxHomeAppPolicy.toggledFavorite("k1", in: favorite0)
check(BloomBoxHomeAppPolicy.favorites(from: favorite1) == ["k2", "k1"],
      "Favorites must keep user order")
check(BloomBoxHomeAppPolicy.favorites(
        from: BloomBoxHomeAppPolicy.toggledFavorite("k2", in: favorite1)) == ["k1"],
      "Unfavorite must remove only requested key")
check(BloomBoxHomeAppPolicy.toggledFavorite("", in: favorite0) == favorite0,
      "Empty key must not change saved favorites")
check(BloomBoxHomeAppPolicy.favorites(from: "bad json").isEmpty,
      "Malformed legacy favorites must decode safely")

let categories = "[\"Games\",\"Ports\"]"
let created = BloomBoxHomeAppPolicy.addingCategory("  Creativity ", to: categories)
check(BloomBoxHomeAppPolicy.categoryNames(from: created) == ["Games", "Ports", "Creativity"],
      "Category should be trimmed and appended")
check(BloomBoxHomeAppPolicy.addingCategory("creativity", to: created) == created,
      "Category names must be case-insensitively unique")
check(BloomBoxHomeAppPolicy.addingCategory(String(repeating: "x", count: 31), to: created) == created,
      "Category length limit regression")
check(BloomBoxHomeAppPolicy.addingCategory("   ", to: created) == created,
      "Empty category regression")
check(BloomBoxHomeAppPolicy.categoryNames(from: "corrupt") == ["Games", "Ports", "Tools"],
      "Saved category fallback changed")

let assigned = BloomBoxHomeAppPolicy.assigningCategory("Games", to: "k1", in: "{}")
check(BloomBoxHomeAppPolicy.assignedCategories(from: assigned)["k1"] == "Games",
      "Assigned category missing")
let removed = BloomBoxHomeAppPolicy.assigningCategory(nil, to: "k1", in: assigned)
check(BloomBoxHomeAppPolicy.assignedCategories(from: removed)["k1"] == nil,
      "Uncategorizing app must remove persisted mapping")
check(BloomBoxHomeAppPolicy.assigningCategory("Games", to: "", in: "{}") == "{}",
      "Empty keys must not be stored")
print("BloomBox Home app search, favorites and categories tests passed.")

// Compare the actual production function with the original comparator, including ties.
func gameRegression(_ size: Int, _ show: Bool, _ alpha: Bool, _ empty: Bool) {
    let items = Array((0..<size).reversed())
    func key(_ i: Int) -> String { String(i % 73) }
    func name(_ i: Int) -> String { ["Árbol 10", "Árbol 2", "同", "Árbol 2", "A"][i % 5] }
    let fav = empty ? "[]" : #"["1","7","5","12","13","27","7"]"#
    let hide = empty ? "[]" : #"["1","5","6","77"]"#
    var reads = 0
    func load(_ json: String) -> Set<String> {
        reads += 1
        return Set(BloomBoxHomeAppPolicy.favorites(from: json))
    }
    let start = ProcessInfo.processInfo.systemUptime
    let previous = items.enumerated().filter { show || !load(hide).contains(key($0.element)) }
        .sorted { lhs, rhs in
            let left = load(fav).contains(key(lhs.element))
            let right = load(fav).contains(key(rhs.element))
            if left != right { return left }
            if alpha {
                let c = name(lhs.element).localizedStandardCompare(name(rhs.element))
                if c != .orderedSame { return c == .orderedAscending }
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    let middle = ProcessInfo.processInfo.systemUptime
    let oldReads = reads
    reads = 0
    let current = BloomBoxHomeAppPolicy.gameOrder(items, hidden: show ? [] : load(hide),
                        favorites: load(fav), alphabetical: alpha, key: key, title: name)
    let end = ProcessInfo.processInfo.systemUptime
    precondition(previous == current && reads <= 2)
    if size == 120 && !show && !empty {
        print("GAMEORDER alphaSort=\(alpha) oldDecodes=\(oldReads) newDecodes=\(reads) beforeMs=\((middle-start)*1000) afterMs=\((end-middle)*1000)")
    }
}
for size in [0, 1, 12, 120] {
    for show in [false,true] {
        for alpha in [false,true] {
            for empty in [false,true] { gameRegression(size, show, alpha, empty) }
        }
    }
}
precondition(BloomBoxHomeAppPolicy.favorites(from: "{") == [])
print("PASS: 32 GameBox ordering cases, malformed preferences")

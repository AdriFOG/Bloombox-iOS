import Foundation

@main
struct OriginCatalogTests {
    static func main() {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            precondition(condition(), label)
            checks += 1
        }
        let items = [
            BBOriginCatalogItem(id: "store:A", name: "Café Racer", category: "Games"),
            BBOriginCatalogItem(id: "store:B", name: "Café Racer", category: "Tools"),
            BBOriginCatalogItem(id: "store:C", name: "ＮＥＳ Player", category: "Games"),
            BBOriginCatalogItem(id: "store:D", name: "Delta", category: ""),
            BBOriginCatalogItem(id: "store:E", name: "Other", category: " games ")
        ]
        func results(_ query: String = "", _ category: String? = nil) -> [BBOriginCatalogItem] {
            BBOriginCatalogFilter.results(in: items, query: query, category: category)
        }
        check(results().count == 5, "all includes every supplied listing")
        check(results("cafe").map(\.id) == ["store:A", "store:B"], "duplicate names retain stable distinct IDs")
        check(results("CAFÉ").count == 2, "case insensitive")
        check(results("cafe racer").count == 2, "accent insensitive and multiword")
        check(results("racer cafe").count == 2, "words do not require exact phrase order")
        check(results("cafe", "Games").map(\.id) == ["store:A"], "category and search intersect")
        check(results("nes").map(\.id) == ["store:C"], "width insensitive")
        check(results("tools").isEmpty, "search is names only, not category")
        check(results("store:A").isEmpty, "search is names only, not ID")
        check(results("  \n\t").count == 5, "whitespace query shows all")
        check(results("", "games").count == 3, "category canonical match")
        check(results("missing").isEmpty, "empty search result")
        check(results("", "missing").isEmpty, "empty category result")
        check(results("Delta").first?.category == "", "missing category remains data, no invented feed category")
        check(BBOriginCatalogFilter.categories(in: items) == ["Games", "Tools"], "real categories distinct without empty placeholders")
        check(BBOriginCatalogFilter.categories(in: []).isEmpty, "empty store has only UI All filter")
        check(BBOriginCatalogFilter.results(in: [], query: "", category: nil).isEmpty, "empty catalog")
        let big = (0..<6000).map { BBOriginCatalogItem(id: "large:\($0)", name: "App \($0)", category: $0.isMultiple(of: 2) ? "Games" : "Tools") }
        check(BBOriginCatalogFilter.results(in: big, query: "", category: "Games").count == 3000, "no silent 80/100 row cap")
        check(BBOriginCatalogFilter.results(in: big, query: "5999", category: nil).first?.id == "large:5999", "tail of large catalog searchable")
        check(BBOriginCatalogStore(id: "bloom", name: "BloomBox", provenance: "BloomBox").warning == nil, "official origin need not falsely claim unverified")
        let external = BBOriginCatalogStore(id: "external", name: "Store", provenance: "External", warning: "Existing warning")
        check(external.warning == "Existing warning", "warning preserved unchanged")
        print("PASS: \(checks) origin-catalog checks")
    }
}

import Foundation

typealias Library = BloomBoxRetroArchLibrary

func fixture(_ name: String, system: String = "RPG Maker", index: Int = 0,
             title: String = "TestGame", core: String? = "EasyRPG", titleId: String? = nil) -> [String: String] {
    var result = ["titleId": titleId ?? name, "filename": name, "titleName": title,
                  "gameId": "\(system).lpl:\(index)", "system": system, "developer": "", "version": ""]
    result["coreName"] = core
    return result
}

func encoded(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

func reply(_ data: Data, scheme: String = "livecontainer") -> URL {
    URL(string: "\(scheme)://retroarch?games=\(encoded(data))")!
}

func reply(_ rows: [[String: String]], scheme: String = "livecontainer") -> URL {
    reply(try! JSONSerialization.data(withJSONObject: rows), scheme: scheme)
}

var checks = 0
func expect(_ condition: @autoclosure () -> Bool, _ test: String) {
    guard condition() else { fatalError("FAIL: \(test)") }
    checks += 1
}
func decode(_ url: URL) -> Library.Report? { Library.decode(url, appScheme: "livecontainer") }

expect(Library.libraryRequest(callbackScheme: "livecontainer")?.absoluteString ==
       "retroarch://library?scheme=livecontainer", "exact request contract")
expect(Library.libraryRequest(callbackScheme: "thirdparty") == nil, "foreign scheme")
expect(Library.libraryRequest(callbackScheme: "livecontainer&game=Injection") == nil, "query injection")
expect(Library.callbackMatches(reply([]), appScheme: "livecontainer"), "exact callback scope")
expect(!Library.callbackMatches(reply([], scheme: "bloombox"), appScheme: "livecontainer"), "wrong callback scheme")
expect(decode(reply([]))?.rows.count == 0, "empty valid response")
let normal = decode(reply([fixture("TestGame.zip"), fixture("Game.nes", system: "NES", core: nil)]))
expect(normal?.rows.count == 2 && normal?.rows.first?.entry.possibleEasyRPG == true &&
       normal?.rows.last?.entry.possibleEasyRPG == false && normal?.repeatedRowCount == 0, "normal and optional coreName")
let duplicates = decode(reply([fixture("RPG_RT.ldb", system: "First"), fixture("RPG_RT.ldb", system: "Second", core: nil)]))
expect(duplicates?.repeatedRowCount == 2 && duplicates?.rows.allSatisfy { $0.observedMatches == 2 } == true,
       "duplicate basename separated by playlist and core")
let folded = decode(reply([fixture("Café.zip"), fixture("CAFE\u{301}.ZIP", system: "Other", core: "DOSBox")]))
expect(folded?.repeatedRowCount == 2 && folded?.rows.first?.observedMatches == 2, "case, normal form and other core")
expect(decode(reply([fixture("Test.zip"), fixture("Other.zip")])) == nil, "duplicate playlist ID")
expect(decode(reply([fixture("Test.zip", titleId: "OTHER.zip")])) == nil, "title id must equal filename")
expect(decode(reply([fixture("../samples/Test.zip")])) == nil, "posix path")
expect(decode(reply([fixture("dir\\Test.zip")])) == nil, "windows path")
expect(decode(reply([fixture("Test.zip", title: "Fake\u{202E}Title")])) == nil, "unsafe Unicode")
expect(decode(reply(Data("[{\"titleId\":\"bad\"".utf8))) == nil, "truncated JSON")
expect(decode(reply(Data("{\"games\":[]}".utf8))) == nil, "non-array shape")
expect(decode(URL(string: reply([]).absoluteString + "&games=WyBd")!) == nil, "duplicate query")
expect(decode(URL(string: reply([]).absoluteString + "#more")!) == nil, "fragment")
expect(decode(URL(string: "livecontainer://anything@retroarch?games=W10")!) == nil, "userinfo")
expect(decode(URL(string: "livecontainer://retroarch/unrelated?games=W10")!) == nil, "path")
expect(decode(URL(string: "livecontainer://retroarch?games=W11")!) == nil, "non-canonical base64")
expect(decode(reply(Data(repeating: 32, count: Library.maxURLBytes))) == nil, "oversize")
let many = (0...Library.maxEntries).map { fixture("m.zip", index: $0) }
expect(decode(reply(many)) == nil, "too many parsed rows")
let t = Date(timeIntervalSince1970: 5_000)
let scope = Library.Scope(profileID: "primary", guestKey: "owned", container: "A", installedAt: t, version: "1")
let pending = Library.Pending(scope: scope, callbackScheme: "livecontainer", startedAt: t)
let otherProfile = Library.Scope(profileID: "secondary", guestKey: "owned", container: "A", installedAt: t, version: "1")
let otherContainer = Library.Scope(profileID: "primary", guestKey: "owned", container: "B", installedAt: t, version: "1")
let otherVersion = Library.Scope(profileID: "primary", guestKey: "owned", container: "A", installedAt: t, version: "2")
expect(pending.accepts(scope: scope, scheme: "livecontainer", now: t + 1), "live user request")
expect(!pending.accepts(scope: scope, scheme: "livecontainer", now: t + 61), "expired request")
expect(!pending.accepts(scope: scope, scheme: "livecontainer", now: t - 1), "clock moves backwards")
expect(!pending.accepts(scope: otherProfile, scheme: "livecontainer", now: t + 1), "profile changed")
expect(!pending.accepts(scope: otherContainer, scheme: "livecontainer", now: t + 1), "container changed")
expect(!pending.accepts(scope: otherVersion, scheme: "livecontainer", now: t + 1), "guest version changed")
expect(!pending.accepts(scope: scope, scheme: "livecontainer2", now: t + 1), "host scheme changed")
func wrap(_ url: URL, scheme: String = "livecontainer") -> URL {
    let encoded = Data(url.absoluteString.utf8).base64EncodedString()
    return URL(string: "\(scheme)://open-url?url=\(encoded)")!
}
func delivery(_ url: URL) -> Library.Delivery? { Library.delivery(url, appScheme: "livecontainer") }
let direct = reply([])
let wrapped = wrap(direct)
expect(delivery(direct)?.transport == .direct, "recognize direct reply")
expect(delivery(wrapped)?.transport == .wrapped, "recognize existing wrapper")
expect(delivery(wrapped).flatMap { decode($0.url) }?.rows.count == 0, "decode wrapped empty library")
let wrappedInvalid = wrap(URL(string: "livecontainer://retroarch?games=W11")!)
expect(delivery(wrappedInvalid).flatMap { decode($0.url) } == nil, "wrapped reply uses same payload checks")
expect(delivery(wrap(wrapped)) == nil, "reject nested wrapper")
expect(delivery(wrap(direct, scheme: "bloombox")) == nil, "reject foreign wrapper scheme")
expect(delivery(wrap(reply([], scheme: "bloombox"))) == nil, "reject foreign inner scheme")
expect(delivery(wrap(URL(string: "https://example.invalid/file")!)) == nil, "ignore ordinary wrapped links")
expect(delivery(URL(string: wrapped.absoluteString + "&url=YQ==")!) == nil, "ambiguous wrapper rejected")
expect(delivery(URL(string: wrapped.absoluteString + "#extra")!) == nil, "wrapper fragment rejected")
expect(delivery(URL(string: "livecontainer://open-url?url=!")!) == nil, "malformed wrapper rejected")
expect(delivery(wrap(reply(Data(repeating: 32, count: Library.maxURLBytes)))) == nil, "oversize wrapper rejected")
print("\(checks) RetroArch diagnostics checks passed.")

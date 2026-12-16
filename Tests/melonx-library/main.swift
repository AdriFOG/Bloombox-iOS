import Foundation

typealias Library = BloomBoxMeloNXLibrary

func callback(_ games: [[String: String]], host: String = "melonx", scheme: String = "livecontainer") -> URL {
    let data = try! JSONSerialization.data(withJSONObject: games)
    let encoded = data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    return URL(string: "\(scheme)://\(host)?games=\(encoded)")!
}

let game = ["titleId": "0100abcdef123456", "titleName": "Demo ✓", "bundleId": "not-used", "iconData": "not-read"]
let copy = ["titleId": "0100ABCDEF123456", "titleName": "Duplicate"]
let malformed = ["titleId": "ignored://12345", "titleName": "invalid"]
let result = Library.decodeCatalog(callback([game, copy, malformed]), appScheme: "livecontainer")!
precondition(result.count == 1 && result[0].titleName == "Demo ✓")
precondition(Library.gameLink(result[0])?.absoluteString == "melonx://game?id=0100abcdef123456")
precondition(Library.catalogRequest(callbackScheme: "livecontainer")?.absoluteString == "melonx://gameInfo?scheme=livecontainer")
precondition(Library.catalogRequest(callbackScheme: "https") == nil)
precondition(Library.decodeCatalog(callback([game], host: "another"), appScheme: "livecontainer") == nil)
precondition(Library.decodeCatalog(callback([game], scheme: "someotherapp"), appScheme: "livecontainer") == nil)
let duplicateQuery = URL(string: callback([game]).absoluteString + "&games=JHgw")!
precondition(Library.decodeCatalog(duplicateQuery, appScheme: "livecontainer") == nil)
precondition(Library.decodeCatalog(callback(Array(repeating: game, count: 301)), appScheme: "livecontainer") == nil)
precondition(Library.decodeCatalog(callback([]), appScheme: "livecontainer")?.isEmpty == true)
let observed = Date()
let scope = Library.Scope(profileID: "profile-A", guestKey: "shared/MeloNX.app/id", container: "folder-a")
let scopeB = Library.Scope(profileID: "profile-B", guestKey: scope.guestKey, container: "folder-b")
let request = Library.Pending(scope: scope, startedAt: observed)
precondition(request.isCurrent(profileID: "profile-A", now: observed.addingTimeInterval(40)))
precondition(!request.isCurrent(profileID: "profile-A", now: observed.addingTimeInterval(151)))
precondition(!request.isCurrent(profileID: "profile-A", now: observed.addingTimeInterval(-1)))
precondition(!request.isCurrent(profileID: "profile-B", now: observed))
let encoded = Library.saving(.init(scope: scope, games: result), into: Data())!
let both = Library.saving(.init(scope: scopeB, games: []), into: encoded)!
precondition(Library.snapshots(both)["profile-A"]?.games == result)
precondition(Library.snapshots(both)["profile-B"]?.scope == scopeB)
print("15 MeloNX link, import and profile checks passed")

// Wii U sends a raw UInt64 plus title, and can also include local paths.
let decimalID = "9007199254740993"
let cafeJSON = Data("""
[{"id":\(decimalID),"title":"Wii U demo","path":"/private/guest/private-path","icon":"unused","bundleId":"ignored"},
 {"id":\(decimalID),"title":"Duplicate","path":"/private/duplicate"},
 {"id":0,"title":"Invalid"}]
""".utf8)
let cafeEncoded = cafeJSON.base64EncodedString().replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
let cafeURL = URL(string: "livecontainer://melocafe?games=\(cafeEncoded)")!
let cafe = Library.decodeCatalog(cafeURL, appScheme: "livecontainer", provider: .cafe)!
precondition(cafe.count == 1 && cafe[0].titleName == "Wii U demo" && cafe[0].source == .cafe)
precondition(Library.gameLink(cafe[0])?.absoluteString == "melocafe://game?id=\(decimalID)")
precondition(cafe[0].id == "melocafe/" + decimalID)
precondition(Library.catalogRequest(callbackScheme: "livecontainer", provider: .cafe)?.absoluteString
             == "melocafe://gameInfo?scheme=livecontainer")
precondition(Library.decodeCatalog(cafeURL, appScheme: "livecontainer", provider: .nx) == nil)
precondition(Library.decodeCatalog(callback([game]), appScheme: "livecontainer", provider: .cafe) == nil)
let cafeRequest = Library.Pending(scope: scopeB, startedAt: observed, provider: .cafe)
let encodedRequest = try JSONEncoder().encode(cafeRequest)
let decodedCafeRequest = try JSONDecoder().decode(Library.Pending.self, from: encodedRequest)
precondition(decodedCafeRequest.source == .cafe)
let persisted = Library.saving(.init(scope: scopeB, games: cafe), into: Data())!
let persistedText = String(decoding: persisted, as: UTF8.self)
precondition(!persistedText.contains("private-path") && !persistedText.contains("unused") && !persistedText.contains("bundleId"))
precondition(Library.snapshots(persisted)["profile-B"]?.games.first?.source == .cafe)
let overflow = Library.Game(titleId: "18446744073709551616", titleName: "Invalid", provider: .cafe)
precondition(Library.gameLink(overflow) == nil)
print("10 MeloCafe decimal ID, isolation and privacy checks passed")

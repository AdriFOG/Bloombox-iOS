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

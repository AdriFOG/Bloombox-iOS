import Foundation
typealias P = BloomBoxAccountPolicy
precondition(P.state(available: false, email: .present, token: .present, adsid: .present) == .unavailable)
precondition(P.state(available: true, email: .absent, token: .absent, adsid: .absent) == .notLinked)
precondition(P.state(available: true, email: .present, token: .absent, adsid: .absent) == .incomplete)
precondition(P.state(available: true, email: .present, token: .present, adsid: .present) == .saved)
precondition(P.state(available: true, email: .present, token: .unknown, adsid: .present) == .unknown)
precondition(P.initialAccountPage(.saved) == 3)
precondition(P.initialAccountPage(.unavailable) == 3)
precondition(P.initialAccountPage(.unknown) == 2)
precondition(P.initialAccountPage(.notLinked) == 2)
precondition(P.initialAccountPage(.incomplete) == 2)
let now = Date()
let r = P.request(mode: "signin", now: now)
precondition(Set(r.keys) == Set(["id", "mode", "expires"]))
precondition(UUID(uuidString: r["id"] as! String) != nil)
precondition(r["mode"] as? String == "signin")
precondition((r["expires"] as! Date).timeIntervalSince(now) == 120)
print("PASS: local account presence, optional onboarding and short-lived credential-free entry request.")

precondition(P.Destination.allCases.count == 16)
precondition(P.Destination(rawValue: "delete") == nil)
precondition(P.Destination(rawValue: "certificates") == .certificates)
for destination in P.Destination.allCases {
    let request = P.request(mode: destination.rawValue, now: now)
    precondition(request["mode"] as? String == destination.rawValue)
    precondition(Set(request.keys) == Set(["id", "mode", "expires"]))
}
print("PASS: allowlisted signer settings destinations.")

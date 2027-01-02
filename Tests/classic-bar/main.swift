import Foundation
let suite = "BloomBox.Test.Classic." + UUID().uuidString
let d = UserDefaults(suiteName: suite)!
defer { d.removePersistentDomain(forName: suite) }
let original = BloomClassicPreferences.load(d)
precondition(original.duration == 0.38 && original.color == .white && original.alpha == 0.58)
let durations = (0...4).map { level -> Double in
    var settings = original
    settings.sensitivity = level
    return settings.duration
}
precondition(durations == [0.66, 0.50, 0.38, 0.24, 0.16])
d.set(3, forKey: "LCImmersiveHandleEdge")
var value = original
value.color = .black
value.sensitivity = 100
value.opacity = -1
value.save(d)
let saved = BloomClassicPreferences.load(d)
precondition(saved.duration == 0.16 && saved.alpha == 0.18 && saved.color == .black)
original.save(d)
precondition(BloomClassicPreferences.load(d) == original && d.integer(forKey: "LCImmersiveHandleEdge") == 3)
d.set(Data("malformed".utf8), forKey: BloomClassicPreferences.key)
precondition(BloomClassicPreferences.load(d) == original)
print("PASS: classic appearance, duration bounds, reset and saved edge")

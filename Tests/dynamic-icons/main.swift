import Foundation
let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
}()
let expected: [BloomBoxDynamicIconMode] = Array(repeating: .night, count: 6) + Array(repeating: .morning, count: 6) + Array(repeating: .afternoon, count: 7) + Array(repeating: .night, count: 5)
for hour in 0..<24 {
    let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: hour, minute: 0))!
    precondition(BloomBoxDynamicIconMode.automatic.resolved(at: now, calendar: calendar) == expected[hour])
    precondition(BloomBoxDynamicIconMode.night.resolved(at: now, calendar: calendar) == .night)
    let next = BloomBoxDynamicIconMode.nextBoundary(after: now, calendar: calendar)!
    precondition(next > now)
    precondition(calendar.component(.hour, from: next) == (hour < 6 ? 6 : hour < 12 ? 12 : hour < 19 ? 19 : 6))
}
precondition(BloomBoxDynamicIconMode.original.iconName == nil)
precondition(BloomBoxDynamicIconMode.morning.iconName == "BloomMorning")
precondition(BloomBoxDynamicIconMode.afternoon.iconName == "BloomAfternoon")
precondition(BloomBoxDynamicIconMode.night.iconName == "BloomNight")
print("PASS: all 24 local hours, manual mode, next boundaries and icon identifiers.")

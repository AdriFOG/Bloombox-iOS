import Foundation

let hour = ISO8601DateFormatter().date(from: "2026-12-20T20:00:00Z")!
let fixture = #"{"properties":{"meta":{"units":{"air_temperature":"celsius"}},"timeseries":[{"time":"2026-12-20T20:00:00Z","data":{"instant":{"details":{"air_temperature":-3.1}}}}]}}"#
func decode(_ data: Data, now: Date = hour) throws -> BloomBoxHomeWeather {
    try BloomBoxHomeWeather.decode(data, city: "Test", now: now, expires: now.addingTimeInterval(900), modified: nil)
}
let item = try decode(Data(fixture.utf8))
precondition(item.temperature == -3.1)
precondition(item.usable(for: "Test", at: hour.addingTimeInterval(5000)))
precondition(!item.usable(for: "Other", at: hour))
precondition(!item.usable(for: "Test", at: hour.addingTimeInterval(21601)))
precondition(BloomBoxHomeWeather.key("one") != BloomBoxHomeWeather.key("two"))
for bad in ["{}", fixture.replacingOccurrences(of: "celsius", with: "fahrenheit"),
            fixture.replacingOccurrences(of: "-3.1", with: "true"), fixture.replacingOccurrences(of: "-3.1", with: "800")] {
    precondition((try? decode(Data(bad.utf8))) == nil)
}
precondition((try? decode(Data(fixture.utf8), now: hour.addingTimeInterval(3600))) == nil)
precondition(item.symbolCode == nil && item.windSpeed == nil)
let conditions = #"{"properties":{"meta":{"units":{"air_temperature":"celsius","wind_speed":"m/s"}},"timeseries":[{"time":"2026-12-20T20:00:00Z","data":{"instant":{"details":{"air_temperature":19,"wind_speed":12.5}},"next_1_hours":{"summary":{"symbol_code":"rainshowers_day"}},"next_6_hours":{"summary":{"symbol_code":"cloudy"}}}}]}}"#
let withConditions = try decode(Data(conditions.utf8))
precondition(withConditions.symbolCode == "rainshowers_day" && withConditions.windSpeed == 12.5)
let oldCache = try JSONEncoder().encode(item)
let restored = try JSONDecoder().decode(BloomBoxHomeWeather.self, from: oldCache)
precondition(restored == item)
print("PASS: current hour, units, bounds, city, expiration, invalid responses and weather conditions")
if CommandLine.arguments.count == 3 {
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let date = ISO8601DateFormatter().date(from: CommandLine.arguments[2])!
    let reading = try decode(data, now: date)
    print("PASS: MET Norway response", reading.temperature, reading.forecastTime)
}

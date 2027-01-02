import Foundation

/// Only the most recent forecast for a manual search is retained per profile.
struct BloomBoxHomeWeather: Codable, Equatable {
    let city: String
    let temperature: Double
    let forecastTime: Date
    var expires: Date
    var modified: String?
    var symbolCode: String? = nil
    var windSpeed: Double? = nil

    static func key(_ profile: String) -> String { "BloomBoxManualForecast." + profile }

    func usable(for query: String, at now: Date) -> Bool {
        let age = now.timeIntervalSince(forecastTime)
        return city == query && !query.isEmpty && (-3600...21600).contains(age)
            && temperature.isFinite && (-100...70).contains(temperature)
    }

    // Ignore forecasts for a different hour when an offline device reconnects.
    static func decode(_ bytes: Data, city: String, now: Date, expires: Date, modified: String?) throws -> Self {
        guard bytes.count <= 512 * 1024,
              let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let data = root["properties"] as? [String: Any],
              let meta = data["meta"] as? [String: Any],
              let units = meta["units"] as? [String: String], units["air_temperature"] == "celsius",
              let hours = data["timeseries"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        let iso = ISO8601DateFormatter()
        for hour in hours.prefix(12) {
            guard let time = hour["time"] as? String, let date = iso.date(from: time),
                  (0..<3600).contains(now.timeIntervalSince(date)),
                  let sample = hour["data"] as? [String: Any],
                  let instant = sample["instant"] as? [String: Any],
                  let details = instant["details"] as? [String: Any],
                  let temperature = details["air_temperature"] as? NSNumber,
                  String(cString: temperature.objCType) != "c" else { continue }
            let symbol = ["next_1_hours", "next_6_hours", "next_12_hours"].lazy.compactMap { period -> String? in
                guard let block = sample[period] as? [String: Any],
                      let summary = block["summary"] as? [String: Any],
                      let code = summary["symbol_code"] as? String, !code.isEmpty, code.count <= 48 else { return nil }
                return code
            }.first
            let wind = units["wind_speed"] == "m/s" ? (details["wind_speed"] as? Double) : nil
            let reading = Self(city: city, temperature: temperature.doubleValue, forecastTime: date,
                               expires: expires, modified: modified, symbolCode: symbol, windSpeed: wind)
            if reading.usable(for: city, at: now) { return reading }
        }
        throw URLError(.cannotParseResponse)
    }
}

#if canImport(CoreLocation)
import CoreLocation

@MainActor
enum BloomBoxWeatherService {
    private static var pending: [String: Task<BloomBoxHomeWeather, Error>] = [:]

    static func cached(_ city: String, profile: String) -> BloomBoxHomeWeather? {
        guard let data = UserDefaults.standard.data(forKey: BloomBoxHomeWeather.key(profile)),
              let value = try? JSONDecoder().decode(BloomBoxHomeWeather.self, from: data),
              value.usable(for: city, at: Date()) else { return nil }
        return value
    }

    static func refresh(_ city: String, profile: String) async throws -> BloomBoxHomeWeather {
        guard !city.isEmpty, city.count <= 80 else { throw URLError(.badURL) }
        let key = BloomBoxHomeWeather.key(profile)
        let previous = cached(city, profile: profile)
        if let previous, previous.expires > Date() { return previous }
        let requestKey = key + "/" + city
        if let existing = pending[requestKey] { return try await existing.value }
        let task = Task { try await fetch(city, previous: previous) }
        pending[requestKey] = task
        defer { pending[requestKey] = nil }
        let result = try await task.value
        let saved = BloomBoxLaunchPreferences.HomeAppearance.load(LiveContainerPreferencesAdapter.defaults)
        if saved[profile]?.city == city {
            UserDefaults.standard.set(try JSONEncoder().encode(result), forKey: key)
        }
        return result
    }

    private static func fetch(_ city: String, previous: BloomBoxHomeWeather?) async throws -> BloomBoxHomeWeather {
        // Forward geocode the supplied text only. Never request device location.
        let matches = try await CLGeocoder().geocodeAddressString(city)
        guard let point = matches.first?.location?.coordinate,
              CLLocationCoordinate2DIsValid(point) else { throw URLError(.badURL) }
        let path = String(format: "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=%.2f&lon=%.2f",
                          locale: Locale(identifier: "en_US_POSIX"), point.latitude, point.longitude)
        guard let url = URL(string: path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("BloomBox/5.1 (https://github.com/AdriFOG/Bloombox-iOS)", forHTTPHeaderField: "User-Agent")
        if let previous, Date().timeIntervalSince(previous.forecastTime) < 3600 {
            request.setValue(previous.modified, forHTTPHeaderField: "If-Modified-Since")
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let expires = http.value(forHTTPHeaderField: "Expires").flatMap { formatter.date(from: $0) }
        let next = max(Date().addingTimeInterval(900), expires ?? Date())
        if http.statusCode == 304, var previous, previous.usable(for: city, at: Date()) {
            previous.expires = next
            return previous
        }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try BloomBoxHomeWeather.decode(data, city: city, now: Date(), expires: next,
                                              modified: http.value(forHTTPHeaderField: "Last-Modified"))
    }
}
#endif

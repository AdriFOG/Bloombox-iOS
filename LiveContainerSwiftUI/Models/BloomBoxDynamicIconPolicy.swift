import Foundation

enum BloomBoxDynamicIconMode: String, CaseIterable, Identifiable {
    case original, automatic, morning, afternoon, night

    var id: String { rawValue }
    var iconName: String? {
        switch self {
        case .morning: return "BloomMorning"
        case .afternoon: return "BloomAfternoon"
        case .night: return "BloomNight"
        case .original, .automatic: return nil
        }
    }

    static func period(hour: Int) -> Self {
        switch hour {
        case 6..<12: return .morning
        case 12..<19: return .afternoon
        default: return .night
        }
    }

    func resolved(at date: Date, calendar: Calendar = .current) -> Self {
        self == .automatic ? Self.period(hour: calendar.component(.hour, from: date)) : self
    }

    static func nextBoundary(after date: Date, calendar: Calendar = .current) -> Date? {
        [6, 12, 19].compactMap {
            calendar.nextDate(after: date, matching: DateComponents(hour: $0, minute: 0, second: 0),
                              matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }.min()
    }
}

import Foundation

/// No UIKit, timers, rendering or app dependencies.
struct SideSwipeGate {
    enum Result: Equatable { case ignored, armed, opened }
    private(set) var deadline: TimeInterval?
    let interval: TimeInterval = 1.6
    let minimumTravel: Double = 42
    let directionRatio: Double = 1.35

    mutating func finish(inward: Double, cross: Double, now: TimeInterval) -> Result {
        guard inward.isFinite, cross.isFinite, now.isFinite,
              inward >= minimumTravel, inward >= abs(cross) * directionRatio else { return .ignored }
        if let deadline, now < deadline {
            reset()
            return .opened
        }
        deadline = now + interval
        return .armed
    }

    mutating func reset() { deadline = nil }
}

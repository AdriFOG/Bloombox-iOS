import Foundation

/// Local UI consistency only. The source adapter still verifies the live prompt and choices.
struct BloomBoxPromptWindow {
    let request: UUID
    private var current: UUID?
    private var consumed = Set<UUID>()
    private var deadline: TimeInterval = 0

    init(request: UUID) { self.request = request }

    mutating func observe(_ owner: UUID, _ id: UUID, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard owner == request, !consumed.contains(id) else { return false }
        if current != id {
            finish()
            current = id
            deadline = now + 120
        }
        return allows(owner, id, now: now)
    }

    func allows(_ owner: UUID, _ id: UUID, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        owner == request && current == id && now < deadline
    }

    mutating func finish() {
        if let current { consumed.insert(current) }
        current = nil
    }
}

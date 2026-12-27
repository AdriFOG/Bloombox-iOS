import Foundation

/// An event ledger confined to the presentation adapter's main actor.
/// Every time is in host seconds. Scheduling ticks never enter the ledger.
struct BloomMetalFPS {
    enum Kind: Sendable { case native, generated, repeated }
    struct Ticket: Hashable, Sendable {
        let session: UUID
        let number: UInt64
    }
    struct Reading: Equatable {
        let simulated, rendered, produced: Int
        let native, generated, repeated: Int
        let discarded, skipped, unconfirmed: Int
        let nativeLatencyMS, intervalMS: Double?
        var total: Int { native + generated + repeated }
    }

    private struct Submission {
        let kind: Kind
        let submitted: Double
        let simulated: Double?
    }
    private enum Event {
        case simulation, render, generation, skipped, discard, unconfirmed
        case shown(Kind, Double?)
    }
    private var session: UUID?
    private var start = 0.0
    private var sequence: UInt64 = 0
    private var pending: [Ticket: Submission] = [:]
    private var events: [(time: Double, event: Event)] = []
    private var displayed = Set<Double>()

    @discardableResult mutating func connect(at time: Double) -> UUID {
        disconnect()
        let id = UUID()
        start = time
        session = id
        return id
    }

    mutating func disconnect() {
        session = nil
        events.removeAll()
        pending.removeAll()
        displayed.removeAll()
    }

    private mutating func append(_ event: Event, at time: Double) {
        guard session != nil, time.isFinite, time >= start else { return }
        events.append((time, event))
        if events.count > 2048 {
            let old = events.removeFirst()
            if case .shown = old.event { displayed.remove(old.time) }
        }
    }

    mutating func simulate(at time: Double) { append(.simulation, at: time) }
    mutating func skipped(at time: Double) { append(.skipped, at: time) }
    mutating func completed(_ id: UUID, at time: Double, generated: Bool) {
        guard session == id else { return }
        append(.render, at: time)
        if generated { append(.generation, at: time) }
    }

    mutating func submit(_ kind: Kind, at time: Double, simulated: Double? = nil) -> Ticket? {
        guard let session, time.isFinite, time >= start, pending.count < 256 else { return nil }
        sequence += 1
        let ticket = Ticket(session: session, number: sequence)
        pending[ticket] = Submission(kind: kind, submitted: time, simulated: simulated)
        return ticket
    }

    // A zero from the presentation callback or an explicit GPU failure confirms a drop.
    // A missing callback cannot establish that the frame was dropped.
    mutating func presented(_ ticket: Ticket, time: Double, received: Double) {
        guard ticket.session == session, let item = pending.removeValue(forKey: ticket) else { return }
        guard time != 0 else { append(.discard, at: received); return }
        guard time.isFinite, time >= item.submitted, time <= received,
              displayed.insert(time).inserted else {
            append(.unconfirmed, at: received)
            return
        }
        var latency: Double?
        if item.kind == .native, let sim = item.simulated, sim >= start, sim <= item.submitted {
            latency = (time - sim) * 1000
        }
        append(.shown(item.kind, latency), at: time)
    }

    /// Trailing one-second window, delayed 100 ms to absorb ordinary callback jitter.
    /// Counts are grouped by the presentation timestamp, never callback arrival time.
    mutating func read(at now: Double) -> Reading? {
        guard session != nil, now.isFinite else { return nil }
        let end = now - 0.1
        let begin = end - 1
        guard begin >= start else { return nil }
        for (key, item) in pending where now - item.submitted > 1.5 {
            pending.removeValue(forKey: key)
            append(.unconfirmed, at: now)
        }
        var simulated = 0, rendered = 0, produced = 0
        var native = 0, generated = 0, repeated = 0
        var discarded = 0, skipped = 0, unknown = 0
        var times = [Double](), latencies = [Double]()
        for (time, event) in events where time >= begin && time < end {
            switch event {
            case .simulation: simulated += 1
            case .render: rendered += 1
            case .generation: produced += 1
            case .skipped: skipped += 1
            case .discard: discarded += 1
            case .unconfirmed: unknown += 1
            case .shown(let kind, let latency):
                times.append(time)
                if let latency { latencies.append(latency) }
                switch kind {
                case .native: native += 1
                case .generated: generated += 1
                case .repeated: repeated += 1
                }
            }
        }
        events.removeAll { $0.time < begin }
        displayed = displayed.filter { $0 >= begin }
        times.sort()
        let interval = times.count > 1 ? (times[times.count-1] - times[0]) * 1000 / Double(times.count-1) : nil
        let latency = latencies.isEmpty ? nil : latencies.reduce(0, +) / Double(latencies.count)
        return Reading(simulated: simulated, rendered: rendered, produced: produced,
                       native: native, generated: generated, repeated: repeated,
                       discarded: discarded, skipped: skipped, unconfirmed: unknown,
                       nativeLatencyMS: latency, intervalMS: interval)
    }
}

/// A scheduling decision describes work, never evidence of a displayed frame.
/// Paired mode buffers B while showing A, then offers the midpoint between A and B.
/// When there is only one slot per step, native frames always take precedence.
struct BloomMetalPacer {
    enum Mode: String, CaseIterable {
        case native60, repeat30, pair30, pair60
        var paired: Bool { self == .pair30 || self == .pair60 }
        var frequency: Int { self == .pair30 || self == .repeat30 ? 30 : 60 }
        var requested: Int { self == .pair60 ? 120 : 60 }
    }
    enum Action: Equatable {
        case idle, prime, native(skippedMidpoint: Bool), midpoint, repeatFrame
    }
    let mode: Mode
    private var deadline: Double?
    private var waiting = false
    init(_ mode: Mode) { self.mode = mode }

    mutating func next(_ now: Double) -> Action {
        let period = 1 / Double(mode.frequency)
        guard let due = deadline else {
            deadline = now + period
            waiting = mode == .repeat30
            return mode.paired ? .prime : .native(skippedMidpoint: false)
        }
        let tolerance = period * 0.16
        if now >= due - tolerance {
            deadline = now - due >= period ? now + period : due + period
            let missed = waiting && mode.paired
            waiting = mode != .native60
            return .native(skippedMidpoint: missed)
        }
        if waiting && now >= due - period * 0.5 - tolerance {
            waiting = false
            return mode.paired ? .midpoint : .repeatFrame
        }
        return .idle
    }

    static func allowed(enabled: Bool, active: Bool, reduceMotion: Bool,
                        lowPower: Bool, hot: Bool, memoryWarning: Bool) -> Bool {
        enabled && active && !reduceMotion && !lowPower && !hot && !memoryWarning
    }
}

/// Separate opt-in, scoped to the host profile. Never rewrites the app's profile blob.
enum BloomMetalHUDPreference {
    private static func key(_ profile: String) -> String? {
        guard !profile.isEmpty && profile.utf8.count <= 512 else { return nil }
        return "BloomMetal.v1.hud." + Data(profile.utf8).base64EncodedString()
    }

    static func enabled(_ profile: String, in defaults: UserDefaults) -> Bool {
        guard let name = key(profile) else { return false }
        return defaults.object(forKey: name) as? Bool == true
    }

    static func set(_ enabled: Bool, for profile: String, in defaults: UserDefaults) {
        guard let name = key(profile) else { return }
        if enabled { defaults.set(true, forKey: name) }
        else { defaults.removeObject(forKey: name) }
    }
}

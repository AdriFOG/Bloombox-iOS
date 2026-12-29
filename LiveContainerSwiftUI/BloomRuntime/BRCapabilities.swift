import Foundation

// All test documents use the three synthetic cards. A finished navigation is
// evidence of a WebKit load. A generated HTML string alone is not.
struct BRPresentationProbe: Sendable {
    enum Phase: Equatable, Sendable { case idle, loading, list, detail, returned, failed, paused }
    private(set) var session = BRSession()
    private(set) var phase = Phase.idle
    private(set) var document = 0
    private var visitedDetail = false

    mutating func start() {
        document &+= 1
        visitedDetail = false
        session.start()
        do {
            let sample = try BRCatalog.decode(BRCatalog.fixture)
            session.receive(.success(sample), generation: session.generation)
            phase = .loading
        } catch {
            session.receive(.failure(.invalid), generation: session.generation)
            phase = .failed
        }
    }

    mutating func finish(_ ticket: Int) {
        guard document == ticket, phase == .loading,
              case .visible(_, let route) = session.phase else { return }
        switch route {
        case .catalog: phase = visitedDetail ? .returned : .list
        case .detail:
            visitedDetail = true
            phase = .detail
        }
    }

    mutating func follow(_ address: String, ticket: Int) {
        guard document == ticket, phase == .list || phase == .detail || phase == .returned,
              case .visible(_, let from) = session.phase else { return }
        session.follow(address, generation: session.generation, from: from)
        guard case .visible(_, let to) = session.phase, from != to else { return }
        document &+= 1
        phase = .loading
    }

    mutating func fail(_ ticket: Int) {
        guard document == ticket, case .visible(_, let route) = session.phase else { return }
        session.webFailed(generation: session.generation, route: route)
        phase = .failed
    }

    mutating func stop() {
        guard phase != .idle else { return }
        document &+= 1
        session.stop()
        phase = .paused
    }
}

// Author's two home-screen destinations, docs/shortcut.md at 068828d4.
// No parameters, shared scheme, browser fallback or callback URL.
struct BRHandoff: Sendable {
    enum Host: String, CaseIterable, Sendable {
        case full = "ashellplus://baristore"
        case mini = "ashellmini://baristore"

        var name: String { self == .full ? "a-Shell" : "a-Shell mini" }
    }
    enum State: Equatable, Sendable {
        case idle, review(Host), waiting(Host, Int), accepted(Host), unavailable(Host), unknown(Host)
    }
    private(set) var state = State.idle
    private var sequence = 0

    var pending: Int? {
        if case .waiting(_, let ticket) = state { return ticket }
        return nil
    }

    mutating func select(_ host: Host) {
        guard pending == nil else { return }
        state = .review(host)
    }

    mutating func cancelReview() {
        if case .review = state { state = .idle }
    }

    mutating func confirm(_ host: Host, active: Bool) -> (url: URL, ticket: Int)? {
        guard active, state == .review(host), let url = URL(string: host.rawValue) else { return nil }
        sequence &+= 1
        state = .waiting(host, sequence)
        return (url, sequence)
    }

    // The only response is Apple's URL dispatch result. It cannot attest to
    // the receiving app's identity, BariStore's presence or any operation.
    mutating func receive(_ accepted: Bool?, ticket: Int) {
        guard case .waiting(let host, let current) = state, current == ticket else { return }
        switch accepted {
        case .some(true): state = .accepted(host)
        case .some(false): state = .unavailable(host)
        case nil: state = .unknown(host)
        }
    }
}

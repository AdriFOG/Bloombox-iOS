import Foundation

func testCapabilities() {
    let hosts = BRHandoff.Host.allCases
    precondition(hosts.map(\.rawValue) == ["ashellplus://baristore", "ashellmini://baristore"])
    let invalid = ["ashell://baristore", "ashellplus://baristore/", "ashellmini://baristore?x=1",
                   "ashellplus://baristore#x", "ashellplus://baristore%20extra",
                   "ashellplus://test@baristore", "ashellplus://baristore\n",
                   "ASHELLPLUS://baristore", "bloomruntime://card/tempo", ""]
    for url in invalid { precondition(BRHandoff.Host(rawValue: url) == nil) }

    var handoff = BRHandoff()
    precondition(handoff.state == .idle && handoff.pending == nil)
    for host in hosts {
        let other: BRHandoff.Host = host == .full ? .mini : .full
        precondition(handoff.confirm(host, active: true) == nil)
        handoff.select(host)
        precondition(handoff.confirm(other, active: true) == nil)
        precondition(handoff.confirm(host, active: false) == nil)
        handoff.cancelReview()
        precondition(handoff.confirm(host, active: true) == nil)

        for response: Bool? in [false, nil, true] {
            handoff.select(host)
            guard let request = handoff.confirm(host, active: true) else { fatalError() }
            precondition(request.url.absoluteString == host.rawValue)
            precondition(request.url.host == "baristore" && request.url.query == nil)
            precondition(handoff.confirm(host, active: true) == nil)
            handoff.select(other)
            handoff.receive(true, ticket: request.ticket - 1)
            precondition(handoff.state == .waiting(host, request.ticket))
            handoff.receive(response, ticket: request.ticket)
            let expected: BRHandoff.State
            switch response {
            case .some(true): expected = .accepted(host)
            case .some(false): expected = .unavailable(host)
            case nil: expected = .unknown(host)
            }
            handoff.receive(false, ticket: request.ticket)
            precondition(handoff.state == expected && handoff.pending == nil)
        }
    }

    var probe = BRPresentationProbe()
    precondition(probe.phase == .idle)
    probe.start()
    guard case .visible(let sample, .catalog) = probe.session.phase else { fatalError() }
    precondition(sample.runtime == nil && sample.items.map(\.id) == [.garden, .orbit, .tempo])
    precondition(!BRPage.html(sample, route: .catalog).contains("BariStore"))
    let first = probe.document
    probe.follow(BRRoute.detail(.garden).address, ticket: first)
    precondition(probe.phase == .loading && probe.document == first)
    probe.finish(first)
    precondition(probe.phase == .list)
    var nav = BRNavigation()
    precondition(nav.decide(address: "about:blank", main: true, fromMain: true,
                            other: true, tapped: false) == .document)
    for url in hosts.map(\.rawValue) + invalid.filter({ !$0.hasPrefix("bloomruntime:") }) {
        precondition(nav.decide(address: url, main: true, fromMain: true,
                                other: false, tapped: true) == .deny)
        probe.follow(url, ticket: first)
    }
    probe.follow(BRRoute.detail(.public1).address, ticket: first)
    precondition(probe.phase == .list && probe.document == first)
    probe.follow(BRRoute.detail(.garden).address, ticket: first)
    probe.finish(first)
    probe.fail(first)
    precondition(probe.phase == .loading)
    probe.finish(probe.document)
    precondition(probe.phase == .detail)
    probe.follow(BRRoute.catalog.address, ticket: probe.document)
    precondition(probe.phase == .loading)
    probe.finish(probe.document)
    precondition(probe.phase == .returned)
    let old = probe.document
    probe.stop()
    probe.finish(old)
    precondition(probe.phase == .paused && probe.session.phase == .paused)
    probe.start()
    probe.fail(old)
    precondition(probe.phase == .loading)
    probe.fail(probe.document)
    probe.finish(probe.document)
    precondition(probe.phase == .failed)
    probe.start()
    probe.finish(probe.document)
    precondition(probe.phase == .list)
    print("PASS synthetic presentation, dispatch allowlist, consent, rejection, timeout, stale responses")
}

import Foundation

@main enum TestBar {
    static func main() {
        func state(_ visible: Bool, _ hidden: Bool, custom: Bool = true, portrait: Bool = true,
                   inset: CGFloat = 59) -> BloomBoxBarPolicy {
            BloomBoxBarPolicy(custom: custom, visible: visible, portrait: portrait, width: 393, inset: inset, hidden: hidden)
        }
        let trace = [state(true, false), state(true, true), state(false, true), state(true, false),
                     state(true, true), state(true, true, custom: false)]
        precondition(trace.map { $0.draw } == [false, true, false, false, true, false])
        precondition(!state(true, true, portrait: false).wantsHidden)
        precondition(!state(true, true, inset: 0).draw)
        print("PASS: bar policy, system fallback, sheet return, orientation and launcher changes")
    }
}

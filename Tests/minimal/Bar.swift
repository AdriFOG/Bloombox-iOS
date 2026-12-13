import Foundation

@main enum TestBar {
    static func main() {
        func state(_ visible: Bool, _ hidden: Bool, custom: Bool = true, portrait: Bool = true,
                   inset: CGFloat = 59) -> BloomBoxBarPolicy {
            BloomBoxBarPolicy(custom: custom, visible: visible, portrait: portrait, width: 393, inset: inset, hidden: hidden)
        }
        func fade(_ offset: CGFloat, _ content: CGFloat = 600, _ height: CGFloat = 300, _ enabled: Bool = true) -> MinimalFade {
            MinimalFade(content: CGRect(x: 0, y: -offset, width: 320, height: content), height: height, enabled: enabled)
        }
        precondition(fade(0).start == 0 && fade(0).end == 1)
        precondition(fade(14).start == 0.5 && fade(278).end == 0.5)
        precondition(fade(150).start == 1 && fade(150).end == 1)
        precondition(fade(300).end == 0 && fade(350).end == 0)
        precondition(fade(0, 180).end == 0 && fade(0, 600, 76, false).end == 0)
        precondition(fade(0, 100, 32).topStop < fade(0, 100, 32).bottomStop)
        print("PASS: scroll edge opacity, endpoints, small viewport, bounce and closed drawer")
        let trace = [state(true, false), state(true, true), state(false, true), state(true, false),
                     state(true, true), state(true, true, custom: false)]
        precondition(trace.map { $0.draw } == [false, true, false, false, true, false])
        precondition(!state(true, true, portrait: false).wantsHidden)
        precondition(!state(true, true, inset: 0).draw)
        print("PASS: bar policy, system fallback, sheet return, orientation and launcher changes")
    }
}

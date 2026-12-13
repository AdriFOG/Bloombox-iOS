import Foundation

struct MinimalFade {
    let start: CGFloat
    let end: CGFloat
    let topStop: CGFloat
    let bottomStop: CGFloat

    init(content: CGRect, height: CGFloat, enabled: Bool) {
        let scrolls = enabled && height > 0 && content.height > height + 0.5
        start = scrolls ? min(1, max(0, -content.minY / 28)) : 0
        end = scrolls ? min(1, max(0, (content.maxY - height) / 44)) : 0
        let scale = min(1, max(0, height) / 100)
        topStop = 28 * scale / max(1, height)
        bottomStop = 1 - 44 * scale / max(1, height)
    }
}

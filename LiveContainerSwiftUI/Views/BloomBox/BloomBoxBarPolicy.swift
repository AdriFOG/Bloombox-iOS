import Foundation

struct BloomBoxBarPolicy: Equatable {
    let wantsHidden: Bool
    let draw: Bool

    init(custom: Bool, visible: Bool, portrait: Bool, width: CGFloat, inset: CGFloat, hidden: Bool) {
        // Keep a clear central strip for the sensor housing. Unknown geometry
        // and landscape use the system appearance.
        wantsHidden = custom && visible && portrait && width >= 375 && inset >= 44
        draw = wantsHidden && hidden
    }
}

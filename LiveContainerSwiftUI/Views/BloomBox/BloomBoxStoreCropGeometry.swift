import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The frame and image share the same ratio and normalized center in preview and export.
struct BBStoreCropGeometry {
    static let zoomRange: ClosedRange<CGFloat> = 1...5
    static let center = CGPoint(x: 0.5, y: 0.5)

    let image: CGSize
    let viewport: CGSize
    let zoom: CGFloat

    var drawnSize: CGSize {
        guard image.width > 0, image.height > 0, viewport.width > 0, viewport.height > 0 else { return .zero }
        let scale = max(viewport.width / image.width, viewport.height / image.height)
        let amount = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, zoom))
        return CGSize(width: image.width * scale * amount, height: image.height * scale * amount)
    }

    func clamped(_ center: CGPoint) -> CGPoint {
        let size = drawnSize
        guard size.width > 0, size.height > 0 else { return Self.center }
        let x = min(0.5, viewport.width / (2 * size.width))
        let y = min(0.5, viewport.height / (2 * size.height))
        return CGPoint(x: min(1 - x, max(x, center.x)), y: min(1 - y, max(y, center.y)))
    }

    func moved(_ center: CGPoint, by translation: CGSize) -> CGPoint {
        let size = drawnSize
        guard size.width > 0, size.height > 0 else { return Self.center }
        let origin = clamped(center)
        return clamped(CGPoint(x: origin.x - translation.width / size.width,
                               y: origin.y - translation.height / size.height))
    }

    func imageRect(at center: CGPoint) -> CGRect {
        let size = drawnSize
        let focus = clamped(center)
        return CGRect(x: min(0, max(viewport.width - size.width, viewport.width / 2 - focus.x * size.width)),
                      y: min(0, max(viewport.height - size.height, viewport.height / 2 - focus.y * size.height)),
                      width: size.width, height: size.height)
    }
}

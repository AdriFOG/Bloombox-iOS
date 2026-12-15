import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main struct StoreCropGeometryTests {
    static func main() {
        let landscape = CGSize(width: 1600, height: 900)
        let tall = CGSize(width: 1000, height: 2300)
        let cases: [(CGSize, CGSize, CGFloat)] = [
            (landscape, CGSize(width: 220, height: 220), 1),
            (tall, CGSize(width: 800, height: 320), 1),
            (tall, CGSize(width: 800, height: 320), 5),
            (CGSize(width: 144, height: 144), CGSize(width: 220, height: 220), 2),
            (landscape, CGSize(width: 800, height: 320), 0.3)
        ]
        for (image, output, zoom) in cases {
            let view = CGSize(width: output.width / 3, height: output.height / 3)
            let preview = BBStoreCropGeometry(image: image, viewport: view, zoom: zoom)
            let export = BBStoreCropGeometry(image: image, viewport: output, zoom: zoom)
            for delta in [CGSize.zero, CGSize(width: 75, height: -40),
                          CGSize(width: -6000, height: 8000), CGSize(width: 8000, height: -6000)] {
                let focus = preview.moved(BBStoreCropGeometry.center, by: delta)
                let bounds = preview.imageRect(at: focus)
                let rendered = export.imageRect(at: focus)
                precondition(bounds.minX <= 0.000001 && bounds.minY <= 0.000001)
                precondition(bounds.maxX + 0.000001 >= view.width && bounds.maxY + 0.000001 >= view.height)
                precondition(abs(bounds.minX * 3 - rendered.minX) < 0.000001)
                precondition(abs(bounds.minY * 3 - rendered.minY) < 0.000001)
                precondition(abs(bounds.height * 3 - rendered.height) < 0.000001)
                precondition(abs(bounds.width * 3 - rendered.width) < 0.000001)
            }
        }
        let square = CGSize(width: 220, height: 220)
        let exact = BBStoreCropGeometry(image: square, viewport: square, zoom: 1)
        precondition(exact.moved(.zero, by: CGSize(width: 40, height: -40)) == BBStoreCropGeometry.center)
        precondition(exact.imageRect(at: BBStoreCropGeometry.center) == CGRect(origin: .zero, size: square))
        print("PASS: storefront square/banner crop matches export, clamps zoom and does not expose blank edges.")
    }
}

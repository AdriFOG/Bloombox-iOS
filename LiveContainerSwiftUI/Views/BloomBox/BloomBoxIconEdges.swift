import UIKit
import CoreImage

/// Processes icon transparency before BloomBox applies its own icon outline.
/// Callers keep the legacy public type alias so saved icon selections work.
@MainActor enum BloomBoxIconEdges {
    private static let renderer = CIContext(options: [.cacheIntermediates: false])

    static func clean(_ original: UIImage) -> UIImage {
        guard let bitmap = original.cgImage,
              min(bitmap.width, bitmap.height) > 32,
              cornersNeedTrimming(bitmap) else { return original }

        let source = CIImage(cgImage: bitmap)
        let margin = max(1, CGFloat(min(bitmap.width, bitmap.height)) * 0.02)
        let alphaAsGray = source.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)
        ])
        let inside = alphaAsGray.applyingFilter(
            "CIMorphologyMinimum", parameters: [kCIInputRadiusKey: margin])
        let corrected = source.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputMaskImageKey: inside,
            kCIInputBackgroundImageKey: CIImage(color: .clear)
        ])
        let crop = source.extent.insetBy(dx: margin, dy: margin)
        guard let cg = renderer.createCGImage(corrected, from: crop) else { return original }
        return UIImage(cgImage: cg, scale: original.scale, orientation: original.imageOrientation)
    }

    private static func cornersNeedTrimming(_ bitmap: CGImage) -> Bool {
        let width = bitmap.width, height = bitmap.height
        // Large user-supplied artwork is rendered by the standard icon mask.
        guard width <= 4096, height <= 4096 else { return false }
        switch bitmap.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        // Check the same four source pixels without allocating an entire RGBA copy.
        guard let canvas = CGContext(data: nil, width: 1, height: 1,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = canvas.data else { return false }
        canvas.setBlendMode(.copy)
        canvas.interpolationQuality = .none
        for y in [0, height - 1] {
            for x in [0, width - 1] {
                guard let corner = bitmap.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { continue }
                canvas.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                if data.load(fromByteOffset: 3, as: UInt8.self) < 240 { return true }
            }
        }
        return false
    }
}

// Compatibility alias: previously saved icon shapes keep their visual treatment.
typealias LiveBoardIconEdges = BloomBoxIconEdges

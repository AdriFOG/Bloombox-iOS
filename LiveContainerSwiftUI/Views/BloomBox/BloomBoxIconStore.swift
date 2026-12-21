import UIKit
import CoreImage

/// Separate presentation cache: never reuse or rewrite upstream's bordered icon files.
@MainActor enum BloomBoxIconStore {
    private static let icons = BloomMemory.shared
    private static let backgrounds = BloomMemory.shared
    private static let context = CIContext(options: [.cacheIntermediates: false])
    static func identity(_ app: LCAppModel, dark: Bool) -> String {
        String(describing: ObjectIdentifier(app.appInfo)) + app.appInfo.bundlePath() + (dark ? ":dark" : ":light")
    }

    static func image(_ app: LCAppModel, dark: Bool, cacheOnly: Bool = false) -> UIImage? {
        let customizations = BloomBoxAppCustomization.shared
        if let custom = customizations.image(app, cacheOnly: cacheOnly) { return custom }
        // Don't flash the stock icon when the custom artwork is only on disk.
        if cacheOnly, customizations.iconCacheIdentifier(app) != "original" { return nil }
        let key = identity(app, dark: dark) as NSString
        if let image = icons.object(forKey: key) { return image }
        guard !cacheOnly else { return nil }
        guard let image = UIImage.generateIcon(forBundleURL: URL(fileURLWithPath: app.appInfo.bundlePath()), style: dark ? .Dark : .Light, hasBorder: false) else { return nil }
        let cleaned = BloomBoxIconEdges.clean(image)
        icons.setObject(cleaned, forKey: key)
        return cleaned
    }
    static func background(_ app: LCAppModel, dark: Bool) -> UIImage? {
        let key = (String(describing: ObjectIdentifier(app.appInfo)) + app.appInfo.bundlePath() + (dark ? ":dark" : ":light") + ":" + BloomBoxAppCustomization.shared.iconCacheIdentifier(app)) as NSString
        if let image = backgrounds.object(forKey: key) { return image }
        guard let source = image(app, dark: dark) else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let small = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 160), format: format).image { _ in source.draw(in: CGRect(x: 0, y: 0, width: 160, height: 160)) }
        guard let input = CIImage(image: small), let filter = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: input.clampedToExtent(), kCIInputRadiusKey: 18]), let output = filter.outputImage, let cg = context.createCGImage(output, from: input.extent) else { return small }
        let result = UIImage(cgImage: cg); backgrounds.setObject(result, forKey: key)
        return result
    }
}

// Compatibility only: existing host callers and saved names still resolve.
typealias LiveBoardIconStore = BloomBoxIconStore

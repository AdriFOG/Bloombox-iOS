import UIKit
import ImageIO
import os
import Darwin

/// Host-only ownership. A view may retain its image across eviction without
/// invalidating SwiftUI. The weak index can reuse that same image on a redraw.
final class BloomMemory: @unchecked Sendable {
    static let shared = BloomMemory()
    private final class Visible {
        weak var image: UIImage?
        init(_ image: UIImage) { self.image = image }
    }
    private let cache = NSCache<NSString, UIImage>()
    private let visible = NSCache<NSString, Visible>()
    private let lock = NSLock()
    private let mib = 1 << 20
    private var nextCheck = 0.0
    private var pauseUntil = 0.0
    private var generation = 0
    private var hits = 0, misses = 0, warmed = 0, warnings = 0, launches = 0
    private var removed = 0
    private init() {
        cache.countLimit = 384
        visible.countLimit = 768
        updateBudget()
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.trim(.warning)
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let count = BloomTemporaryFiles.clean()
            guard let self else { return }
            self.lock.lock()
            self.removed = count
            self.lock.unlock()
        }
    }

    private func updateBudget() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextCheck else { return }
        nextCheck = now + 5
        let available = Int(os_proc_available_memory()) / mib
        let ceiling = ProcessInfo.processInfo.physicalMemory >= 5 * 1024 * 1024 * 1024 ? 64 : 40
        let budget = now < pauseUntil ? 8 : min(ceiling, max(8, available / 16))
        if cache.totalCostLimit != budget * mib { cache.totalCostLimit = budget * mib }
    }

    func object(forKey key: NSString) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        if let image = cache.object(forKey: key) ?? visible.object(forKey: key)?.image {
            hits &+= 1
            return image
        }
        misses &+= 1
        return nil
    }

    private func insert(_ image: UIImage, _ key: NSString) {
        updateBudget()
        visible.setObject(Visible(image), forKey: key)
        guard let cg = image.cgImage else { return }
        let cost = cg.bytesPerRow * cg.height
        if cost > 0 && cost <= cache.totalCostLimit {
            cache.setObject(image, forKey: key, cost: cost)
        }
    }

    func setObject(_ image: UIImage, forKey key: NSString) {
        lock.lock()
        defer { lock.unlock() }
        insert(image, key)
    }

    func removeObject(forKey key: NSString) {
        lock.lock()
        defer { lock.unlock() }
        visible.removeObject(forKey: key)
        cache.removeObject(forKey: key)
    }

    enum Reason { case warning, launch, manual }
    func trim(_ reason: Reason) {
        let interval = BloomPerformance.begin("BloomMemoryTrim")
        defer { BloomPerformance.end("BloomMemoryTrim", interval) }
        lock.lock()
        defer { lock.unlock() }
        generation &+= 1
        if reason == .warning { warnings &+= 1 }
        if reason == .launch { launches &+= 1 }
        if reason == .manual { visible.removeAllObjects() }
        pauseUntil = max(pauseUntil, ProcessInfo.processInfo.systemUptime + (reason == .warning ? 60 : 10))
        nextCheck = 0
        cache.removeAllObjects()
        updateBudget()
    }

    struct Request: Sendable {
        let url: URL
        let pixels: Int
        var version = ""
        var fillSide: Int? = nil
        var key: NSString {
            if let fillSide { return "fill:\(fillSide):\(pixels):\(version):\(url.path)" as NSString }
            return "file:\(pixels):\(version):\(url.path)" as NSString
        }
    }

    func android(_ url: URL, fillSide: Int? = nil) -> UIImage? {
        // Reinstalls can replace an icon under the same profile and filename.
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let version = "\(info.st_ino)-\(info.st_mtimespec.tv_sec)-\(info.st_mtimespec.tv_nsec)-\(info.st_size)"
        return image(Request(url: url, pixels: 1024, version: version, fillSide: fillSide))
    }

    private func ticket(prefetch: Bool) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        if prefetch {
            updateBudget()
            let process = ProcessInfo.processInfo
            guard process.systemUptime >= pauseUntil, cache.totalCostLimit >= 24 * mib,
                  !process.isLowPowerModeEnabled, process.thermalState.rawValue < 2 else { return nil }
        }
        return generation
    }

    func image(_ request: Request, prefetch: Bool = false) -> UIImage? {
        let key = request.key
        if let cached = object(forKey: key) { return cached }
        guard let token = ticket(prefetch: prefetch) else { return nil }
        let interval = BloomPerformance.begin("BloomMemoryDecode")
        defer { BloomPerformance.end("BloomMemoryDecode", interval) }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(request.url as CFURL, options) else { return nil }
        var maxPixelSize = request.pixels
        // Preserve the short axis of aspect-fill icons, up to the old cap.
        if let side = request.fillSide, side > 0,
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = properties[kCGImagePropertyPixelWidth] as? Int,
           let h = properties[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 {
            let ratio = Double(max(w, h)) / Double(min(w, h))
            maxPixelSize = Int(min(Double(request.pixels), ceil(Double(side) * ratio)))
        }
        let thumb: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumb as CFDictionary) else { return nil }
        let result = UIImage(cgImage: cg)
        lock.lock()
        defer { lock.unlock() }
        // Never wait for a speculative decode. Keep a single winner if focus
        // moved mid-decode and discard stale work after a warning or launch.
        if let winner = cache.object(forKey: key) ?? visible.object(forKey: key)?.image { return winner }
        if token == generation && (!prefetch || !Task.isCancelled) {
            insert(result, key)
            if prefetch { warmed &+= 1 }
        }
        return result
    }

    var summary: String {
        lock.lock()
        defer { lock.unlock() }
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let footprint = status == KERN_SUCCESS ? String(info.phys_footprint / UInt64(mib)) : "—"
        if Locale.preferredLanguages.first?.hasPrefix("es") == true {
            return "BloomPerformance · BloomMemory\nRAM \(footprint) MiB · límite sugerido \(cache.totalCostLimit / mib) MiB\nReusos \(hits) · sin caché \(misses) · precargas \(warmed)\nAvisos \(warnings) · aperturas \(launches) · temporales \(removed)"
        }
        return "BloomPerformance · BloomMemory\nRAM \(footprint) MiB · cache target \(cache.totalCostLimit / mib) MiB\nhits \(hits) · misses \(misses) · prefetch \(warmed)\nwarnings \(warnings) · launches \(launches) · tmp \(removed)"
    }
}

/// Serial, off-main, cancellation inherited from the focused SwiftUI task.
actor BloomArtworkPrefetch {
    static let shared = BloomArtworkPrefetch()
    func warm(_ requests: [BloomMemory.Request]) {
        for request in requests {
            guard !Task.isCancelled else { return }
            autoreleasepool { _ = BloomMemory.shared.image(request, prefetch: true) }
        }
    }
}

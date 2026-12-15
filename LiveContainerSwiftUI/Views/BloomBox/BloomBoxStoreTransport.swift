import Foundation
import SwiftUI
import ImageIO

// One ephemeral session per bounded request. Delegate callbacks are serial.
// No redirect, cookies, authentication, file downloads or intermediate URLs.
private final class BBStoreRequest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private let image: Bool
    private var data = Data()
    private var completion: CheckedContinuation<Data, Error>?

    private init(limit: Int, image: Bool) {
        self.limit = limit
        self.image = image
    }

    static func load(_ url: URL, limit: Int, image: Bool = false) async throws -> Data {
        if image {
            guard BBExternalCatalog.artwork(url.absoluteString) == url else { throw BBExternalCatalog.Failure.invalid }
        } else {
            guard [BBExternalCatalog.manifestURL, BBExternalCatalog.feedURL].contains(url) else {
                throw BBExternalCatalog.Failure.invalid
            }
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = image ? 10 : 20
        config.timeoutIntervalForResource = image ? 15 : 45
        let receiver = BBStoreRequest(limit: limit, image: image)
        let session = URLSession(configuration: config, delegate: receiver, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                receiver.completion = continuation
                let task = session.dataTask(with: url)
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        }, onCancel: { session.getAllTasks { tasks in tasks.forEach { $0.cancel() } } })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.expectedContentLength <= Int64(limit),
              image ? (response.mimeType?.hasPrefix("image/") == true) :
                ["application/json", "text/plain", "application/octet-stream"].contains(response.mimeType ?? "")
        else { completionHandler(.cancel); return }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard chunk.count <= limit - data.count else { data.removeAll(); dataTask.cancel(); return }
        data.append(chunk)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let completion else { return }
        self.completion = nil
        if let error { completion.resume(throwing: error) }
        else if data.isEmpty { completion.resume(throwing: BBExternalCatalog.Failure.transport) }
        else { completion.resume(returning: data) }
    }
}

extension BBStoreRepository {
    static let shared = BBStoreRepository(
        folder: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BloomBoxStore", isDirectory: true),
        fetch: { url, bytes in try await BBStoreRequest.load(url, limit: bytes) })
}

actor BBStoreImages {
    static let shared = BBStoreImages()
    private let cache = NSCache<NSObject, UIImage>()

    init() { cache.totalCostLimit = 20 * 1024 * 1024; cache.countLimit = 100 }

    func thumbnail(_ url: URL, pixels: Int) async -> UIImage? {
        let key = "\(pixels)-\(url.absoluteString)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard !Task.isCancelled,
              let bytes = try? await BBStoreRequest.load(url, limit: pixels > 256 ? 4_000_000 : 1_000_000, image: true),
              !Task.isCancelled else { return nil }
        return decode(bytes, pixels: pixels, key: key)
    }

    // Validated, embedded JPEGs only. Cache by content so repeated app IDs across
    // subscriptions and edits to an existing icon cannot return the wrong image.
    func communityIcon(_ bytes: Data) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let key = bytes as NSData
        if let hit = cache.object(forKey: key) { return hit }
        return decode(bytes, pixels: 240, key: key)
    }

    private func decode(_ bytes: Data, pixels: Int, key: NSObject) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: thumb)
        cache.setObject(image, forKey: key, cost: thumb.bytesPerRow * thumb.height)
        return image
    }
}

struct BBStoreArtwork: View {
    let url: URL?
    let size: CGFloat
    var screenshot = false
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.09)
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: screenshot ? .fit : .fill)
            } else {
                Image(systemName: screenshot ? "photo" : "app.dashed").font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: screenshot ? size * 1.85 : size)
        .clipShape(RoundedRectangle(cornerRadius: min(18, size * 0.28), style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let url else { return }
            let loaded = await BBStoreImages.shared.thumbnail(url, pixels: screenshot ? 850 : 240)
            if !Task.isCancelled { image = loaded }
        }
    }
}

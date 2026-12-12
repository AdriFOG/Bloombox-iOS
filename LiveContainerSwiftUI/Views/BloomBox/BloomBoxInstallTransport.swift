import Foundation
import Darwin

final class BloomBoxInstallTransport: NSObject, URLSessionTaskDelegate {
    static func accepts(_ url: URL, from previous: URL? = nil) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil else { return false }
        if url.scheme?.lowercased() == "https" { return true }
        guard url.scheme?.lowercased() == "http" else { return false }
        if let previous {
            guard previous.scheme?.lowercased() == "http",
                  previous.host?.lowercased() == host,
                  (previous.port ?? 80) == (url.port ?? 80) else { return false }
        }
        if host == "localhost" || host.hasSuffix(".local") { return true }
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            let value = UInt32(bigEndian: v4.s_addr)
            return value >> 24 == 127 || value >> 24 == 10 ||
                value >> 20 == 0xac1 || value >> 16 == 0xc0a8 || value >> 16 == 0xa9fe
        }
        var v6 = in6_addr()
        let address = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).components(separatedBy: "%")[0]
        guard inet_pton(AF_INET6, address, &v6) == 1 else { return false }
        let bytes = withUnsafeBytes(of: v6) { Array($0) }
        return (bytes.prefix(15).allSatisfy { $0 == 0 } && bytes[15] == 1)
            || bytes[0] & 0xfe == 0xfc || (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let origin = response.url, let target = request.url, Self.accepts(target, from: origin)
        else { completionHandler(nil); return }
        completionHandler(request)
    }

    static func manifest(_ url: URL) async throws -> (Data, URL) {
        guard accepts(url) else { throw URLError(.appTransportSecurityRequiresSecureConnection) }
        let (stream, response) = try await URLSession.shared.bytes(from: url, delegate: BloomBoxInstallTransport())
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let final = http.url, accepts(final, from: url) else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            guard data.count < 2_097_152 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, final)
    }
}

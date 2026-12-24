import Foundation
import Network
import Security
import Darwin

// Narrow HTTP/1.1 client for user-requested reviews and community JSON.
// Resolve once per hop, connect to the checked numeric address, and still
// require the original DNS name for SNI and platform certificate trust.
enum BBPublicFetch {
    enum Failure: Error { case origin, response, size, format, busy, timeout, redirectDenied, space, truncated, connection, drivePage }
    enum Kind {
        case catalog, package, selection, page, rom, driveROM, driveApp, browserAPK, appArchive, bstore
        var isDrive: Bool { self == .driveROM || self == .driveApp }
        var limit: Int { self == .catalog ? 262144 : (self == .bstore ? 16 * 1024 * 1024 : (self == .page ? 1048576 : Int.max)) }
    }

    static func valid(_ url: URL) -> Bool {
        guard BBExternalCatalog.link(url.absoluteString) == url, url.fragment == nil,
              let host = url.host, !host.hasSuffix(".invalid"), !host.hasSuffix(".example"),
              !host.contains(".intranet"), !host.hasSuffix(".corp"),
              !url.absoluteString.contains("%00") else { return false }
        return true
    }

    // A browser page may need its fragment for client-side routing. Exclude
    // it only from origin validation; callers still open the original URL.
    static func validWebPage(_ url: URL) -> Bool {
        guard var origin = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        origin.fragment = nil
        origin.port = nil
        guard let checked = origin.url else { return false }
        return valid(checked) && !url.absoluteString.contains("%00")
    }

    static func routable(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 4 else { return false }
        let a = bytes[0], b = bytes[1], c = bytes[2]
        if [0, 10, 127].contains(a) || a >= 224 { return false }
        if a == 100 && (64...127).contains(b) || a == 169 && b == 254 ||
            a == 172 && (16...31).contains(b) || a == 192 && (b == 168 || b == 0 || (b == 88 && c == 99)) ||
            a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100)) ||
            a == 203 && b == 0 && c == 113 { return false }
        return true
    }

    static func address(_ host: String) throws -> IPv4Address {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host + ".", nil, &hints, &list) == 0, let head = list else { throw Failure.connection }
        defer { freeaddrinfo(head) }
        var result: IPv4Address?
        var current = list
        while let node = current {
            guard let pointer = node.pointee.ai_addr, node.pointee.ai_family == AF_INET else { throw Failure.origin }
            var ip = pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            let bytes = withUnsafeBytes(of: &ip) { Data($0) }
            guard routable(Array(bytes)), let candidate = IPv4Address(bytes) else { throw Failure.origin }
            if result == nil { result = candidate }
            current = node.pointee.ai_next
        }
        guard let result else { throw Failure.origin }
        return result
    }

    static func redirect(_ location: String, from url: URL, count: Int) throws -> URL {
        guard count < 3, !location.contains("\\"), let next = URL(string: location, relativeTo: url)?.absoluteURL,
              valid(next), next.host?.lowercased() == url.host?.lowercased() else { throw Failure.origin }
        return next
    }

    // Only trust the Location received directly over the authenticated
    // github.com Release request. Never accept a CDN URL on name alone.
    static func releaseHop(_ source: URL, _ target: URL) -> Bool {
        guard BBPackage.release(source, filename: source.lastPathComponent) else { return false }
        return githubAssetHop(source, target)
    }

    private static func romReleaseHop(_ source: URL, _ target: URL) -> Bool {
        guard BBRomFile.link(source.absoluteString) == source, source.host?.lowercased() == "github.com" else { return false }
        let parts = source.path.split(separator: "/")
        guard parts.count == 6, parts[2] == "releases", parts[3] == "download" else { return false }
        return githubAssetHop(source, target)
    }

    private static func githubAssetHop(_ source: URL, _ target: URL) -> Bool {
        let name = source.lastPathComponent
        guard valid(source), valid(target),
              target.host == "release-assets.githubusercontent.com",
              let components = URLComponents(url: target, resolvingAgainstBaseURL: false),
              let query = components.queryItems else { return false }
        let parts = components.percentEncodedPath.split(separator: "/")
        guard parts.count == 3, parts[0] == "github-production-release-asset",
              UInt64(parts[1]) != nil, UUID(uuidString: String(parts[2])) != nil else { return false }
        func unique(_ key: String) -> String? {
            let matches = query.filter { $0.name == key }
            return matches.count == 1 ? matches.first?.value : nil
        }
        guard let sig = unique("sig"), !sig.isEmpty,
              let disposition = unique("rscd") else { return false }
        // URLComponents preserves a literal '+' in a query value, but GitHub's
        // release CDN uses form encoding here for the space after the semicolon.
        // Match that separator only; don't decode or alter the filename or URL.
        return [" ", "+"].contains { separator in
            disposition == "attachment;\(separator)filename=\(name)" ||
            disposition == "attachment;\(separator)filename=\"\(name)\""
        }
    }

    static func destination(_ location: String, from url: URL, kind: Kind, count: Int) throws -> URL {
        if kind == .selection || kind == .package, count == 0,
           !location.contains("\\"), let target = URL(string: location), releaseHop(url, target) { return target }
        if kind == .browserAPK || kind == .appArchive || (kind == .package && url.pathExtension.lowercased() == "tipa") {
            if count == 0, url.host?.lowercased() == "github.com",
               (kind == .appArchive ? ["zip", "7z", "rar"].contains(url.pathExtension.lowercased()) :
                url.pathExtension.lowercased() == (kind == .browserAPK ? "apk" : "tipa")),
               url.path.split(separator: "/").count == 6,
               url.path.split(separator: "/")[2] == "releases",
               url.path.split(separator: "/")[3] == "download",
               let target = URL(string: location), githubAssetHop(url, target) { return target }
            guard url.host != "release-assets.githubusercontent.com",
                  let next = try? redirect(location, from: url, count: count) else { throw Failure.redirectDenied }
            return next
        }
        if kind.isDrive {
            guard count < 3, !location.contains("\\"), let original = BBDriveROMSource(url),
                  let next = URL(string: location, relativeTo: url)?.absoluteURL,
                  valid(next), original.permitsHop(to: next) else { throw Failure.redirectDenied }
            return next
        }
        if kind == .rom {
            if count == 0, let target = URL(string: location), romReleaseHop(url, target) { return target }
            guard let next = try? redirect(location, from: url, count: count),
                  BBRomFile.link(next.absoluteString) == next,
                  next.lastPathComponent == url.lastPathComponent else { throw Failure.redirectDenied }
            return next
        }
        guard kind != .bstore, let next = try? redirect(location, from: url, count: count),
              kind == .catalog || (kind == .package && url.host != "release-assets.githubusercontent.com") ||
              next.absoluteString == url.absoluteString else { throw Failure.redirectDenied }
        return next
    }

    static func spaceFits(free: Int, stored: Int, target: Int) -> Bool {
        // Remaining download, two IPA sizes for import and 128 MiB headroom.
        let margin = 128 * 1024 * 1024
        guard free >= margin, stored >= 0, target >= stored, target - stored <= free - margin else { return false }
        return target <= (free - margin - (target - stored)) / 2
    }

    static func checkDisk(_ file: URL, stored: Int, target: Int) throws {
        guard let free = try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
              spaceFits(free: free, stored: stored, target: target) else { throw Failure.space }
    }

    // The supplied URL goes through the same TLS and public-address validation as reviews.
    // Only a completed download is copied into the ROMs folder at BloomBox's document root.
    static func downloadROM(_ source: URL, console: BBStoreDraft.Category,
                            progress: @escaping @Sendable (Int, Int?) -> Void,
                            publishArchive: @Sendable (URL, String, String) async throws -> URL,
                            willImport: @Sendable () async throws -> Void = {}) async throws -> URL {
        let drive = BBDriveROMSource(source)
        guard (drive != nil || BBRomFile.link(source.absoluteString, console: console) == source),
              BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
        else { throw Failure.origin }
        return try await transferWithDisposition(resolveDriveURL(source), kind: drive == nil ? .rom : .driveROM,
                                                 progress: progress) { file, final, page, disposition in
            guard !page, BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
            else { throw Failure.origin }
            let filename: String
            if let drive {
                guard drive.permitsHop(to: final),
                      let name = BBDriveROMSource.attachmentName(disposition),
                      BBRomFile.permitsFilename(name, console: console) else { throw Failure.format }
                filename = name
            } else {
                guard final == source || romReleaseHop(source, final) ||
                    (final.host?.lowercased() == source.host?.lowercased() &&
                     final.lastPathComponent == source.lastPathComponent &&
                     BBRomFile.link(final.absoluteString, console: console) == final)
                else { throw Failure.origin }
                filename = source.lastPathComponent
            }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let start = try handle.read(upToCount: 256) ?? Data()
            guard !start.isEmpty else { throw Failure.format }
            let prefix = String(decoding: start, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !prefix.hasPrefix("<!doctype"), !prefix.hasPrefix("<html"),
                  !start.starts(with: [0x7f, 0x45, 0x4c, 0x46]), !start.starts(with: [0x4d, 0x5a]),
                  !start.starts(with: [0xcf, 0xfa, 0xed, 0xfe]),
                  !start.starts(with: [0xfe, 0xed, 0xfa, 0xcf]) else { throw Failure.format }
            try await willImport()
            try Task.checkCancellation()
            guard BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
            else { throw Failure.origin }
            if ["zip", "7z", "rar"].contains((filename as NSString).pathExtension.lowercased()) {
                return try await publishArchive(file, filename, BBRomFile.folder(console))
            }
            return try await BloomBoxFileStore.romDocuments().saveROM(file, filename: filename,
                console: BBRomFile.folder(console), beforePublish: willImport)
        }
    }

    static func downloadDriveApp<T: Sendable>(_ original: URL,
        progress: @escaping @Sendable (Int, Int?) -> Void,
        inspect: @Sendable (URL, URL, String) async throws -> T
    ) async throws -> T {
        guard let share = BBDriveROMSource(original) else { throw Failure.origin }
        return try await transferWithDisposition(resolveDriveURL(original), kind: .driveApp,
                                                 progress: progress) { file, final, page, disposition in
            guard !page, share.permitsHop(to: final),
                  let filename = BBDriveROMSource.attachmentName(disposition)
            else { throw Failure.format }
            return try await inspect(file, final, filename)
        }
    }

    // No caller-provided path, no persistent downloads or shared app-group files.
    static func staged<T: Sendable>(_ source: URL, kind: Kind,
                                     inspect: @Sendable (URL, URL) throws -> T) async throws -> T {
        try await transfer(source, kind: kind, progress: { _, _ in }) { file, final, _ in
            try inspect(file, final)
        }
    }

    static func transfer<T: Sendable>(_ source: URL, kind: Kind,
        progress: @escaping @Sendable (Int, Int?) -> Void,
        inspect: @Sendable (URL, URL, Bool) async throws -> T) async throws -> T {
        try await transferWithDisposition(source, kind: kind, progress: progress) { file, final, page, _ in
            try await inspect(file, final, page)
        }
    }

    private static func transferWithDisposition<T: Sendable>(_ source: URL, kind: Kind,
        progress: @escaping @Sendable (Int, Int?) -> Void,
        inspect: @Sendable (URL, URL, Bool, String?) async throws -> T) async throws -> T {
        let fm = FileManager.default
        let directory = try await workspace.allocate()
        defer { try? fm.removeItem(at: directory) }
        let file = directory.appendingPathComponent(kind == .bstore ? "catalog.bstore" : kind == .catalog ? "catalog.json" : ((kind == .rom || kind == .driveROM) ? "rom.part" : "candidate.ipa"))
        guard fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw Failure.format }
        var url = source
        for count in 0...3 {
            try Task.checkCancellation()
            guard valid(url) else { throw Failure.origin }
            if kind == .catalog || kind == .bstore {
                _ = try BBCommunityCatalog.link(url.absoluteString, feed: true)
                guard (kind == .bstore) == (url.pathExtension.lowercased() == "bstore") else { throw Failure.origin }
            }
            let exchange = Exchange(progress: progress)
            let next = try await exchange.start(url, kind: kind, file: file)
            if let next {
                url = try destination(next, from: url, kind: kind, count: count)
                continue
            }
            try Task.checkCancellation()
            guard valid(url) else { throw Failure.origin }
            if kind == .selection && exchange.reader.page && source != url { throw Failure.format }
            if !exchange.reader.page && kind != .catalog {
                try checkDisk(file, stored: exchange.reader.written, target: exchange.reader.written)
            }
            return try await inspect(file, url, exchange.reader.page, exchange.reader.contentDisposition)
        }
        throw Failure.origin
    }

    // Serialize only allocation. Sweep remnants of a previous process once,
    // before issuing the first directory. Each transfer removes only its own.
    actor Workspace {
        private var swept = false
        private let base: URL

        init(root: URL = FileManager.default.temporaryDirectory) {
            base = root.appendingPathComponent("BBPublicReview-v1", isDirectory: true)
        }

        func allocate() throws -> URL {
            let fm = FileManager.default
            try fm.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard try base.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.format }
            if !swept {
                for old in try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
                    where UUID(uuidString: old.lastPathComponent) != nil {
                    try fm.removeItem(at: old)
                }
                swept = true
            }
            let directory = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            return directory
        }
    }
    private static let workspace = Workspace()

    struct Reader {
        let kind: Kind
        var page = false
        var contentDisposition: String?
        var expected: Int?
        var maximum: Int { page ? 1024 * 1024 : kind.limit }
        var buffer = Data()
        var header = false
        var remaining: Int?
        var written = 0
        var chunked = false
        var terminator = false
        var chunks = 0
        var done = false

        var untilClose = false

        mutating func endOfStream() throws {
            if header && untilClose && written > 0 { done = true }
            guard done, expected == nil || expected == written else { throw Failure.truncated }
        }

        mutating func consume(_ data: Data, prepare: (Int?) throws -> Void = { _ in }, write: (Data) throws -> Void) throws -> String? {
            buffer.append(data)
            if !header {
                guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                    guard buffer.count < 32768 else { throw Failure.response }
                    return nil
                }
                guard buffer.distance(from: buffer.startIndex, to: end.lowerBound) < 32768,
                      let raw = String(data: buffer[..<end.lowerBound], encoding: .isoLatin1) else { throw Failure.response }
                let lines = raw.components(separatedBy: "\r\n")
                let status = lines[0].split(separator: " ")
                guard status.count >= 2, status[0] == "HTTP/1.1" || status[0] == "HTTP/1.0",
                      let code = Int(status[1]) else { throw Failure.response }
                var fields = [String: String]()
                for line in lines.dropFirst() {
                    guard let colon = line.firstIndex(of: ":"), line.first?.isWhitespace == false else { throw Failure.response }
                    let key = line[..<colon].lowercased()
                    if ["location","content-length","transfer-encoding","content-encoding","content-type"].contains(key) ||
                        (kind.isDrive && key == "content-disposition") {
                        guard fields[key] == nil else { throw Failure.response }
                        fields[key] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    }
                }
                if [301,302,303,307,308].contains(code), let target = fields["location"] { return target }
                if kind.isDrive, [401, 403, 404, 410, 429].contains(code) { throw Failure.drivePage }
                guard code == 200, (fields["content-encoding"] ?? "identity").lowercased() == "identity" else { throw Failure.response }
                let mime = fields["content-type"]?.lowercased().components(separatedBy: ";").first ?? ""
                if kind.isDrive, ["text/html", "application/xhtml+xml"].contains(mime) { throw Failure.drivePage }
                if kind.isDrive {
                    contentDisposition = fields["content-disposition"]
                    guard BBDriveROMSource.attachmentName(contentDisposition) != nil else { throw Failure.format }
                }
                let allowed: [String]
                switch kind {
                case .bstore: allowed = ["application/zip","application/octet-stream","application/vnd.bloombox.store"]
                case .catalog: allowed = ["application/json","text/plain","application/octet-stream"]
                case .driveApp: allowed = ["application/zip", "application/x-zip-compressed",
                    "application/x-7z-compressed", "application/x-rar-compressed", "application/vnd.rar",
                    "application/octet-stream", "binary/octet-stream", "application/vnd.android.package-archive",
                    "application/x-itunes-ipa", "application/ipa", "application/x-ios-app"]
                case .appArchive: allowed = ["application/zip", "application/x-zip-compressed",
                    "application/x-7z-compressed", "application/x-rar-compressed", "application/vnd.rar",
                    "application/octet-stream", "binary/octet-stream"]
                case .browserAPK: allowed = ["application/vnd.android.package-archive", "application/zip",
                                             "application/x-zip-compressed", "application/octet-stream", "binary/octet-stream"]
                case .rom, .driveROM: allowed = ["application/octet-stream", "application/zip", "application/x-zip-compressed",
                                      "application/x-7z-compressed", "application/x-rar-compressed", "application/vnd.rar",
                                      "application/x-iso9660-image", "application/x-nintendo-ds-rom",
                                      "application/x-gameboy-rom", "application/x-nes-rom", "binary/octet-stream"]
                default: allowed = ["application/zip","application/x-zip-compressed","application/octet-stream",
                                    "application/x-itunes-ipa","application/ipa","application/x-ios-app"]
                }
                page = (kind == .selection || kind == .page) && ["text/html","application/xhtml+xml"].contains(mime)
                guard page || (kind != .page && allowed.contains(mime)) else { throw Failure.format }
                if let encoding = fields["transfer-encoding"] {
                    guard encoding.lowercased() == "chunked", fields["content-length"] == nil else { throw Failure.response }
                    chunked = true
                } else if let value = fields["content-length"] {
                    guard value.utf8.allSatisfy({ (48...57).contains($0) }),
                          let length = Int(value), length > 0 else { throw Failure.response }
                    guard length <= maximum else { throw Failure.size }
                    expected = length
                    remaining = length
                } else {
                    guard maximum == Int.max else { throw Failure.response }
                    untilClose = true
                }
                if maximum == Int.max { try prepare(expected) }
                buffer.removeSubrange(..<end.upperBound)
                header = true
            }
            let crlf = Data([13,10])
            while !buffer.isEmpty {
                if terminator {
                    guard buffer.count >= 2 else { return nil }
                    guard buffer.starts(with: crlf) else { throw Failure.response }
                    buffer.removeFirst(2)
                    terminator = false
                    if remaining == 0 { done = true; break }
                }
                if chunked && remaining == nil {
                    guard let end = buffer.range(of: crlf) else {
                        guard buffer.count <= 16 else { throw Failure.response }
                        return nil
                    }
                    let size = buffer[..<end.lowerBound]
                    guard size.count <= 16, size.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }), let count = Int(String(decoding: size, as: UTF8.self), radix: 16),
                          count >= 0, count <= maximum - written, (maximum == Int.max || chunks < 65536) else { throw Failure.size }
                    chunks += 1
                    buffer.removeSubrange(..<end.upperBound)
                    remaining = count
                    if count == 0 { terminator = true; continue }
                }
                if untilClose {
                    guard buffer.count <= Int.max - written else { throw Failure.size }
                    try write(buffer)
                    written += buffer.count
                    buffer.removeAll(keepingCapacity: true)
                    return nil
                }
                guard let left = remaining else { throw Failure.response }
                let amount = min(left, buffer.count)
                if amount > 0 {
                    try write(Data(buffer.prefix(amount)))
                    written += amount
                    buffer.removeFirst(amount)
                }
                remaining = left - amount
                if remaining == 0 {
                    if !chunked { done = true; break }
                    remaining = nil
                    terminator = true
                }
            }
            guard !done || (buffer.isEmpty && written > 0) else { throw Failure.response }
            return nil
        }
    }

    // Every mutable field below is confined to queue. No redirects, cookies,
    // proxies or credentials are supplied by an ambient URL session.
    private final class Exchange: @unchecked Sendable {
        private let queue = DispatchQueue(label: "BloomBox.PublicFetch")
        private var task: CheckedContinuation<String?, Error>?
        private var stream: NWConnection?
        private var outputURL: URL?
        private var handle: FileHandle?
        private(set) var reader = Reader(kind: .catalog)
        private let progress: @Sendable (Int, Int?) -> Void
        private var lastUpdate = 0
        private var staged = 0
        private var nextCheck = -1
        private var expectedBytes: Int?
        private var activity = DispatchTime.now()
        private func watchIdle(_ limit: Int) {
            queue.asyncAfter(deadline: .now() + .seconds(limit)) { [weak self] in
                guard let self, self.task != nil else { return }
                if DispatchTime.now() >= self.activity + .seconds(limit) { self.finish(.failure(Failure.timeout)) }
                else { self.watchIdle(limit) }
            }
        }

        init(progress: @escaping @Sendable (Int, Int?) -> Void) { self.progress = progress }
        private var cancelled = false

        func start(_ url: URL, kind: Kind, file: URL) async throws -> String? {
            try await withTaskCancellationHandler(operation: {
                try await withCheckedThrowingContinuation { continuation in
                    queue.async {
                        self.task = continuation
                        guard !self.cancelled, let host = url.host else { self.finish(.failure(CancellationError())); return }
                        self.reader = Reader(kind: kind)
                        if kind == .selection || kind == .package || kind == .rom || kind.isDrive || kind == .browserAPK || kind == .appArchive { self.watchIdle(60) }
                        else {
                            self.queue.asyncAfter(deadline: .now() + (kind == .catalog ? 15 : 120)) { [weak self] in
                                self?.finish(.failure(Failure.timeout))
                            }
                        }
                        DispatchQueue.global(qos: .utility).async {
                            let resolved = Result { try address(host) }
                            self.queue.async {
                                guard self.task != nil else { return }
                                do {
                                    let target = try resolved.get()
                                    self.outputURL = file
                                    self.handle = try FileHandle(forWritingTo: file)
                                    try self.connect(url, host: host, ip: target)
                                } catch { self.finish(.failure(error)) }
                            }
                        }
                    }
                }
            }, onCancel: {
                self.queue.async {
                    self.cancelled = true
                    self.finish(.failure(CancellationError()))
                }
            })
        }

        private func finish(_ result: Result<String?, Error>) {
            guard let task else { return }
            self.task = nil
            stream?.stateUpdateHandler = nil
            stream?.cancel()
            stream = nil
            do { try handle?.close(); task.resume(with: result) }
            catch { task.resume(throwing: error) }
            handle = nil
        }

        private func connect(_ url: URL, host: String, ip: IPv4Address) throws {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw Failure.origin }
            var path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
            if let query = parts.percentEncodedQuery { path += "?" + query }
            guard path.hasPrefix("/"), path.utf8.allSatisfy({ (33...126).contains($0) }) else { throw Failure.origin }
            let tls = NWProtocolTLS.Options()
            let security = tls.securityProtocolOptions
            sec_protocol_options_set_min_tls_protocol_version(security, .TLSv12)
            sec_protocol_options_set_tls_server_name(security, host)
            sec_protocol_options_add_tls_application_protocol(security, "http/1.1")
            sec_protocol_options_set_verify_block(security, { _, trust, complete in
                let reference = sec_trust_copy_ref(trust).takeRetainedValue()
                let policy = SecPolicyCreateSSL(true, host as CFString)
                complete(SecTrustSetPolicies(reference, policy) == errSecSuccess &&
                         SecTrustEvaluateWithError(reference, nil))
            }, DispatchQueue.global(qos: .utility))
            let connection = NWConnection(host: .ipv4(ip), port: .https, using: NWParameters(tls: tls))
            stream = connection
            connection.stateUpdateHandler = { [weak self] state in
                guard let self, self.task != nil else { return }
                switch state {
                case .ready:
                    let request = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n"
                    self.stream?.send(content: Data(request.utf8), completion: .contentProcessed { error in
                        if let error { self.finish(.failure(error)) } else { self.receive() }
                    })
                case .failed(let error), .waiting(let error): self.finish(.failure(error))
                default: break
                }
            }
            connection.start(queue: queue)
        }

        private func receive() {
            stream?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, eof, error in
                guard let self, self.task != nil, let file = self.handle else { return }
                do {
                    if let error { throw error }
                    guard let output = self.outputURL else { throw Failure.format }
                    self.activity = .now()
                    if let data, let location = try self.reader.consume(data, prepare: { total in
                        self.expectedBytes = total
                        self.nextCheck = 0
                        try checkDisk(output, stored: 0, target: total ?? 0)
                        self.progress(0, total)
                    }, write: { bytes in
                        let end = self.staged + bytes.count
                        if self.nextCheck >= 0 && end >= self.nextCheck {
                            try checkDisk(output, stored: self.staged, target: self.expectedBytes ?? end)
                            self.nextCheck = end + 1048576
                        }
                        do { try file.write(contentsOf: bytes) }
                        catch let error as NSError where error.code == NSFileWriteOutOfSpaceError || error.code == Int(ENOSPC) {
                            throw Failure.space
                        }
                        self.staged = end
                    }) {
                        self.finish(.success(location))
                    } else {
                        if eof { try self.reader.endOfStream() }
                        if self.reader.done || self.reader.written - self.lastUpdate >= 262144 {
                            self.lastUpdate = self.reader.written
                            self.progress(self.lastUpdate, self.reader.expected)
                        }
                        if self.reader.done { self.finish(.success(nil)) }
                        else { self.receive() }
                    }
                } catch { self.finish(.failure(error)) }
            }
        }
    }
}

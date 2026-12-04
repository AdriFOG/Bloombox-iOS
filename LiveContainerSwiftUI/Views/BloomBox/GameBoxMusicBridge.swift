import Foundation

struct BloomBoxMediaBridgeSnapshot: Decodable, Equatable {
    let version: Int
    let source: String
    let title: String
    let artist: String
    let updatedAt: Date
    let positionAt: Date
    let duration: Double?
    let position: Double?
    let rate: Double?
    let artwork: Data?
    let ticket: String?
    let ackID: String?
    let ackStatus: String?

    var valid: Bool {
        version == 1 && !title.isEmpty &&
        ["com.google.ios.youtubemusic", "com.spotify.client", "com.apple.music"].contains(source) &&
        (artwork?.count ?? 0) <= 65536
    }

    func isFresh(at date: Date) -> Bool {
        let age = date.timeIntervalSince(updatedAt)
        return age >= -1 && age <= 6
    }

    func reportedPosition(at date: Date) -> Double? {
        guard let position, position.isFinite, position >= 0 else { return nil }
        var result = position
        if let rate, rate.isFinite, rate > 0, rate <= 4,
           positionAt <= updatedAt {
            // Never advance a stale snapshot beyond its last observed heartbeat.
            let reference = isFresh(at: date) ? date : min(date, updatedAt)
            result += max(0, reference.timeIntervalSince(positionAt)) * rate
        }
        if let duration, duration.isFinite, duration > 0 {
            result = min(duration, result)
        }
        return result.isFinite ? result : nil
    }
}


enum GameBoxMusicSource: String, CaseIterable {
    case youtube = "com.google.ios.youtubemusic", spotify = "com.spotify.client", apple = "com.apple.music"

    var name: String {
        switch self {
        case .youtube: return "YouTube Music"
        case .spotify: return "Spotify"
        case .apple: return "Apple Music"
        }
    }

    var launchURL: URL {
        let scheme: String
        switch self {
        case .youtube: scheme = "youtubemusic"
        case .spotify: scheme = "spotify"
        case .apple: scheme = "music"
        }
        return URL(string: "\(scheme)://")!
    }

    func guestURL(folder: String, link: URL? = nil) -> URL? {
        var url = URLComponents()
        url.scheme = "bloomboxmedia"
        url.host = "livecontainer-launch"
        var items = [URLQueryItem(name: "bundle-name", value: folder)]
        if let link {
            items.append(URLQueryItem(name: "open-url", value: Data(link.absoluteString.utf8).base64EncodedString()))
        }
        url.queryItems = items
        return url.url
    }
}

enum GameBoxMusicPlayback {
    case absent, stale, unknown, paused, playing
    var offersCompanion: Bool { self != .playing && self != .paused }
}

extension BloomBoxMediaBridgeSnapshot {
    func playback(at now: Date) -> GameBoxMusicPlayback {
        guard isFresh(at: now) else { return .stale }
        guard let rate, rate.isFinite, (0...4).contains(rate) else { return .unknown }
        return rate == 0 ? .paused : .playing
    }

    func action(at now: Date) -> String? {
        guard source == GameBoxMusicSource.youtube.rawValue,
              let ticket, UUID(uuidString: ticket) != nil else { return nil }
        switch playback(at: now) {
        case .playing: return "pause"
        case .paused: return "play"
        default: return nil
        }
    }
}

struct GameBoxMusicCommand: Codable {
    let id: String
    let issuedAt: Date
    let ticket: String
    let action: String

    enum Status: String { case pending, expired, confirmed, unsupported }

    func status(_ snapshot: BloomBoxMediaBridgeSnapshot?, at now: Date) -> Status {
        if snapshot?.ackID == id, let result = snapshot?.ackStatus.flatMap(Status.init(rawValue:)),
           result != .pending { return result }
        let age = now.timeIntervalSince(issuedAt)
        return (0..<8).contains(age) ? .pending : .expired
    }
}

struct GameBoxMusicBridge {
    let root: URL
    private var marker: URL { root.appendingPathComponent("MediaBloomGameBoxV1.enabled") }
    private var report: URL { root.appendingPathComponent("MediaBloomGameBoxV1.plist") }
    private var request: URL { root.appendingPathComponent("MediaBloomGameBoxV2.command") }
    var enabled: Bool { FileManager.default.fileExists(atPath: marker.path) }

    private func read<T: Decodable>(_ type: T.Type, from url: URL, limit: Int) -> T? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1...limit).contains(size), let data = try? Data(contentsOf: url), data.count <= limit else { return nil }
        return try? PropertyListDecoder().decode(type, from: data)
    }

    var snapshot: BloomBoxMediaBridgeSnapshot? {
        guard enabled, let value = read(BloomBoxMediaBridgeSnapshot.self, from: report, limit: 131072), value.valid else { return nil }
        return value
    }

    var command: GameBoxMusicCommand? { enabled ? read(GameBoxMusicCommand.self, from: request, limit: 2048) : nil }

    func setEnabled(_ value: Bool) throws {
        if enabled == value { return }
        let files = value ? [request, report] : [marker, request, report]
        for file in files where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        if value { try Data().write(to: marker, options: .atomic) }
    }

    func send(_ action: String, ticket: String, at now: Date) throws {
        guard let latest = snapshot, latest.ticket == ticket, latest.action(at: now) == action,
              command?.status(latest, at: now) != .pending else { return }
        let next = GameBoxMusicCommand(id: UUID().uuidString, issuedAt: now, ticket: ticket, action: action)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(next).write(to: request, options: .atomic)
    }
}

struct GameBoxCompanionLink {
    static let home = URL(string: "bloomboxmedia://")!
    static let releases = URL(string: "https://github.com/AdriFOG/MediaBloom-iOS/releases/latest")!
    private(set) var openFailed = false
    var destination: URL { openFailed ? Self.releases : Self.home }
    mutating func completed(_ url: URL, success: Bool) {
        if url == Self.home { openFailed = !success }
    }
}

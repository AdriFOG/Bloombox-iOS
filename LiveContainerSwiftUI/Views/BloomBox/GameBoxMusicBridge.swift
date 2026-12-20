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
    let volumeLevel: Double?
    let volumeTicket: String?
    let volumeAckID: String?
    let pauseDiagnostic: GameBoxPauseDiagnostic?
    // Optional explicit V2 capabilities. Only legacy YouTube tickets imply play/pause.
    let supportedActions: [String]?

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

enum GameBoxPauseDiagnostic: String, Decodable {
    case audioDisabled = "audio_disabled"
    case noAVPlayer = "no_avplayer"
    case rendererOnly = "renderer_only"
    case metadataMismatch = "metadata_mismatch"
    case playerNotReady = "player_not_ready"
    case timelineMismatch = "timeline_mismatch"
    case ambiguous
    case playerWaiting = "player_waiting"
    case unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }
}

enum GameBoxMusicPlayback {
    case absent, stale, unknown, paused, playing
    var offersCompanion: Bool { self != .playing && self != .paused }
}

extension BloomBoxMediaBridgeSnapshot {
    func controllableVolume(at now: Date) -> Double? {
        guard source == GameBoxMusicSource.youtube.rawValue, isFresh(at: now),
              let level = volumeLevel, (0...1).contains(level),
              let volumeTicket, UUID(uuidString: volumeTicket) != nil else { return nil }
        return level
    }

    func playback(at now: Date) -> GameBoxMusicPlayback {
        guard isFresh(at: now) else { return .stale }
        guard let rate, rate.isFinite, (0...4).contains(rate) else { return .unknown }
        return rate == 0 ? .paused : .playing
    }

    func action(at now: Date) -> String? {
        let verb = playback(at: now) == .playing ? "pause" : "play"
        return supports(verb, at: now) ? verb : nil
    }

    func supports(_ verb: String, at now: Date) -> Bool {
        guard valid, isFresh(at: now), let ticket, UUID(uuidString: ticket) != nil else { return false }
        let state = playback(at: now)
        switch verb {
        case "pause": guard state == .playing && pauseDiagnostic == nil else { return false }
        case "play": guard state == .paused && pauseDiagnostic == nil else { return false }
        case "next": guard state == .playing || state == .paused else { return false }
        default: return false
        }
        if let supportedActions { return supportedActions.contains(verb) }
        return source == GameBoxMusicSource.youtube.rawValue && verb != "next"
    }

    func allows(_ verb: String, after command: GameBoxMusicCommand?, at now: Date) -> Bool {
        supports(verb, at: now) && command?.status(self, at: now) != .pending && command?.ticket != ticket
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

struct GameBoxMusicVolumeRequest: Codable {
    let id: String
    let issuedAt: Date
    let ticket: String
    let level: Double

    func status(_ snapshot: BloomBoxMediaBridgeSnapshot?, at now: Date) -> GameBoxMusicCommand.Status {
        if let snapshot, snapshot.volumeAckID == id,
           let applied = snapshot.controllableVolume(at: now),
           abs(applied - level) < 0.001 { return .confirmed }
        return (0..<8).contains(now.timeIntervalSince(issuedAt)) ? .pending : .expired
    }
}

struct GameBoxMusicBridge {
    let root: URL
    private var marker: URL { root.appendingPathComponent("MediaBloomGameBoxV1.enabled") }
    private var report: URL { root.appendingPathComponent("MediaBloomGameBoxV1.plist") }
    private var request: URL { root.appendingPathComponent("MediaBloomGameBoxV2.command") }
    private var volumeURL: URL { root.appendingPathComponent("MediaBloomGameBoxV1.volume") }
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

    var volumeRequest: GameBoxMusicVolumeRequest? {
        enabled ? read(GameBoxMusicVolumeRequest.self, from: volumeURL, limit: 2048) : nil
    }

    @discardableResult
    func setVolume(to requested: Double, at now: Date) throws -> GameBoxMusicVolumeRequest? {
        guard requested.isFinite, let latest = snapshot, let level = latest.controllableVolume(at: now), let ticket = latest.volumeTicket,
              volumeRequest?.status(latest, at: now) != .pending else { return nil }
        let target = (min(1, max(0, requested)) * 100).rounded() / 100
        guard abs(target - level) >= 0.001 else { return nil }
        let next = GameBoxMusicVolumeRequest(id: UUID().uuidString, issuedAt: now, ticket: ticket, level: target)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(next).write(to: volumeURL, options: .atomic)
        return next
    }

    func setEnabled(_ value: Bool) throws {
        if enabled == value { return }
        let files = value ? [request, volumeURL, report] : [marker, request, volumeURL, report]
        for file in files where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        if value { try Data().write(to: marker, options: .atomic) }
    }

    /// Read the mailbox again at tap time. Heartbeats may rotate tickets while
    /// the same track is on screen. Never redirect an action to another track.
    @discardableResult
    func submit(_ action: String, displayed: BloomBoxMediaBridgeSnapshot, at now: Date) throws -> Bool {
        guard displayed.supports(action, at: now), let latest = snapshot,
              latest.source == displayed.source, latest.title == displayed.title,
              latest.artist == displayed.artist, latest.duration == displayed.duration,
              latest.playback(at: now) == displayed.playback(at: now),
              let ticket = latest.ticket else { return false }
        return try send(action, ticket: ticket, at: now)
    }

    @discardableResult
    func send(_ action: String, ticket: String, at now: Date) throws -> Bool {
        guard let latest = snapshot, latest.ticket == ticket,
              latest.allows(action, after: command, at: now) else { return false }
        let next = GameBoxMusicCommand(id: UUID().uuidString, issuedAt: now, ticket: ticket, action: action)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(next).write(to: request, options: .atomic)
        return true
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

extension GameBoxMusicSource {
    func playlistURL(_ input: String) -> URL? {
        guard input.utf8.count <= 2048,
              var url = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased() else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        func validID(_ id: String) -> Bool {
            !id.isEmpty && id.utf8.count <= 160 && id.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
            }
        }
        url.fragment = nil
        switch self {
        case .youtube:
            guard ["music.youtube.com", "www.youtube.com", "youtube.com"].contains(host), path == ["playlist"] else { return nil }
            let ids = (url.queryItems ?? []).filter { $0.name == "list" }
            guard ids.count == 1, let id = ids[0].value, validID(id) else { return nil }
            url.host = "music.youtube.com"
            url.path = "/playlist"
            url.queryItems = [URLQueryItem(name: "list", value: id)]
        case .spotify:
            guard host == "open.spotify.com", path.count == 2, path[0] == "playlist", validID(path[1]) else { return nil }
            url.query = nil
        case .apple:
            guard host == "music.apple.com", path.count == 4, path[0].count == 2, path[1] == "playlist",
                  path[3].hasPrefix("pl."), validID(String(path[3].dropFirst(3))) else { return nil }
            url.query = nil
        }
        return url.url
    }
}

struct GameBoxMusicPresentation {
    var isOpen = false
    private(set) var input = 0

    mutating func handle(_ key: Int) {
        guard isOpen else { return }
        if key == 5 { isOpen = false }
        else if (0...4).contains(key) { input = (input / 10 + 1) * 10 + key }
    }
}

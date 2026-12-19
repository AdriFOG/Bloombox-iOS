import Foundation
import Combine

// A transfer belongs to the launcher, never to a sheet or a tab. Only its
// current attempt may report progress, even when a retry reuses the same row.
@MainActor
final class BloomDownload: ObservableObject, Identifiable {
    typealias Work = @MainActor (BloomDownload) async throws -> Phase
    typealias Permission = @MainActor () async -> Bool
    enum Phase {
        case queued, connecting, retrying, receiving, checking, importing
        case choose([String], @MainActor (Int) -> Work)
        case app(BBMiniDownloadFile, Permission)
        case rom(URL, BloomBoxRPGGameLibrary.Game?)
        case failed(String), cancelled

        var active: Bool {
            switch self {
            case .queued, .connecting, .retrying, .receiving, .checking, .importing: return true
            default: return false
            }
        }
    }

    let id = UUID()
    let name: String
    let profile: String
    let external: Bool
    let artwork: BloomDownloadArtwork?
    @Published fileprivate(set) var phase: Phase = .queued
    private(set) var bytes = 0
    private(set) var total: Int?
    private var attempt = UUID()
    fileprivate var task: Task<Void, Never>?
    fileprivate var work: Work?
    fileprivate let describe: (Error) -> String

    init(name: String, profile: String, external: Bool, artwork: BloomDownloadArtwork? = nil,
         describe: @escaping (Error) -> String,
         work: @escaping Work) {
        self.name = name
        self.profile = profile
        self.external = external
        self.artwork = artwork
        self.describe = describe
        self.work = work
    }

    var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, Double(bytes) / Double(total))
    }

    func retry() {
        attempt = UUID()
        bytes = 0
        total = nil
        phase = .retrying
    }

    func progress() -> @Sendable (Int, Int?) -> Void {
        let token = UUID()
        attempt = token
        return { [weak self] received, expected in
            Task { @MainActor in
                guard let self, self.attempt == token, self.task != nil,
                      received >= self.bytes else { return }
                self.bytes = received
                self.total = expected
                self.phase = .receiving
            }
        }
    }

    func checking(importing: Bool = false) {
        attempt = UUID()
        phase = importing ? .importing : .checking
    }
}

@MainActor
final class BloomDownloadCenter: ObservableObject {
    static let shared = BloomDownloadCenter()
    @Published private(set) var jobs: [BloomDownload] = []
    @Published private(set) var notices: [BloomDownload] = []
    @Published private(set) var opening: UUID?

    @discardableResult
    func enqueue(name: String, profile: String, external: Bool, artwork: BloomDownloadArtwork? = nil,
                 describe: @escaping (Error) -> String,
                 work: @escaping BloomDownload.Work) -> BloomDownload {
        let job = BloomDownload(name: name, profile: profile, external: external, artwork: artwork, describe: describe, work: work)
        jobs.append(job)
        pump()
        return job
    }

    private func pump() {
        // Bound simultaneous network streams and archive staging on older phones.
        while jobs.filter({ $0.task != nil }).count < 3,
              let job = jobs.first(where: { $0.work != nil }), let work = job.work {
            job.work = nil
            job.phase = .connecting
            job.task = Task { @MainActor in
                defer {
                    job.task = nil
                    switch job.phase {
                    case .cancelled: break
                    default: notices.append(job)
                    }
                    pump()
                }
                do {
                    try Task.checkCancellation()
                    let result = try await work(job)
                    // A committed ROM must still refresh the library if cancellation
                    // raced the atomic publication. All other results are disposable.
                    switch result {
                    case .rom: job.phase = result
                    default:
                        try Task.checkCancellation()
                        job.phase = result
                    }
                } catch is CancellationError {
                    job.phase = .cancelled
                } catch {
                    job.phase = Task.isCancelled ? .cancelled : .failed(job.describe(error))
                }
            }
        }
    }

    func choose(_ job: BloomDownload, index: Int) {
        guard case let .choose(names, makeWork) = job.phase, names.indices.contains(index) else { return }
        acknowledge(job)
        job.work = makeWork(index)
        job.phase = .queued
        pump()
    }

    func cancel(_ job: BloomDownload) {
        if let task = job.task { task.cancel() }
        else if job.work != nil {
            job.work = nil
            job.phase = .cancelled
        }
    }

    func acknowledge(_ job: BloomDownload) {
        notices.removeAll { $0.id == job.id }
    }

    func remove(_ job: BloomDownload) {
        guard !job.phase.active, opening != job.id else { return }
        acknowledge(job)
        jobs.removeAll { $0.id == job.id }
    }

    func revokeExternalConsent() {
        for job in jobs where job.external {
            cancel(job)
            switch job.phase {
            case .app, .choose: remove(job)
            default: break
            }
        }
    }

    // Only the banner and the explicit panel action can enter this method.
    func review(_ job: BloomDownload, using importer: BBMiniImportAction) async {
        guard opening == nil, jobs.contains(where: { $0 === job }),
              case let .app(file, allowed) = job.phase else { return }
        opening = job.id
        defer { opening = nil }
        acknowledge(job)
        guard await allowed(), BloomBoxProfileStore.active.id == job.profile,
              FileManager.default.fileExists(atPath: file.url.path) else {
            job.phase = .failed(job.describe(BBPublicFetch.Failure.origin))
            notices.append(job)
            return
        }
        guard !Task.isCancelled else { return }
        if importer.open(file, job.profile) {
            opening = nil
            remove(job) // The chooser now retains the staged package.
        } else {
            notices.append(job) // A busy installer must not consume the file.
        }
    }
}

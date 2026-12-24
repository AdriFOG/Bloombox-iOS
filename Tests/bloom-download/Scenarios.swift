@MainActor final class Detail {
    func app(_ name: String, digest: String? = "test", kind: BBMiniDownloadKind = .ipa,
             allowed: @escaping @MainActor @Sendable () async -> Bool = { true }) -> BloomDownload {
        let url = URL(string: "https://fixture.invalid/" + name + "." + kind.rawValue)!
        let request = BBMiniDownloadRequest(page: url, name: name, digest: digest, stillAllowed: allowed)
        let download = BBAppDownload(choice: .init(url: url, kind: kind), request: request, profile: "test")
        return BloomDownloadCenter.shared.enqueue(name: name, profile: "test", external: true,
            describe: download.failureMessage, work: download.run)
    }
    func rom() -> BloomDownload {
        let download = BBROMDownload(subscription: BBSubscription(), radarStore: nil,
            url: URL(string: "https://fixture.invalid/Test.zip")!, console: .gba,
            title: "Test", artwork: Data([42]))
        return BloomDownloadCenter.shared.enqueue(name: "Test GBA", profile: "test", external: true,
            describe: download.failureDescription, work: download.run)
    }
}

@MainActor func eventually(_ test: () -> Bool) async throws {
    for _ in 0..<500 {
        if test() { return }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    fatalError("Timed out")
}

@MainActor func scenarios() async throws {
    let center = BloomDownloadCenter.shared
    var taps = 0
    let importer = BBMiniImportAction { file, profile in
        taps += 1
        precondition(profile == "test" && FileManager.default.fileExists(atPath: file.url.path))
        return taps == 2
    }
    let docs = LCPath.docPath
    let refresh = NotificationCenter.default.addObserver(forName: .bloomBoxROMFilesChanged, object: nil, queue: nil) { _ in
        let indexed = try! BloomBoxRPGGameLibrary.scan(documents: docs).games
        precondition(indexed.map(\.relativePath) == ["GBA/Test/Test.gba"])
        precondition((try? Data(contentsOf: docs.appendingPathComponent("icon.fixture"))) == Data([42]))
        try! Data().write(to: docs.appendingPathComponent("refreshed"))
    }
    defer { NotificationCenter.default.removeObserver(refresh) }

    var detail: Detail? = Detail()
    weak var released = detail
    let app = detail!.app("Test")
    let rom = detail!.rom()
    let failed = detail!.app("Fail")
    let mismatch = detail!.app("Mismatch", digest: "wrong")
    guard case .queued = mismatch.phase else { fatalError("Expected a queued fourth item") }
    try await eventually { app.fraction == 0.5 && rom.bytes > 0 }
    precondition(rom.fraction == nil)
    detail = nil
    precondition(released == nil)
    print("PASS simultaneous IPA + ROM, 50% and indeterminate progress, detail released")
    try await eventually { center.jobs.allSatisfy { !$0.phase.active } }
    guard case .failed = failed.phase, case .failed = mismatch.phase,
          case .app = app.phase, case .rom(let saved, let game?) = rom.phase else { fatalError("Bad results") }
    precondition(FileManager.default.fileExists(atPath: docs.appendingPathComponent("refreshed").path))
    precondition((try? Data(contentsOf: saved.appendingPathComponent("Test.gba"))) == Data("ROM-test".utf8))
    precondition(Set(center.notices.map(\.id)).count == 4)
    print("PASS isolated HTTP 503, rejected digest fixture, ZIP extracted, ROM published and indexed after icon callback")
    let guest = docs.appendingPathComponent("Guest.app")
    func request() -> URL? {
        try? BloomBoxRPGLegacyLaunch.request(game: game, documents: docs, guestApp: guest, grants: ["ROMs":"write"])
    }
    precondition(request() == nil)
    let folder = guest.appendingPathComponent("Frameworks/mgba.libretro.framework")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data([1]).write(to: folder.appendingPathComponent("mgba.libretro"))
    precondition(request() != nil)
    print("PASS missing and present RetroArch core fixtures")
    precondition(taps == 0)
    await center.review(app, using: importer)
    precondition(taps == 1 && center.jobs.contains { $0 === app })
    await center.review(app, using: importer)
    precondition(taps == 2 && !center.jobs.contains { $0 === app })
    print("PASS explicit review only, busy chooser retains the package")

    let archive = Detail().app("Choose", kind: .zip)
    try await eventually { !archive.phase.active }
    guard case .choose(let choices, _) = archive.phase, choices == ["A.ipa", "B.tipa"] else {
        fatalError("Archive choice missing")
    }
    center.choose(archive, index: 1)
    try await eventually { !archive.phase.active }
    guard case .app(let file, _) = archive.phase, file.url.pathExtension == "tipa" else {
        fatalError("Wrong archive selection")
    }
    precondition(taps == 2)
    print("PASS multi-package ZIP keeps selection alive, TIPA validated by fixture without opening installer")

    let permitted = Detail().app("Android", digest: nil, kind: .apk)
    let blocked = Detail().app("Restricted", kind: .apk)
    let cancelled = Detail().app("Cancelled")
    center.cancel(cancelled)
    try await eventually { center.jobs.allSatisfy { !$0.phase.active } }
    guard case .app(let apk, _) = permitted.phase, apk.url.pathExtension == "apk",
          case .failed = blocked.phase, case .cancelled = cancelled.phase else { fatalError("APK routing") }
    precondition(!center.notices.contains { $0 === cancelled })
    print("PASS APK fixture, publisher constraints and cancellation")

    let permission = Permission()
    let stale = Detail().app("Revoked", allowed: { permission.enabled })
    try await eventually { !stale.phase.active }
    guard case .app = stale.phase else { fatalError("Package not ready") }
    permission.enabled = false
    await center.review(stale, using: importer)
    guard case .failed = stale.phase, taps == 2 else { fatalError("Revoked package opened") }
    print("PASS source revoked between download and tap")

    let direct = try BloomBoxFileStore(root: docs)
    let input = docs.appendingPathComponent("original")
    try Data([23]).write(to: input)
    do {
        _ = try await direct.saveROM(input, filename: "Denied.gba", console: "GBA") {
            throw BBPublicFetch.Failure.origin
        }
        fatalError("direct publish after revocation")
    } catch BBPublicFetch.Failure.origin {}
    let remaining = try FileManager.default.contentsOfDirectory(atPath: docs.appendingPathComponent("ROMs/GBA").path)
    precondition(!remaining.contains("Denied.gba") && !remaining.contains { $0.hasSuffix(".part") })
    print("PASS revocation after copy removes staging before direct rename")
    async let one = Task.detached { try direct.saveROM(input, filename: "Name.gba", console: "GBA") }.value
    async let two = Task.detached { try direct.saveROM(input, filename: "Name.gba", console: "GBA") }.value
    let files = try await [one, two]
    precondition(Set(files.map(\.lastPathComponent)) == ["Name.gba", "Name (2).gba"])
    print("PASS concurrent same-name ROM saves preserve both copies")
}
@MainActor final class Permission { var enabled = true }
try await scenarios()

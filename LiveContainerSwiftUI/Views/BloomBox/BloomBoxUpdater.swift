import Foundation
import SwiftUI
import CryptoKit
import UserNotifications
import Network
import BackgroundTasks

@MainActor final class BloomBoxUpdater: ObservableObject {
    static let shared = BloomBoxUpdater()
    static let installNotification = Notification.Name("BloomBoxVerifiedSelfUpdate")
    private let defaults = UserDefaults.standard
    private var cachedAnnouncements: [BloomBoxUpdateRelease]?
    @Published var releases: [BloomBoxUpdateRelease] = [] { didSet { cachedAnnouncements = nil } }
    @Published var busy = false
    @Published var status = ""
    @Published var readyTag = ""
    @Published private var dismissedBannerTag = ""
    @Published var showPanel = false
    @Published var panelReleaseTag: String?
    @Published private(set) var downloadingTag: String?
    @Published private(set) var downloadFraction: Double?
    private var pendingHandoff: URL?
    private var handoffClaimed = false
    private var handoffTimeout: Task<Void, Never>?
    private var handoffContinuation: CheckedContinuation<Void, Error>?
    private var installRequested = false
    private var diagnosticStage = "idle"

    private func trace(_ event: String, _ detail: String = "") {
        diagnosticStage = event
        do {
            try BloomBoxUpdateLog.append(event + (detail.isEmpty ? "" : " " + detail),
                                         in: BloomBoxUpdateStorage.directory())
        } catch {
            NSLog("[BloomBoxUpdater] Diagnostic write failed: %@", BloomBoxUpdateLog.safeError(error))
        }
    }

    private func report(_ error: Error) {
        let stage = diagnosticStage
        let code = BloomBoxUpdateLog.safeError(error)
        trace("error", "stage=" + stage + " " + code)
        let explanation: String
        let ns = error as NSError
        if ns.domain == "BloomBoxUpdateHTTP" {
            explanation = tr("GitHub respondió con un error HTTP", "GitHub returned an HTTP error")
        } else if ns.domain == "BloomBoxUpdateTransfer" && ns.code == 4 {
            explanation = tr("No se pudo conservar el archivo al terminar la descarga", "Could not retain the file when the download finished")
        } else {
            switch stage {
            case "prepare", "cache.inspect": explanation = tr("No se pudo preparar el almacenamiento", "Could not prepare storage")
            case "download.start": explanation = tr("Falló la descarga de la IPA", "IPA download failed")
            case "download.retained", "verify.start": explanation = tr("Falló la verificación de tamaño, firma de integridad o compatibilidad", "Size, integrity or compatibility check failed")
            case "publish.start": explanation = tr("No se pudo guardar la IPA verificada", "Could not save the verified IPA")
            case "handoff.stage", "handoff.retry": explanation = tr("No se pudo preparar el archivo para SideStore", "Could not prepare the file for SideStore")
            case "handoff.request", "handoff.claim", "handoff.external": explanation = tr("No se pudo abrir SideStore para instalar", "Could not open SideStore for installation")
            case "catalog.start": explanation = tr("No se pudieron consultar las versiones", "Could not check releases")
            case "network.wifi": explanation = tr("Conéctate a Wi-Fi para descargar la actualización", "Connect to Wi-Fi to download the update")
            default: explanation = tr("No se pudo completar la actualización", "Could not complete the update")
            }
        }
        if ns.domain == "BloomBoxUpdater" {
            status = error.localizedDescription + " (" + code + ")"
        } else {
            status = explanation + " (" + code + ")"
        }
    }

    func exportLog() -> URL? {
        do {
            let root = try BloomBoxUpdateStorage.directory()
            let url = BloomBoxUpdateLog.file(in: root)
            if !FileManager.default.fileExists(atPath: url.path) {
                try BloomBoxUpdateLog.append("diagnostics.empty", in: root)
            }
            return url
        } catch {
            status = tr("No se pudo exportar el registro", "Could not export the log") + " (" + BloomBoxUpdateLog.safeError(error) + ")"
            return nil
        }
    }

    // The temporary file is only guaranteed to live until the completion
    // callback returns. Move it synchronously on URLSession's callback queue.
    nonisolated private static func downloadRetained(session: URLSession, url: URL, root: URL) async throws -> URL {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                session.downloadTask(with: url) { file, response, error in
                    do {
                        let retained = try BloomBoxUpdateTransfer.finish(file: file, response: response, error: error, in: root)
                        continuation.resume(returning: retained)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }.resume()
            }
        }, onCancel: {
            session.invalidateAndCancel()
        })
    }
    @Published var channel: BloomBoxUpdateChannel = .stable {
        didSet { defaults.set(channel.rawValue, forKey: "BloomBoxUpdateChannel") }
    }
    @Published var notifyBeta = false {
        didSet {
            cachedAnnouncements = nil
            defaults.set(notifyBeta, forKey: "BloomBoxUpdateNotifyBeta")
            if !notifyBeta { clearNotification(.beta) }
        }
    }
    @Published var notifyNightly = false {
        didSet {
            cachedAnnouncements = nil
            defaults.set(notifyNightly, forKey: "BloomBoxUpdateNotifyNightly")
            if !notifyNightly { clearNotification(.nightly) }
        }
    }
    @Published var autoInstallStable = true { didSet { defaults.set(autoInstallStable, forKey: BloomBoxAutomaticPolicy.installKey) } }
    @Published var autoDownload = true { didSet { defaults.set(autoDownload, forKey: "BloomBoxUpdateAutoDownload") } }
    @Published var wifiOnly = true { didSet { defaults.set(wifiOnly, forKey: "BloomBoxUpdateWiFi") } }
    @Published var skippedTag = "" { didSet { cachedAnnouncements = nil; defaults.set(skippedTag, forKey: "BloomBoxUpdateSkipped") } }
    private var lastCheck = Date.distantPast
    private var monitor = NWPathMonitor()
    private var onWiFi = false
    private(set) lazy var installedTag = Bundle.main.object(forInfoDictionaryKey: "BloomBoxReleaseTag") as? String ?? ""
    private(set) lazy var installedCommit = Bundle.main.object(forInfoDictionaryKey: "BloomBoxBuildCommit") as? String ?? ""
    private(set) lazy var installedDate: Date? = {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "BloomBoxBuildDate") as? String else { return nil }
        return ISO8601DateFormatter().date(from: s)
    }()
    var available: [BloomBoxUpdateRelease] { releases.filter { $0.channel == channel }.sorted(by: BloomBoxUpdateRelease.newer) }
    var latest: BloomBoxUpdateRelease? {
        BloomBoxUpdatePolicy.latest(in: channel, releases: releases, installedTag: installedTag,
            installedCommit: installedCommit, installedDate: installedDate, skippedTag: skippedTag)
    }
    var announcements: [BloomBoxUpdateRelease] {
        if let cachedAnnouncements { return cachedAnnouncements }
        let result = BloomBoxUpdatePolicy.announcements(releases: releases, installedTag: installedTag,
            installedCommit: installedCommit, installedDate: installedDate, skippedTag: skippedTag,
            beta: notifyBeta, nightly: notifyNightly)
        cachedAnnouncements = result
        return result
    }
    var announcedRelease: BloomBoxUpdateRelease? { announcements.first }
    var bannerVisible: Bool {
        guard let release = announcedRelease else { return false }
        return release.id != dismissedBannerTag
    }
    func dismissBanner() { dismissedBannerTag = announcedRelease?.id ?? "" }
    func openDetails(_ release: BloomBoxUpdateRelease) {
        panelReleaseTag = release.id
        showPanel = true
    }
    private init() {
        let tag = Bundle.main.object(forInfoDictionaryKey: "BloomBoxReleaseTag") as? String ?? ""
        let initial: BloomBoxUpdateChannel = tag.hasPrefix("nightly-") ? .nightly : (tag.contains("-beta.") ? .beta : .stable)
        channel = BloomBoxUpdateChannel(rawValue: defaults.string(forKey: "BloomBoxUpdateChannel") ?? "") ?? initial
        // Experimental notifications require explicit opt-in, independent of browsing channel.
        notifyBeta = defaults.bool(forKey: "BloomBoxUpdateNotifyBeta")
        notifyNightly = defaults.bool(forKey: "BloomBoxUpdateNotifyNightly")
        autoInstallStable = BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.installKey)
        autoDownload = defaults.object(forKey: "BloomBoxUpdateAutoDownload") as? Bool ?? true
        wifiOnly = defaults.object(forKey: "BloomBoxUpdateWiFi") as? Bool ?? true
        skippedTag = defaults.string(forKey: "BloomBoxUpdateSkipped") ?? ""
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
            Task { @MainActor in self?.onWiFi = wifi }
        }
        monitor.start(queue: DispatchQueue(label: "BloomBoxUpdateNetwork"))
    }
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    func check(force: Bool = false, allowDownload: Bool = true) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if force || Date().timeIntervalSince(lastCheck) > 1800 {
            do {
                trace("catalog.start")
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/AdriFOG/Bloombox-iOS/releases?per_page=100")!)
                request.timeoutInterval = 25
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8 * 1024 * 1024 else { throw failure("GitHub") }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                try Task.checkCancellation()
                releases = try decoder.decode([BloomBoxUpdateRelease].self, from: data).filter { $0.officialAsset != nil }
                lastCheck = Date()
                status = tr("Comprobación completada", "Check complete")
                trace("catalog.success", "releases=" + String(releases.count))
            } catch { report(error); return }
        }
        guard !Task.isCancelled else { return }
        // At most one automatic download: the highest-priority allowed update.
        if allowDownload, autoDownload, (!wifiOnly || onWiFi), let release = announcedRelease,
           readyTag != release.id || localIPA(release) == nil {
            do {
                let active = try await prepare(release)
                if let asset = release.officialAsset { pruneAfterDownload(active, size: asset.size) }
            } catch { report(error) }
        }
        for release in announcements {
            guard !Task.isCancelled else { return }
            await notify(release)
        }
    }
    func foregroundAutomation() async {
        await check()
        await syncSigningAlerts()
        guard BBSigner.current == .side, autoInstallStable, autoDownload, !busy, !installRequested,
              UIApplication.shared.applicationState == .active,
              BloomSignSourceAdapter.available, UserDefaults.sideStoreExist(), !BloomSignSourceAdapter.operationInProgress,
              BloomBoxAutoRenewal.tunnelPresent, (!wifiOnly || onWiFi),
              let release = announcements.first(where: { $0.channel == .stable }),
              isReady(release) else { return }
        let key = "BloomBoxAutoInstallAttempt." + release.id
        guard Date().timeIntervalSince(defaults.object(forKey: key) as? Date ?? .distantPast) >= 86400 else { return }
        defaults.set(Date(), forKey: key)
        // Existing verified handoff retains the host replacement confirmation.
        await install(release)
    }

    func syncSigningAlerts() async {
        await BloomBoxHostRenewalReminder.shared.synchronize()
        let center = UNUserNotificationCenter.current()
        let identifiers = ["BloomBoxSigningExpiry24h", "BloomBoxSigningExpiry1h"]
        guard BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.alertsKey) else {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            return
        }
        let permission = await center.notificationSettings()
        guard permission.authorizationStatus == .authorized || permission.authorizationStatus == .provisional,
              let snapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps() else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard let earliest = snapshot.apps.filter({ $0.isActive && $0.expiration > Date() }).min(by: { $0.expiration < $1.expiration }) else { return }
        for (index, offset) in [86400.0, 3600.0].enumerated() {
            let fire = earliest.expiration.addingTimeInterval(-offset)
            guard fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = tr("Firma de BloomBox", "BloomBox signing")
            content.body = earliest.name + " · " + (index == 0 ? tr("Caduca en 24 horas", "Expires in 24 hours") : tr("Caduca en una hora", "Expires in one hour"))
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifiers[index], content: content, trigger: trigger))
        }
    }

    private static let refreshID = "com.kdt.livecontainer.bgtask.bloombox-update"
    private static var refreshRegistered = false

    static func registerBackgroundRefresh() {
        guard !refreshRegistered,
              (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.contains(refreshID) == true else { return }
        refreshRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshID, using: .main) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            let operation = Task { @MainActor in
                let updater = BloomBoxUpdater.shared
                let previous = updater.lastCheck
                scheduleBackgroundRefresh()
                await updater.check(force: true, allowDownload: false)
                refresh.setTaskCompleted(success: !Task.isCancelled && updater.lastCheck > previous)
            }
            refresh.expirationHandler = { operation.cancel() }
        }
    }
    static func scheduleBackgroundRefresh() {
        guard refreshRegistered, UserDefaults.standard.bool(forKey: "BloomBoxWizardInitialCompletedV1") else { return }
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func clearNotification(_ channel: BloomBoxUpdateChannel) {
        let id = "BloomBoxUpdateAvailable." + channel.rawValue
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
    private func notify(_ release: BloomBoxUpdateRelease) async {
        guard BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.alertsKey),
              let channel = release.channel,
              channel == .stable || (channel == .beta ? notifyBeta : notifyNightly) else { return }
        let key = "BloomBoxUpdateNotified." + channel.rawValue
        guard defaults.string(forKey: key) != release.id else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional,
              announcements.contains(where: { $0.id == release.id }) else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("Actualización de BloomBox", "BloomBox update") + " · " + channel.title
        content.body = release.id + " · " + (isReady(release) ? tr("Lista para instalar", "Ready to install") : tr("Disponible", "Available"))
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: "BloomBoxUpdateAvailable." + channel.rawValue, content: content, trigger: nil))
            defaults.set(release.id, forKey: key)
        } catch { }
    }
    func requestNotifications() async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        await BloomBoxHostRenewalReminder.shared.synchronize()
    }
    func skip(_ release: BloomBoxUpdateRelease) {
        guard release.channel != .stable else { return }
        skippedTag = release.id
        if let channel = release.channel { clearNotification(channel) }
    }
    private func failure(_ detail: String) -> NSError {
        NSError(domain: "BloomBoxUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: tr("No se pudo verificar la actualización: ", "Could not verify update: ") + detail])
    }
    private func destination(_ asset: BloomBoxUpdateRelease.Asset) throws -> URL {
        try BloomBoxUpdateStorage.destination(asset, in: BloomBoxUpdateStorage.directory())
    }
    nonisolated private static func validate(_ url: URL, asset: BloomBoxUpdateRelease.Asset, installedID: String, extensions: Set<String>) throws {
        let interval = BloomPerformance.begin("UpdateVerify")
        defer { BloomPerformance.end("UpdateVerify", interval) }
        let fm = FileManager.default
        func invalid(_ reason: String) -> NSError { NSError(domain: "BloomBoxUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "IPA: " + reason]) }
        guard (try fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value == asset.size else { throw invalid("tamaño / size") }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty { hash.update(data: chunk) }
        let digest = "sha256:" + hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == asset.digest?.lowercased() else { throw invalid("SHA-256") }
        let ipa = try BloomBoxArchive.inspectIPA(url)
        guard let bundle = ipa["bundle"] as? String, BloomBoxRAMRelease.compatibleIdentity(installed: installedID, sourceBundle: bundle) else { throw invalid("identidad / identity") }
        guard BloomBoxRAMRelease.preservesExtensions(installed: extensions, candidate: Set(ipa["extensions"] as? [String] ?? [])) else { throw invalid("extensiones / extensions") }
    }
    // Only the explicit download/check paths may prune, never install().
    private func pruneAfterDownload(_ active: URL, size: Int64) {
        guard !installRequested, BloomBoxUpdateStorage.hasExpectedFile(active, size: size) else { return }
        let root = active.deletingLastPathComponent()
        BloomBoxUpdateStorage.pruneIdle(in: root, preserving: active) { event in
            do { try BloomBoxUpdateLog.append(event, in: root) }
            catch { NSLog("[BloomBoxUpdater] Cleanup log failed: %@", BloomBoxUpdateLog.safeError(error)) }
        }
        let exists = BloomBoxUpdateStorage.hasExpectedFile(active, size: size)
        trace("cleanup.complete", "activeExists=" + String(exists))
        if !exists {
            readyTag = ""
            report(CocoaError(.fileReadNoSuchFile))
        }
    }

    private func prepare(_ release: BloomBoxUpdateRelease) async throws -> URL {
        trace("prepare", "installed=" + installedTag + " target=" + release.id)
        guard let asset = release.officialAsset else { throw failure("asset") }
        downloadingTag = release.id
        downloadFraction = nil
        defer { downloadingTag = nil; downloadFraction = nil }
        let dest = try destination(asset)
        let fm = FileManager.default
        let installedID = Bundle.main.bundleIdentifier ?? ""
        let extensions = Set(((try? fm.contentsOfDirectory(atPath: Bundle.main.builtInPlugInsURL?.path ?? "")) ?? []).filter { $0.hasSuffix(".appex") })
        trace("cache.inspect", "expectedBytes=" + String(asset.size))
        if BloomBoxUpdateStorage.hasExpectedFile(dest, size: asset.size) {
            trace("verify.start", "source=cache")
            status = tr("Verificando IPA guardada…", "Verifying cached IPA…")
            do {
                try await Task.detached(priority: .utility) { try Self.validate(dest, asset: asset, installedID: installedID, extensions: extensions) }.value
                readyTag = release.id
                status = tr("IPA verificada, lista para instalar", "Verified IPA, ready to install")
                guard BloomBoxUpdateStorage.hasExpectedFile(dest, size: asset.size) else { throw CocoaError(.fileReadNoSuchFile) }
                trace("ready", "source=cache activeExists=true")
                return dest
            } catch {
                trace("cache.invalid", BloomBoxUpdateLog.safeError(error))
                if readyTag == release.id { readyTag = "" }
                try Task.checkCancellation()
            }
        }
        if readyTag == release.id { readyTag = "" }
        if fm.fileExists(atPath: dest.path) {
            trace("cache.replace", "file=" + dest.lastPathComponent + " reason=invalid_or_incomplete")
            try fm.removeItem(at: dest)
            trace("cache.replace.removed", "file=" + dest.lastPathComponent)
        }
        trace("network.wifi", "wifiOnly=" + String(wifiOnly) + " onWiFi=" + String(onWiFi))
        guard !wifiOnly || onWiFi else { throw failure(tr("Se requiere Wi-Fi", "Wi-Fi required")) }
        trace("download.start", "expectedBytes=" + String(asset.size))
        status = tr("Descargando IPA…", "Downloading IPA…")
        downloadFraction = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.allowsCellularAccess = !wifiOnly
        configuration.timeoutIntervalForRequest = 35
        configuration.timeoutIntervalForResource = 240
        let session = URLSession(configuration: configuration)
        let reporter = Task { @MainActor in
            while !Task.isCancelled {
                let tasks: [URLSessionTask] = await withCheckedContinuation { continuation in
                    session.getAllTasks { continuation.resume(returning: $0) }
                }
                guard !Task.isCancelled else { return }
                if let task = tasks.first, asset.size > 0 {
                    self.downloadFraction = min(1, max(0, Double(task.countOfBytesReceived) / Double(asset.size)))
                }
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
        }
        defer { reporter.cancel(); session.finishTasksAndInvalidate() }
        let partial = try await Self.downloadRetained(session: session, url: asset.browser_download_url,
                                                      root: dest.deletingLastPathComponent())
        defer { try? fm.removeItem(at: partial) }
        reporter.cancel()
        downloadFraction = nil
        trace("download.retained", "expectedSize=" + String(BloomBoxUpdateStorage.hasExpectedFile(partial, size: asset.size)))
        try Task.checkCancellation()
        trace("verify.start", "source=download")
        status = tr("Verificando SHA-256 e identidad de la IPA…", "Verifying IPA SHA-256 and identity…")
        try await Task.detached(priority: .utility) { try Self.validate(partial, asset: asset, installedID: installedID, extensions: extensions) }.value
        try Task.checkCancellation()
        trace("publish.start")
        try fm.moveItem(at: partial, to: dest)
        guard BloomBoxUpdateStorage.hasExpectedFile(dest, size: asset.size) else { throw CocoaError(.fileReadNoSuchFile) }
        // No pruning or removal of other cached IPAs on this path.
        readyTag = release.id
        status = tr("IPA verificada, lista para instalar", "Verified IPA, ready to install")
        trace("ready", "source=download activeExists=true")
        return dest
    }
    func download(_ release: BloomBoxUpdateRelease) async {
        guard !busy else { return }
        guard !wifiOnly || onWiFi else {
            status = tr("Conéctate a Wi-Fi para descargar la actualización.", "Connect to Wi-Fi to download the update.")
            return
        }
        busy = true
        defer { busy = false }
        do {
                let active = try await prepare(release)
                if let asset = release.officialAsset { pruneAfterDownload(active, size: asset.size) }
            } catch { report(error) }
    }
    func install(_ release: BloomBoxUpdateRelease) async {
        guard BBSigner.current == .side else {
            status = "Comparte la IPA verificada con un instalador externo. Una extensión de BloomBox no puede garantizar su propia sustitución."
            return
        }
        guard !installRequested else { return }
        installRequested = true
        defer { installRequested = false }
        while busy {
            do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return }
        }
        guard !Task.isCancelled else { return }
        busy = true
        defer { busy = false }
        do {
            trace("install.start", "target=" + release.id)
            if wifiOnly && !onWiFi && localIPA(release) == nil {
                trace("network.wifi")
                throw failure(tr("Conéctate a Wi-Fi", "Connect to Wi-Fi"))
            }
            let verified = try await prepare(release)
            guard let asset = release.officialAsset else { throw failure("asset") }
            trace("install.verified", "activeExists=" + String(BloomBoxUpdateStorage.hasExpectedFile(verified, size: asset.size)))
            var link = URLComponents()
            link.scheme = "sidestore"
            link.host = "install"
            if UserDefaults.sideStoreExist() {
                trace("handoff.stage")
                status = tr("Preparando IPA para SideStore…", "Preparing IPA for SideStore…")
                let root = try BloomBoxUpdateStorage.directory()
                let source = verified
                trace("handoff.source", "activeExists=" + String(BloomBoxUpdateStorage.hasExpectedFile(source, size: asset.size)))
                let staged: URL
                do {
                    staged = try await Task.detached(priority: .userInitiated) {
                        try BloomBoxUpdateStorage.stage(source, size: asset.size, in: root)
                    }.value
                } catch {
                    // A missing file can be recovered once without weakening validation.
                    guard !BloomBoxUpdateStorage.hasExpectedFile(source, size: asset.size) else { throw error }
                    readyTag = ""
                    trace("handoff.retry", BloomBoxUpdateLog.safeError(error))
                    let recovered = try await prepare(release)
                    trace("handoff.stage", "activeExists=" + String(BloomBoxUpdateStorage.hasExpectedFile(recovered, size: asset.size)))
                    staged = try await Task.detached(priority: .userInitiated) {
                        try BloomBoxUpdateStorage.stage(recovered, size: asset.size, in: root)
                    }.value
                }
                trace("handoff.copy", "activeExists=" + String(BloomBoxUpdateStorage.hasExpectedFile(source, size: asset.size)) + " stagedExists=" + String(BloomBoxUpdateStorage.hasExpectedFile(staged, size: asset.size)))
                guard BloomBoxUpdateStorage.hasExpectedFile(staged, size: asset.size) else { throw CocoaError(.fileReadNoSuchFile) }
                guard let url = BloomSignNativeInstallRequest.link(for: staged) else { throw failure("SideStore") }
                status = tr("Enviando la IPA verificada a SideStore…", "Handing the verified IPA to SideStore…")
                trace("handoff.request", "fileReady=" + String(BloomBoxUpdateStorage.hasExpectedFile(staged, size: asset.size)))
                try await requestHandoff(url)
                trace("handoff.returned")
                status = tr("Solicitud enviada a SideStore. Confirma la instalación allí.", "Request sent to SideStore. Confirm installation there.")
            } else {
                link.queryItems = [URLQueryItem(name: "url", value: asset.browser_download_url.absoluteString)]
                guard let url = link.url else { throw failure("SideStore") }
                status = tr("Abriendo SideStore externo; puede descargar de nuevo.", "Opening external SideStore; it may download again.")
                trace("handoff.external")
                let opened = await UIApplication.shared.open(url)
                if !opened { throw failure(tr("SideStore no está disponible. Comparte la IPA verificada.", "SideStore unavailable. Share the verified IPA.")) }
                trace("handoff.returned", "external=true")
            }
        } catch { report(error) }
    }
    // A fire-and-forget notification previously allowed a rejected handoff to disappear silently.
    private func requestHandoff(_ url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingHandoff = url
            handoffClaimed = false
            handoffContinuation = continuation
            NotificationCenter.default.post(name: Self.installNotification, object: url)
            if !handoffClaimed {
                finishHandoff(url, error: failure(tr("SideStore no recibió la solicitud", "SideStore did not receive the request")))
            } else if pendingHandoff == url {
                handoffTimeout = Task { @MainActor [weak self] in
                    do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                    guard let self, self.pendingHandoff == url else { return }
                    self.finishHandoff(url, error: self.failure(self.tr("No se confirmó la apertura del instalador. Revisa el motor antes de reintentar.", "Installer opening was not confirmed. Check the signing engine before retrying.")))
                }
            }
        }
    }
    func claimHandoff(_ url: URL) -> Bool {
        guard pendingHandoff == url, !handoffClaimed else { return false }
        handoffClaimed = true
        trace("handoff.claim")
        return true
    }
    func finishHandoff(_ url: URL, error: Error? = nil) {
        guard pendingHandoff == url, let continuation = handoffContinuation else { return }
        handoffTimeout?.cancel()
        handoffTimeout = nil
        pendingHandoff = nil
        handoffContinuation = nil
        handoffClaimed = false
        if let error { continuation.resume(throwing: error) }
        else { continuation.resume(returning: ()) }
    }
    func localIPA(_ release: BloomBoxUpdateRelease) -> URL? {
        guard let asset = release.officialAsset, let url = try? destination(asset),
              BloomBoxUpdateStorage.hasExpectedFile(url, size: asset.size) else { return nil }
        return url
    }
    func isReady(_ release: BloomBoxUpdateRelease) -> Bool {
        readyTag == release.id && localIPA(release) != nil
    }
}

struct BloomBoxUpdateView: View {
    @ObservedObject private var updater = BloomBoxUpdater.shared
    @State private var selected: BloomBoxUpdateRelease?
    @State private var sharedIPA: URL?
    @State private var updateIPA: URL?
    @AppStorage(BBSigner.key) private var signer = ""
    private var bari: Bool { signer == BBSigner.bari.rawValue }
    let focusedTag: String?
    let ownsBackdrop: Bool
    init(focusedTag: String? = nil, ownsBackdrop: Bool = true) {
        self.focusedTag = focusedTag
        self.ownsBackdrop = ownsBackdrop
    }
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill").font(.system(size: 50)).foregroundStyle(.purple)
                    Text("BloomBox").font(.title.bold())
                    Text(updater.installedTag.isEmpty ? tr("Compilación sin etiqueta", "Unlabelled build") : updater.installedTag).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(20).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Canal de actualización", "Update channel")).font(.headline)
                    Picker(tr("Canal", "Channel"), selection: $updater.channel) {
                        ForEach(BloomBoxUpdateChannel.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).disabled(updater.busy)
                    Text(updater.channel == .stable ? tr("Versiones finales", "Final releases") : updater.channel == .beta ? tr("Versiones de prueba", "Preview releases") : tr("Compilaciones experimentales", "Experimental builds")).font(.footnote).foregroundStyle(.secondary)
                    Toggle(tr("Descarga automática", "Automatic downloads"), isOn: $updater.autoDownload)
                    if !bari {
                        Toggle(tr("Instalación automática de estables", "Automatic stable installation"), isOn: $updater.autoInstallStable)
                            .disabled(!updater.autoDownload)
                    }
                    Toggle(tr("Solo Wi-Fi", "Wi-Fi only"), isOn: $updater.wifiOnly)
                }.padding(16).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Avisos de actualizaciones", "Update alerts")).font(.headline)
                    HStack {
                        Label("Stable · Releases", systemImage: "checkmark.shield.fill")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(tr("Siempre activo", "Always on")).font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    Toggle(tr("Avisarme de Beta", "Notify me about Beta"), isOn: $updater.notifyBeta)
                        .disabled(updater.busy)
                    Toggle(tr("Avisarme de Nightly", "Notify me about Nightly"), isOn: $updater.notifyNightly)
                        .disabled(updater.busy)
                    Text(tr("Los avisos de versiones estables siempre aparecen en Novedades. Las notificaciones de iOS dependen de tus permisos.", "Stable release alerts always appear in News. iOS notifications depend on your permissions."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    Button { clearNotifications() } label: {
                        Label("lc.settings.clearNotifications".loc, systemImage: "bell.slash")
                    }
                }.padding(16).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                Button { Task { await updater.requestNotifications(); await updater.check(force: true) } } label: {
                    Label(tr("Buscar actualizaciones", "Check for updates"), systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(updater.busy)
                if updater.busy {
                    if let fraction = updater.downloadFraction {
                        ProgressView(value: fraction) { Text("\(Int(fraction * 100))%") }
                    } else { ProgressView() }
                }
                if !updater.status.isEmpty { Text(updater.status).font(.footnote).foregroundStyle(.secondary) }
                Button {
                    sharedIPA = updater.exportLog()
                } label: {
                    Label(tr("Exportar registro del actualizador", "Export updater log"), systemImage: "doc.text").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).disabled(updater.busy)
                if let release = highlightedRelease {
                    releaseRow(release)
                    if release.channel != .stable {
                        Button(tr("Omitir esta versión", "Skip this version")) { updater.skip(release) }.font(.footnote)
                    }
                }
                Text(tr("Historial de versiones", "Release history")).font(.headline)
                ForEach(updater.available.filter { $0.id != highlightedRelease?.id }) { release in releaseRow(release) }
                if bari {
                    Text("Respalda tus datos. Usa una versión que conserve BloomBari y las demás extensiones. Confirma la actualización en Firmas.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(tr("Instala encima de BloomBox con la misma cuenta y conserva las extensiones. Haz un respaldo antes de cambiar de versión. SideStore puede pedir confirmación. Si es externo, puede descargar de nuevo la IPA.", "Install over BloomBox using the same account and preserve extensions. Back up before changing versions. SideStore may require confirmation. An external SideStore may download the IPA again.")).font(.footnote).foregroundStyle(.secondary)
                }
            }.padding(16)
        }
        .background {
            if ownsBackdrop { BloomBoxUpdateBackdrop().ignoresSafeArea() }
        }
        .sheet(isPresented: Binding(get: { sharedIPA != nil }, set: { if !$0 { sharedIPA = nil } })) {
            if let sharedIPA { BloomBoxUpdateShare(url: sharedIPA) }
        }
        .fullScreenCover(isPresented: Binding(get: { updateIPA != nil }, set: { if !$0 { updateIPA = nil } })) {
            BBSigningPanel(route: "installIPA", package: updateIPA).ignoresSafeArea()
        }
        .navigationTitle(tr("Actualizaciones", "Updates"))
        .task { await updater.requestNotifications(); await updater.check() }
        .onChange(of: updater.channel) { _ in Task { await updater.check() } }
        .onChange(of: updater.notifyBeta) { _ in Task { await updater.requestNotifications(); await updater.check() } }
        .onChange(of: updater.notifyNightly) { _ in Task { await updater.requestNotifications(); await updater.check() } }
        .alert(tr("¿Instalar esta versión?", "Install this version?"), isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            Button(tr("Cancelar", "Cancel"), role: .cancel) { selected = nil }
            Button(tr("Actualizar", "Install")) {
                if let release = selected { Task { await updater.install(release) } }
                selected = nil
            }
        } message: { Text((selected?.id ?? "") + "\n" + tr("No desinstales BloomBox. Conserva las extensiones y respalda tus datos.", "Do not uninstall BloomBox. Preserve extensions and back up your data.")) }
    }
    private func clearNotifications() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.removeAllDeliveredNotifications()
        notificationCenter.removeAllPendingNotificationRequests()
        if #available(iOS 16.0, *) {
            notificationCenter.setBadgeCount(0)
        } else {
            UIApplication.shared.applicationIconBadgeNumber = 0
        }
    }

    private var highlightedRelease: BloomBoxUpdateRelease? {
        if let focusedTag, let release = updater.announcements.first(where: { $0.id == focusedTag }) { return release }
        return updater.latest
    }
    private func releaseRow(_ release: BloomBoxUpdateRelease) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(release.id).font(.headline)
            if let asset = release.officialAsset { Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file)).font(.caption).foregroundStyle(.secondary) }
            if let body = release.body, !body.isEmpty { Text(body).font(.footnote).lineLimit(5) }
            if bari {
                if !updater.isReady(release) {
                    Button { Task { await updater.download(release) } } label: {
                        Label(tr("Descargar IPA", "Download IPA"), systemImage: "arrow.down.circle")
                    }.buttonStyle(.bordered).disabled(updater.busy || release.id == updater.installedTag)
                }
            } else {
                Button { selected = release } label: {
                    Label(updater.isReady(release) ? tr("Instalar IPA lista", "Install ready IPA") : tr("Descargar e instalar", "Download and install"), systemImage: "arrow.down.circle")
                }.buttonStyle(.bordered).disabled(updater.busy || release.id == updater.installedTag)
            }
            if updater.isReady(release), let local = updater.localIPA(release) {
                if bari {
                    Button("Actualizar con BariStore") { updateIPA = local }
                        .buttonStyle(.borderedProminent).disabled(updater.busy)
                }
                if #available(iOS 16.0, *) {
                    ShareLink(item: local) { Label(tr("Compartir IPA", "Share IPA"), systemImage: "square.and.arrow.up") }
                } else {
                    Button { sharedIPA = local } label: { Label(tr("Compartir IPA", "Share IPA"), systemImage: "square.and.arrow.up") }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// Transient desktop alert. Dismissing it never hides the persistent News card.
struct BloomBoxUpdateBanner: View {
    @ObservedObject private var updater = BloomBoxUpdater.shared
    var body: some View {
        if let release = updater.announcedRelease, updater.bannerVisible {
            HStack {
                Button { updater.openDetails(release); updater.dismissBanner() } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(BloomBoxL10n.isEnglish ? "BloomBox update available" : "Actualización de BloomBox").font(.headline)
                            Text(release.id).font(.caption)
                        }
                    } icon: { Image(systemName: "arrow.down.circle.fill").font(.title2) }
                }.buttonStyle(.plain)
                Spacer()
                Button { updater.dismissBanner() } label: { Image(systemName: "xmark.circle").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }.padding(12).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .gesture(DragGesture(minimumDistance: 30).onEnded { if abs($0.translation.width) > 40 { updater.dismissBanner() } })
        }
    }
}

/// A persistent, compact card between Profiles and quick-access applications.
struct BloomBoxUpdateNewsCard: View {
    @AppStorage(BBSigner.key) private var signer = ""
    @ObservedObject private var updater = BloomBoxUpdater.shared
    @State private var accentHex = BloomBoxProfileStore.active.accentHex
    @State private var selected: BloomBoxUpdateRelease?
    private var accent: Color { BloomBoxWizardPalette.color(accentHex) }
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    var body: some View {
        if let release = updater.announcedRelease {
            let ready = updater.isReady(release)
            let downloading = updater.downloadingTag == release.id
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 48, height: 48)
                        .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ready ? tr("Actualización lista", "Update ready") : tr("Actualización disponible", "Update available")).font(.headline)
                        Text("BloomBox · " + (release.channel?.title ?? "")).font(.caption).foregroundStyle(accent)
                        Text(release.id).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let asset = release.officialAsset {
                        Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if downloading {
                    if let fraction = updater.downloadFraction {
                        ProgressView(value: fraction) { Text("\(Int(fraction * 100))%") }.tint(accent)
                    } else { ProgressView().tint(accent) }
                    Text(updater.status).font(.caption).foregroundStyle(.secondary)
                } else if let body = release.body, !body.isEmpty {
                    Text(body).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if !downloading && !updater.status.isEmpty {
                    Text(updater.status).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 10) {
                    Button {
                        if ready && signer == BBSigner.bari.rawValue { updater.openDetails(release) }
                        else if ready { selected = release }
                        else { Task { await updater.download(release) } }
                    } label: {
                        Label(ready ? (signer == BBSigner.bari.rawValue ? tr("Ver IPA", "View IPA") : tr("Actualizar", "Update")) : tr("Descargar", "Download"), systemImage: ready ? "arrow.triangle.2.circlepath" : "arrow.down.circle")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(accent).disabled(updater.busy)
                    Button { updater.openDetails(release) } label: {
                        Text(tr("Ver novedades", "What's new")).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).tint(accent)
                }
            }
            .padding(14)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(accent.opacity(0.30), lineWidth: 1))
            .onAppear { accentHex = BloomBoxProfileStore.active.accentHex }
            .onReceive(NotificationCenter.default.publisher(for: BloomBoxProfileStore.didActivate)) { _ in
                accentHex = BloomBoxProfileStore.active.accentHex
            }
            .accessibilityIdentifier("bloombox.news.updateCard")
            .alert(tr("¿Instalar esta versión?", "Install this version?"), isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
                Button(tr("Cancelar", "Cancel"), role: .cancel) { selected = nil }
                Button(tr("Actualizar", "Update")) {
                    if let selected, updater.announcements.contains(where: { $0.id == selected.id }) {
                        Task { await updater.install(selected) }
                    }
                    selected = nil
                }
            } message: {
                Text((selected?.id ?? "") + "\n" + tr("SideStore firmará e instalará la actualización. Respalda tus datos y no desinstales BloomBox.", "SideStore will sign and install the update. Back up your data and do not uninstall BloomBox."))
            }
        }
    }
}

private struct BloomBoxUpdateShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct BloomBoxUpdateBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let symbols = ["flower", "arrow.down.circle", "gearshape", "sparkles", "shippingbox", "heart", "gamecontroller", "music.note"]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 80)
                for index in 0..<24 {
                    let x = CGFloat((index * 137) % 100) / 100 * size.width
                    let position = (Double(index * 53 % 100) / 100 + time / 80).truncatingRemainder(dividingBy: 1)
                    let y = CGFloat(position) * size.height
                    context.draw(Text(Image(systemName: symbols[index % symbols.count])).font(.system(size: 20 + CGFloat(index % 4) * 7)).foregroundColor(.purple.opacity(0.12)), at: CGPoint(x: x, y: y))
                }
            }
        }.background(Color.black.opacity(0.92)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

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
    @Published var releases: [BloomBoxUpdateRelease] = []
    @Published var busy = false
    @Published var status = ""
    @Published var readyTag = ""
    @Published var bannerVisible = false
    @Published var showPanel = false
    @Published var channel: BloomBoxUpdateChannel = .stable {
        didSet { defaults.set(channel.rawValue, forKey: "BloomBoxUpdateChannel"); bannerVisible = false }
    }
    @Published var notifications = true { didSet { defaults.set(notifications, forKey: "BloomBoxUpdateNotifications") } }
    @Published var autoDownload = true { didSet { defaults.set(autoDownload, forKey: "BloomBoxUpdateAutoDownload") } }
    @Published var wifiOnly = true { didSet { defaults.set(wifiOnly, forKey: "BloomBoxUpdateWiFi") } }
    @Published var skippedTag = "" { didSet { defaults.set(skippedTag, forKey: "BloomBoxUpdateSkipped") } }
    private var lastCheck = Date.distantPast
    private var monitor = NWPathMonitor()
    private var onWiFi = false
    var installedTag: String { Bundle.main.object(forInfoDictionaryKey: "BloomBoxReleaseTag") as? String ?? "" }
    var installedCommit: String { Bundle.main.object(forInfoDictionaryKey: "BloomBoxBuildCommit") as? String ?? "" }
    var installedDate: Date? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "BloomBoxBuildDate") as? String else { return nil }
        return ISO8601DateFormatter().date(from: s)
    }
    var available: [BloomBoxUpdateRelease] { releases.filter { $0.channel == channel }.sorted(by: BloomBoxUpdateRelease.newer) }
    var latest: BloomBoxUpdateRelease? {
        guard let first = available.first, first.id != installedTag, first.id != skippedTag,
              first.target_commitish != installedCommit || installedCommit.isEmpty else { return nil }
        if channel == .nightly {
            if let installedDate, let date = first.published_at, date <= installedDate { return nil }
        } else if !installedTag.isEmpty {
            let installed = installedTag.dropFirst().split(whereSeparator: { $0 == "." || $0 == "-" }).map { Int($0) ?? 0 }
            // A stable release supersedes a beta of the same base version, never the reverse.
            let oldBase = Array(installed.prefix(3)), newBase = Array(first.versionParts.prefix(3))
            if oldBase.count == 3 && !installedTag.hasPrefix("nightly-") {
                if newBase.lexicographicallyPrecedes(oldBase) { return nil }
                if newBase == oldBase {
                    if !installedTag.contains("-") { return nil }
                    if channel == .beta && !installed.lexicographicallyPrecedes(first.versionParts) { return nil }
                }
            }
        } else { return nil } // Unknown build: list versions for explicit selection only.
        return first
    }
    private init() {
        let tag = Bundle.main.object(forInfoDictionaryKey: "BloomBoxReleaseTag") as? String ?? ""
        let initial: BloomBoxUpdateChannel = tag.hasPrefix("nightly-") ? .nightly : (tag.contains("-beta.") ? .beta : .stable)
        channel = BloomBoxUpdateChannel(rawValue: defaults.string(forKey: "BloomBoxUpdateChannel") ?? "") ?? initial
        notifications = defaults.object(forKey: "BloomBoxUpdateNotifications") as? Bool ?? true
        autoDownload = defaults.object(forKey: "BloomBoxUpdateAutoDownload") as? Bool ?? true
        wifiOnly = defaults.object(forKey: "BloomBoxUpdateWiFi") as? Bool ?? true
        skippedTag = defaults.string(forKey: "BloomBoxUpdateSkipped") ?? ""
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
            Task { @MainActor in self?.onWiFi = wifi }
        }
        monitor.start(queue: DispatchQueue(label: "BloomBoxUpdateNetwork"))
    }
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }
    func check(force: Bool = false, allowDownload: Bool = true) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if !force && Date().timeIntervalSince(lastCheck) <= 1800 {
            if allowDownload, autoDownload, (!wifiOnly || onWiFi), let release = latest, readyTag != release.id {
                do { try await prepare(release) } catch { status = error.localizedDescription }
                await notify(release)
            }
            return
        }
        do {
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
            guard let release = latest else { bannerVisible = false; return }
            bannerVisible = true
            if allowDownload && autoDownload && (!wifiOnly || onWiFi) {
                do { try await prepare(release) }
                catch { status = error.localizedDescription }
            }
            await notify(release)
        } catch { status = error.localizedDescription }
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

    private func notify(_ release: BloomBoxUpdateRelease) async {
        guard notifications, defaults.string(forKey: "BloomBoxUpdateNotified") != release.id else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("Actualización de BloomBox", "BloomBox update")
        content.body = release.id + " · " + (readyTag == release.id ? tr("Lista para instalar", "Ready to install") : tr("Disponible", "Available"))
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: "BloomBoxUpdateAvailable", content: content, trigger: nil))
            defaults.set(release.id, forKey: "BloomBoxUpdateNotified")
        } catch { }
    }
    func requestNotifications() async {
        if notifications { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
    }
    func skip(_ release: BloomBoxUpdateRelease) { skippedTag = release.id; bannerVisible = false }
    private func failure(_ detail: String) -> NSError {
        NSError(domain: "BloomBoxUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: tr("No se pudo verificar la actualización: ", "Could not verify update: ") + detail])
    }
    private func destination(_ asset: BloomBoxUpdateRelease.Asset) throws -> URL {
        let dir = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("BloomBoxUpdates", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(String((asset.digest ?? "").dropFirst(7)) + ".ipa")
    }
    nonisolated private static func validate(_ url: URL, asset: BloomBoxUpdateRelease.Asset, installedID: String, extensions: Set<String>) throws {
        let fm = FileManager.default
        func invalid() -> NSError { NSError(domain: "BloomBoxUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "IPA: SHA-256 / identity / extensions validation failed"]) }
        guard (try fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value == asset.size else { throw invalid() }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty { hash.update(data: chunk) }
        let digest = "sha256:" + hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == asset.digest?.lowercased() else { throw invalid() }
        let ipa = try BloomBoxArchive.inspectIPA(url)
        guard let bundle = ipa["bundle"] as? String, BloomBoxRAMRelease.compatibleIdentity(installed: installedID, sourceBundle: bundle),
              BloomBoxRAMRelease.preservesExtensions(installed: extensions, candidate: Set(ipa["extensions"] as? [String] ?? [])) else { throw invalid() }
    }
    private func prepare(_ release: BloomBoxUpdateRelease) async throws {
        guard let asset = release.officialAsset else { throw failure("asset") }
        let dest = try destination(asset)
        let fm = FileManager.default
        let installedID = Bundle.main.bundleIdentifier ?? ""
        let extensions = Set(((try? fm.contentsOfDirectory(atPath: Bundle.main.builtInPlugInsURL?.path ?? "")) ?? []).filter { $0.hasSuffix(".appex") })
        if fm.fileExists(atPath: dest.path) {
            do {
                try await Task.detached(priority: .utility) { try Self.validate(dest, asset: asset, installedID: installedID, extensions: extensions) }.value
                readyTag = release.id
                return
            } catch { try? fm.removeItem(at: dest) }
        }
        status = tr("Descargando y verificando…", "Downloading and verifying…")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.allowsCellularAccess = !wifiOnly
        configuration.timeoutIntervalForResource = 900
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: asset.browser_download_url)
        defer { try? fm.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw failure("HTTP") }
        try await Task.detached(priority: .utility) { try Self.validate(file, asset: asset, installedID: installedID, extensions: extensions) }.value
        try fm.moveItem(at: file, to: dest)
        for old in (try? fm.contentsOfDirectory(at: dest.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? [] where old != dest && old.pathExtension == "ipa" { try? fm.removeItem(at: old) }
        readyTag = release.id
        status = tr("IPA verificada, lista para instalar", "Verified IPA, ready to install")
    }
    func install(_ release: BloomBoxUpdateRelease) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await prepare(release)
            guard let asset = release.officialAsset else { throw failure("asset") }
            var link = URLComponents()
            link.scheme = "sidestore"
            link.host = "install"
            if UserDefaults.sideStoreExist() {
                let staged = try await BloomBoxSideStoreHandoff.prepareFile(destination(asset))
                link.queryItems = [URLQueryItem(name: "url", value: staged.absoluteString)]
                guard let url = link.url else { throw failure("SideStore") }
                status = tr("Enviando la IPA verificada a SideStore…", "Handing the verified IPA to SideStore…")
                showPanel = false
                NotificationCenter.default.post(name: Self.installNotification, object: url)
            } else {
                link.queryItems = [URLQueryItem(name: "url", value: asset.browser_download_url.absoluteString)]
                guard let url = link.url else { throw failure("SideStore") }
                status = tr("Abriendo SideStore externo; puede descargar de nuevo.", "Opening external SideStore; it may download again.")
                let opened = await UIApplication.shared.open(url)
                if !opened { status = tr("SideStore no está disponible. Comparte la IPA verificada.", "SideStore unavailable. Share the verified IPA.") }
            }
        } catch { status = error.localizedDescription }
    }
    func localIPA(_ release: BloomBoxUpdateRelease) -> URL? {
        guard let asset = release.officialAsset, let url = try? destination(asset), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}

struct BloomBoxUpdateView: View {
    @ObservedObject private var updater = BloomBoxUpdater.shared
    @State private var selected: BloomBoxUpdateRelease?
    @State private var sharedIPA: URL?
    @Environment(\.dismiss) private var dismiss
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }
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
                    Toggle(tr("Notificar actualizaciones", "Update notifications"), isOn: $updater.notifications)
                        .onChange(of: updater.notifications) { _ in Task { await updater.requestNotifications() } }
                    Toggle(tr("Descarga automática", "Automatic downloads"), isOn: $updater.autoDownload)
                    Toggle(tr("Solo Wi-Fi", "Wi-Fi only"), isOn: $updater.wifiOnly)
                }.padding(16).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                Button { Task { await updater.requestNotifications(); await updater.check(force: true) } } label: {
                    Label(tr("Buscar actualizaciones", "Check for updates"), systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(updater.busy)
                if updater.busy { ProgressView() }
                if !updater.status.isEmpty { Text(updater.status).font(.footnote).foregroundStyle(.secondary) }
                if let release = updater.latest {
                    releaseRow(release)
                    Button(tr("Omitir esta versión", "Skip this version")) { updater.skip(release) }.font(.footnote)
                }
                Text(tr("Historial de versiones", "Release history")).font(.headline)
                ForEach(updater.available) { release in releaseRow(release) }
                Text(tr("Instala encima de BloomBox con la misma cuenta y conserva las extensiones. Haz un respaldo antes de cambiar de versión. SideStore puede pedir confirmación. Si es externo, puede descargar de nuevo la IPA.", "Install over BloomBox using the same account and preserve extensions. Back up before changing versions. SideStore may require confirmation. An external SideStore may download the IPA again.")).font(.footnote).foregroundStyle(.secondary)
            }.padding(16)
        }
        .background(BloomBoxUpdateBackdrop().ignoresSafeArea())
        .sheet(isPresented: Binding(get: { sharedIPA != nil }, set: { if !$0 { sharedIPA = nil } })) {
            if let sharedIPA { BloomBoxUpdateShare(url: sharedIPA) }
        }
        .navigationTitle(tr("Actualizaciones", "Updates"))
        .task { await updater.requestNotifications(); await updater.check() }
        .onChange(of: updater.channel) { _ in Task { await updater.check(force: true) } }
        .alert(tr("¿Instalar esta versión?", "Install this version?"), isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            Button(tr("Cancelar", "Cancel"), role: .cancel) { selected = nil }
            Button(tr("Actualizar", "Install")) {
                if let release = selected { Task { await updater.install(release) } }
                selected = nil
            }
        } message: { Text((selected?.id ?? "") + "\n" + tr("No desinstales BloomBox. Conserva las extensiones y respalda tus datos.", "Do not uninstall BloomBox. Preserve extensions and back up your data.")) }
    }
    private func releaseRow(_ release: BloomBoxUpdateRelease) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(release.id).font(.headline)
            if let asset = release.officialAsset { Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file)).font(.caption).foregroundStyle(.secondary) }
            if let body = release.body, !body.isEmpty { Text(body).font(.footnote).lineLimit(5) }
            Button { selected = release } label: {
                Label(updater.readyTag == release.id ? tr("Instalar IPA lista", "Install ready IPA") : tr("Descargar e instalar", "Download and install"), systemImage: "arrow.down.circle")
            }.buttonStyle(.bordered).disabled(updater.busy || release.id == updater.installedTag)
            if let local = updater.localIPA(release) {
                if #available(iOS 16.0, *) {
                    ShareLink(item: local) { Label(tr("Compartir IPA", "Share IPA"), systemImage: "square.and.arrow.up") }
                } else {
                    Button { sharedIPA = local } label: { Label(tr("Compartir IPA", "Share IPA"), systemImage: "square.and.arrow.up") }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct BloomBoxUpdateBanner: View {
    @ObservedObject private var updater = BloomBoxUpdater.shared
    var body: some View {
        if let release = updater.latest, updater.bannerVisible {
            HStack {
                Button { updater.showPanel = true } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(BloomBoxL10n.isEnglish ? "BloomBox update available" : "Actualización de BloomBox").font(.headline)
                            Text(release.id).font(.caption)
                        }
                    } icon: { Image(systemName: "arrow.down.circle.fill").font(.title2) }
                }.buttonStyle(.plain)
                Spacer()
                Button { updater.bannerVisible = false } label: { Image(systemName: "xmark.circle").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }.padding(12).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .gesture(DragGesture(minimumDistance: 30).onEnded { if abs($0.translation.width) > 40 { updater.bannerVisible = false } })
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

private struct BloomBoxUpdateBackdrop: View {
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

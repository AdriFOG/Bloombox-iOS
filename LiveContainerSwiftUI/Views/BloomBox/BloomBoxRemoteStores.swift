import SwiftUI
import CryptoKit
import PhotosUI
import UniformTypeIdentifiers

// BloomBox-native remote stores, separated from Home layout to keep SwiftUI
// compilation bounded and guest launch behavior unchanged.
struct BloomBoxTweakTarget: Codable {
    let bundleID: String
    let minVersion: String?
    let maxVersion: String?
}

struct BloomBoxTweakEntry: Codable, Identifiable {
    let id: String
    let name: String
    let version: String
    let developer: String?
    // Optional original author repository or official website; display only.
    // Never use this URL as a tweak download source.
    let officialSourceURL: String?
    let description: String?
    let descriptionEn: String?
    let priority: String?
    let alertLevel: Int?
    let alertTitle: String?
    let alertMessage: String?
    let alertTitleEn: String?
    let alertMessageEn: String?
    let bundleID: String?
    let supportedApps: [BloomBoxTweakTarget]?
    let minAppVersion: String?
    let maxAppVersion: String?
    let fileName: String?
    let fileType: String?
    // Optional direct URL of the target app's *official* App Store artwork.
    // The iTunes lookup API is used when appIconURL is absent.
    let appIconURL: String?
    let appStoreID: Int?
    // A listing may be visible for discovery even if its format or target is
    // not currently supported by the automatic BloomBox installer.
    let listingOnly: Bool?
    let useAtOwnRisk: Bool?
    let targetAppName: String?
    let notes: String?
    let notesEn: String?
    let downloadURL: String
    let sha256: String

    var officialProjectURL: URL? {
        guard let officialSourceURL, officialSourceURL.count <= 2048,
              let link = URL(string: officialSourceURL),
              link.scheme == "https", link.host != nil,
              link.user == nil, link.password == nil else { return nil }
        return link
    }

    func localizedDescription(english: Bool) -> String {
        english ? (descriptionEn ?? description ?? "Compatibility fix") : (description ?? "Corrección de compatibilidad")
    }
    func localizedNotes(english: Bool) -> String? { english ? (notesEn ?? notes) : notes }

    func localizedAlertMessage(english: Bool) -> String? {
        english ? (alertMessageEn ?? alertMessage.map(BloomBoxL10n.t)) : alertMessage
    }

    func localizedAlertTitle(english: Bool) -> String? {
        english ? (alertTitleEn ?? alertTitle.map(BloomBoxL10n.t)) : alertTitle
    }

    var projectLinkLabel: String {
        guard let url = officialProjectURL else { return "Sitio del autor" }
        return url.host?.lowercased() == "github.com"
            ? "Ver repositorio" : "Sitio oficial"
    }

    var creditedAuthor: String {
        guard let developer, !developer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Autor no especificado"
        }
        return developer
    }

    var officialIconURL: URL? {
        guard let appIconURL, let url = URL(string: appIconURL),
              BloomBoxAppStoreArtwork.isTrustedArtwork(url) else { return nil }
        return url
    }

    var targetBundleID: String? {
        supportedApps?.first?.bundleID ?? bundleID
    }

    var assetName: String {
        fileName ?? URL(string: downloadURL)?.lastPathComponent ?? ""
    }

    var isInstallable: Bool {
        listingOnly != true && isValid
    }

    var isValid: Bool {
        // Listings with no compatible on-device installer remain discoverable,
        // but their assets cannot be automatically downloaded or injected.
        guard !id.isEmpty, id.count <= 90, !name.isEmpty, name.count <= 120,
              (0...3).contains(alertLevel ?? 0) else { return false }
        if listingOnly == true {
            return officialProjectURL != nil && !creditedAuthor.isEmpty
        }
        guard !id.isEmpty, id.count <= 90, !name.isEmpty, name.count <= 120,
              !version.isEmpty, version.count <= 60,
              sha256.count == 64,
              sha256.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdef").contains($0) }),
              (0...3).contains(alertLevel ?? 0),
              fileType == nil || fileType == "dylib",
              let url = URL(string: downloadURL), url.scheme == "https",
              url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              assetName.count < 90, assetName.hasSuffix(".dylib"),
              assetName != ".", assetName != "..",
              assetName.unicodeScalars.allSatisfy({
                  CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-").contains($0)
              })
        else { return false }
        let sections = url.path.split(separator: "/").map(String.init)
        return sections.count == 6 && sections[2] == "releases" &&
               sections[3] == "download" && sections[5] == assetName &&
               !(supportedApps ?? []).isEmpty || (
                  sections.count == 6 && sections[2] == "releases" &&
                  sections[3] == "download" && sections[5] == assetName &&
                  bundleID != nil
               )
    }

    func applies(to app: LCAppModel) -> Bool {
        guard !(app.appInfo is BuiltInSideStoreAppInfo) else { return false }
        let identifiers = [
            app.bundleIdentifier,
            app.appInfo.relativeBundlePath ?? "",
            app.appInfo.bundlePath().map { URL(fileURLWithPath: $0).lastPathComponent } ?? "",
            app.appInfo.info()["LCOrignalBundleIdentifier"] as? String ?? ""
        ]
        let targets = supportedApps?.isEmpty == false
            ? supportedApps! : (bundleID.map { [BloomBoxTweakTarget(bundleID: $0,
                                         minVersion: minAppVersion, maxVersion: maxAppVersion)] } ?? [])
        return targets.contains { target in
            guard identifiers.contains(where: {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(target.bundleID) == .orderedSame
            }) else { return false }
            let version = app.version
            if let lower = target.minVersion, version.compare(lower, options: .numeric) == .orderedAscending { return false }
            if let upper = target.maxVersion, version.compare(upper, options: .numeric) == .orderedDescending { return false }
            return true
        }
    }

    func installedFile(for app: LCAppModel) -> URL? {
        guard let folder = app.uiTweakFolder, !folder.isEmpty,
              !folder.contains("/"), folder != ".", folder != ".." else { return nil }
        let root = app.uiIsShared ? LCPath.lcGroupTweakPath : LCPath.tweakPath
        return root.appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent(assetName)
    }

    func isInstalled(for app: LCAppModel) -> Bool {
        installedFile(for: app).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func isActive(for app: LCAppModel) -> Bool {
        isInstalled(for: app) && !app.uiDontInjectTweakLoader && !app.uiDontLoadTweakLoader
    }
}

private struct BloomBoxTweakIndex: Codable {
    let schemaVersion: Int
    let tweakEntries: [BloomBoxTweakEntry]
}

final class BloomBoxTweakCatalog: ObservableObject {
    static let shared = BloomBoxTweakCatalog()
    @Published private(set) var entries: [BloomBoxTweakEntry] = []
    @Published private(set) var lastError: String?
    @Published private(set) var refreshing = false
    @Published private(set) var lastSuccessfulSync: Date?
    private var refreshedAt: Date?
    private static let lastSyncKey = "BloomBoxTweakCatalogLastSuccessfulSync-v2"
    private static let cacheKey = "BloomBoxTweakCatalogVerifiedCache-v2"
    private static let catalogURL = URL(string:
        "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/tweaks-v2.json")!

    private init() {
        lastSuccessfulSync = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let parsed = try? JSONDecoder().decode(BloomBoxTweakIndex.self, from: data),
           parsed.schemaVersion == 2 {
            entries = parsed.tweakEntries.filter(\.isValid)
        }
    }

    @MainActor
    func refreshIfNeeded(force: Bool = false) async {
        if refreshing { return }
        if !force, let last = refreshedAt, Date().timeIntervalSince(last) < 90 { return }
        refreshing = true
        defer { refreshing = false }
        do {
            // URLSession's conditional-cache policy can serve a stale catalog
            // even after the JSON was removed from GitHub. A distinct query
            // string also bypasses stale raw.githubusercontent.com CDN entries.
            var urlParts = URLComponents(url: Self.catalogURL, resolvingAgainstBaseURL: false)!
            urlParts.queryItems = [URLQueryItem(
                name: "refresh",
                value: String(Int64(Date().timeIntervalSince1970 * 1000))
            )]
            var request = URLRequest(url: urlParts.url ?? Self.catalogURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
            request.setValue("no-cache", forHTTPHeaderField: "Pragma")
            request.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200...299).contains(response.statusCode),
                  data.count < 256_000 else {
                throw "No se pudo descargar el catálogo remoto de tweaks."
            }
            let index = try JSONDecoder().decode(BloomBoxTweakIndex.self, from: data)
            guard index.schemaVersion == 2,
                  index.tweakEntries.count <= 150,
                  index.tweakEntries.allSatisfy(\.isValid) else {
                throw "El catálogo remoto contiene entradas incompatibles."
            }
            entries = index.tweakEntries
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
            refreshedAt = Date()
            lastSuccessfulSync = refreshedAt
            UserDefaults.standard.set(lastSuccessfulSync, forKey: Self.lastSyncKey)
            lastError = nil
        } catch {
            // Keep the previously verified catalog for offline launches.
            refreshedAt = Date()
            lastError = BloomBoxL10n.t(error.localizedDescription)
        }
    }

    func criticalMissing(for app: LCAppModel) -> BloomBoxTweakEntry? {
        entries.first { ($0.alertLevel ?? 0) == 3 &&
            $0.applies(to: app) && !$0.isActive(for: app) }
    }
}


// Apple's public Search API exposes artworkUrl512 for App Store apps.
// Cache by Apple ID or bundle ID, not a device's data-container UUID.
private actor BloomBoxAppStoreArtwork {
    static let shared = BloomBoxAppStoreArtwork()
    private var resolved: [String: URL] = [:]
    private var unavailable = Set<String>()

    static func isTrustedArtwork(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return false }
        return host == "mzstatic.com" || host.hasSuffix(".mzstatic.com")
    }

    private struct Lookup: Decodable {
        let results: [Result]
    }

    private struct Result: Decodable {
        let bundleId: String?
        let artworkUrl512: String?
        let artworkUrl100: String?
    }

    func iconURL(appStoreID: Int?, bundleID: String?) async -> URL? {
        let id = appStoreID ?? 0
        guard id > 0 || bundleID != nil else { return nil }
        let key = id > 0 ? "id:\(id)" : "bundle:\(bundleID ?? "")"
        if let url = resolved[key] { return url }
        if unavailable.contains(key) { return nil }

        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        var queries = [URLQueryItem(name: "country", value: "us")]
        if id > 0 {
            queries.append(URLQueryItem(name: "id", value: String(id)))
        } else if let bundleID, bundleID.count < 160 {
            queries.append(URLQueryItem(name: "bundleId", value: bundleID))
        } else {
            return nil
        }
        components.queryItems = queries
        guard let url = components.url else { return nil }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 6
            request.cachePolicy = .returnCacheDataElseLoad
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode), data.count < 100_000 else {
                return nil
            }
            let responseData = try JSONDecoder().decode(Lookup.self, from: data)
            if let app = responseData.results.first,
               let str = app.artworkUrl512 ?? app.artworkUrl100,
               let artwork = URL(string: str),
               Self.isTrustedArtwork(artwork) {
                resolved[key] = artwork
                return artwork
            }
            unavailable.insert(key)
        } catch {
            // On offline requests, the installed-app icon remains visible.
        }
        return nil
    }
}

private struct BloomBoxTweakTargetIcon: View {
    let app: LCAppModel?
    let entry: BloomBoxTweakEntry
    @State private var fetchedArtwork: URL?

    var body: some View {
        Group {
            if let remote = entry.officialIconURL ?? fetchedArtwork {
                AsyncImage(url: remote) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty, .failure:
                        localIcon
                    @unknown default:
                        localIcon
                    }
                }
            } else {
                localIcon
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityLabel("Icono de \(app?.displayName ?? entry.targetAppName ?? "aplicación")")
        .task(id: entry.id) {
            if entry.officialIconURL == nil {
                fetchedArtwork = await BloomBoxAppStoreArtwork.shared.iconURL(
                    appStoreID: entry.appStoreID,
                    bundleID: entry.targetBundleID
                )
            }
        }
    }

    @ViewBuilder private var localIcon: some View {
        if let app {
            LiveBoardIconImage(app: app, dark: false)
        } else {
            ZStack {
                Color(red: 0.31, green: 0.25, blue: 0.47)
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 25))
                    .foregroundStyle(.white)
            }
        }
    }
}

private struct BloomBoxTweakMatch: Identifiable {
    let app: LCAppModel
    let entry: BloomBoxTweakEntry
    var id: String {
        "\(entry.id)|\(app.appInfo.relativeBundlePath ?? app.bundleIdentifier)|\(app.uiIsShared)"
    }
}

// BloomBox 2.0: shared, lightweight header style for the integrated stores.
private struct BloomBoxV2StoreHeader: View {
    let symbol: String
    let title: String
    let subtitle: String
    let accent: Color
    let symbolInk: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(symbolInk)
                .frame(width: 62, height: 62)
                .background(
                    LinearGradient(colors: [accent, accent.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .strokeBorder(.white.opacity(0.24), lineWidth: 1)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(title)).font(.system(size: 22, weight: .bold, design: .rounded))
                Text(LocalizedStringKey(subtitle)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(accent.opacity(0.085)))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                 .strokeBorder(accent.opacity(0.36), lineWidth: 1)
        }
    }
}

struct BloomBoxTweakStore: View {
    let apps: [LCAppModel]
    let focusedApp: LCAppModel?

    init(apps: [LCAppModel], focusedApp: LCAppModel?) {
        self.apps = apps
        self.focusedApp = focusedApp
    }
    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeActiveID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeProfilesData = Data()
    private var profileAccentHex: String {
        BloomBoxProfileTheme.hex(activeID: themeActiveID, profilesData: themeProfilesData)
    }
    private var profileAccent: Color { BloomBoxWizardPalette.color(profileAccentHex) }
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"
    private var englishUI: Bool { preferredLanguage == "en" || (preferredLanguage == "system" && (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en")) }
    @ObservedObject private var catalog = BloomBoxTweakCatalog.shared
    @State private var installingID: String?
    @State private var notice: String?
    @State private var errorText: String?
    @State private var importMatch: BloomBoxTweakMatch?
    @State private var selectedLocalFile = false
    @State private var selectedSection = 0
    @State private var pendingRiskMatch: BloomBoxTweakMatch?
    @State private var confirmRiskInstallation = false

    private var installedApps: [LCAppModel] {
        let provided = apps + sharedModel.apps
        let all = sharedModel.isHiddenAppUnlocked ? provided + sharedModel.hiddenApps : provided
        var found = Set<ObjectIdentifier>()
        return all.filter { found.insert(ObjectIdentifier($0)).inserted }
    }
    private var matches: [BloomBoxTweakMatch] {
        var result: [BloomBoxTweakMatch] = []
        let targets = focusedApp.map { [$0] } ?? installedApps
        for entry in catalog.entries {
            for app in targets where entry.applies(to: app) {
                result.append(BloomBoxTweakMatch(app: app, entry: entry))
            }
        }
        return result.sorted { ($0.entry.alertLevel ?? 0) > ($1.entry.alertLevel ?? 0) }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BloomBoxV2StoreHeader(
                        symbol: "puzzlepiece.extension.fill",
                        title: "Tweak Store",
                        subtitle: "Correcciones, personalización y herramientas",
                        accent: profileAccent,
                        symbolInk: BloomBoxProfileTheme.ink(for: profileAccentHex)
                    )
                    NavigationLink {
                        BloomBoxMyTweaksView()
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: "square.grid.2x2.fill")
                                .font(.title3)
                                .foregroundStyle(profileAccent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Mis tweaks").font(.headline)
                                Text("Ver y administrar tweaks descargados")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(15)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bloombox.tweakstore.my-tweaks")
                    HStack {
                        Label(englishUI ? "\(catalog.entries.count) tweaks in catalog" : "\(catalog.entries.count) tweaks en catálogo", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Actualizar") { Task { await catalog.refreshIfNeeded(force: true) } }
                            .disabled(catalog.refreshing || installingID != nil)
                    }
                    if catalog.refreshing {
                        ProgressView("Sincronizando catálogo...")
                    } else if let lastSuccess = catalog.lastSuccessfulSync {
                        Label(englishUI ? "Catalog synced: \(lastSuccess.formatted(date: .abbreviated, time: .shortened))" : "Catálogo sincronizado: \(lastSuccess.formatted(date: .abbreviated, time: .shortened))",
                              systemImage: "checkmark.arrow.trianglehead.clockwise")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if !catalog.entries.isEmpty {
                        Label("Datos locales: pendientes de verificación en línea",
                              systemImage: "externaldrive")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let lastError = catalog.lastError {
                        Text(englishUI ? "Offline or catalog unavailable. Keeping the last valid list. \(lastError)" : "Sin conexión o catálogo no disponible. Se conserva la última lista válida. \(lastError)")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if let notice {
                        Label(notice, systemImage: "checkmark.circle.fill")
                            .font(.footnote).foregroundStyle(.green)
                    }
                    if let errorText {
                        Label(BloomBoxL10n.t(errorText), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    Picker("Tienda", selection: $selectedSection) {
                        Text("Mis apps").tag(0)
                        Text("Explorar").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if selectedSection == 0 {
                        if matches.isEmpty && !catalog.refreshing {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Sin correcciones compatibles").font(.headline)
                                Text("Explora todos los tweaks aunque todavía no tengas instaladas sus apps.")
                                    .font(.footnote).foregroundStyle(.secondary)
                                Button("Ir a Explorar") { selectedSection = 1 }
                                    .buttonStyle(.bordered)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                        }
                        ForEach(matches) { match in
                            installedTweakCard(match)
                        }
                    } else {
                        Text("Todos los tweaks · incluidos los de apps no instaladas")
                            .font(.footnote).foregroundStyle(.secondary)
                        ForEach(catalog.entries) { entry in
                            if let match = matches.first(where: { $0.entry.id == entry.id }) {
                                installedTweakCard(match)
                            } else {
                                availableTweakCard(entry)
                            }
                        }
                    }
                    Text("Los tweaks son código nativo: solo instala correcciones de autores confiables. La tienda no realiza instalaciones silenciosas ni distribuye juegos.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .background(BloomBoxProfileThemeBackdrop())
            .tint(profileAccent)
            .navigationTitle("Tweak Store")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } } }
            .task { await catalog.refreshIfNeeded() }
            .confirmationDialog("Tweak no verificado en BloomBox",
                                isPresented: $confirmRiskInstallation,
                                titleVisibility: .visible) {
                Button("Instalar bajo mi responsabilidad", role: .destructive) {
                    if let match = pendingRiskMatch {
                        Task { await install(match: match, localData: nil) }
                    }
                    pendingRiskMatch = nil
                }
                Button("Cancelar", role: .cancel) { pendingRiskMatch = nil }
            } message: {
                Text("Este tweak es de terceros y no ha sido probado en BloomBox. Puede cerrar la app, afectar sus datos o requerir funciones no disponibles. Haz un respaldo antes de continuar.")
            }
            .fileImporter(isPresented: $selectedLocalFile, allowedContentTypes: [.data, .item]) { result in
                guard let match = importMatch else { return }
                do {
                    let fileURL = try result.get()
                    Task { await importVerified(fileURL, match: match) }
                } catch {
                    errorText = error.localizedDescription
                }
            }
        }
    }

    private func installedTweakCard(_ match: BloomBoxTweakMatch) -> some View {
        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center, spacing: 13) {
                                BloomBoxTweakTargetIcon(app: match.app, entry: match.entry)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(match.entry.name).font(.headline)
                                    Text(englishUI ? "For: \(match.app.displayName)" : "Para: \(match.app.displayName)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                if (match.entry.alertLevel ?? 0) == 3 {
                                    Text("NIVEL 3")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8).padding(.vertical, 5)
                                        .background(.orange.opacity(0.22), in: Capsule())
                                } else if let level = match.entry.alertLevel, level > 0 {
                                    Text(englishUI ? "LEVEL \(level)" : "NIVEL \(level)")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8).padding(.vertical, 5)
                                        .background(.secondary.opacity(0.12), in: Capsule())
                                }
                            }
                            Text(match.entry.localizedDescription(english: englishUI))
                                .font(.subheadline).foregroundStyle(.secondary)
                            if match.entry.useAtOwnRisk == true {
                                Label("Uso bajo tu propio riesgo · No verificado en BloomBox",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                            if let notes = match.entry.localizedNotes(english: englishUI) {
                                Text(notes).font(.caption).foregroundStyle(.secondary)
                            }
                            Text("\(match.app.displayName) · \(englishUI ? (match.app.uiIsShared ? "Shared" : "Private") : (match.app.uiIsShared ? "Compartida" : "Privada"))")
                                .font(.footnote.bold())
                            Text(englishUI ? "Bundle: \(match.app.bundleIdentifier) · Folder: \(match.app.appInfo.relativeBundlePath ?? "?")" : "Bundle: \(match.app.bundleIdentifier) · Carpeta: \(match.app.appInfo.relativeBundlePath ?? "?")")
                                .font(.caption2).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text(englishUI ? "Version \(match.entry.version)" : "Versión \(match.entry.version)")
                                .font(.caption2).foregroundStyle(.secondary)
                            HStack(alignment: .center, spacing: 10) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Desarrollado por")
                                        .font(.caption2).foregroundStyle(.secondary)
                                    Text(match.entry.creditedAuthor)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                Spacer(minLength: 0)
                            }
                            if let originalURL = match.entry.officialProjectURL {
                                Link(destination: originalURL) {
                                    Label(LocalizedStringKey(match.entry.projectLinkLabel), systemImage: "arrow.up.right.square")
                                        .font(.footnote.weight(.medium))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(Color.accentColor.opacity(0.09),
                                            in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityHint("Abrir sitio del autor en el navegador")
                            }
                            if match.entry.listingOnly == true {
                                Label("Solo consulta · Instalación automática aún no compatible",
                                      systemImage: "info.circle")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if match.entry.isActive(for: match.app) {
                                Label("Instalado y habilitado", systemImage: "checkmark.shield.fill")
                                    .font(.footnote).foregroundStyle(.green)
                            } else if match.entry.isInstalled(for: match.app) {
                                Label("Instalado; cargador de tweaks desactivado", systemImage: "exclamationmark.triangle")
                                    .font(.footnote).foregroundStyle(.orange)
                                Button("Activar para esta app") {
                                    match.app.uiDontInjectTweakLoader = false
                                    match.app.uiDontLoadTweakLoader = false
                                    notice = (BloomBoxL10n.isEnglish ? "Loader enabled. Restart \(match.app.displayName)." : "Cargador habilitado. Reinicia \(match.app.displayName).")
                                }.buttonStyle(.borderedProminent)
                            } else {
                                Button {
                                    if match.entry.useAtOwnRisk == true {
                                        pendingRiskMatch = match
                                        confirmRiskInstallation = true
                                    } else {
                                        Task { await install(match: match, localData: nil) }
                                    }
                                } label: {
                                    Label(installingID == match.id ? "Instalando…" : "Instalar \(match.entry.name)",
                                          systemImage: "arrow.down.to.line")
                                        .frame(maxWidth: .infinity)
                                }.buttonStyle(.borderedProminent)
                                    .disabled(installingID != nil || !match.entry.isInstallable)
                                Button {
                                    importMatch = match
                                    selectedLocalFile = true
                                } label: {
                                    Label("Importar .dylib verificado", systemImage: "doc.badge.plus")
                                }
                                .buttonStyle(.bordered)
                                .disabled(installingID != nil)
                            }
        }
        .padding(17)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private func availableTweakCard(_ entry: BloomBoxTweakEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                BloomBoxTweakTargetIcon(app: nil, entry: entry)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.name).font(.headline)
                    Text(englishUI ? "For: \(entry.targetAppName ?? entry.targetBundleID ?? "Various games and apps")" : "Para: \(entry.targetAppName ?? entry.targetBundleID ?? "Varios juegos y apps")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Text(entry.localizedDescription(english: englishUI))
                .font(.subheadline).foregroundStyle(.secondary)
            if entry.useAtOwnRisk == true {
                Label("Uso bajo tu propio riesgo · No verificado en BloomBox",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
            if entry.listingOnly == true {
                Label("Solo consulta · Instalación automática aún no compatible",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Label("App compatible no instalada o versión no reconocida",
                      systemImage: "square.and.arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let notes = entry.localizedNotes(english: englishUI) {
                Text(notes).font(.caption).foregroundStyle(.secondary)
            }
            Text(englishUI ? "Version \(entry.version) · Author: \(entry.creditedAuthor)" : "Versión \(entry.version) · Autor: \(entry.creditedAuthor)")
                .font(.caption).foregroundStyle(.secondary)
            if let original = entry.officialProjectURL {
                Link(destination: original) {
                    Label(LocalizedStringKey(entry.projectLinkLabel), systemImage: "arrow.up.right.square")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(Color.accentColor)
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    @MainActor
    private func importVerified(_ url: URL, match: BloomBoxTweakMatch) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard url.lastPathComponent == match.entry.assetName else {
                throw (BloomBoxL10n.isEnglish ? "Select the original file, \(match.entry.assetName)." : "Selecciona el archivo original \(match.entry.assetName).")
            }
            // A selected file may reside on a slow provider. Stop one byte past
            // the existing validation ceiling, even if the provider misreports size.
            let data = try await Task.detached(priority: .userInitiated) {
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                var result = Data()
                let ceiling = 10_000_001
                while result.count < ceiling {
                    let count = min(262_144, ceiling - result.count)
                    guard let block = try input.read(upToCount: count), !block.isEmpty else { break }
                    result.append(block)
                }
                return result
            }.value
            try Task.checkCancellation()
            await install(match: match, localData: data)
        } catch { errorText = error.localizedDescription }
    }

    @MainActor
    private func install(match: BloomBoxTweakMatch, localData: Data?) async {
        guard installingID == nil else { return }
        installingID = match.id
        notice = nil
        errorText = nil
        defer { installingID = nil }
        do {
            let app = match.app, entry = match.entry
            guard entry.isInstallable, entry.applies(to: app),
                  !app.isAppRunning, !app.uiIsLocked else {
                throw "La app no coincide con el tweak, está bloqueada o está en ejecución."
            }
            let data: Data
            if let localData {
                data = localData
            } else {
                guard let source = URL(string: entry.downloadURL) else { throw "URL inválida" }
                var request = URLRequest(url: source)
                request.timeoutInterval = 35
                let (download, response) = try await URLSession.shared.data(for: request)
                guard let response = response as? HTTPURLResponse,
                      (200...299).contains(response.statusCode) else {
                    throw "La descarga no se completó."
                }
                data = download
            }
            guard (8_192...10_000_000).contains(data.count),
                  Array(data.prefix(8)) == [0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0, 0, 0x01] else {
                throw "El archivo no es una biblioteca ARM64 válida."
            }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == entry.sha256 else {
                throw "SHA-256 no coincide con la versión aprobada en el catálogo."
            }
            // Always work in a fresh, isolated copy. The old folder may
            // belong to another guest, so never modify or re-sign it in place.
            let next = try BloomBoxInstalledTweaks.isolatedFolder(for: app)
            let folder = next.url
            let dest = folder.appendingPathComponent(entry.assetName)
            let fm = FileManager.default
            do {
                try data.write(to: dest, options: .atomic)
                LCParseMachO((dest.path as NSString).utf8String, false) { path, header, _, _ in
                    LCPatchAddRPath(path, header)
                }
                try await LCUtils.signTweaks(tweakFolderUrl: folder, force: true) { _ in }
                // Commit the guest's folder pointer only after signing
                // succeeds. Keep the old folder for other apps and recovery.
                app.uiTweakFolder = next.name
                app.uiDontInjectTweakLoader = false
                app.uiDontLoadTweakLoader = false
                if !app.uiIsShared && !sharedModel.tweakFolderNames.contains(next.name) {
                    sharedModel.tweakFolderNames.append(next.name)
                }
                // Keep a verified master copy and version metadata for Mis tweaks.
                // An archive failure must be visible, not silently hidden.
                do {
                    try BloomBoxInstalledTweaks.recordInstalled(entry, from: dest, for: app)
                    notice = (BloomBoxL10n.isEnglish ? "Installed \(entry.name) v\(entry.version) for \(app.displayName). Restart the app." : "\(entry.name) v\(entry.version) instalado para \(app.displayName). Reinicia la app.")
                } catch {
                    notice = (BloomBoxL10n.isEnglish ? "Installed \(entry.name) for \(app.displayName). Could not save a copy in My tweaks: \(BloomBoxL10n.t(error.localizedDescription))" : "\(entry.name) instalado para \(app.displayName). No se pudo guardar una copia para Mis tweaks: \(error.localizedDescription)")
                }
            } catch {
                // No active guest points to the staged directory on failure.
                try? fm.removeItem(at: folder)
                throw error
            }
        } catch { errorText = error.localizedDescription }
    }
}


// MARK: - BloomBox App Store: remote, author-attributed guest IPA discovery
// This is a launcher catalogue, not the official Apple App Store.
// Only explicitly reviewed upstream release URLs with a published SHA-256
// enter the existing installation flow; other items remain external listings.

private struct BloomBoxAppCatalogResponse: Decodable {
    let schemaVersion: Int
    let apps: [BloomBoxAppListing]
}

struct BloomBoxAppListing: Decodable, Identifiable {
    struct JITInfo: Decodable {
        let externalHelper: String?
        let scriptStatus: String?
        let bloomboxTested: Bool?
    }

    let id: String
    let name: String
    let creator: String
    let category: String
    let description: String
    let descriptionEn: String?
    let officialWebsite: String
    let officialReleases: String
    let currentOfficialRelease: String?
    let directDownloadURL: String?
    let fileName: String?
    let sha256: String?
    let installMode: String?
    let buildTool: String?
    let sourceVerified: Bool?
    let featured: Bool?
    let useAtOwnRisk: Bool?
    let notes: String?
    let notesEn: String?
    let warnings: [String]?
    let jit: JITInfo?
    let bundleID: String?
    let appStoreID: Int?
    let appIconURL: String?
    let aliases: [String]?

    private static func safeWebsite(_ value: String) -> URL? {
        guard value.count <= 2048, let url = URL(string: value),
              url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    // Artwork published in this catalog lives alongside apps.json. Accept only
    // a single plain PNG filename under its icon directory, never a general URL.
    var catalogIcon: URL? {
        let root = "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/icons/"
        guard let appIconURL, appIconURL.hasPrefix(root), appIconURL.count < 350 else { return nil }
        let file = appIconURL.dropFirst(root.count)
        guard file.hasSuffix(".png"), file.count > 4,
              file.dropLast(4).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) })
        else { return nil }
        return URL(string: appIconURL)
    }

    var officialURL: URL? { Self.safeWebsite(officialWebsite) }
    var releasesURL: URL? { Self.safeWebsite(officialReleases) }
    var buildToolURL: URL? {
        guard let buildTool else { return nil }
        return Self.safeWebsite(buildTool)
    }

    var isValid: Bool {
        !id.isEmpty && id.count < 100 &&
        !name.isEmpty && name.count < 140 &&
        !creator.isEmpty && creator.count < 150 &&
        officialURL != nil && releasesURL != nil
    }

    var verifiedGuestIPA: URL? {
        guard installMode == "guest", sourceVerified == true,
              let directDownloadURL, let fileName, BBPackage.digest(sha256) != nil,
              let url = Self.safeWebsite(directDownloadURL),
              BBPackage.release(url, filename: fileName) else { return nil }
        return url
    }

    func installReason(_ english: Bool) -> String {
        guard let directDownloadURL else {
            return english ? "Only a release page is listed." : "Solo se publicó la página de lanzamientos."
        }
        guard let url = Self.safeWebsite(directDownloadURL), url.pathExtension.lowercased() == "ipa" else {
            return english ? "No compatible HTTPS IPA link." : "Falta un enlace HTTPS compatible a una IPA."
        }
        var missing: [String] = []
        if BBPackage.digest(sha256) == nil { missing.append("SHA-256") }
        if fileName == nil { missing.append(english ? "filename" : "nombre del archivo") }
        else if !BBPackage.release(url, filename: fileName ?? "") {
            missing.append(english ? "matching GitHub release asset" : "archivo coincidente en GitHub Releases")
        }
        if sourceVerified != true { missing.append(english ? "source authorization" : "autorización de origen") }
        if installMode != "guest" { missing.append(english ? "guest installation mode" : "modo de instalación invitada") }
        return (english ? "IPA link detected. Required — " : "Enlace a IPA detectado. Falta — ") + missing.joined(separator: ", ")
    }

    func localizedDescription(english: Bool) -> String { english ? (descriptionEn ?? description) : description }
    func localizedNotes(english: Bool) -> String? { english ? (notesEn ?? notes) : notes }

    var shouldWarn: Bool { useAtOwnRisk != false }
    var requiresJIT: Bool { jit?.externalHelper != nil }
    var categoryTitle: String {
        switch category {
        case "emulation": return "Emuladores"
        case "ports": return "Ports de juegos"
        case "tools": return "Herramientas"
        case "utilities": return "Utilidades"
        default: return "Aplicaciones"
        }
    }
}

final class BloomBoxAppCatalog: ObservableObject {
    static let shared = BloomBoxAppCatalog()
    @Published private(set) var listings: [BloomBoxAppListing] = []
    @Published private(set) var refreshing = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastSync: Date?
    private var refreshedAt: Date?
    private static let cacheKey = "BloomBoxAppStoreCatalogueVerified-v1"
    private static let syncKey = "BloomBoxAppStoreCatalogueLastSync-v1"
    private static let source = URL(string:
        "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/apps.json")!
    private static let githubContents = URL(string:
        "https://api.github.com/repos/AdriFOG/Bloombox-Remote-Systems/contents/catalog/apps.json?ref=main")!

    private struct GitHubFile: Decodable {
        let content: String
        let encoding: String
    }

    /// Prefer GitHub's branch-aware Contents API; raw.githubusercontent.com is
    /// an independent fallback for rate limits or temporary API outages.
    private static func fetchCatalogue(at source: URL, githubAPI: Bool) async throws -> Data {
        var components = URLComponents(url: source, resolvingAgainstBaseURL: false)!
        var queryItems = components.queryItems ?? []
        queryItems.append(URLQueryItem(
            name: "_refresh", value: String(Int64(Date().timeIntervalSince1970 * 1000))
        ))
        components.queryItems = queryItems

        var request = URLRequest(url: components.url ?? source)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.setValue("BloomBox/1.2 (App Store catalogue)", forHTTPHeaderField: "User-Agent")
        if githubAPI {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        }
        request.timeoutInterval = 15

        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty, data.count < 700_000 else {
            throw "No se pudo descargar el catálogo remoto de apps."
        }
        guard githubAPI else { return data }
        let file = try JSONDecoder().decode(GitHubFile.self, from: data)
        guard file.encoding.lowercased() == "base64",
              let decoded = Data(base64Encoded: file.content, options: .ignoreUnknownCharacters) else {
            throw "La respuesta de GitHub no contiene un catálogo válido."
        }
        return decoded
    }

    private init() {
        lastSync = UserDefaults.standard.object(forKey: Self.syncKey) as? Date
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let response = try? JSONDecoder().decode(BloomBoxAppCatalogResponse.self, from: data),
           response.schemaVersion == 1 {
            listings = response.apps.filter(\.isValid)
        }
    }

    @MainActor
    func refreshIfNeeded(force: Bool = false) async {
        if refreshing { return }
        if !force, let refreshedAt, Date().timeIntervalSince(refreshedAt) < 90 { return }
        refreshing = true
        defer { refreshing = false }

        do {
            let data: Data
            do {
                data = try await Self.fetchCatalogue(at: Self.githubContents, githubAPI: true)
            } catch {
                data = try await Self.fetchCatalogue(at: Self.source, githubAPI: false)
            }
            guard data.count < 300_000 else {
                throw "La tienda recibió un catálogo demasiado grande."
            }
            let decoded = try JSONDecoder().decode(BloomBoxAppCatalogResponse.self, from: data)
            guard decoded.schemaVersion == 1, decoded.apps.count <= 120,
                  decoded.apps.allSatisfy(\.isValid) else {
                throw "La tienda recibió fichas inválidas."
            }
            listings = decoded.apps
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
            let now = Date()
            refreshedAt = now
            lastSync = now
            UserDefaults.standard.set(now, forKey: Self.syncKey)
            lastError = nil
        } catch {
            // Keep the last verified catalogue. Do not throttle the next retry
            // after a network failure; the user may have just reconnected.
            lastError = BloomBoxL10n.t(error.localizedDescription)
        }
    }
}

private struct BloomBoxAppStoreIcon: View {
    let app: BloomBoxAppListing
    var size: CGFloat = 62
    @State private var artwork: URL?

    var body: some View {
        Group {
            if let artwork {
                AsyncImage(url: artwork) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty, .failure:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .task(id: app.id) {
            if let icon = app.catalogIcon {
                artwork = icon
            } else if let direct = app.appIconURL, let url = URL(string: direct),
               BloomBoxAppStoreArtwork.isTrustedArtwork(url) {
                artwork = url
            } else if app.appStoreID != nil || app.bundleID != nil {
                artwork = await BloomBoxAppStoreArtwork.shared.iconURL(
                    appStoreID: app.appStoreID, bundleID: app.bundleID
                )
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            Color(red: 0.20, green: 0.48, blue: 0.65)
            Image(systemName: app.category == "emulation" ? "gamecontroller.fill" :
                    app.category == "tools" ? "wrench.and.screwdriver.fill" : "app.fill")
                .font(.system(size: 25))
                .foregroundStyle(.white)
        }
    }
}

struct BloomBoxCuratedCollection: View {
    let apps: [LCAppModel]
    let openSources: () -> Void

    private let focusedListingID: String?
    private let detailClose: (() -> Void)?
    private let offersOriginNavigation: Bool

    init(apps: [LCAppModel], focusedListingID: String? = nil,
         detailClose: (() -> Void)? = nil, offersOriginNavigation: Bool = true, openSources: @escaping () -> Void) {
        self.focusedListingID = focusedListingID
        self.detailClose = detailClose
        self.offersOriginNavigation = offersOriginNavigation
        self.apps = apps
        self.openSources = openSources
    }

    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeActiveID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey, store: LiveContainerPreferencesAdapter.defaults)
    private var themeProfilesData = Data()
    private var profileAccentHex: String {
        BloomBoxProfileTheme.hex(activeID: themeActiveID, profilesData: themeProfilesData)
    }
    private var profileAccent: Color { BloomBoxWizardPalette.color(profileAccentHex) }
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.colorScheme) private var detailScheme
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"
    private var englishUI: Bool { preferredLanguage == "en" || (preferredLanguage == "system" && (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en")) }
    private var detailPalette: BBStorePalette { BBStorePalette(dark: detailScheme == .dark) }
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    @ObservedObject private var iosPorts = BloomBoxPortCatalog.shared

    @State private var originPresented = false
    @State private var originSelection: String?
    @State private var detailBackdrop = UIColor(red: 31.0/255, green: 19.0/255, blue: 20.0/255, alpha: 1)
    @State private var detailArtwork: URL?
    @State private var section = 0
    @State private var query = ""
    @State private var miniRequest: BBMiniDownloadRequest?
    @Environment(\.bbMiniImport) private var miniImporter

    private var visibleListings: [BloomBoxAppListing] {
        let base: [BloomBoxAppListing]
        switch section {
        case 0: base = catalog.listings.filter { $0.featured == true }
        case 2: base = catalog.listings.filter { $0.category == "ports" }
        case 3: base = []
        default: base = catalog.listings
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return base }
        return base.filter {
            [$0.name, $0.creator, $0.categoryTitle, $0.description, $0.descriptionEn ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(needle) }
        }
    }

    /// MeloCafé and MeloCafe (or apps renamed during sideloading) should
    /// resolve to the same app without confusing unrelated bundle IDs.
    private func normalizedAppName(_ value: String) -> String {
        let folded = value.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        return folded.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func installed(_ listing: BloomBoxAppListing) -> Bool {
        let installedApps = apps + sharedModel.apps +
            (sharedModel.isHiddenAppUnlocked ? sharedModel.hiddenApps : [])
        let expectedBundle = listing.bundleID?.lowercased()
        let expectedNames = Set(([listing.name, listing.id] + (listing.aliases ?? []))
            .map(normalizedAppName)
            .filter { !$0.isEmpty })

        return installedApps.contains { guest in
            guard !(guest.appInfo is BuiltInSideStoreAppInfo) else { return false }
            if let expectedBundle,
               expectedBundle.caseInsensitiveCompare(guest.bundleIdentifier) == .orderedSame {
                return true
            }
            let bundleTail = guest.bundleIdentifier.split(separator: ".").last.map(String.init) ?? ""
            let installationName = URL(fileURLWithPath:
                guest.appInfo.relativeBundlePath ?? ""
            ).deletingPathExtension().lastPathComponent
            return [guest.displayName, bundleTail, installationName].contains {
                expectedNames.contains(normalizedAppName($0))
            }
        }
    }

    private func closeDetail() { if let detailClose { detailClose() } else { dismiss() } }

    var body: some View {
        NavigationView {
            Group {
                if let focusedListingID {
                    if let listing = catalog.listings.first(where: { $0.id == focusedListingID }) {
                        curatedDetail(listing)
                    } else {
                        VStack { detailCloseButton; Text(englishUI ? "This app is no longer listed." : "Esta app ya no está en el catálogo.") }.padding(22)
                    }
                } else {
                    ScrollView { VStack(alignment: .leading, spacing: 18) { storeContents }.padding(20) }
                        .background { BloomBoxProfileThemeBackdrop() }
                }
            }
            .navigationBarHidden(focusedListingID != nil)
            .tint(profileAccent)
            .navigationTitle("App Store")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if focusedListingID == nil { Button("Cerrar") { dismiss() } }
                }
            }
            .task { if focusedListingID == nil { await catalog.refreshIfNeeded(force: true) } }
            .bbMiniDownload($miniRequest) { closeDetail() }

        }
    }

    @ViewBuilder private var storeContents: some View {
        BloomBoxV2StoreHeader(
            symbol: "bag.fill",
            title: "BloomBox App Store",
            subtitle: englishUI ? "Apps from independent developers" : "Aplicaciones de creadores independientes",
            accent: profileAccent,
            symbolInk: BloomBoxProfileTheme.ink(for: profileAccentHex)
        )

        HStack {
            Label(section == 3 ?
                  (englishUI ? "\(iosPorts.iosPorts.count) iOS ports" : "\(iosPorts.iosPorts.count) ports para iPhone") :
                  (englishUI ? "\(catalog.listings.count) apps in catalog" : "\(catalog.listings.count) apps en catálogo"),
                  systemImage: "square.stack.3d.up")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(englishUI ? "Refresh" : "Actualizar") {
                Task {
                    if section == 3 {
                        await iosPorts.refresh(force: true)
                    } else {
                        await catalog.refreshIfNeeded(force: true)
                    }
                }
            }.disabled(section == 3 ? iosPorts.loading : catalog.refreshing)
        }
        if catalog.refreshing {
            ProgressView("Actualizando tienda...")
        } else if let last = catalog.lastSync {
            Label(englishUI ? "Synced: \(last.formatted(date: .abbreviated, time: .shortened))" : "Sincronizado: \(last.formatted(date: .abbreviated, time: .shortened))",
                  systemImage: "checkmark.circle")
                .font(.caption2).foregroundStyle(.secondary)
        }
        if let error = catalog.lastError {
            Label(englishUI ? "Offline: keeping the last valid list. \(error)" : "Sin conexión: se conserva la última lista válida. \(error)",
                  systemImage: "wifi.exclamationmark")
                .font(.caption).foregroundStyle(.orange)
        }

        Picker("Explorar apps", selection: $section) {
            Text(englishUI ? "Featured" : "Destacadas").tag(0)
            Text(englishUI ? "Explore" : "Explorar").tag(1)
            Text("Ports").tag(2)
            Text("iPhone").tag(3)
        }.pickerStyle(.segmented)

        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(section == 3 ?
                      (englishUI ? "Search iPhone ports" : "Buscar ports para iPhone") :
                      (englishUI ? "Search apps, authors, categories" : "Buscar apps, autores, categorías"),
                      text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(profileAccent.opacity(0.24), lineWidth: 1)
        }

        if section == 3 {
            BloomBoxIOSPortsSection(search: query)
        } else {
            if visibleListings.isEmpty && !catalog.refreshing {
                VStack(alignment: .leading, spacing: 6) {
                    Text(englishUI ? "No applications found" : "No se encontraron aplicaciones").font(.headline)
                    Text(englishUI ? "Try another search or refresh the catalog." :
                         "Prueba otra búsqueda o actualiza el catálogo.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }

            ForEach(visibleListings) { listing in
                listingCard(listing)
            }
        }

        Button {
            dismiss()
            DispatchQueue.main.async { openSources() }
        } label: {
            Label("Explorar repositorios AltStore", systemImage: "tray.full.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        Text(section == 3 ?
             (englishUI ? "iPhone port listings link to publishers' original builds. They have not been independently tested for BloomBox. Some require game files you own." :
              "Los ports para iPhone enlazan a las compilaciones originales de sus autores. No están probados en BloomBox; algunos requieren archivos originales del juego.") :
             (englishUI ? "BloomBox does not distribute third-party IPAs. Only download from projects you trust. Guest apps may be restricted by iOS or JIT." :
              "BloomBox no distribuye IPAs de terceros. Cada ficha enlaza al autor original. Solo descarga archivos de proyectos en los que confíes. La ejecución dentro del contenedor puede fallar por restricciones de iOS o JIT."))
            .font(.footnote).foregroundStyle(.secondary)
    }

    private static func curatedTarget(_ item: BloomBoxAppListing) -> URL? {
        let direct = item.directDownloadURL.flatMap { BBExternalCatalog.link($0) }
        if let verified = item.verifiedGuestIPA, BBPublicFetch.valid(verified) { return verified }
        if let direct, BBPublicFetch.validWebPage(direct),
           BBDriveROMSource(direct) != nil || (BBPublicFetch.valid(direct) && BBMiniDownloadKind.iOSDownload(direct) != nil) {
            return direct
        }
        return item.releasesURL.flatMap { BBPublicFetch.valid($0) ? $0 : nil }
    }

    @MainActor private func openCuratedDownload(_ selected: BloomBoxAppListing) {
        guard builtInGate.allows(.bloomBox), miniImporter != nil,
              let current = catalog.listings.first(where: { $0.id == selected.id }),
              let target = Self.curatedTarget(selected), Self.curatedTarget(current) == target,
              selected.sha256 == current.sha256, selected.bundleID == current.bundleID,
              selected.verifiedGuestIPA == current.verifiedGuestIPA else { return }
        miniRequest = .init(page: target, name: current.name, bundle: current.bundleID, digest: current.sha256,
                            needsExternalConsent: false,
                            directKind: BBMiniDownloadKind.iOSDownload(target),
                            artwork: current.catalogIcon.map { .storeURL($0) },
                            stillAllowed: { [builtInGate, catalog] in
            guard await builtInGate.permitsDownload(.bloomBox),
                  let latest = catalog.listings.first(where: { $0.id == current.id }) else { return false }
            return Self.curatedTarget(latest) == target && latest.sha256 == current.sha256 &&
                latest.bundleID == current.bundleID && latest.verifiedGuestIPA == current.verifiedGuestIPA
        })
    }

    @ViewBuilder private func curatedActions(_ item: BloomBoxAppListing, detailStyle: Bool = false) -> some View {
        if !builtInGate.allows(.bloomBox) {
            Label(englishUI ? "Catalog paused" : "Catálogo en pausa", systemImage: "pause.circle")
                .font(.footnote).foregroundStyle(.secondary)
        } else if installed(item) {
            Label(englishUI ? "Detected in BloomBox" : "Detectada en BloomBox", systemImage: "checkmark.circle")
                .font(.footnote).foregroundStyle(.green)
        } else if miniImporter != nil, let target = Self.curatedTarget(item), let host = target.host {
            if !detailStyle {
                Label(host, systemImage: "globe").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(item.verifiedGuestIPA == nil
                 ? (englishUI ? "The original download will open in BloomBox. Compatibility is not verified." :
                                "Se abrirá la descarga original en BloomBox. La compatibilidad no está verificada.")
                 : (englishUI ? "Guest IPA · SHA-256 required. Integrity does not guarantee safety." :
                                "IPA invitada · SHA-256 obligatorio. La integridad no garantiza su seguridad."))
                .font(.footnote).foregroundStyle(.secondary)
            if !detailStyle {
                BBInstallSlide(domain: host, installationStyle: focusedListingID != nil, busy: miniRequest != nil) {
                    openCuratedDownload(item)
                }
            }
            if item.verifiedGuestIPA == nil, BBPackage.isReviewCandidate(target) {
                DisclosureGroup(englishUI ? "Review without installing" : "Solo revisar sin instalar") {
                    BBPackageReview(target: target, source: "BloomBox", expectedBundle: item.bundleID,
                                    publisherHash: item.sha256, builtInSource: .bloomBox).id(item.id)
                }.font(.caption)
            }
        } else {
            Label(item.installReason(englishUI), systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var detailCloseButton: some View {
        HStack {
            Spacer()
            Button { closeDetail() } label: {
                Image(systemName: "xmark").frame(width: 36, height: 36)
                    .background(detailPalette.panel, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(englishUI ? "Close" : "Cerrar")
        }
    }

    private func curatedDetail(_ item: BloomBoxAppListing) -> some View {
        let target = Self.curatedTarget(item)
        let canOpenDownload = builtInGate.allows(.bloomBox) && miniImporter != nil && target != nil
        let openDownload: (() -> Void)? = canOpenDownload ? { openCuratedDownload(item) } : nil
        return BBInstallationPresentation(title: item.name, author: item.creator,
                                   iconURL: detailArtwork, close: closeDetail, onBackdropChange: { detailBackdrop = $0 },
                                   appHeader: BBAppDetailHeader(category: item.categoryTitle, version: item.currentOfficialRelease ?? "—",
                                       status: installed(item) ? (englishUI ? "Installed" : "Instalada") :
                                           (englishUI ? "Catalog" : "Catálogo"), source: "BloomBox",
                                       favoriteID: "bloom:" + item.id, openDownload: openDownload,
                                       downloadBusy: miniRequest != nil)) {
            if canOpenDownload, !installed(item), let host = target?.host {
                BBInstallSlide(domain: host, installationStyle: true, detailStyle: true, busy: miniRequest != nil) {
                    openCuratedDownload(item)
                }
            }
            BBInstallationOrigin(name: "BloomBox Store",
                                 subtitle: (englishUI ? "BloomBox catalog" : "Catálogo BloomBox") + " · \(catalog.listings.count) apps",
                                 canOpen: offersOriginNavigation && builtInGate.allows(.bloomBox),
                                 action: { originPresented = true }, appDetailStyle: true) {
                Image(systemName: "shippingbox.fill")
            }
            if canOpenDownload, !installed(item), let host = target?.host { BBAppDetailDomain(host: host) }
            VStack(alignment: .leading, spacing: 9) { curatedActions(item, detailStyle: true) }
            Text(englishUI ? "About this app" : "Acerca de esta app").font(.headline)
            Text(item.localizedDescription(english: englishUI))
                .font(.subheadline).lineSpacing(4).foregroundStyle(.secondary)
            listingNotes(item)
            listingLinks(item, includeDownload: false)
            if let bundle = item.bundleID {
                Text(bundle).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("store.curated.detail")
        .sheet(isPresented: $originPresented, onDismiss: { originSelection = nil }) {
            if builtInGate.allows(.bloomBox) {
                BBInstallationCatalogNavigation(selected: originSelection != nil) {

                    BBStoreOriginCatalog(store: BBOriginCatalogStore(id: "bloomBox", name: "BloomBox Store",
                        provenance: englishUI ? "BloomBox catalog" : "Catálogo BloomBox", warning: nil),
                        items: catalog.listings.map { BBOriginCatalogItem(id: $0.id, name: $0.name, category: $0.categoryTitle) },
                        backdrop: detailBackdrop, onBack: { originPresented = false }, onSelect: { originSelection = $0 },
                        storeIcon: { Image(systemName: "shippingbox.fill") },
                        appIcon: { row in
                            Group { if let listing = catalog.listings.first(where: { $0.id == row.id }) {
                                BloomBoxAppStoreIcon(app: listing, size: 48)
                            } }
                        })
                } detail: {
                    if let id = originSelection {
                    BloomBoxCuratedCollection(apps: apps, focusedListingID: id,
                        detailClose: { originSelection = nil }, offersOriginNavigation: false, openSources: openSources)
                    }
                }
            }
        }
        .task(id: item.id) {
            detailArtwork = nil
            if let icon = item.catalogIcon { detailArtwork = icon }
            else if let address = item.appIconURL, let url = URL(string: address),
                    BloomBoxAppStoreArtwork.isTrustedArtwork(url) { detailArtwork = url }
            else if item.appStoreID != nil || item.bundleID != nil {
                let url = await BloomBoxAppStoreArtwork.shared.iconURL(appStoreID: item.appStoreID, bundleID: item.bundleID)
                if !Task.isCancelled { detailArtwork = url }
            }
        }
    }

    private func listingCard(_ item: BloomBoxAppListing) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                BloomBoxAppStoreIcon(app: item)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.name).font(.headline)
                    Text(item.creator)
                        .font(.caption).foregroundStyle(.secondary)
                    Text(LocalizedStringKey(item.categoryTitle))
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if installed(item) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3).foregroundStyle(.green)
                        .accessibilityLabel("Instalada")
                }
            }
            HStack {
                Text("BloomBox").font(.caption.bold()).padding(8)
                    .background(.thinMaterial, in: Capsule())
                Spacer()
                BBStoreSave(id: "bloom:" + item.id)
            }
            curatedActions(item)
            Text(item.localizedDescription(english: englishUI))
                .font(.subheadline).foregroundStyle(.secondary)
            listingNotes(item)
            if let release = item.currentOfficialRelease {
                Text(englishUI ? "Published version: \(release)" : "Versión publicada: \(release)")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            listingLinks(item)
        }
        .padding(17)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    @ViewBuilder private func listingNotes(_ item: BloomBoxAppListing) -> some View {
        if item.requiresJIT {
            Label(englishUI ? "May require JIT · \(item.jit?.externalHelper ?? "debugger")" : "Puede requerir JIT · \(item.jit?.externalHelper ?? "depurador")",
                  systemImage: "bolt.fill")
                .font(.caption).foregroundStyle(.orange)
        }
        if item.shouldWarn {
            Label("Uso bajo tu propio riesgo · No probado en BloomBox",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium)).foregroundStyle(.orange)
        }
        if let note = item.localizedNotes(english: englishUI), !note.isEmpty {
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func listingLinks(_ item: BloomBoxAppListing, includeDownload: Bool = true) -> some View {
        HStack(spacing: 16) {
            if let project = item.officialURL {
                Link(destination: project) {
                    Label("Autor", systemImage: "person.crop.circle")
                }
            }
            if includeDownload, builtInGate.allows(.bloomBox), miniImporter != nil, Self.curatedTarget(item) != nil {
                Button { openCuratedDownload(item) } label: {
                    Label(englishUI ? "View download" : "Ver descarga", systemImage: "arrow.up.right.square")
                }
            }
            if let builder = item.buildToolURL {
                Link(destination: builder) {
                    Label("PadMint", systemImage: "hammer.fill")
                }
            }
        }
        .font(.footnote.weight(.medium))
    }
}


// The card shares layout only. Each catalog keeps its own selection and trust rules.
struct BBRecommendationLabel<Icon: View>: View {
    let title: String
    let source: String
    let summary: String
    let icon: Icon

    var body: some View {
        HStack(spacing: 12) {
            icon.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(.headline).lineLimit(2)
                Text(verbatim: source).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(verbatim: summary).font(.subheadline).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

// Keep only the order in view state. Details and installation always resolve
// against the store's current validated records, including after a refresh.
struct BloomBoxMinimalRecommendations: View {
    let apps: [LCAppModel]
    var community: [BBCommunityListing] = []
    @State private var selectedCommunity: BBCommunityListing?

    private enum AppPick: Identifiable {
        case bloom(BloomBoxAppListing), accretion(BBStoreRecord), community(BBCommunityListing)
        var id: String {
            switch self {
            case .bloom(let app): return "bloom:" + app.id
            case .accretion(let record): return "accretion:" + record.id
            case .community(let row): return "community:" + row.id
            }
        }
    }

    private var mixedAppPicks: [AppPick] {
        let groups: [[AppPick]] = [
            recommendations.map(AppPick.bloom),
            (showExternal ? external : []).map(AppPick.accretion),
            community.prefix(6).map(AppPick.community)
        ]
        return (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in
            groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
        }
    }

    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @ObservedObject private var ports = BloomBoxPortCatalog.shared
    @AppStorage(BBStoreVisibility.accretionHomeKey) private var suggestions = true
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomPreference = true
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    private var bloomEnabled: Bool { bloomPreference && builtInGate.allows(.bloomBox) }
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var showExternal: Bool {
        builtInGate.allows(.accretion) && BBExternalStoreConsent.permits(suggestions, version: externalVersion)
    }
    @State private var external: [BBStoreRecord] = []
    @State private var selectedExternal: BBStoreRecord?
    @Environment(\.minimalTabVisible) private var minimalTabVisible
    private struct SuggestionRequest: Equatable {
        let excluded: Set<String>
        let revision: Int
    }
    @State private var storeRevision = 0
    @State private var appliedRequest: SuggestionRequest?
    @State private var requestedRefresh = false
    private var curatedBundles: Set<String> {
        Set(catalog.listings.compactMap { $0.bundleID?.lowercased() })
    }

    @MainActor private func discover(_ request: SuggestionRequest) async {
        guard request != appliedRequest else { return }
        let excluded = request.excluded
        for online in [false, true] {
            guard !Task.isCancelled, minimalTabVisible, showExternal else { return }
            if online && requestedRefresh { break }
            let sample = await BBStoreRepository.shared.suggestions(
                excluding: excluded, retaining: external.map(\.id), online: online)
            guard !Task.isCancelled, minimalTabVisible, showExternal,
                  request.revision == storeRevision, excluded == curatedBundles else { return }
            if online { requestedRefresh = true }
            appliedRequest = nil // A cached sample may replace the old one before cancellation.
            external = sample
            if let selectedExternal, !sample.contains(where: { $0.id == selectedExternal.id }) {
                self.selectedExternal = nil
            }
        }
        appliedRequest = request
    }

    @State private var appIDs: [String] = []
    @State private var portIDs: [String] = []
    @State private var selectedApp: BloomBoxAppListing?
    @State private var selectedPort: BloomBoxCatalogPort?
    private var english: Bool { BloomBoxL10n.isEnglish }

    private func order(_ previous: [String], from ids: [String], limit: Int) -> [String] {
        var remaining = Set(ids)
        let retained = previous.filter { remaining.remove($0) != nil }
        return retained + Array(remaining.shuffled().prefix(max(0, limit - retained.count)))
    }

    private var recommendations: [BloomBoxAppListing] {
        guard bloomEnabled else { return [] }
        return appIDs.compactMap { id in catalog.listings.first { $0.id == id } }
    }

    private var games: [BloomBoxCatalogPort] {
        portIDs.compactMap { id in ports.iosPorts.first { $0.id == id } }
    }

    var body: some View {
        // Coalesce catalog updates while Home is hidden. Returning to an
        // unchanged tab must not request another sample.
        let request = minimalTabVisible && showExternal
            ? SuggestionRequest(excluded: curatedBundles, revision: storeRevision) : nil
        let picks = mixedAppPicks
        VStack(alignment: .leading, spacing: 14) {
            if bloomEnabled || showExternal || !community.isEmpty {
                Text(english ? "Recommended apps" : "Apps recomendadas").font(.headline)
            }
            if bloomEnabled && picks.isEmpty {
                if catalog.refreshing {
                    ProgressView()
                } else {
                    Text(english ? "No apps available" : "Sin aplicaciones disponibles")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button(english ? "Refresh" : "Actualizar") {
                        Task { await catalog.refreshIfNeeded(force: true) }
                    }
                }
            }
            ForEach(picks) { pick in
                switch pick {
                case .bloom(let app):
                    Button { selectedApp = app } label: {
                        BBRecommendationLabel(title: app.name, source: "BloomBox · " + app.creator,
                                              summary: app.localizedDescription(english: english),
                                              icon: BloomBoxAppStoreIcon(app: app))
                    }.buttonStyle(.plain)
                    .accessibilityIdentifier("minimal.recommendation." + app.id)
                case .accretion(let item):
                    Button { selectedExternal = item } label: {
                        BBRecommendationLabel(title: item.title,
                                              source: english ? "Accretion · External, unreviewed" : "Accretion · Externa sin revisar",
                                              summary: item.summary, icon: BBStoreArtwork(url: item.icon, size: 62))
                    }.buttonStyle(.plain)
                    .accessibilityIdentifier("minimal.recommendation." + item.id)
                case .community(let row):
                    Button { selectedCommunity = row } label: { BBCommunityListingLabel(row: row) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("minimal.recommendation.community." + row.id)
                }
            }
            if !games.isEmpty { portShelf }
        }
        .onReceive(catalog.$listings) { values in
            appIDs = order(appIDs, from: values.map(\.id), limit: 4)
        }
        .onReceive(ports.$iosPorts) { values in
            portIDs = order(portIDs, from: values.map(\.id), limit: 6)
        }
        .task(id: bloomEnabled) { if bloomEnabled { await catalog.refreshIfNeeded() } }
        .task { await ports.refresh() }
        .task(id: request) {
            if let request { await discover(request) }
        }
        .onChange(of: showExternal) { enabled in
            if !enabled {
                appliedRequest = nil
                external = []
                selectedExternal = nil
            }
        }
        .onChange(of: bloomEnabled) { on in if !on { selectedApp = nil } }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxStoreSnapshotChanged"))) { _ in
            Task { @MainActor in
                requestedRefresh = true
                storeRevision &+= 1
            }
        }
        .onChange(of: community.map(\.id)) { ids in
            if let selectedCommunity, !ids.contains(selectedCommunity.id) { self.selectedCommunity = nil }
        }
        .sheet(item: $selectedCommunity) { row in
            if community.contains(where: { $0.id == row.id }) { BBCommunityListingSheet(row: row) }
        }
        .sheet(item: $selectedExternal) { item in if showExternal { BBExternalDetails(item: item) } }
        .sheet(item: $selectedApp) { app in
            BloomBoxAppStore(apps: apps, focusedListingID: app.id, openSources: {})
        }
        .sheet(item: $selectedPort) { port in
            NavigationView {
                BloomBoxIOSPortDetails(port: port)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(english ? "Done" : "Listo") { selectedPort = nil }
                        }
                    }
            }
            .navigationViewStyle(.stack)
        }
    }

    private var portShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(english ? "iPhone ports" : "Ports para iPhone").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(games) { port in
                        Button { selectedPort = port } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                AsyncImage(url: port.coverURL) { phase in
                                    if case .success(let image) = phase {
                                        image.resizable().scaledToFit()
                                    } else {
                                        Image(systemName: "gamecontroller").font(.title)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 144, height: 184)
                                .background(.thinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                                Text(port.title).font(.subheadline.bold()).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 144, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("minimal.port." + port.id)
                    }
                }
            }
            Link("OpenPortsGames · CC BY 4.0", destination: URL(string: "https://openportsgames.com/")!)
                .font(.caption)
        }
    }
}

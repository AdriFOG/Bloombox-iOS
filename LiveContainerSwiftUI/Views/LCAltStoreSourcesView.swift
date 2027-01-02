//
//  LCAltStoreSourcesView.swift
//  LiveContainerSwiftUI
//
//  Created by Stephen B on 2025/2/15.
//

import Foundation
import SwiftUI
import UIKit
import CryptoKit

struct AltStoreSourceAppVersion: Identifiable, Hashable {
    let id = UUID()
    let version: String
    let buildVersion: String?
    let releaseDate: Date?
    let localizedDescription: String?
    let downloadURL: URL
    let size: Int64?
}

struct AltStoreSourceApp: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let bundleIdentifier: String
    let developerName: String?
    let subtitle: String?
    let description: String?
    let iconURL: URL?
    let tintColor: Color?
    let screenshots: [URL]
    let versions: [AltStoreSourceAppVersion]
    let latestVersion: AltStoreSourceAppVersion?
    let isBeta: Bool
}

struct AltStoreSource: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let identifier: String?
    let subtitle: String?
    let description: String?
    let iconURL: URL?
    let headerURL: URL?
    let tintColor: Color?
    let website: URL?
    let apps: [AltStoreSourceApp]
}

private struct AltStoreSourceResponse: Decodable {
    let name: String?
    let identifier: String?
    let subtitle: String?
    let description: String?
    let iconURL: String?
    let headerURL: String?
    let tintColor: String?
    let website: String?
    let apps: [AltStoreSourceAppResponse]?
}

private struct AltStoreSourceAppResponse: Decodable {
    let beta: Bool?
    let name: String?
    let bundleIdentifier: String?
    let developerName: String?
    let subtitle: String?
    let version: String?
    let versionDate: String?
    let versionDescription: String?
    let downloadURL: String?
    let localizedDescription: String?
    let iconURL: String?
    let tintColor: String?
    let screenshotURLs: [String]?
    let versions: [AltStoreSourceAppVersionResponse]?
    
    enum CodingKeys: String, CodingKey {
        case beta
        case name
        case bundleIdentifier
        case developerName
        case subtitle
        case version
        case versionDate
        case versionDescription
        case downloadURL
        case localizedDescription
        case iconURL
        case tintColor
        case screenshotURLs
        case versions
    }
}

private struct AltStoreSourceAppVersionResponse: Decodable {
    let version: String?
    let buildVersion: String?
    let date: String?
    let localizedDescription: String?
    let downloadURL: String?
    let size: Int64?
    
    enum CodingKeys: String, CodingKey {
        case version
        case buildVersion = "buildNumber"
        case date
        case localizedDescription
        case downloadURL
        case size
    }
}

// Only the owner-managed directory is fetched here. External source contents
// are never requested until the person explicitly confirms adding one.
private enum BBRemoteSourceDirectory {
    struct Entry: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let url: URL
    }

    private struct Manifest: Decodable {
        struct Source: Decodable {
            let id: String
            let name: String?
            let sourceURL: String?
            let format: String?
            let enabled: Bool?
            let sourceTrust: String?
            let requiresUserConfirmation: Bool?
        }
        let schemaVersion: Int
        let sources: [Source]
    }

    private enum DirectoryError: Error {
        case invalid, oversized
    }

    private static let maxBytes = 128 * 1024

    static func canonicalURL(_ raw: String) -> URL? {
        guard raw.utf8.count <= 2048,
              var parts = URLComponents(string: raw),
              parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, host.contains("."),
              !host.lowercased().hasSuffix(".local"),
              parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443,
              parts.fragment == nil else { return nil }
        if parts.path.isEmpty { parts.path = "/" }
        return parts.url
    }

    static func decode(_ data: Data) throws -> [Entry] {
        guard data.count <= maxBytes else { throw DirectoryError.oversized }
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard manifest.schemaVersion == 1, manifest.sources.count <= 64 else {
            throw DirectoryError.invalid
        }
        var ids = Set<String>()
        var urls = Set<URL>()
        var entries: [Entry] = []
        for source in manifest.sources {
            // Accretion remains the existing curated external route; never add
            // a duplicate or interpret directory flags as user authorization.
            guard source.id != "accretion", source.enabled == true,
                  source.format == "altstore",
                  source.sourceTrust == "third-party-unreviewed",
                  source.requiresUserConfirmation == true,
                  !source.id.isEmpty, source.id.utf8.count <= 128,
                  let name = source.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty, name.utf8.count <= 240,
                  let raw = source.sourceURL, let url = canonicalURL(raw),
                  url != canonicalURL(BBExternalCatalog.feedURL.absoluteString),
                  ids.insert(source.id).inserted, urls.insert(url).inserted else { continue }
            entries.append(Entry(id: source.id, name: name, url: url))
        }
        return entries
    }

    static func load() async throws -> [Entry] {
        let url = BBExternalCatalog.manifestURL
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == url,
              (200...299).contains(http.statusCode),
              response.expectedContentLength <= Int64(maxBytes) else {
            throw DirectoryError.invalid
        }
        var data = Data()
        data.reserveCapacity(min(maxBytes, max(0, Int(response.expectedContentLength))))
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < maxBytes else { throw DirectoryError.oversized }
            data.append(byte)
        }
        return try decode(data)
    }
}

@MainActor
final class AltStoreSourcesViewModel: ObservableObject {
    struct SourceItem: Identifiable, Hashable {
        let id: URL
        let url: URL
        var source: AltStoreSource?
        var isLoading: Bool
        var error: String?
        
        init(url: URL, isLoading: Bool = false, source: AltStoreSource? = nil, error: String? = nil) {
            self.url = url
            self.id = url
            self.isLoading = isLoading
            self.source = source
            self.error = error
        }
        
        var displayName: String {
            if let source {
                return source.name
            }
            if let host = url.host, !host.isEmpty {
                return host
            }
            return url.absoluteString
        }
        
        var primaryIconURL: URL? {
            if let icon = source?.iconURL {
                return icon
            }
            if let appIcon = source?.apps.first(where: { $0.iconURL != nil })?.iconURL {
                return appIcon
            }
            return nil
        }
    }
    
    @Published private(set) var sources: [SourceItem] = []
    @Published var isRefreshingAll = false
    private let defaultsKey = "LCAltStoreSourceURLs"

    private let cacheDirectoryName = "AltStoreSourceCache"
    private var hasLoadedSources = false

    func loadSourcesIfNeeded() {
        guard !hasLoadedSources else { return }
        hasLoadedSources = true
        loadStoredSources()
        Task {
            await refreshAllSources()
        }
    }
    
    func addSource(from rawValue: String) async -> String? {
        guard let normalizedURL = normalizeSourceURL(from: rawValue) else {
            return "lc.sources.error.invalidUrl".loc
        }
        
        if sources.contains(where: { $0.url == normalizedURL }) {
            return "lc.sources.error.duplicate".loc
        }
        
        sources.append(SourceItem(url: normalizedURL, isLoading: true))
        persistSources()
        await refreshSource(url: normalizedURL)
        return nil
    }
    
    // The community sheet only reads saved URLs initially. After a person
    // confirms a directory entry, reuse the original source addition path.
    func savedDirectoryURLs() -> Set<URL> {
        let values = UserDefaults.standard.array(forKey: defaultsKey) as? [String] ?? []
        return Set(values.compactMap(BBRemoteSourceDirectory.canonicalURL))
    }

    fileprivate func addConfirmedDirectorySource(_ entry: BBRemoteSourceDirectory.Entry) async -> String? {
        loadStoredSources()
        if let error = await addSource(from: entry.url.absoluteString) { return error }
        return sources.first(where: { $0.url == entry.url })?.error
    }

    func removeSource(_ item: SourceItem) {
        sources.removeAll { $0.id == item.id }
        persistSources()
        removeCache(for: item.url)
    }
    
    func refreshSource(_ item: SourceItem) async {
        await refreshSource(url: item.url)
    }
    
    func refreshAllSources() async {
        guard !sources.isEmpty else {
            return
        }
        isRefreshingAll = true
        for url in sources.map({ $0.url }) {
            await refreshSource(url: url)
        }
        isRefreshingAll = false
    }
    
    private func refreshSource(url: URL) async {
        guard let index = sources.firstIndex(where: { $0.url == url }) else {
            return
        }
        sources[index].isLoading = true
        sources[index].error = nil
        let previousData = cachedData(for: url)
        do {
            let (source, data) = try await AltStoreSourceLoader.load(from: url)
            guard let sourceIndex = sources.firstIndex(where: { $0.url == url }) else {
                return
            }
            if let previousData, previousData == data {
                sources[sourceIndex].isLoading = false
                return
            }
            sources[sourceIndex].source = source
            sources[sourceIndex].isLoading = false
            storeCache(data, for: url)
        } catch {
            if let sourceIndex = sources.firstIndex(where: { $0.url == url }) {
                sources[sourceIndex].error = error.localizedDescription
                sources[sourceIndex].isLoading = false
            }
        }
    }
    
    private func loadStoredSources() {
        let defaults = UserDefaults.standard
        let stored = defaults.array(forKey: defaultsKey) as? [String] ?? []
        let urls = stored.compactMap { URL(string: $0) }
        self.sources = urls.map { SourceItem(url: $0, isLoading: false) }
        for index in sources.indices {
            let url = sources[index].url
            if let data = cachedData(for: url),
               let cachedSource = try? AltStoreSourceLoader.decode(from: data, baseURL: url) {
                sources[index].source = cachedSource
            }
        }
    }
    
    private func persistSources() {
        let urls = sources.map { $0.url.absoluteString }
        UserDefaults.standard.set(urls, forKey: defaultsKey)
    }
    
    private func normalizeSourceURL(from rawValue: String) -> URL? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        if let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty {
            return url
        }
        if let httpsURL = URL(string: "https://\(trimmed)") {
            return httpsURL
        }
        return nil
    }
}

private extension AltStoreSourcesViewModel {
    func cachedData(for url: URL) -> Data? {
        guard let fileURL = cacheFileURL(for: url) else { return nil }
        return try? Data(contentsOf: fileURL)
    }
    
    func storeCache(_ data: Data, for url: URL) {
        // Some Archive items have huge file lists. Keep the on-device catalogue
        // cache bounded; a large list may be refreshed without saving it.
        guard data.count <= 4 * 1024 * 1024 else { return }
        guard let fileURL = cacheFileURL(for: url) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Ignore cache write errors
        }
    }
    
    func cacheFileURL(for url: URL) -> URL? {
        guard let directory = ensureCacheDirectory() else { return nil }
        let fileName = cacheFileName(for: url)
        return directory.appendingPathComponent(fileName)
    }
    
    func ensureCacheDirectory() -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent(cacheDirectoryName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                return nil
            }
        }
        return directory
    }
    
    func cacheFileName(for url: URL) -> String {
        let data = Data(url.absoluteString.utf8)
        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex).json"
    }
    
    func removeCache(for url: URL) {
        guard let fileURL = cacheFileURL(for: url) else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch {
            // Ignore cache removal errors
        }
    }
}

enum AltStoreSourceLoader {
    static func load(from url: URL) async throws -> (AltStoreSource, Data) {
        // A pasted Internet Archive details link is an item, not AltStore JSON.
        // Ask Archive's metadata API for its file list without downloading any IPA.
        let fetchURL: URL
        if let identifier = archiveIdentifier(for: url) {
            guard let metadataURL = URL(string: "https://archive.org/metadata/\(identifier)") else {
                throw sourceError("Enlace de Internet Archive inválido.")
            }
            fetchURL = metadataURL
        } else {
            guard url.isFileURL || ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
                throw sourceError("Solo se admiten archivos locales y enlaces HTTP(S).")
            }
            fetchURL = url
        }
        let (data, response) = try await URLSession.shared.data(from: fetchURL)
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw NSError(domain: "AltStoreSource", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(httpResponse.statusCode)"])
        }
        let source = try decode(from: data, baseURL: url)
        return (source, data)
    }
    
    static func decode(from data: Data, baseURL: URL) throws -> AltStoreSource {
        try decodeSource(from: data, baseURL: baseURL)
    }
    
    // Only an Archive item URL is treated as an Archive source. We do not
    // scrape search results, guess filenames, or pre-bundle third-party lists.
    private static func archiveIdentifier(for url: URL) -> String? {
        guard url.scheme?.lowercased() == "https",
              ["archive.org", "www.archive.org"].contains(url.host?.lowercased() ?? "") else {
            return nil
        }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.count >= 2,
              ["details", "download", "metadata"].contains(segments[0]) else {
            return nil
        }
        let identifier = segments[1]
        guard identifier.count <= 120,
              identifier.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil,
              identifier != ".", identifier != ".." else {
            return nil
        }
        return identifier
    }

    private static func sourceError(_ message: String) -> NSError {
        NSError(domain: "BloomBoxSources", code: 1,
                userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func decodeArchiveItem(from data: Data, identifier: String) throws -> AltStoreSource {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = root["files"] as? [[String: Any]] else {
            throw sourceError("No se pudo leer la lista de archivos de Internet Archive.")
        }
        let metadata = root["metadata"] as? [String: Any] ?? [:]
        let title = (metadata["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceName = (title?.isEmpty == false) ? title! : identifier
        let details = URL(string: "https://archive.org/details/\(identifier)")
        let icon = URL(string: "https://archive.org/services/img/\(identifier)")
        let items = Array(files.lazy.compactMap { file -> AltStoreSourceApp? in
            guard let filename = file["name"] as? String,
                  filename.lowercased().hasSuffix(".ipa"),
                  filename.utf8.count <= 1024,
                  file["private"] as? String != "true" else {
                return nil
            }
            let components = filename.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard !components.isEmpty,
                  !components.contains(where: { $0 == "." || $0 == ".." || $0.hasPrefix(".") }) else {
                return nil
            }
            var download = URL(string: "https://archive.org/download/\(identifier)")!
            for component in components {
                download.appendPathComponent(component)
            }
            let name = ((components.last ?? filename) as NSString).deletingPathExtension
            let sizeString = file["size"] as? String
            let size = sizeString.flatMap(Int64.init)
            let version = AltStoreSourceAppVersion(
                version: "IPA",
                buildVersion: nil,
                releaseDate: nil,
                localizedDescription: "Archivo público alojado en Internet Archive.",
                downloadURL: download,
                size: size
            )
            return AltStoreSourceApp(
                name: name,
                // Archive metadata does not contain the internal IPA bundle ID.
                // This is only a catalogue identifier, never the app's signed ID.
                bundleIdentifier: "archive:\(identifier)/\(filename)",
                developerName: nil,
                subtitle: size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
                description: "El identificador, la versión y la firma reales se leen al instalar el IPA.",
                iconURL: nil,
                tintColor: nil,
                screenshots: [],
                versions: [version],
                latestVersion: version,
                isBeta: false
            )
        }.prefix(500))
        guard !items.isEmpty else {
            throw sourceError("Este elemento no contiene archivos .ipa públicos.")
        }
        return AltStoreSource(
            name: sourceName,
            identifier: "archive:\(identifier)",
            subtitle: "Internet Archive · \(items.count) archivos IPA",
            description: "Fuente agregada manualmente. BloomBox no aloja estos archivos.",
            iconURL: icon,
            headerURL: nil,
            tintColor: nil,
            website: details,
            apps: items
        )
    }

    private static func decodeSource(from data: Data, baseURL: URL) throws -> AltStoreSource {
        if let identifier = archiveIdentifier(for: baseURL) {
            return try decodeArchiveItem(from: data, identifier: identifier)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom({ decoder in
            let container = try decoder.singleValueContainer()
            let rawValue = try container.decode(String.self)
            if let isoDate = ISO8601DateFormatter().date(from: rawValue) {
                return isoDate
            }
            let shortFormatter = DateFormatter()
            shortFormatter.dateFormat = "yyyy-MM-dd"
            if let shortDate = shortFormatter.date(from: rawValue) {
                return shortDate
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date format: \(rawValue)")
        })
        
        let response = try decoder.decode(AltStoreSourceResponse.self, from: data)
        guard let name = response.name else {
            throw NSError(domain: "AltStoreSource", code: 0, userInfo: [NSLocalizedDescriptionKey: "lc.sources.error.malformed".loc])
        }
        let apps = (response.apps ?? []).compactMap { appResponse in
            buildApp(from: appResponse, baseURL: baseURL, fallbackTint: response.tintColor)
        }
        return AltStoreSource(
            name: name,
            identifier: response.identifier,
            subtitle: response.subtitle,
            description: response.description,
            iconURL: url(for: response.iconURL, baseURL: baseURL),
            headerURL: url(for: response.headerURL, baseURL: baseURL),
            tintColor: color(from: response.tintColor),
            website: url(for: response.website, baseURL: baseURL),
            apps: apps
        )
    }
    
    private static func buildApp(from response: AltStoreSourceAppResponse, baseURL: URL, fallbackTint: String?) -> AltStoreSourceApp? {
        guard let name = response.name,
              let bundleIdentifier = response.bundleIdentifier else {
            return nil
        }
        
        let versions = buildVersions(from: response, baseURL: baseURL)
        let latest = versions.first ?? buildLegacyVersion(from: response, baseURL: baseURL)
        
        return AltStoreSourceApp(
            name: name,
            bundleIdentifier: bundleIdentifier,
            developerName: response.developerName,
            subtitle: response.subtitle,
            description: response.localizedDescription ?? response.versionDescription,
            iconURL: url(for: response.iconURL, baseURL: baseURL),
            tintColor: color(from: response.tintColor ?? fallbackTint),
            screenshots: (response.screenshotURLs ?? []).compactMap { url(for: $0, baseURL: baseURL) },
            versions: versions,
            latestVersion: latest,
            isBeta: response.beta ?? false
        )
    }
    
    private static func buildVersions(from response: AltStoreSourceAppResponse, baseURL: URL) -> [AltStoreSourceAppVersion] {
        guard let versions = response.versions else { return [] }
        return versions.compactMap { version in
            guard let versionString = version.version,
                  let downloadURLString = version.downloadURL,
                  let downloadURL = url(for: downloadURLString, baseURL: baseURL) else {
                return nil
            }
            return AltStoreSourceAppVersion(
                version: versionString,
                buildVersion: version.buildVersion,
                releaseDate: parseDate(version.date),
                localizedDescription: version.localizedDescription,
                downloadURL: downloadURL,
                size: version.size
            )
        }
    }
    
    private static func buildLegacyVersion(from response: AltStoreSourceAppResponse, baseURL: URL) -> AltStoreSourceAppVersion? {
        guard let versionString = response.version,
              let downloadURLString = response.downloadURL,
              let downloadURL = url(for: downloadURLString, baseURL: baseURL) else {
            return nil
        }
        return AltStoreSourceAppVersion(
            version: versionString,
            buildVersion: nil,
            releaseDate: parseDate(response.versionDate),
            localizedDescription: response.versionDescription ?? response.localizedDescription,
            downloadURL: downloadURL,
            size: nil
        )
    }
    
    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        if let isoDate = ISO8601DateFormatter().date(from: value) {
            return isoDate
        }
        let shortFormatter = DateFormatter()
        shortFormatter.dateFormat = "yyyy-MM-dd"
        return shortFormatter.date(from: value)
    }
    
    private static func url(for string: String?, baseURL: URL) -> URL? {
        guard let string = string, !string.isEmpty else { return nil }
        if let absoluteURL = URL(string: string), absoluteURL.scheme != nil {
            return absoluteURL
        }
        return URL(string: string, relativeTo: baseURL)?.absoluteURL
    }
    
    private static func color(from hex: String?) -> Color? {
        guard let hex = hex else { return nil }
        return Color(hexString: hex)
    }
}

private extension Color {
    init?(hexString: String) {
        var cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "#", with: "")
        
        if cleaned.count == 3 {
            var expanded = ""
            for character in cleaned {
                expanded.append(character)
                expanded.append(character)
            }
            cleaned = expanded
        }
        
        if cleaned.count == 6 {
            cleaned.append("FF")
        }
        
        guard cleaned.count == 8,
              let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        
        let red = Double((value & 0xFF00_0000) >> 24) / 255.0
        let green = Double((value & 0x00FF_0000) >> 16) / 255.0
        let blue = Double((value & 0x0000_FF00) >> 8) / 255.0
        let alpha = Double(value & 0x0000_00FF) / 255.0
        
        self = Color(red: red, green: green, blue: blue, opacity: alpha)
    }
}

struct LCSourcesView: View {
    @StateObject private var viewModel = AltStoreSourcesViewModel()
    @State private var errorMessage: String?
    @State private var sourcePendingRemoval: AltStoreSourcesViewModel.SourceItem?
    @ObservedObject public var searchContext: SearchContext = SearchContext()
    @State private var expandedSources: Set<URL> = []
    @State private var isManagingSources = false
    
    @EnvironmentObject private var sharedModel : SharedModel
    
    @State private var isViewAppeared = false
    
    var body: some View {
        NavigationView {
            Group {
                if viewModel.sources.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text("Importa tus catálogos JSON o un enlace de archive.org/details/ para explorar archivos IPA.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Button {
                            isManagingSources = true
                        } label: {
                            Label(communityText("Ver fuentes disponibles", "Browse available sources",
                                                portuguese: "Ver fontes disponíveis"), systemImage: "plus.circle")
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            Button {
                                isManagingSources = true
                            } label: {
                                Label(communityText("Ver fuentes disponibles", "Browse available sources",
                                                    portuguese: "Ver fontes disponíveis"), systemImage: "plus.circle")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("sources.directory.browse")
                            .padding(.horizontal)
                            ForEach(viewModel.sources, id: \.id) { item in
                                let apps = filteredApps(for: item)
                                AltStoreSourceSectionView(
                                    item: item,
                                    filteredApps: apps,
                                    isFiltering: isFiltering,
                                    isExpanded: expandedSources.contains(item.id),
                                    onRefresh: { Task { await viewModel.refreshSource(item) } },
                                    onInstall: install(app:),
                                    onRemove: { sourcePendingRemoval = item },
                                    toggleExpanded: { toggleExpansion(for: item.id) }
                                )
                                .padding(.horizontal)
                                .animation(.easeInOut, value: apps.count)
                            }
                            
                            if totalFilteredAppCount == 0 {
                                VStack(spacing: 8) {
                                    Text("lc.sources.section.noApps".loc)
                                        .foregroundStyle(.gray)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 160, alignment: .center)
                                .padding(.horizontal)
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("Mis fuentes")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if viewModel.isRefreshingAll {
                        ProgressView()
                    } else {
                        Button("lc.sources.refreshAll".loc, systemImage: "arrow.clockwise") {
                            Task { await viewModel.refreshAllSources() }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("lc.sources.addSource".loc, systemImage: "plus") {
                        isManagingSources = true
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .alert("lc.common.error".loc, isPresented: Binding<Bool>(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } })
        ) {
            Button("lc.common.ok".loc, role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("lc.sources.removeConfirmation.title".loc, isPresented: Binding(
            get: { sourcePendingRemoval != nil },
            set: { if !$0 { sourcePendingRemoval = nil } })
        ) {
            Button("lc.common.remove".loc, role: .destructive) {
                if let sourcePendingRemoval {
                    viewModel.removeSource(sourcePendingRemoval)
                }
                sourcePendingRemoval = nil
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                sourcePendingRemoval = nil
            }
        } message: {
            if let name = sourcePendingRemoval?.displayName {
                Text("lc.sources.removeConfirmation.message %@".localizeWithFormat(name))
            } else {
                Text("lc.sources.removeConfirmation.message %@".localizeWithFormat(""))
            }
        }
        .sheet(isPresented: $isManagingSources) {
            if #available(iOS 16.0, *) {
                ManageSourcesSheet(
                    viewModel: viewModel,
                    isPresented: $isManagingSources,
                    onAdd: { rawValue in
                        await handleAddSource(rawValue)
                    }
                )
                .presentationDetents([.large])
            } else {
                ManageSourcesSheet(
                    viewModel: viewModel,
                    isPresented: $isManagingSources,
                    onAdd: { rawValue in
                        await handleAddSource(rawValue)
                    }
                )
            }
        }
        .searchable(text: $searchContext.query, placement: .navigationBarDrawer(displayMode: .always))

        .onAppear {
            if sharedModel.selectedTab == .sources {
                viewModel.loadSourcesIfNeeded()
            }
            expandedSources = []
            if !isViewAppeared {
                guard sharedModel.selectedTab == .sources, let link = sharedModel.deepLink else { return }
                sharedModel.deepLink = nil
                handleURL(url: link)
                isViewAppeared = true
            }
        }
        .onChange(of: sharedModel.selectedTab) { tab in
            if tab == .sources {
                viewModel.loadSourcesIfNeeded()
            }
        }
        .onChange(of: viewModel.sources) { newSources in
            let newSet = Set(newSources.map { $0.id })
            expandedSources = expandedSources.intersection(newSet)
        }
        .onChange(of: sharedModel.deepLink) { link in
            guard sharedModel.selectedTab == .sources, let link else { return }
            sharedModel.deepLink = nil
            handleURL(url: link)
        }
    }
    
    private var isFiltering: Bool {
        !searchContext.debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    private var totalFilteredAppCount: Int {
        viewModel.sources.reduce(0) { partialResult, item in
            partialResult + filteredApps(for: item).count
        }
    }
    
    private func filteredApps(for item: AltStoreSourcesViewModel.SourceItem) -> [AltStoreSourceApp] {
        guard let source = item.source else { return [] }
        let query = searchContext.debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return source.apps
        }
        return source.apps.filter { app in
            let lower = query.lowercased()
            if app.name.lowercased().contains(lower) {
                return true
            }
            if app.bundleIdentifier.lowercased().contains(lower) {
                return true
            }
            if let developer = app.developerName?.lowercased(), developer.contains(lower) {
                return true
            }
            if let subtitle = app.subtitle?.lowercased(), subtitle.contains(lower) {
                return true
            }
            return false
        }
    }
    
    @MainActor
    private func handleAddSource(_ rawValue: String) async -> Bool {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let error = await viewModel.addSource(from: trimmed)
        if let error {
            errorMessage = error
            return false
        }
        return true
    }
    
    @MainActor
    private func install(app: AltStoreSourceApp) {
        guard let downloadURL = app.latestVersion?.downloadURL else {
            errorMessage = "lc.sources.error.missingDownload".loc
            return
        }
        withAnimation {
            DataManager.shared.model.selectedTab = .apps
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NotificationCenter.default.post(name: NSNotification.InstallAppNotification, object: ["url": downloadURL])
        }


    }
    
    private func toggleExpansion(for id: URL) {
        withAnimation(.easeInOut) {
            if expandedSources.contains(id) {
                expandedSources.remove(id)
            } else {
                expandedSources.insert(id)
            }
        }
    }
    
    func handleURL(url : URL) {
        if url.host == "source" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var sourceUrl : String? = nil
                for queryItem in components.queryItems ?? [] {
                    if queryItem.name == "url", let installUrl1 = queryItem.value {
                        sourceUrl = installUrl1
                    }
                }
                if let sourceUrl {
                    DataManager.shared.model.selectedTab = .sources
                    Task { await handleAddSource(sourceUrl) }
                }
            }
        }
    }
}


@MainActor
struct BBCommunityIOSSourceSection: View {
    @StateObject private var model = AltStoreSourcesViewModel()
    @State private var entries: [BBRemoteSourceDirectory.Entry] = []
    @State private var saved: Set<URL> = []
    @State private var loading = false
    @State private var adding = false
    @State private var failed = false
    @State private var pending: BBRemoteSourceDirectory.Entry?
    @State private var message: String?

    var body: some View {
        Section {
            if loading { ProgressView(communityText("Cargando fuentes…", "Loading sources…", portuguese: "Carregando fontes…")) }
            else if failed {
                Text(communityText("No se pudo consultar el catálogo remoto.", "Could not load the remote directory.",
                                   portuguese: "Não foi possível carregar o catálogo remoto.")).foregroundStyle(.secondary)
            } else if entries.isEmpty {
                Text(communityText("No hay fuentes disponibles.", "No available sources.", portuguese: "Nenhuma fonte disponível."))
                    .foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                Button {
                    pending = entry
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "link").font(.title2).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.name).font(.headline).foregroundStyle(.primary)
                            Text(entry.url.host ?? "").font(.caption).foregroundStyle(.secondary)
                            Label(communityText("Sin verificar", "Unverified", portuguese: "Não verificada"),
                                  systemImage: "exclamationmark.shield")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: saved.contains(entry.url) ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(saved.contains(entry.url) ? Color.green : Color.accentColor)
                            .accessibilityLabel(saved.contains(entry.url)
                                ? communityText("Añadida", "Added", portuguese: "Adicionada")
                                : communityText("Añadir", "Add", portuguese: "Adicionar"))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .disabled(loading || adding || saved.contains(entry.url))
                .accessibilityIdentifier("store.community.source." + entry.id)
            }
            if adding { ProgressView() }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            Button {
                Task { await refresh() }
            } label: {
                Label(communityText("Actualizar lista", "Refresh list", portuguese: "Atualizar lista"),
                      systemImage: "arrow.clockwise")
            }.disabled(loading || adding)
        } header: {
            Text(communityText("Fuentes iOS disponibles", "Available iOS sources", portuguese: "Fontes iOS disponíveis"))
                .font(.title2.bold()).textCase(nil)
        } footer: {
            Text(communityText("Catálogos externos sin verificar. Se añadirán a Mis fuentes solo cuando confirmes.",
                               "Unverified external catalogs. They are added to My sources only after confirmation.",
                               portuguese: "Catálogos externos não verificados. São adicionados às Minhas fontes só após confirmação."))
        }
        .alert(communityText("¿Añadir fuente externa?", "Add external source?", portuguese: "Adicionar fonte externa?"),
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { entry in
            Button(communityText("Añadir", "Add", portuguese: "Adicionar")) {
                pending = nil
                Task { await add(entry) }
            }
            Button("lc.common.cancel".loc, role: .cancel) {}
        } message: { entry in
            Text(entry.name + "\n" + entry.url.absoluteString + "\n\n" +
                 communityText("Fuente externa sin verificar. BloomBox no audita ni aloja los archivos. Las apps pueden ser incompatibles o poner tus datos en riesgo.",
                               "Unverified external source. BloomBox does not audit or host the files. Apps may be incompatible or put your data at risk.",
                               portuguese: "Fonte externa não verificada. O BloomBox não audita nem hospeda os arquivos. Os apps podem ser incompatíveis ou colocar seus dados em risco."))
        }
        .task { await refresh() }
    }

    private func refresh() async {
        guard !loading, !adding else { return }
        saved = model.savedDirectoryURLs()
        loading = true
        defer { loading = false }
        do {
            let fresh = try await BBRemoteSourceDirectory.load()
            guard !Task.isCancelled else { return }
            entries = fresh
            failed = false
        } catch {
            guard !Task.isCancelled else { return }
            entries = []
            failed = true
        }
    }

    private func add(_ entry: BBRemoteSourceDirectory.Entry) async {
        guard !adding, !loading, !model.savedDirectoryURLs().contains(entry.url) else { return }
        adding = true
        defer { adding = false }
        do {
            // A source may have been disabled in the remote directory while
            // the sheet was visible. Revalidate before the user's one-time add.
            let fresh = try await BBRemoteSourceDirectory.load()
            guard !Task.isCancelled else { return }
            entries = fresh
            failed = false
            guard fresh.contains(entry) else {
                message = communityText("La fuente ya no está disponible.", "Source is no longer available.",
                                        portuguese: "A fonte não está mais disponível.")
                return
            }
            let error = await model.addConfirmedDirectorySource(entry)
            saved = model.savedDirectoryURLs()
            if let error { message = error }
            else { message = communityText("Fuente guardada en Mis fuentes.", "Source saved in My sources.",
                                           portuguese: "Fonte salva em Minhas fontes.") }
        } catch {
            entries = []
            failed = true
            message = communityText("No se pudo verificar la disponibilidad. Inténtalo de nuevo.",
                                    "Could not check availability. Try again.",
                                    portuguese: "Não foi possível verificar a disponibilidade. Tente novamente.")
        }
    }
}

private struct ManageSourcesSheet: View {
    @ObservedObject var viewModel: AltStoreSourcesViewModel
    @Binding var isPresented: Bool
    let onAdd: (String) async -> Bool
    
    @State private var manualSourceValue = ""
    @State private var isAddingManual = false
    @State private var availableSources: [BBRemoteSourceDirectory.Entry] = []
    @State private var directoryLoading = false
    @State private var directoryFailed = false
    @State private var pendingDirectorySource: BBRemoteSourceDirectory.Entry?
    @State private var addingDirectorySource = false
    @State private var sourcePendingRemoval: AltStoreSourcesViewModel.SourceItem?
    @FocusState private var isManualFieldFocused: Bool
    
    var body: some View {
        NavigationView {
            List {
                Section {
                    if viewModel.sources.isEmpty {
                        Text("lc.sources.empty".loc)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.sources, id: \.id) { item in
                            HStack(alignment: .top, spacing: 12) {
                                SourceIconView(url: resolvedIconURL(for: item))
                                    .frame(width: 36, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.displayName)
                                        .bold()
                                    Text(item.url.absoluteString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    sourcePendingRemoval = item
                                } label: {
                                    Label("lc.sources.removeSource".loc, systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Text("lc.sources.manage.current".loc)
                }
                directorySection
                if !viewModel.sources.isEmpty {
                    Section {
                        Button {
                            UIPasteboard.general.string = viewModel.sources
                                .map { $0.url.absoluteString }
                                .joined(separator: "\n")
                        } label: {
                            Label("Copiar lista de fuentes", systemImage: "doc.on.doc")
                        }
                    } footer: {
                        Text("Puedes guardar o compartir los enlaces; no se exportan datos privados ni archivos IPA.")
                    }
                }
                
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Pega una fuente AltStore (.json) o el enlace a un elemento de Internet Archive que contenga archivos .ipa.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        TextField("https://archive.org/details/identificador", text: $manualSourceValue)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .focused($isManualFieldFocused)
                        
                        Button {
                            attemptManualAdd()
                        } label: {
                            if isAddingManual {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("lc.sources.addSource".loc)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(manualSourceValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAddingManual || addingDirectorySource)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Mis fuentes · Importación manual")
                } footer: {
                    Text("Se guarda solo en este dispositivo. Los archivos se descargan desde el servidor original cuando eliges instalar. Verifica el origen y los permisos de distribución.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Mis fuentes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("lc.common.close".loc) {
                        isPresented = false
                    }
                }
            }
        }
        .confirmationDialog(
            "lc.sources.removeConfirmation.title".loc,
            isPresented: Binding<Bool>(
                get: { sourcePendingRemoval != nil },
                set: { if !$0 { sourcePendingRemoval = nil } }
            ),
            presenting: sourcePendingRemoval
        ) { item in
            Button("lc.common.remove".loc, role: .destructive) {
                viewModel.removeSource(item)
                sourcePendingRemoval = nil
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                sourcePendingRemoval = nil
            }
        } message: { item in
            Text("lc.sources.removeConfirmation.message %@".localizeWithFormat(item.displayName))
        }
        .alert(communityText("¿Añadir fuente externa?", "Add external source?",
                             portuguese: "Adicionar fonte externa?"),
               isPresented: Binding(get: { pendingDirectorySource != nil },
                                    set: { if !$0 { pendingDirectorySource = nil } }),
               presenting: pendingDirectorySource) { entry in
            Button(communityText("Añadir", "Add", portuguese: "Adicionar")) {
                guard !alreadyAdded(entry), !addingDirectorySource, !isAddingManual else { return }
                addingDirectorySource = true
                pendingDirectorySource = nil
                Task {
                    _ = await onAdd(entry.url.absoluteString)
                    addingDirectorySource = false
                }
            }
            Button("lc.common.cancel".loc, role: .cancel) {}
        } message: { entry in
            Text(entry.name + "\n" + entry.url.absoluteString + "\n\n" +
                 communityText("Fuente externa sin verificar. BloomBox no audita ni aloja los archivos. Solo añade fuentes de confianza; las apps pueden no ser compatibles o poner tus datos en riesgo.",
                               "Unverified external source. BloomBox does not audit or host the files. Only add sources you trust; apps may be incompatible or put your data at risk.",
                               portuguese: "Fonte externa não verificada. O BloomBox não audita nem hospeda os arquivos. Adicione apenas fontes de confiança; os apps podem ser incompatíveis ou colocar seus dados em risco."))
        }
        .task { await refreshDirectory() }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var directorySection: some View {
        Section {
            if directoryLoading {
                ProgressView(communityText("Cargando fuentes…", "Loading sources…",
                                           portuguese: "Carregando fontes…"))
            } else if directoryFailed {
                Text(communityText("No se pudo consultar el catálogo remoto.", "Could not load the remote directory.",
                                   portuguese: "Não foi possível carregar o catálogo remoto."))
                    .foregroundStyle(.secondary)
            } else if availableSources.isEmpty {
                Text(communityText("No hay fuentes disponibles.", "No available sources.",
                                   portuguese: "Nenhuma fonte disponível."))
                    .foregroundStyle(.secondary)
            }
            ForEach(availableSources) { entry in
                Button {
                    pendingDirectorySource = entry
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.name).font(.headline).foregroundStyle(.primary)
                            Text(entry.url.host ?? "").font(.caption).foregroundStyle(.secondary)
                            Label(communityText("Sin verificar", "Unverified", portuguese: "Não verificada"),
                                  systemImage: "exclamationmark.shield")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if alreadyAdded(entry) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                .accessibilityLabel(communityText("Añadida", "Added", portuguese: "Adicionada"))
                        } else {
                            Image(systemName: "plus.circle.fill").font(.title2)
                                .accessibilityLabel(communityText("Añadir", "Add", portuguese: "Adicionar"))
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .disabled(alreadyAdded(entry) || addingDirectorySource || isAddingManual)
                .accessibilityIdentifier("sources.directory." + entry.id)
            }
            Button {
                Task { await refreshDirectory() }
            } label: {
                Label(communityText("Actualizar lista", "Refresh list", portuguese: "Atualizar lista"),
                      systemImage: "arrow.clockwise")
            }
            .disabled(directoryLoading)
        } header: {
            Text(communityText("Fuentes disponibles", "Available sources", portuguese: "Fontes disponíveis"))
        } footer: {
            Text(communityText("Añade únicamente las fuentes que elijas. No se activa ninguna automáticamente.",
                               "Only add the sources you choose. None are activated automatically.",
                               portuguese: "Adicione apenas as fontes que escolher. Nenhuma é ativada automaticamente."))
        }
    }

    private func alreadyAdded(_ entry: BBRemoteSourceDirectory.Entry) -> Bool {
        viewModel.sources.contains { item in
            BBRemoteSourceDirectory.canonicalURL(item.url.absoluteString) == entry.url
        }
    }

    @MainActor private func refreshDirectory() async {
        guard !directoryLoading else { return }
        directoryLoading = true
        directoryFailed = false
        defer { directoryLoading = false }
        do {
            let entries = try await BBRemoteSourceDirectory.load()
            guard !Task.isCancelled else { return }
            availableSources = entries
        } catch {
            guard !Task.isCancelled else { return }
            availableSources = []
            directoryFailed = true
        }
    }
    
    private func resolvedIconURL(for item: AltStoreSourcesViewModel.SourceItem) -> URL? {
        if let icon = item.primaryIconURL {
            return icon
        }
        if let existing = viewModel.sources.first(where: { $0.url == item.url }) {
            if let icon = existing.primaryIconURL {
                return icon
            }
        }
        return nil
    }
    
    private func attemptManualAdd() {
        let trimmed = manualSourceValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAddingManual, !addingDirectorySource else { return }
        isAddingManual = true
        Task {
            let success = await onAdd(trimmed)
            if success {
                manualSourceValue = ""
                isManualFieldFocused = false
            }
            isAddingManual = false
        }
    }
}

private struct AltStoreSourceSectionView: View {
    let item: AltStoreSourcesViewModel.SourceItem
    let filteredApps: [AltStoreSourceApp]
    let isFiltering: Bool
    let isExpanded: Bool
    let onRefresh: () -> Void
    let onInstall: (AltStoreSourceApp) -> Void
    let onRemove: () -> Void
    let toggleExpanded: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Button(action: toggleExpanded) {
                    HStack(spacing: 10) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .foregroundStyle(.secondary)
                        SourceIconView(url: item.primaryIconURL)
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(item.source?.name ?? item.displayName)
                            .font(.system(.title2).bold())
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if item.isLoading {
                    ProgressView()
                } else {
                    Menu {
                        Button("lc.sources.refresh".loc, systemImage: "arrow.clockwise", action: onRefresh)
                        Button("lc.sources.removeSource".loc, systemImage: "trash", role: .destructive, action: onRemove)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .imageScale(.large)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            if let subtitle = item.source?.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if item.source == nil, let host = item.url.host {
                Text(host)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            
            if let error = item.error {
                VStack(alignment: .leading, spacing: 6) {
                    Text("lc.sources.section.error".loc)
                        .font(.subheadline)
                        .bold()
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("lc.sources.refresh".loc, action: onRefresh)
                        .font(.footnote)
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Color(uiColor: UIColor.secondarySystemBackground))
                )
            } else if let source = item.source, isExpanded || isFiltering {
                VStack(spacing: 12) {
                    ForEach(filteredApps[0..<min(50, filteredApps.count)]) { app in
                        LCSourceAppBanner(app: app, source: source, installAction: onInstall)
                    }
                    if filteredApps.isEmpty {
                        if source.apps.isEmpty || isFiltering {
                            Text("lc.sources.section.noApps".loc)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if filteredApps.count > 50 {
                        Text("lc.sources.section.tooManyApps".loc)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else if item.isLoading {
                ProgressView("lc.sources.loading".loc)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct LCSourceAppBanner: View {
    let app: AltStoreSourceApp
    let source: AltStoreSource
    let installAction: (AltStoreSourceApp) -> Void
    
    @AppStorage("dynamicColors") private var dynamicColors = true
    @Environment(\.colorScheme) var colorScheme
    
    private var primaryColor: Color {
        guard dynamicColors else { return Color("FontColor") }
        return app.tintColor ?? source.tintColor ?? Color("FontColor")
    }
    
    private var textColor: Color {
        _ = colorScheme == .dark // trigger refresh
        let color = dynamicColors ? primaryColor : Color("FontColor")
        return color.readableTextColor()
    }
    
    private var backgroundColor: Color {
        dynamicColors ? primaryColor.opacity(0.5) : Color("AppBannerBG")
    }
    
    private var metadataText: String {
        if source.identifier?.hasPrefix("archive:") == true {
            return "Archivo IPA · \(app.subtitle ?? "Tamaño desconocido")"
        }
        guard let latest = app.latestVersion else {
            return app.bundleIdentifier
        }
        if let build = latest.buildVersion, !build.isEmpty {
            return "\(latest.version) (\(build)) • \(app.bundleIdentifier)"
        }
        return "\(latest.version) • \(app.bundleIdentifier)"
    }
    
    private var subtitleText: String {
        if let subtitle = app.subtitle, !subtitle.isEmpty {
            return subtitle
        }
        if let developer = app.developerName, !developer.isEmpty {
            return developer
        }
        return ""
    }
    
    var body: some View {
        HStack {
            HStack(alignment: .center, spacing: 12) {
                SourceIconView(url: app.iconURL)
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.system(size: 16)).bold()
                        if app.isBeta {
                            Text("lc.sources.badge.beta".loc.uppercased())
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.orange))
                        }
                    }
                    Text(metadataText)
                        .font(.system(size: 12))
                        .foregroundColor(textColor)
                        .lineLimit(1)
                    if !subtitleText.isEmpty {
                        Text(subtitleText)
                            .font(.system(size: 11))
                            .foregroundColor(textColor)
                            .lineLimit(1)
                    }
                }
            }
            .allowsHitTesting(false)
            Spacer()
            Button {
                installAction(app)
            } label: {
                Text("lc.common.install".loc)
                    .bold()
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .frame(height: 32)
                    .minimumScaleFactor(0.1)
            }
            .buttonStyle(BasicButtonStyle())
            .padding()
            .frame(idealWidth: 70)
            .frame(height: 32)
            .fixedSize()
            .background(
                Capsule().fill(dynamicColors ? primaryColor : Color("FontColor"))
            )
            .clipShape(Capsule())
        }
        .padding()
        .frame(height: 88)
        .background {
            RoundedRectangle(cornerSize: CGSize(width: 22, height: 22))
                .fill(backgroundColor)
        }
    }
}

private struct SourceIconView: View {
    let url: URL?
    
    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    placeholder
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    placeholder
                @unknown default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }
    
    private var placeholder: some View {
        Image("DefaultIcon")
            .resizable()
            .scaledToFill()
    }
}

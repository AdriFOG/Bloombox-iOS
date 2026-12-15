import SwiftUI
import CryptoKit
import UIKit
import UniformTypeIdentifiers

func communityText(_ spanish: String, _ english: String) -> String {
    BloomBoxL10n.isEnglish ? english : spanish
}

struct BBCommunityRoundControl: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    let inverse: Bool
    let action: () -> Void

    var body: some View {
        let foreground: Color = inverse && scheme == .dark ? .black : .white
        let background: Color = inverse && scheme == .dark ? .white : .black.opacity(inverse ? 1 : 0.78)
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: 46, height: 46)
                .background(background, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "xmark" ? communityText("Cerrar", "Close") : communityText("Volver", "Back"))
    }
}

/// Removes only the downloaded catalog metadata and its visibility preferences.
@MainActor enum BBCommunityRemoval {
    static func remove(_ id: UUID) async throws {
        try await BBCommunityCache.shared.remove(id)
        let defaults = UserDefaults.standard
        let paused = defaults.data(forKey: BBStoreVisibility.pausedKey) ?? Data()
        let overrides = defaults.data(forKey: BBStoreVisibility.homeOverridesKey) ?? Data()
        defaults.set(BBStoreVisibility.setting(id, enabled: true, in: paused), forKey: BBStoreVisibility.pausedKey)
        defaults.set(BBStoreVisibility.settingHome(id, enabled: nil, in: overrides), forKey: BBStoreVisibility.homeOverridesKey)
        NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
    }

    static let warning = communityText(
        "Se quitará el catálogo de este dispositivo. No se borrarán apps instaladas, ROMs descargadas ni borradores.",
        "This removes the catalog from this device. Installed apps, downloaded ROMs, and drafts will not be deleted.")
}

struct BBCommunityView: View {
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
    @State private var items: [BBSubscription] = []
    @State private var recommendedStores: [BBVerifiedDirectory.Store] = []
    @State private var address = ""
    @State private var files = false
    @State private var request: URL?
    @State private var previous: BBSubscription?
    @State private var draft: BBSubscription?
    @State private var message: String?
    @State private var busy = false
    @State private var job: Task<Void, Never>?
    @State private var removing: BBSubscription?
    private let cache = BBCommunityCache.shared

    var body: some View {
        NavigationView {
            List {
                HStack {
                    Text(communityText("Tiendas", "Stores"))
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    BBCommunityRoundControl(symbol: "xmark", inverse: true) { dismiss() }
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                Section {
                    addStoreCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .disabled(busy || draft != nil)
                } footer: {
                    Label(communityText("Fuentes independientes sin verificar. Solo fichas y páginas originales. Hasta 100 fichas y 256 KiB por catálogo.",
                                        "Independent, unverified sources. Listings and original pages only. Up to 100 listings and 256 KiB per catalog."),
                          systemImage: "exclamationmark.triangle")
                        .textCase(nil)
                }
                BBVerifiedDirectorySection(stores: recommendedStores)
                if busy {
                    HStack {
                        ProgressView()
                        Button(communityText("Cancelar", "Cancel")) { job?.cancel() }
                    }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if let draft {
                    Section {
                        info(draft)
                        Text(domains(draft)).font(.caption).textSelection(.enabled)
                        Button(communityText("Guardar en este dispositivo", "Save on this device")) {
                            run {
                                try await cache.save(draft)
                                items = await cache.list()
                                NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
                                self.draft = nil
                                address = ""
                            }
                        }
                        Button(communityText("Cancelar", "Cancel"), role: .cancel) { self.draft = nil }
                    } header: {
                        Text(communityText("Confirmar tienda y dominios", "Confirm store and domains"))
                    }.disabled(busy)
                }
                Section {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            if BBStoreVisibility.onHome(item, overrides: BBStoreVisibility.overrides(homeOverrides),
                                                       legacyPaused: BBStoreVisibility.paused(pausedStores)) {
                                NavigationLink { BBCommunityDetail(item: item) } label: { info(item) }
                            } else {
                                info(item)
                                Text(communityText("Apagada · Mis catálogos", "Off · My catalogs"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Button(role: .destructive) { removing = item } label: {
                                Label(communityText("Quitar tienda", "Remove store"), systemImage: "trash")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minHeight: 44, alignment: .leading)
                            }
                            .buttonStyle(.borderless)
                            .tint(.red)
                            .accessibilityHint(item.catalog.name)
                            .accessibilityIdentifier("store.community.remove." + item.id.uuidString)
                        }
                        .listRowBackground(panel)
                        .swipeActions {
                            if let source = item.source {
                                Button { previous = item; request = source } label: {
                                    Label(communityText("Actualizar", "Refresh"), systemImage: "arrow.clockwise")
                                }.tint(.blue)
                            }
                        }
                    }
                } header: {
                    Text(communityText("Mis tiendas", "My stores")).font(.title2.bold()).textCase(nil)
                } footer: {
                    Text(communityText("Desliza una tienda con enlace para actualizarla. Las copias locales se pueden leer sin conexión.",
                                       "Swipe a linked store to refresh it. Local copies are available offline."))
                }.disabled(busy || draft != nil)
            }
            .modifier(BBCommunityListBackdrop())
            .background {
                if reducedTransparency { Color(uiColor: .systemGroupedBackground) }
                else { Rectangle().fill(.ultraThinMaterial).ignoresSafeArea() }
            }
            .navigationBarHidden(true)
            .fileImporter(isPresented: $files, allowedContentTypes: [.json]) { result in
                guard case .success(let file) = result else { return }
                run {
                    let candidate = try await Task.detached(priority: .utility) {
                        let access = file.startAccessingSecurityScopedResource()
                        defer { if access { file.stopAccessingSecurityScopedResource() } }
                        return try BBSubscription(source: nil, data: BBCommunityCatalog.read(file))
                    }.value
                    try Task.checkCancellation()
                    draft = candidate
                }
            }
            .confirmationDialog(communityText("¿Consultar este catálogo externo?", "Fetch this external catalog?"),
                isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
                titleVisibility: .visible, presenting: request) { url in
                Button(communityText("Consultar JSON", "Fetch JSON")) {
                    run { draft = try await cache.fetch(url, previous: previous) }
                }
                Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
            } message: { url in Text(url.absoluteString) }
            .alert(communityText("¿Quitar tienda?", "Remove store?"),
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing) { item in
                Button(communityText("Quitar", "Remove"), role: .destructive) {
                    run {
                        try await BBCommunityRemoval.remove(item.id)
                        items = await cache.list()
                    }
                }
                Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
            } message: { item in Text(item.catalog.name + "\n\n" + BBCommunityRemoval.warning) }
        }
        .navigationViewStyle(.stack)
        .modifier(BBCommunitySheetBackground(opaque: reducedTransparency))
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedDirectoryUpdated)) { _ in
            Task { @MainActor in recommendedStores = await BBVerifiedDirectory.shared.cached() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
            Task { @MainActor in items = await cache.list() }
        }
        .task {
            guard externalAccepted else { dismiss(); return }
            items = await cache.list()
            recommendedStores = await BBVerifiedDirectory.shared.cached()
            guard !Task.isCancelled, externalAccepted else { return }
            recommendedStores = await BBVerifiedDirectory.shared.refresh()
        }
        .onChange(of: externalAccepted) { accepted in
            if !accepted { job?.cancel(); dismiss() }
        }
        .onDisappear { job?.cancel() }
    }

    private var addStoreCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(communityText("Añadir tienda", "Add store")).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            TextField(communityText("Enlace de tu catálogo JSON", "Link to your JSON catalog"), text: $address)
                .accessibilityLabel(communityText("URL HTTPS del JSON", "HTTPS catalog URL"))
                .autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL)
                .padding(.horizontal, 14).frame(minHeight: 45)
                .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.2)))
            Button {
                previous = nil
                do { request = try BBCommunityCatalog.link(address, feed: true) }
                catch {
                    message = communityText("Usa una URL HTTPS pública que termine en .json, sin parámetros.",
                                            "Use a public HTTPS URL ending in .json without query parameters.")
                }
            } label: {
                Text(communityText("Revisar origen", "Review source")).font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    .background(scheme == .dark ? Color.white : Color.black, in: Capsule())
            }.buttonStyle(.plain).disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button { files = true } label: {
                Text(communityText("Importar desde Archivos", "Import from Files")).font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.secondary.opacity(0.16), in: Capsule())
            }.buttonStyle(.plain)
        }.padding(16)
         .background { panel }
         .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.secondary.opacity(0.15)))
    }

    @MainActor private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        job = Task { @MainActor in
            defer { job = nil; busy = false }
            do { try await action() }
            catch {
                guard !Task.isCancelled else { return }
                if case BBPublicFetch.Failure.busy = error {
                    message = communityText("Espera un minuto antes de volver a consultar.", "Wait a minute before refreshing.")
                } else {
                    message = communityText("No se pudo importar o actualizar. Revisa la red, el formato y los límites. Se conserva la última copia válida.",
                                            "Import or refresh failed. Check connectivity, format and limits. The last valid copy is retained.")
                }
            }
        }
    }

    private func domains(_ draft: BBSubscription) -> String {
        Set(draft.catalog.apps.compactMap { $0.page.host }).sorted().joined(separator: " · ")
    }

    @ViewBuilder private var panel: some View {
        if reducedTransparency {
            RoundedRectangle(cornerRadius: 20).fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 20).fill(.thinMaterial)
        }
    }

    private func info(_ item: BBSubscription) -> some View {
        HStack(spacing: 14) {
            BBCommunityStoreIcon(design: item.catalog.design, size: 58)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.catalog.name).font(.title3.bold())
                let entryType = item.catalog.isROMStore ? "ROMs" : "apps"
                Text(item.catalog.author + " · \(item.catalog.apps.count) " + entryType)
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    Text(item.source?.host ?? communityText("Local", "Local")).lineLimit(1)
                    Text("·")
                    Text(item.saved, style: .date)
                }.font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 6)
    }
}

private struct BBCommunityListBackdrop: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}

private struct BBCommunitySheetBackground: ViewModifier {
    let opaque: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *), !opaque {
            content.presentationBackground(.ultraThinMaterial)
        } else {
            content
        }
    }
}

private struct BBCommunityAppIcon: View {
    let app: BBStoreDraft.App?
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        let bytes = app?.iconJPEG
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: app?.icon.rawValue ?? "cube.fill")
                    .font(.system(size: size * 0.45, weight: .semibold))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
        .task(id: bytes) {
            image = nil
            guard let bytes else { return }
            let loaded = await BBStoreImages.shared.communityIcon(bytes)
            if !Task.isCancelled { image = loaded }
        }
    }
}

struct BBCommunityListingLabel: View {
    let row: BBCommunityListing
    var sourceOverride: String? = nil

    var body: some View {
        BBRecommendationLabel(title: row.entry.name, source: sourceOverride ?? row.sourceLine,
                              summary: row.summary ?? communityText("Sin descripción", "No description"),
                              icon: BBCommunityAppIcon(app: row.designApp, size: 62))
            .accessibilityHint(communityText("Ver ficha de una tienda externa sin revisar.",
                                             "View app details from an unreviewed external store."))
    }
}

// Shared by Minimal and the storefront. This sheet represents one app only.
struct BBCommunityListingSheet: View {
    let row: BBCommunityListing
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @Environment(\.bbMiniImport) private var miniImporter
    @State private var miniRequest: BBMiniDownloadRequest?
    @State private var confirm = false
    @State private var pending: URL?
    @State private var failed = false

    private var palette: BBStorePalette { BBStorePalette(dark: scheme == .dark) }
    private var warning: String {
        communityText("Tienda externa sin revisar. BloomBox no ha revisado esta app.",
                      "Unreviewed external store. BloomBox has not reviewed this app.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Spacer()
                    BBCommunityRoundControl(symbol: "xmark", inverse: false) { dismiss() }
                }
                HStack(spacing: 14) {
                    BBCommunityAppIcon(app: row.designApp, size: 75)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: row.entry.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(verbatim: row.sourceLine).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    BBStoreDetailMetric(value: row.entry.version, label: communityText("Versión", "Version"),
                                        palette: palette)
                    BBStoreDetailMetric(value: row.store.catalog.name, label: communityText("Origen", "Source"),
                                        palette: palette)
                    BBStoreDetailMetric(value: communityText("Sin revisar", "Unreviewed"),
                                        label: communityText("Estado", "Status"), palette: palette)
                }
                Label(warning, systemImage: "exclamationmark.triangle").font(.footnote)
                downloadAction
                Text(communityText("Acerca de esta app", "About this app")).font(.headline)
                Text(verbatim: row.summary ?? communityText("Sin descripción", "No description"))
                    .font(.subheadline).lineSpacing(4).foregroundStyle(.secondary)
            }.padding(22)
        }
        .foregroundColor(palette.ink)
        .background(palette.background.ignoresSafeArea())
        .accessibilityIdentifier("store.community.app." + row.id)
        .bbMiniDownload($miniRequest) { dismiss() }
        .task(id: pending) {
            guard let page = pending else { return }
            defer { pending = nil }
            let valid = await Task.detached(priority: .utility) {
                (try? BBPublicFetch.address(page.host ?? "")) != nil
            }.value
            guard !Task.isCancelled else { return }
            guard valid, page == row.downloadPage else { failed = true; return }
            if miniImporter != nil, BBPublicFetch.valid(page) { miniRequest = .init(page: page) }
            else { openURL(page) { accepted in failed = !accepted } }
        }
    }

    @ViewBuilder private var downloadAction: some View {
        if let page = row.downloadPage, let host = page.host {
            Button {
                failed = false
                confirm = true
            } label: {
                VStack(spacing: 3) {
                    Label(communityText("Ver descarga", "View download"), systemImage: "arrow.up.right")
                        .font(.subheadline.bold())
                    Text(verbatim: host).font(.caption).lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundColor(palette.background)
                .background(palette.ink, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(pending != nil)
            .accessibilityIdentifier("store.community.app.download")
            .confirmationDialog(communityText("¿Abrir en el navegador?", "Open in browser?"),
                                isPresented: $confirm, titleVisibility: .visible) {
                Button(communityText("Abrir página original", "Open original page")) { pending = page }
                Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
            } message: {
                Text(verbatim: page.absoluteString + "\n" + warning + " " +
                    communityText("El navegador controla las redirecciones. Revisa el destino final.",
                                  "The browser controls redirects. Check the final destination."))
            }
            if failed {
                Text(communityText("No se pudo abrir la página.", "Could not open this page.")).font(.footnote)
            }
        } else {
            Text(communityText("Enlace de descarga no disponible.", "Download link unavailable."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct BBROMSearchResult: Identifiable {
    let item: BBSubscription
    let entry: BBCommunityCatalog.Entry
    let console: BBStoreDraft.Category
    let radar: BBVerifiedDirectory.Store?

    var id: String { (radar.map { "radar:" + String($0.id) } ?? item.id.uuidString) + ":" + entry.id }

    static func matching(_ query: String, manual: [BBSubscription],
                         recommended: [(store: BBVerifiedDirectory.Store, item: BBSubscription)]) -> [Self] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        let subscribedURLs = Set(manual.compactMap(\.source))
        var matches: [Self] = []
        func append(_ item: BBSubscription, radar: BBVerifiedDirectory.Store?) {
            guard item.catalog.isROMStore, let design = item.catalog.design else { return }
            for (entry, app) in zip(item.catalog.apps, design.apps) {
                guard let console = design.categories.first(where: { $0.id == app.category }) else { continue }
                let suffix = app.romURL.flatMap { BBRomFile.link($0, console: console) }?.pathExtension ?? ""
                let fields = [entry.name, entry.description, console.name, console.id,
                              suffix, item.catalog.name, item.catalog.author]
                if terms.allSatisfy({ term in
                    fields.contains { $0.range(of: String(term), options: [.caseInsensitive, .diacriticInsensitive]) != nil }
                }) {
                    matches.append(Self(item: item, entry: entry, console: console, radar: radar))
                }
            }
        }
        for item in manual { append(item, radar: nil) }
        for (store, item) in recommended where item.source.map({ !subscribedURLs.contains($0) }) ?? true {
            append(item, radar: store)
        }
        return matches
    }
}

struct BBCommunityDetail: View {
    let item: BBSubscription
    var focusedEntryID: String? = nil
    var closeSheet: (() -> Void)? = nil
    var radarStore: BBVerifiedDirectory.Store? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var closeSymbol: String { closeSheet == nil ? "chevron.left" : "xmark" }

    private func close() {
        if let closeSheet { closeSheet() } else { dismiss() }
    }

    private var entries: [BBCommunityCatalog.Entry] {
        guard let focusedEntryID, let highlighted = item.catalog.apps.first(where: { $0.id == focusedEntryID }) else {
            return item.catalog.apps
        }
        return [highlighted] + item.catalog.apps.filter { $0.id != focusedEntryID }
    }
    @Environment(\.openURL) private var openURL
    @State private var target: URL?
    @State private var failed = false
    @State private var checking = false
    @State private var console: String?
    @State private var setInitialConsole = false
    @State private var radarSaved = false
    @State private var confirmRadarSave = false
    @State private var savingRadar = false
    @State private var radarSaveFailed = false
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }

    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let design = item.catalog.design {
                    BBCommunityBanner(design: design, large: true, close: close, closeSymbol: closeSymbol)
                    if let links = design.creatorLinks, !links.isEmpty { creatorButtons(links) }
                } else {
                    BBCommunityRoundControl(symbol: closeSymbol, inverse: false, action: close)
                    HStack {
                        BBCommunityStoreIcon(design: nil, size: 66)
                        VStack(alignment: .leading) {
                            Text(item.catalog.name).font(.title.bold())
                            Text(item.catalog.author).foregroundStyle(.secondary)
                            Text(communityText("Tienda externa sin verificar", "Unverified external store"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let radarStore {
                    radarSaveAction
                    Button { target = radarStore.repoURL } label: {
                        Label(communityText("Ver en GitHub", "View on GitHub"), systemImage: "arrow.up.right")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                HStack(alignment: .top, spacing: 8) {
                    metric(item.catalog.isROMStore ? "ROMs" : "Apps") { Text("\(entries.count)") }
                    metric(communityText("Actualizada", "Updated")) { Text(item.saved, style: .date) }
                    metric(communityText("Origen", "Source")) {
                        Text(item.source?.host ?? communityText("Local", "Local")).lineLimit(1)
                    }
                }.padding(14).background { glass }
                if failed { Text(communityText("No se pudo abrir la página.", "Could not open this page.")) }
                if item.catalog.isROMStore, let design = item.catalog.design {
                    romListings(design.categories)
                } else {
                    Text("Apps").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ForEach(entries) { entry in appCard(entry) }
                }
            }.padding(16)
        }
        .background((scheme == .dark ? Color(white: 0.055) : Color(uiColor: .systemGroupedBackground)).ignoresSafeArea())
        .navigationBarHidden(true)
        .onAppear {
            guard !setInitialConsole else { return }
            setInitialConsole = true
            if let focusedEntryID, item.catalog.isROMStore {
                console = item.catalog.design?.apps.first(where: { $0.id == focusedEntryID })?.category
            }
        }
        .task(id: radarStore?.catalogKey) {
            guard let radarStore, externalAccepted else { return }
            radarSaved = await BBCommunityCache.shared.list().contains { $0.source == radarStore.catalogURL }
        }
        .task(id: savingRadar) {
            guard savingRadar, let radarStore else { return }
            await addRadarStore(radarStore)
        }
        .onChange(of: externalAccepted) { accepted in
            if !accepted { target = nil; confirmRadarSave = false; savingRadar = false; close() }
        }
        .confirmationDialog(communityText("¿Añadir esta tienda?", "Add this store?"),
                            isPresented: $confirmRadarSave, titleVisibility: .visible) {
            Button(communityText("Guardar catálogo", "Save catalog")) { savingRadar = true }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text("\(item.catalog.name) · \(radarStore?.repository ?? "")\n" +
                 communityText("Se guardará el catálogo en Mis tiendas. No se instala nada ni se activa en Inicio.",
                               "This saves the catalog to My Stores. Nothing is installed or enabled on Home."))
        }
        .confirmationDialog(communityText("¿Abrir en el navegador?", "Open in browser?"),
            isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
            titleVisibility: .visible, presenting: target) { url in
            Button(communityText("Abrir página original", "Open original page")) {
                guard externalAccepted else { return }
                checking = true
                failed = false
                Task { @MainActor in
                    defer { checking = false }
                    let valid = await Task.detached(priority: .utility) {
                        (try? BBPublicFetch.address(url.host ?? "")) != nil
                    }.value
                    guard externalAccepted, valid else { failed = true; return }
                    openURL(url) { accepted in failed = !accepted }
                }
            }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: { url in
            Text(url.absoluteString + "\n" + communityText("El navegador controla las redirecciones. Revisa el destino final.",
                                                         "The browser controls redirects. Check the final destination."))
        }
    }

    private var radarSaveAction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { confirmRadarSave = true } label: {
                if savingRadar {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 28)
                } else {
                    Label(radarSaved ? communityText("Añadida a Mis tiendas", "Added to My Stores") :
                                      communityText("Añadir a Mis tiendas", "Add to My Stores"),
                          systemImage: radarSaved ? "checkmark.circle" : "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(savingRadar || radarSaved || !externalAccepted)
            .accessibilityIdentifier("store.radar.save")
            if radarSaveFailed {
                Text(communityText("No se guardó la tienda. Revisa tu conexión o vuelve a abrir el catálogo si cambió.",
                                   "The store was not saved. Check your connection or reopen the catalog if it changed."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @MainActor private func addRadarStore(_ store: BBVerifiedDirectory.Store) async {
        defer { if !Task.isCancelled { savingRadar = false } }
        guard externalAccepted else { return }
        radarSaveFailed = false
        do {
            _ = await BBVerifiedDirectory.shared.refresh()
            let current = try await BBVerifiedDirectory.shared.catalog(store, preview: false)
            try Task.checkCancellation()
            guard externalAccepted, current.data == item.data else { throw BBPublicFetch.Failure.origin }
            try await BBCommunityCache.shared.addReviewedRadar(current, store: store)
            radarSaved = true
            NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
        } catch {
            if !Task.isCancelled && externalAccepted { radarSaveFailed = true }
        }
    }

    @ViewBuilder private func romListings(_ categories: [BBStoreDraft.Category]) -> some View {
        let available = categories.filter { !item.catalog.entries(in: $0).isEmpty }
        Picker(communityText("Consola", "Console"), selection: $console) {
            Text(communityText("Todas las consolas", "All consoles")).tag(nil as String?)
            ForEach(available) { category in Text(category.name).tag(Optional(category.id)) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("store.community.rom.console")
        ForEach(available.filter { console == nil || $0.id == console }) { group in
            Text(group.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(romEntries(in: group)) { entry in appCard(entry) }
        }
    }

    private func romEntries(in group: BBStoreDraft.Category) -> [BBCommunityCatalog.Entry] {
        let ids = Set(item.catalog.entries(in: group).map(\.id))
        return entries.filter { ids.contains($0.id) }
    }

    @ViewBuilder private var glass: some View {
        if reducedTransparency {
            RoundedRectangle(cornerRadius: 22).fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 22).fill(scheme == .dark ? Color.white.opacity(0.065) : Color.white.opacity(0.75))
        }
    }

    private func metric<Content: View>(_ title: String, @ViewBuilder value: () -> Content) -> some View {
        VStack(spacing: 4) {
            value().font(.headline.bold()).lineLimit(1).minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func creatorButtons(_ links: [BBStoreDraft.CreatorLink]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
            ForEach(links) { link in
                if let url = try? link.checkedURL() {
                    Button { target = url } label: {
                        Label(link.label, systemImage: link.kind.symbol)
                            .font(.subheadline.bold()).lineLimit(2)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), in: Capsule())
                    }.buttonStyle(.plain).disabled(checking)
                      .accessibilityHint(url.host ?? "")
                      .accessibilityIdentifier("store.community.link." + link.kind.rawValue)
                }
            }
        }
    }

    private func appCard(_ entry: BBCommunityCatalog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let design = item.catalog.design, let app = design.apps.first(where: { $0.id == entry.id }) {
                BBCommunityCard(app: app, design: design, prominent: true)
                if design.isROMStore, let address = app.romURL,
                   let group = design.categories.first(where: { $0.id == app.category }),
                   let url = BBRomFile.link(address, console: group) {
                    BBRomDownloadButton(subscription: item, radarStore: radarStore ?? item.radarOrigin, url: url, console: group)
                }
            } else {
                Text(entry.name + " · " + entry.version).font(.headline)
                Text(entry.description).font(.subheadline)
            }
            Button { target = entry.page } label: {
                VStack(spacing: 3) {
                    Text(communityText("Abrir página original", "Open original page")).font(.subheadline.bold())
                    if let host = entry.page.host { Text(host).font(.caption).lineLimit(1) }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                .background(scheme == .dark ? Color.white : Color.black, in: Capsule())
            }.buttonStyle(.plain).disabled(checking)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background { glass }
    }

}

// The only trust anchor is shipped with BloomBox. Leave unset until the
// operator has generated a key on their device; no fetch or display in that state.
private struct BBRomDownloadButton: View {
    let subscription: BBSubscription
    let radarStore: BBVerifiedDirectory.Store?
    let url: URL
    let console: BBStoreDraft.Category
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    @State private var confirmation = false
    @State private var transfer: Task<Void, Never>?
    @State private var token = UUID()
    @State private var completed: URL?
    @State private var failure: String?
    @State private var progress: Double?
    @State private var reveal = false

    private var allowed: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    private var path: String { "BloomBox → ROMs → " + BBRomFile.folder(console) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if transfer != nil {
                if let progress { ProgressView(value: progress) }
                else { ProgressView() }
                Button(communityText("Cancelar descarga", "Cancel download")) { transfer?.cancel() }
                    .buttonStyle(.bordered)
            } else {
                Button { confirmation = true } label: {
                    Label(communityText("Descargar en ROMs", "Download to ROMs"), systemImage: "arrow.down.to.line")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent)
                    .disabled(!allowed)
                    .accessibilityIdentifier("store.community.rom.download")
            }
            if let completed {
                Text(communityText("Guardado en", "Saved to") + " " + path + " · " + completed.lastPathComponent)
                    .font(.caption)
                Button(communityText("Ver carpeta ROMs", "Open ROMs folder")) { reveal = true }
                    .buttonStyle(.bordered)
            }
            if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
        }
        .confirmationDialog(communityText("Descargar archivo externo", "Download external file"), isPresented: $confirmation,
                            titleVisibility: .visible) {
            Button(communityText("Descargar", "Download"), action: start)
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(url.absoluteString + "\n" + path + "\n" +
                 communityText("BloomBox lo guarda como archivo. No lo verifica, instala ni abre.",
                               "BloomBox saves it as a file. It does not verify, install or open it."))
        }
        .sheet(isPresented: $reveal) { BloomBoxFilesView(roms: true) }
        .onDisappear { transfer?.cancel() }
        .onChange(of: allowed) { value in if !value { confirmation = false; transfer?.cancel() } }
    }

    @MainActor private func start() {
        guard allowed, transfer == nil else { return }
        let request = UUID()
        token = request
        completed = nil
        failure = nil
        progress = nil
        transfer = Task { @MainActor in
            defer { transfer = nil }
            do {
                if let radarStore {
                    // Radar previews are not saved subscriptions. Recheck the signed
                    // entry and require the exact catalog the user just confirmed.
                    let current = try await BBVerifiedDirectory.shared.catalog(radarStore, preview: false)
                    guard current.source == subscription.source, current.data == subscription.data else {
                        throw BBPublicFetch.Failure.origin
                    }
                } else {
                    let current = await BBCommunityCache.shared.list()
                    guard current.contains(where: { $0.id == subscription.id && $0.data == subscription.data }) else {
                        throw BBPublicFetch.Failure.origin
                    }
                }
                try Task.checkCancellation()
                guard allowed else { return }
                completed = try await BBPublicFetch.downloadROM(url, console: console) { received, total in
                    Task { @MainActor in
                        guard token == request, transfer != nil else { return }
                        if let total, total > 0 { progress = min(1, Double(received) / Double(total)) }
                    }
                }
            } catch is CancellationError {
                // An interrupted transfer does not publish a partial file.
            } catch BBPublicFetch.Failure.origin where radarStore != nil {
                if !Task.isCancelled {
                    failure = communityText("No se pudo confirmar el origen. Vuelve a abrir la tienda e inténtalo de nuevo.",
                                            "Could not confirm the source. Reopen the store and try again.")
                }
            } catch BBPublicFetch.Failure.space {
                failure = communityText("No hay espacio suficiente para guardar el archivo.", "Not enough space to save the file.")
            } catch {
                if !Task.isCancelled {
                    failure = communityText("No se guardó la ROM. Revisa el enlace directo o abre la página original.",
                                            "The ROM wasn’t saved. Check the direct link or open the original page.")
                }
            }
        }
    }
}

extension Notification.Name {
    static let bloomBoxVerifiedDirectoryUpdated = Self("BloomBox.VerifiedCommunityDirectoryUpdated")
    static let bloomBoxVerifiedArtworkUpdated = Self("BloomBox.VerifiedCommunityArtworkUpdated")
}

/// The main BloomBox window refreshes stores on foreground entry without
/// delaying launcher rendering or contacting sources before consent.
struct BBStoreStartupRefresh: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(BBExternalStoreConsent.key) private var consent = 0

    func body(content: Content) -> some View {
        let active = scenePhase == .active && BBExternalStoreConsent.accepted(consent)
        content.task(id: active) {
            guard active else { return }
            do { try await Task.sleep(nanoseconds: 650_000_000) }
            catch { return }
            await BBStoreForegroundUpdater.shared.refreshIfDue()
        }
    }
}

private actor BBStoreForegroundUpdater {
    static let shared = BBStoreForegroundUpdater()
    private var lastAttempt: Date?

    func refreshIfDue() async {
        guard !Task.isCancelled, accepted,
              lastAttempt.map({ Date().timeIntervalSince($0) >= 300 }) ?? true else { return }
        lastAttempt = .now
        async let linked: Void = refreshLinked()
        async let radar: Void = refreshRadar()
        _ = await (linked, radar)
    }

    private var accepted: Bool {
        BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
    }

    private func refreshLinked() async {
        let stores = await BBCommunityCache.shared.list()
        guard !Task.isCancelled, accepted else { return }
        let defaults = UserDefaults.standard
        let overrides = BBStoreVisibility.overrides(defaults.data(forKey: BBStoreVisibility.homeOverridesKey) ?? Data())
        let paused = BBStoreVisibility.paused(defaults.data(forKey: BBStoreVisibility.pausedKey) ?? Data())
        let ids = Set(stores.filter {
            BBStoreVisibility.onHome($0, overrides: overrides, legacyPaused: paused)
        }.map(\.id))
        guard !ids.isEmpty else { return }
        if await BBCommunityCache.shared.refreshLinked(ids: ids) {
            await MainActor.run {
                NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
            }
        }
    }

    private func refreshRadar() async {
        let stores = await BBVerifiedDirectory.shared.refresh()
        for store in stores.prefix(8) {
            guard !Task.isCancelled, accepted else { return }
            _ = try? await BBVerifiedDirectory.shared.catalog(store, preview: true)
        }
    }
}

actor BBVerifiedDirectory {
    static let shared = BBVerifiedDirectory()
    private static let pinnedKey = "BLZDNJVkB0PyMxiuMSkhG9ZAyOU+w7YC3V+5KWJq+HTVU/slmjaB0yKfozzyD3JWpi5E1uXAwhqDqHfvSbqfOKc="
    private static let endpoint = URL(string: "https://raw.githubusercontent.com/AdriFOG/Bloombox-Remote-Systems/main/catalog/community-stores.signed.json")!
    private static let limit = 512 * 1024

    struct Store: Codable, Identifiable, Sendable {
        let repoID: Int64
        let ownerID: Int64
        let repository: String
        let name: String
        let featured: Bool
        var id: Int64 { repoID }
        var catalogKey: String { String(repoID) + ":" + String(ownerID) + ":" + repository }
        var repoURL: URL { URL(string: "https://github.com/" + repository)! }
        var catalogURL: URL {
            URL(string: "https://api.github.com/repositories/\(repoID)/contents/bloombox-store.json")!
        }

        var valid: Bool {
            guard repoID > 0, ownerID > 0, (1...120).contains(name.utf8.count),
                  name == name.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format
                  }),
                  repository.utf8.count <= 140,
                  repository.range(of: #"\A[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?/[A-Za-z0-9_.-]{1,100}\z"#,
                                   options: .regularExpression) != nil
            else { return false }
            let repo = repository.split(separator: "/")[1]
            return repo != "." && repo != ".." && !repo.lowercased().hasSuffix(".git")
        }
    }

    private struct Envelope: Decodable {
        let payload: Data
        let signature: Data
    }

    private struct Directory: Decodable {
        let schemaVersion: Int
        let revision: Int64
        let stores: [Store]
        let blockedRepoIDs: [Int64]
        let blockedOwnerIDs: [Int64]

        func approved() throws -> [Store] {
            let repoBlocks = Set(blockedRepoIDs)
            let ownerBlocks = Set(blockedOwnerIDs)
            guard schemaVersion == 1, revision > 0, stores.count <= 1_000,
                  blockedRepoIDs.count <= 5_000, blockedOwnerIDs.count <= 5_000,
                  repoBlocks.count == blockedRepoIDs.count, ownerBlocks.count == blockedOwnerIDs.count,
                  repoBlocks.allSatisfy({ $0 > 0 }), ownerBlocks.allSatisfy({ $0 > 0 }),
                  stores.allSatisfy(\.valid), Set(stores.map(\.id)).count == stores.count,
                  Set(stores.map { $0.repository.lowercased() }).count == stores.count
            else { throw Invalid.directory }
            return stores.filter { !repoBlocks.contains($0.id) && !ownerBlocks.contains($0.ownerID) }
        }
    }

    private struct GitHubIdentity: Decodable {
        struct Owner: Decodable { let id: Int64 }
        let id: Int64
        let owner: Owner
        let full_name: String
        let `private`: Bool
    }

    private struct GitHubCatalogFile: Decodable {
        let path: String
        let type: String
        let size: Int
        let encoding: String
        let content: String
    }

    private struct LoadedCatalog {
        let ownerID: Int64
        let repository: String
        let item: BBSubscription
    }
    private var catalogCache: [Int64: LoadedCatalog] = [:]
    private var catalogRequests: [String: Task<BBSubscription, Error>] = [:]
    private var previewAttempts: [Date] = []

    private func stillApproved(_ store: Store) -> Bool {
        cached().contains {
            $0.id == store.id && $0.ownerID == store.ownerID && $0.repository == store.repository
        }
    }

    func catalog(_ store: Store, preview: Bool, reloadPreview: Bool = false) async throws -> BBSubscription {
        guard stillApproved(store) else { throw Invalid.directory }
        try Task.checkCancellation()
        let requestKey = store.catalogKey
        if let pending = catalogRequests[requestKey] {
            let result = try await pending.value
            try Task.checkCancellation()
            guard stillApproved(store) else { throw Invalid.directory }
            return result
        }
        if preview {
            if !reloadPreview, let entry = catalogCache[store.id], entry.ownerID == store.ownerID,
               entry.repository == store.repository, Date().timeIntervalSince(entry.item.saved) < 300 {
                return entry.item
            }
            previewAttempts = previewAttempts.filter { Date().timeIntervalSince($0) < 60 }
            guard previewAttempts.count < 8 else { throw Invalid.directory }
            previewAttempts.append(Date())
        }
        let pending = Task<BBSubscription, Error> { try await self.fetchCatalog(store) }
        catalogRequests[requestKey] = pending
        defer { catalogRequests[requestKey] = nil }
        let item = try await pending.value
        try Task.checkCancellation()
        guard stillApproved(store) else { throw Invalid.directory }
        if catalogCache.count >= 12, let oldest = catalogCache.min(by: { $0.value.item.saved < $1.value.item.saved }) {
            catalogCache.removeValue(forKey: oldest.key)
        }
        let previous = catalogCache[store.id]?.item
        catalogCache[store.id] = LoadedCatalog(ownerID: store.ownerID, repository: store.repository, item: item)
        if let previous, previous.data != item.data {
            await MainActor.run {
                NotificationCenter.default.post(name: .bloomBoxVerifiedArtworkUpdated, object: store.id)
            }
        }
        return item
    }

    private func fetchCatalog(_ store: Store) async throws -> BBSubscription {
        _ = try await checkedRepository(store)
        // Address the repository by its signed numeric ID, not a redirectable name.
        let url = store.catalogURL
        try Task.checkCancellation()
        let bytes = try await read(url, limit: 400 * 1024)
        try Task.checkCancellation()
        let file = try JSONDecoder().decode(GitHubCatalogFile.self, from: bytes)
        guard file.path == "bloombox-store.json", file.type == "file", file.encoding == "base64",
              (1...BBCommunityCatalog.maxBytes).contains(file.size),
              let data = Data(base64Encoded: file.content.filter { !$0.isNewline }),
              data.count == file.size else { throw Invalid.directory }
        return try BBSubscription(source: url, data: data)
    }

    // Revalidate the association between the signed directory and GitHub.
    func checkedRepository(_ store: Store) async throws -> URL {
        let endpoint = URL(string: "https://api.github.com/repos/" + store.repository)!
        let metadata = try await read(endpoint, limit: 128 * 1024)
        let identity = try JSONDecoder().decode(GitHubIdentity.self, from: metadata)
        guard stillApproved(store), identity.id == store.id, identity.owner.id == store.ownerID,
              !identity.`private`, identity.full_name.lowercased() == store.repository.lowercased()
        else { throw Invalid.directory }
        return store.repoURL
    }

    private enum Invalid: Error { case directory }
    private struct Snapshot {
        let revision: Int64
        let stores: [Store]
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private var last: Snapshot?
    private var initialized = false
    private var refreshing = false
    private var lastAttempt: Date?
    private let revisionKey = "BloomBox.VerifiedCommunityDirectory.Revision.v1"
    private let cacheURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("VerifiedCommunityDirectory-v1.json")
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }()

    private func verify(_ data: Data, key: P256.Signing.PublicKey) throws -> Snapshot {
        guard data.count <= Self.limit else { throw Invalid.directory }
        let decoder = JSONDecoder()
        let envelope = try decoder.decode(Envelope.self, from: data)
        guard envelope.payload.count <= Self.limit / 2, (8...80).contains(envelope.signature.count),
              key.isValidSignature(try P256.Signing.ECDSASignature(derRepresentation: envelope.signature),
                                   for: envelope.payload)
        else { throw Invalid.directory }
        let directory = try decoder.decode(Directory.self, from: envelope.payload)
        return Snapshot(revision: directory.revision, stores: try directory.approved())
    }

    private func loadedKey() -> P256.Signing.PublicKey? {
        guard let keyData = Data(base64Encoded: Self.pinnedKey), keyData.count == 65
        else { return nil }
        return try? P256.Signing.PublicKey(x963Representation: keyData)
    }

    private var revisionFloor: Int64 {
        Int64(UserDefaults.standard.string(forKey: revisionKey) ?? "") ?? 0
    }

    func cached() -> [Store] {
        guard let key = loadedKey() else { return [] }
        if !initialized {
            initialized = true
            if let values = try? cacheURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize, size <= Self.limit,
               let data = try? Data(contentsOf: cacheURL),
               let result = try? verify(data, key: key), result.revision >= revisionFloor {
                last = result
                UserDefaults.standard.set(String(result.revision), forKey: revisionKey)
            }
        }
        return last?.stores ?? []
    }

    func refresh(force: Bool = false) async -> [Store] {
        _ = cached()
        guard let key = loadedKey(), !refreshing,
              force || (lastAttempt.map { Date().timeIntervalSince($0) >= 60 } ?? true)
        else { return last?.stores ?? [] }
        refreshing = true
        lastAttempt = Date()
        defer { refreshing = false }
        do {
            let data = try await read(Self.endpoint, limit: Self.limit)
            let incoming = try verify(data, key: key)
            guard incoming.revision > revisionFloor,
                  last.map({ incoming.revision > $0.revision }) ?? true
            else { return last?.stores ?? [] }
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: cacheURL, options: .atomic)
            UserDefaults.standard.set(String(incoming.revision), forKey: revisionKey)
            last = incoming
            catalogCache.removeAll()
            let approvedKeys = Set(incoming.stores.map(\.catalogKey))
            for (key, request) in catalogRequests where !approvedKeys.contains(key) { request.cancel() }
            await MainActor.run {
                NotificationCenter.default.post(name: .bloomBoxVerifiedDirectoryUpdated, object: nil)
            }
        } catch { /* An invalid or unavailable feed never replaces a verified snapshot. */ }
        return last?.stores ?? []
    }

    private func read(_ url: URL, limit: Int) async throws -> Data {
        try Task.checkCancellation()
        let consent = UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key)
        guard BBExternalStoreConsent.accepted(consent) else { throw CancellationError() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.expectedContentLength <= Int64(limit)
        else { throw Invalid.directory }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Invalid.directory }
            data.append(byte)
        }
        return data
    }

}

private struct BBVerifiedDirectorySection: View {
    let stores: [BBVerifiedDirectory.Store]

    var body: some View {
        if !stores.isEmpty {
            Section {
                ForEach(stores, id: \.catalogKey) { store in
                    BBVerifiedDirectoryLink(store: store)
                }
            } header: {
                Text(communityText("Tiendas recomendadas", "Recommended stores")).font(.title2.bold()).textCase(nil)
            } footer: {
                Text(communityText("Lista publicada por BloomBox. Puedes abrir la tienda sin instalar nada. Las apps y ROMs no están verificadas.",
                                   "List published by BloomBox. You can open a store without installing anything. Apps and ROMs are not verified."))
            }
        }
    }
}


struct BBVerifiedDirectoryHome: View {
    let stores: [BBVerifiedDirectory.Store]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(communityText("Tiendas recomendadas", "Recommended stores")).font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(stores, id: \.catalogKey) { store in
                        BBVerifiedDirectoryLink(store: store)
                            .frame(width: 180)
                            .padding(10)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }
}

private struct BBVerifiedDirectoryLink: View {
    let store: BBVerifiedDirectory.Store
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    @State private var previewDesign: BBStoreDraft?
    @State private var artworkRevision = 0
    @State private var selected: BBSubscription?
    @State private var checking = false
    @State private var failed = false

    private var allowed: Bool { BBExternalStoreConsent.accepted(externalVersion) }

    var body: some View {
        Button { checking = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                if let bytes = previewDesign?.coverJPEG, let cover = UIImage(data: bytes) {
                    GeometryReader { size in
                        Image(uiImage: cover).resizable().scaledToFill()
                            .frame(width: size.size.width, height: size.size.height)
                            .clipped()
                    }
                    .frame(height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                }
                HStack(spacing: 8) {
                    BBCommunityStoreIcon(design: previewDesign, size: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: store.name).font(.headline).lineLimit(2)
                        Text(verbatim: store.repository).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if checking { ProgressView() }
                    else { Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(checking || !allowed)
        .accessibilityHint(communityText("Abre el catálogo en BloomBox", "Opens the catalog in BloomBox"))
        .task(id: checking) {
            guard checking && allowed else { return }
            await openStore()
        }
        .onDisappear { checking = false }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedArtworkUpdated)) { note in
            if note.object as? Int64 == store.id { artworkRevision += 1 }
        }
        .task(id: "\(externalVersion):\(artworkRevision)") {
            guard allowed else { checking = false; previewDesign = nil; selected = nil; return }
            let item = try? await BBVerifiedDirectory.shared.catalog(store, preview: true)
            guard !Task.isCancelled, allowed, let item else { return }
            previewDesign = item.catalog.design
        }
        .sheet(item: $selected) { item in
            if allowed {
                BBCommunityDetail(item: item, closeSheet: { selected = nil }, radarStore: store)
            }
        }
        .alert(communityText("No se pudo abrir la tienda", "Could not open the store"), isPresented: $failed) {
            Button(communityText("Aceptar", "OK"), role: .cancel) {}
        } message: {
            Text(communityText("Revisa tu conexión o confirma que la tienda publicó un catálogo válido.",
                               "Check your connection or make sure the store published a valid catalog."))
        }
    }

    @MainActor private func openStore() async {
        defer { if !Task.isCancelled { checking = false } }
        do {
            let item = try await BBVerifiedDirectory.shared.catalog(store, preview: false)
            guard !Task.isCancelled, allowed else { return }
            previewDesign = item.catalog.design
            selected = item
        } catch {
            if !Task.isCancelled && allowed { failed = true }
        }
    }
}

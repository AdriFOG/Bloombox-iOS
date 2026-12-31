import SwiftUI
import UIKit

private func storeLocalized(_ spanish: String, _ english: String) -> String {
    BloomBoxL10n.pick(spanish, english, useEnglish: BloomBoxL10n.isEnglish)
}

private extension BBStoreFilter {
    var label: String {
        switch self {
        case .all: return storeLocalized("Todo", "All")
        case .games: return storeLocalized("Juegos", "Games")
        case .emulation: return storeLocalized("Emuladores", "Emulators")
        case .tools: return storeLocalized("Herramientas", "Tools")
        case .media: return storeLocalized("Multimedia", "Media")
        case .bloom: return "BloomBox"
        case .accretion: return "Accretion"
        case .favorites: return storeLocalized("Favoritos", "Favorites")
        case .ports: return "Ports"
        case .social: return "Social"
        case .lifestyle: return storeLocalized("Estilo de vida", "Lifestyle")
        case .other: return storeLocalized("Otras", "Other")
        }
    }
}

private extension BBStoreRecord {
    var source: String { external ? "Accretion" : "BloomBox" }
    var categoryName: String {
        switch category {
        case "utilities": return storeLocalized("Utilidades", "Utilities")
        case "developer": return storeLocalized("Desarrollo", "Development")
        case "entertainment": return storeLocalized("Entretenimiento", "Entertainment")
        case "photo-video": return storeLocalized("Foto y vídeo", "Photo & video")
        case "apps": return "Apps"
        case "": return storeLocalized("Sin categoría", "Uncategorized")
        case "games", "emulation", "tools", "ports", "social", "lifestyle", "other":
            return BBStoreFilter(rawValue: category)?.label ?? category
        default: return storeLocalized("Sin categoría", "Uncategorized")
        }
    }
}

struct BBStorePalette {
    let dark: Bool
    var background: Color { Color(red: dark ? 0.043 : 0.949, green: dark ? 0.043 : 0.949, blue: dark ? 0.051 : 0.957) }
    var surface: Color { dark ? Color(red: 0.11, green: 0.11, blue: 0.122) : .white }
    var panel: Color { dark ? Color(white: 0.17) : Color(red: 0.89, green: 0.89, blue: 0.906) }
    var ink: Color { dark ? .white : Color(white: 0.067) }
    var line: Color { Color.secondary.opacity(0.16) }
}

struct BBStoreSave: View {
    let id: String
    var installationStyle = false
    var coverStyle = false
    @AppStorage("BloomBox.Store.Favorites.v1") private var data = Data()
    private var favorites: Set<String> { BBStoreFavorites.read(data) }

    var body: some View {
        let saved = favorites.contains(id)
        Button {
            data = BBStoreFavorites.toggle(id, in: data)
        } label: {
            if coverStyle {
                Image(systemName: saved ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(saved ? Color(red: 1, green: 0.44, blue: 0.55) : .white)
                    .frame(width: 48, height: 48)
                    .background(.black.opacity(0.40), in: Circle())
            } else {
            Label(saved ? storeLocalized(installationStyle ? "Guardado" : "Guardada", "Saved") : storeLocalized("Guardar", "Save"),
                  systemImage: saved ? "heart.fill" : "heart")
                .font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 46)
                .background {
                    if installationStyle { RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)) }
                    else { RoundedRectangle(cornerRadius: 14).fill(.regularMaterial) }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? storeLocalized("Quitar de favoritos", "Remove from favorites") : storeLocalized("Guardar", "Save"))
        .accessibilityValue(saved ? storeLocalized("Guardado", "Saved") : "")
        .accessibilityIdentifier("store.favorite")
    }
}

struct BBStoreCuratedRoute {
    let focusedListingID: String?
    let openSources: () -> Void
}

struct BloomBoxAppStore: View {
    let curated: (BBStoreCuratedRoute) -> AnyView
    let focusedListingID: String?
    let embedded: Bool
    var minimalInset: CGFloat = 0
    let openSources: () -> Void
    var externalDirectory: (() -> AnyView)? = nil
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomPreference = true
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    private var bloomEnabled: Bool { bloomPreference && builtInGate.allows(.bloomBox) }

    var body: some View {
        if let focusedListingID, bloomEnabled {
            curated(.init(focusedListingID: focusedListingID, openSources: openSources))
        } else {
            BBStoreFront(curated: curated, embedded: embedded, minimalInset: minimalInset, openSources: openSources, externalDirectory: externalDirectory)
        }
    }
}

struct BBStoreManagement: View {
    let openSources: () -> Void

    init(openSources: @escaping () -> Void) {
        self.openSources = openSources
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomEnabled = true
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    @AppStorage(BBStoreVisibility.accretionHomeKey) private var accretionHome = true
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    @State private var externalNotice = false
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    @AppStorage(BBStoreVisibility.pausedKey) private var legacyPaused = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
    @AppStorage("BloomBox.Store.Favorites.v1") private var saved = Data()
    @State private var communityStores: [BBSubscription] = []
    @State private var communityRevision = 0
    @State private var snapshot = BBStoreRepository.Snapshot(rows: [], state: .unavailable)
    @State private var refreshing = false
    @State private var unavailable = [UUID]()
    @State private var inventoryFailed = false
    @State private var removeCandidate: BBSubscription?
    @State private var removingCatalog = false
    @State private var removeFailed = false

    private var palette: BBStorePalette { BBStorePalette(dark: scheme == .dark) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(storeLocalized("Mis catálogos", "My catalogs")).font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    BBCommunityRoundControl(symbol: "xmark", inverse: true) { dismiss() }
                }
                Text(storeLocalized("Elige qué tiendas aparecen en Inicio y Tiendas.", "Choose which stores appear on Home and in Stores."))
                    .foregroundStyle(.secondary).padding(.bottom, 6)
                if !externalAccepted { BBExternalStoreNotice { externalNotice = true } }
                catalogs
                BBApprovedStoreSwitches()
                actions
                Text(storeLocalized("Las fuentes externas no están revisadas. Las sugerencias se eligen al azar.",
                                    "External sources are not reviewed. Suggestions are selected at random."))
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.top, 4)
            }.padding(.horizontal, 16).padding(.vertical, 22)
        }
        .background(palette.background.ignoresSafeArea())
        .foregroundColor(palette.ink)
        .sheet(isPresented: $externalNotice) {
            BBExternalStoreOptInSheet(savedAccretion: accretionHome) { chosen in
                accretionHome = chosen
                externalVersion = BBExternalStoreConsent.currentVersion
            }
        }
        .alert(storeLocalized("¿Quitar tienda?", "Remove store?"),
               isPresented: Binding(get: { removeCandidate != nil }, set: { if !$0 { removeCandidate = nil } }),
               presenting: removeCandidate) { item in
            Button(storeLocalized("Quitar tienda", "Remove store"), role: .destructive) { remove(item) }
            Button(storeLocalized("Cancelar", "Cancel"), role: .cancel) {}
        } message: { item in
            Text(item.catalog.name + "\n\n" + BBCommunityRemoval.warning)
        }
        .alert(storeLocalized("No se pudo quitar la tienda", "Could not remove the store"),
               isPresented: $removeFailed) {
            Button(storeLocalized("Entendido", "OK"), role: .cancel) {}
        } message: {
            Text(storeLocalized("Actualiza la lista e inténtalo de nuevo.", "Refresh the list and try again."))
        }
        .task { snapshot = await BBStoreRepository.shared.offline() }
        .task(id: communityRevision) {
            do {
                let result = try await BBCommunityCache.shared.snapshot()
                guard !Task.isCancelled else { return }
                communityStores = result.items
                unavailable = result.unavailable
                inventoryFailed = false
            } catch { if !Task.isCancelled { inventoryFailed = true } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
            communityRevision += 1
        }
    }

    private var catalogs: some View {
        VStack(spacing: 10) {
            let pausedText = storeLocalized("En pausa", "Paused")
            let bloomAvailable = builtInGate.allows(.bloomBox)
            let accretionAvailable = builtInGate.allows(.accretion)
            card("BloomBox", detail: appCount(catalog.listings.count) + " · " + (bloomAvailable ? bloomStatus : pausedText),
                 toggle: Binding(get: { bloomAvailable && bloomEnabled }, set: { bloomEnabled = $0 }),
                 id: "bloom") {
                builtinIcon("🌸", color: .purple)
            }.disabled(!bloomAvailable)
            card("Accretion", detail: appCount(snapshot.rows.count) + " · " + (accretionAvailable ? accretionStatus : pausedText),
                 toggle: Binding(get: { accretionAvailable && externalAccepted && accretionHome }, set: { accretionHome = $0 }),
                 id: "accretion") {
                builtinIcon("A", color: .blue)
            }.disabled(!accretionAvailable || !externalAccepted)
            if inventoryFailed {
                Button(communityText("Reintentar lectura de catálogos", "Retry reading catalogs",
                                     portuguese: "Tentar ler os catálogos novamente")) { communityRevision += 1 }
            }
            ForEach(unavailable, id: \.self) { id in
                BBUnavailableStoreRow(id: id) { communityRevision += 1 }
            }
            ForEach(communityStores) { item in
                let origin = item.source?.host ?? storeLocalized("Local", "Local")
                card(item.catalog.name,
                     detail: appCount(item.catalog.apps.count) + " · " + item.catalog.author + " · " + origin,
                     toggle: Binding(get: {
                         externalAccepted && BBStoreVisibility.onHome(item, overrides: BBStoreVisibility.overrides(homeOverrides),
                                                  legacyPaused: BBStoreVisibility.paused(legacyPaused))
                     }, set: {
                         homeOverrides = BBStoreVisibility.settingHome(item.id, enabled: $0, in: homeOverrides)
                     }), id: item.id.uuidString, toggleEnabled: externalAccepted, remove: {
                        removeCandidate = item
                     }) {
                    BBCommunityStoreIcon(design: item.catalog.design, size: 48)
                }
            }
        }
    }

    private func card<Icon: View>(_ title: String, detail: String, toggle: Binding<Bool>, id: String,
                                  toggleEnabled: Bool = true, remove: (() -> Void)? = nil,
                                  @ViewBuilder icon: () -> Icon) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { toggle.wrappedValue }, set: { newValue in
                guard newValue != toggle.wrappedValue else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                toggle.wrappedValue = newValue
            })) {
                HStack(spacing: 12) {
                    icon().accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    }.fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
            .toggleStyle(BBStoreHomeSwitchStyle())
            .disabled(!toggleEnabled || removingCatalog)
            .accessibilityIdentifier("store.manage.source." + id)
            if let remove {
                Button(role: .destructive, action: remove) {
                    Label(storeLocalized("Quitar tienda", "Remove store"), systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(removingCatalog)
                .accessibilityHint(title)
                .accessibilityIdentifier("store.manage.remove." + id)
            }
        }
        .padding(12)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    @MainActor private func remove(_ item: BBSubscription) {
        guard !removingCatalog else { return }
        removingCatalog = true
        Task { @MainActor in
            defer { removingCatalog = false }
            do {
                try await BBCommunityRemoval.remove(item.id)
                communityStores = await BBCommunityCache.shared.list()
            } catch {
                communityStores = await BBCommunityCache.shared.list()
                removeFailed = true
            }
        }
    }

    private func builtinIcon(_ symbol: String, color: Color) -> some View {
        Text(symbol).font(.title2.bold()).foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background(color, in: RoundedRectangle(cornerRadius: 13))
    }

    private func appCount(_ count: Int) -> String { count == 1 ? "1 app" : "\(count) apps" }

    private var bloomStatus: String {
        if catalog.lastError != nil { return storeLocalized("No se pudo actualizar", "Refresh failed") }
        if catalog.lastSync != nil { return storeLocalized("Actualizado", "Up to date") }
        return storeLocalized("Sin actualizar", "Not refreshed")
    }

    private var accretionStatus: String {
        switch snapshot.state {
        case .fresh: return storeLocalized("⚠ Sin revisar", "⚠ Unreviewed")
        case .cached: return storeLocalized("⚠ Copia local sin revisar", "⚠ Unreviewed cached copy")
        case .disabled: return storeLocalized("Fuente no disponible", "Source disabled")
        case .unavailable: return storeLocalized("Sin copia disponible", "No copy available")
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                dismiss()
                openSources()
            } label: {
                Label(communityText("Fuentes iOS disponibles", "Available iOS sources", portuguese: "Fontes iOS disponíveis"),
                      systemImage: "plus.rectangle.on.rectangle")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(palette.panel, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("store.manage.externalSources")
            Button(action: refresh) {
                Group {
                    if refreshing { ProgressView() }
                    else { Label(storeLocalized("Actualizar catálogos", "Refresh catalogs"), systemImage: "arrow.clockwise") }
                }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                .foregroundColor(palette.background)
                .background(palette.ink, in: Capsule())
            }.buttonStyle(.plain).disabled(refreshing || catalog.refreshing)
            Label(storeLocalized("Favoritos guardados", "Saved favorites") + " · \(BBStoreFavorites.read(saved).count)",
                  systemImage: "heart")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                .background(palette.panel, in: Capsule())
        }.padding(.top, 6)
    }

    @MainActor private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        Task { @MainActor in
            defer { refreshing = false }
            await catalog.refreshIfNeeded(force: true)
            if externalAccepted {
                if await BBCommunityCache.shared.refreshLinked() {
                    NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
                }
                _ = await BBVerifiedDirectory.shared.refresh(force: true)
            }
            guard BBExternalStoreConsent.permits(accretionHome, version: externalVersion) else { return }
            let updated = await BBStoreRepository.shared.refresh()
            guard BBExternalStoreConsent.permits(accretionHome, version: externalVersion) else { return }
            snapshot = updated
            NotificationCenter.default.post(name: Notification.Name("BloomBoxManagedCatalog"), object: updated)
            NotificationCenter.default.post(name: Notification.Name("BloomBoxStoreSnapshotChanged"), object: nil)
        }
    }
}

private struct BBStoreHomeSwitchStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 2)
                Capsule().fill(configuration.isOn ? Color.green : Color.secondary.opacity(0.35))
                    .frame(width: 52, height: 32)
                    .overlay {
                        Circle().fill(.white)
                            .frame(width: 25, height: 25)
                            .offset(x: configuration.isOn ? 10 : -10)
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.62),
                               value: configuration.isOn)
                    .frame(minHeight: 44)
                    .accessibilityHidden(true)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
         .accessibilityRepresentation {
             Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
                 .accessibilityHint(storeLocalized("Muestra u oculta el catálogo en Inicio y Tiendas.",
                                                   "Shows or hides the catalog on Home and in Stores."))
         }
    }
}

private struct BBStoreFront: View {
    let curated: (BBStoreCuratedRoute) -> AnyView
    let embedded: Bool
    let minimalInset: CGFloat
    let openSources: () -> Void
    var externalDirectory: (() -> AnyView)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @AppStorage("BloomBox.Store.Favorites.v1") private var saved = Data()
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @State private var snapshot = BBStoreRepository.Snapshot(rows: [], state: .unavailable)
    @State private var index = BBStoreIndex(curated: [], external: [])
    @State private var results: [BBStoreRecord] = []
    @State private var highlights: [BBStoreRecord] = []
    @State private var indexRevision = 0
    @State private var sourceRevision = 0
    @State private var builtSourceRevision: Int?
    @State private var appliedSearch: Search?
    @Environment(\.minimalTabVisible) private var minimalTabVisible
    @State private var refreshID = 0
    @State private var loading = true
    @State private var searching = true
    @State private var query = ""
    @State private var filter = BBStoreFilter.all
    @State private var reverse = false
    @State private var limit = 48
    @State private var selection: BBStoreRecord?
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomPreference = true
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    private var bloomEnabled: Bool { bloomPreference && builtInGate.allows(.bloomBox) }
    @AppStorage(BBStoreVisibility.accretionHomeKey) private var accretionPreference = true
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    @State private var externalNotice = false
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    private var accretionEnabled: Bool {
        builtInGate.allows(.accretion) && BBExternalStoreConsent.permits(accretionPreference, version: externalVersion)
    }
    @AppStorage(BBStoreVisibility.pausedKey) private var legacyPaused = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
    @State private var community = false
    @State private var openSourcesAfterCommunity = false
    @State private var creatingStore = false
    @State private var storeActions = false
    @State private var nextStoreAction: StoreAction?
    @State private var resumeAddingAfterConsent = false

    private enum StoreAction { case addExternal, create }
    @State private var communityStores: [BBSubscription] = []
    @State private var communityRevision = 0
    @State private var communitySelection: BBCommunityListing?
    @State private var addedStoreSelection: BBSubscription?
    @State private var romSelection: BBROMSearchResult?
    @State private var approvedCommunityKeys: Set<String> = []
    @State private var approvedSearchStores: [BBVerifiedDirectory.Store] = []
    @State private var previewSearchCatalogs: [String: BBPreviewLease] = [:]
    @State private var previewIncomplete = false
    @State private var previewRetry = 0
    @State private var previewSearchSelection: SearchPreview?
    @State private var previewSearchLimit = 6
    @State private var previewSearchLoading = false

    private struct SearchPreview: Identifiable, Sendable {
        let source: BBVerifiedDirectory.Store
        let row: BBCommunityListing
        var id: String { source.catalogKey + ":" + row.entry.id }
    }

    private enum UnifiedResult: Identifiable, Sendable {
        case builtIn(BBStoreRecord), community(BBCommunityListing), rom(BBROMSearchResult), preview(SearchPreview)
        var id: String {
            switch self {
            case .builtIn(let item): return "builtin:" + item.id
            case .community(let row): return "community:" + row.id
            case .rom(let row): return "rom:" + row.id
            case .preview(let hit): return "preview:" + hit.id
            }
        }
        var title: String {
            switch self {
            case .builtIn(let item): return item.title
            case .community(let row): return row.entry.name
            case .rom(let row): return row.entry.name
            case .preview(let hit): return hit.row.entry.name
            }
        }
    }

    private var hasSearchText: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var unaddedSearchStores: [BBVerifiedDirectory.Store] {
        guard externalAccepted && filter == .all && hasSearchText else { return [] }
        let addedKeys = Set(communityStores.compactMap { $0.radarOrigin?.catalogKey })
        let addedURLs = Set(communityStores.compactMap(\.source))
        return approvedSearchStores.filter { !addedKeys.contains($0.catalogKey) && !addedURLs.contains($0.catalogURL) }
    }

    private var searchPreviewTaskID: [String] {
        previewBatch.map(\.catalogKey)
    }

    private var previewBatch: [BBVerifiedDirectory.Store] {
        Array(unaddedSearchStores.dropFirst(max(0, previewSearchLimit - 6)).prefix(6))
    }


    private var searchingROMs: Bool {
        externalAccepted && filter == .all
    }
    @State private var collections = false
    @State private var info = false
    @State private var customScheme: ColorScheme?
    private var palette: BBStorePalette { BBStorePalette(dark: (customScheme ?? scheme) == .dark) }
    private var enabledCommunityStores: [BBSubscription] {
        guard externalAccepted else { return [] }
        let overrides = BBStoreVisibility.overrides(homeOverrides)
        let paused = BBStoreVisibility.paused(legacyPaused)
        return communityStores.filter {
            BBStoreVisibility.activeInListings($0, overrides: overrides, legacyPaused: paused,
                                              approved: approvedCommunityKeys)
        }
    }

    private var addedStoreShelfItems: [BBSubscription] {
        guard externalAccepted else { return [] }
        return communityStores.filter { item in
            item.radarOrigin.map { approvedCommunityKeys.contains($0.catalogKey) } ?? true
        }
    }

    private var hiddenRadarHighlightKeys: Set<String> {
        let overrides = BBStoreVisibility.overrides(homeOverrides)
        let paused = BBStoreVisibility.paused(legacyPaused)
        return Set(communityStores.compactMap { store in
            guard !BBStoreVisibility.onHome(store, overrides: overrides, legacyPaused: paused) else { return nil }
            return store.radarOrigin?.catalogKey
        })
    }

    private var visibleResults: [BBStoreRecord] {
        results.filter { $0.external ? accretionEnabled : bloomEnabled }
    }

    private var discovery: Bool { filter == .all && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var transition: Animation? { reduceMotion ? nil : .easeOut(duration: 0.3) }

    private struct Search: Equatable, Sendable {
        let text: String
        let filter: BBStoreFilter
        let reverse: Bool
        let revision: Int
        let favorites: Data
    }

    private var search: Search {
        Search(text: query, filter: filter, reverse: reverse, revision: indexRevision,
               favorites: filter == .favorites ? saved : Data())
    }

    var body: some View {
        storeWithROMSearch
            .environment(\.colorScheme, customScheme ?? scheme)
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBox.StoreImportReady"))) { _ in
                selection = nil
                if !embedded { dismiss() }
            }
            .sheet(item: $selection) { item in
                if item.external {
                    if accretionEnabled { BBExternalDetails(item: item).preferredColorScheme(customScheme) }
                } else {
                    curated(.init(focusedListingID: String(item.id.dropFirst(6)), openSources: openSources))
                        .preferredColorScheme(customScheme)
                }
            }
            .sheet(isPresented: $storeActions, onDismiss: openStoreAction) {
                storeActionSheet.preferredColorScheme(customScheme)
            }
            .sheet(isPresented: $community, onDismiss: finishCommunityRoute) {
                if externalAccepted {
                    BBCommunityView(openExternalSources: {
                        openSourcesAfterCommunity = true
                        community = false
                    }, externalDirectory: externalDirectory).preferredColorScheme(customScheme)
                }
            }
            .sheet(isPresented: $creatingStore) { BBStoreStudio().preferredColorScheme(customScheme) }
            .sheet(isPresented: $externalNotice, onDismiss: finishExternalNotice) {
                BBExternalStoreOptInSheet(savedAccretion: accretionPreference) { chosen in
                    accretionPreference = chosen
                    externalVersion = BBExternalStoreConsent.currentVersion
                }
                .preferredColorScheme(customScheme)
            }
            .sheet(item: $communitySelection) {
                if externalAccepted { BBCommunityListingSheet(row: $0).preferredColorScheme(customScheme) }
            }
            .sheet(item: $addedStoreSelection) { store in
                if addedStoreShelfItems.contains(where: { $0.id == store.id }) {
                    BBCommunityDetail(item: store, closeSheet: { addedStoreSelection = nil })
                        .preferredColorScheme(customScheme)
                }
            }
            .onChange(of: addedStoreShelfItems.map(\.id)) { ids in
                if let selected = addedStoreSelection, !ids.contains(selected.id) { addedStoreSelection = nil }
            }
            .onChange(of: externalAccepted) { accepted in
                if !accepted {
                    openSourcesAfterCommunity = false
                    community = false; communitySelection = nil; romSelection = nil; addedStoreSelection = nil; approvedCommunityKeys = []
                    approvedSearchStores = []; previewSearchCatalogs = [:]; previewSearchSelection = nil
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
                communityRevision += 1
            }
            .task(id: communityRevision) {
                let subscriptions = await BBCommunityCache.shared.list()
                guard !Task.isCancelled else { return }
                communityStores = subscriptions
            }
            .sheet(isPresented: $collections) {
                curated(.init(focusedListingID: nil, openSources: {
                    collections = false
                    if !embedded { dismiss() }
                    openSources()
                }))
            }
            .alert(storeLocalized("Origen de las apps", "App sources"), isPresented: $info) {
                Button(storeLocalized("Entendido", "OK"), role: .cancel) {}
            } message: {
                Text(storeLocalized("BloomBox conserva su catálogo curado. Accretion reúne fuentes externas sin revisar. No auditamos, recomendamos ni alojamos esas IPAs. Figurar aquí no garantiza compatibilidad ni seguridad.",
                               "BloomBox maintains its curated catalog. Accretion aggregates unreviewed sources. We do not audit, endorse or host those IPAs. A listing does not guarantee compatibility or safety."))
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBoxManagedCatalog"))) { note in
                guard accretionEnabled, let updated = note.object as? BBStoreRepository.Snapshot else { return }
                snapshot = updated
                if updated.state == .disabled {
                    if selection?.external == true { selection = nil }
                    results.removeAll(where: { $0.external })
                }
                sourceRevision += 1
            }
            .task(id: refreshID) { await loadExternal() }
            .task(id: refreshID) {
                if bloomEnabled { await catalog.refreshIfNeeded(force: refreshID > 0) }
            }
            .onChange(of: bloomEnabled) { enabled in
                if !enabled {
                    if selection?.external == false { selection = nil }
                    collections = false
                    if filter == .bloom { filter = .all }
                }
                sourceRevision += 1
                if enabled { refreshID += 1 }
            }
            .onChange(of: accretionEnabled) { enabled in
                if !enabled {
                    if selection?.external == true { selection = nil }
                    if filter == .accretion { filter = .all }
                    loading = false
                }
                sourceRevision += 1
                refreshID += 1
            }
            .onChange(of: enabledCommunityStores.map(\.id)) { ids in
                if let selected = communitySelection, !ids.contains(selected.store.id) { communitySelection = nil }
            }
            .onReceive(catalog.$listings) { _ in sourceRevision += 1 }
            .task(id: minimalTabVisible ? sourceRevision : nil) {
                guard minimalTabVisible, builtSourceRevision != sourceRevision else { return }
                await rebuild()
            }
            .task(id: minimalTabVisible ? search : nil) {
                let request = search
                guard minimalTabVisible, appliedSearch != request || searching else { return }
                await runSearch(request)
            }
    }

    private func finishCommunityRoute() {
        let shouldOpen = openSourcesAfterCommunity
        openSourcesAfterCommunity = false
        guard shouldOpen, externalAccepted else { return }
        if !embedded { dismiss() }
        openSources()
    }

    private func openStoreAction() {
        guard let action = nextStoreAction else { return }
        nextStoreAction = nil
        switch action {
        case .addExternal:
            if externalAccepted { community = true }
            else {
                resumeAddingAfterConsent = true
                externalNotice = true
            }
        case .create:
            creatingStore = true
        }
    }

    private func finishExternalNotice() {
        let shouldResume = resumeAddingAfterConsent
        resumeAddingAfterConsent = false
        if shouldResume && externalAccepted { community = true }
    }

    private var storeActionSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(storeLocalized("Tiendas", "Stores"))
                    .font(.title.bold()).accessibilityAddTraits(.isHeader)
                storeActionRow(.addExternal, id: "store.community", symbol: "folder.badge.plus",
                               title: storeLocalized("Añadir tienda externa", "Add external store"),
                               subtitle: storeLocalized("Conecta un repositorio de apps de terceros",
                                                        "Connect a third-party app repository"))
                storeActionRow(.create, id: "store.create", symbol: "square.grid.2x2",
                               title: storeLocalized("Crear tienda", "Create store"),
                               subtitle: storeLocalized("De apps o de ROMs", "For apps or ROMs"))
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 10)
        }
        .buttonStyle(.plain)
        .foregroundColor(palette.ink)
        .background(palette.surface.ignoresSafeArea())
        .presentationDetents(dynamicType.isAccessibilitySize ? [.large] : [.height(288), .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("store.actions.sheet")
    }

    private func storeActionRow(_ action: StoreAction, id: String, symbol: String,
                                title: String, subtitle: String) -> some View {
        Button {
            nextStoreAction = action
            storeActions = false
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .background(palette.panel, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.dark ? Color(white: 0.144) : palette.background,
                        in: RoundedRectangle(cornerRadius: 19))
            .contentShape(RoundedRectangle(cornerRadius: 19))
        }
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
        .accessibilityIdentifier(id)
    }

    @MainActor private func loadExternal() async {
        guard accretionEnabled else { loading = false; return }
        loading = true
        if refreshID == 0 {
            let cached = await BBStoreRepository.shared.offline()
            guard !Task.isCancelled else { return }
            snapshot = cached
            sourceRevision += 1
        }
        let next = await BBStoreRepository.shared.refresh()
        guard !Task.isCancelled, accretionEnabled else { return }
        snapshot = next
        NotificationCenter.default.post(name: Notification.Name("BloomBoxStoreSnapshotChanged"), object: nil)
        if next.state == .disabled {
            if selection?.external == true { selection = nil }
            results.removeAll(where: { $0.external })
        }
        sourceRevision += 1
        loading = false
    }

    @MainActor private func rebuild() async {
        let revision = sourceRevision
        let english = BloomBoxL10n.isEnglish
        let local = (bloomEnabled ? catalog.listings : []).map { row in
            BBStoreRecord(id: "bloom:" + row.id, bundle: row.bundleID ?? "", title: row.name,
                          author: row.creator, summary: row.localizedDescription(english: english),
                          category: row.category, version: row.currentOfficialRelease,
                          icon: row.catalogIcon, featured: row.featured == true)
        }
        let additional = accretionEnabled ? snapshot.rows : []
        let updated = await Task.detached(priority: .userInitiated) {
            BBStoreIndex(curated: local, external: additional)
        }.value
        guard !Task.isCancelled, minimalTabVisible, revision == sourceRevision else { return }
        index = updated
        builtSourceRevision = revision
        highlights = Array(local.filter(\.featured).prefix(8))
        if highlights.isEmpty { highlights = Array(local.prefix(6)) }
        indexRevision += 1
    }

    @MainActor private func runSearch(_ request: Search) async {
        searching = true
        if !request.text.isEmpty { try? await Task.sleep(nanoseconds: 140_000_000) }
        guard !Task.isCancelled else { return }
        let current = index
        guard let found = try? await BBStoreWork.run(priority: .userInitiated, {
            current.results(request.text, filter: request.filter,
                            favorites: BBStoreFavorites.read(request.favorites), reverse: request.reverse)
        }) else { return }
        guard !Task.isCancelled, minimalTabVisible, request == search else { return }
        appliedSearch = request
        results = found
        limit = 48
        searching = false
    }

    private var storeWithROMSearch: some View {
        store
            .task(id: catalogQuery) { await refreshMatches() }
            .sheet(item: $romSelection) { result in
                if enabledCommunityStores.contains(where: { $0.id == result.item.id }) {
                    BBCommunityDetail(item: result.item, focusedEntryID: result.entry.id,
                                      closeSheet: { romSelection = nil })
                        .preferredColorScheme(customScheme)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedDirectoryUpdated)) { _ in
                Task { @MainActor in
                    let stores = await BBVerifiedDirectory.shared.cached()
                    if externalAccepted { setApprovedSearchStores(stores) }
                }
            }
            .onChange(of: enabledCommunityStores.map(\.id)) { ids in
                if let result = romSelection, !ids.contains(result.item.id) { romSelection = nil }
            }
            .task(id: externalVersion) {
                guard externalAccepted else { return }
                let stores = await BBVerifiedDirectory.shared.cached()
                guard !Task.isCancelled, externalAccepted else { return }
                setApprovedSearchStores(stores)
            }
            .onChange(of: hasSearchText) { searching in
                if !searching { previewSearchLimit = 6 }
            }
            .task(id: minimalTabVisible ? searchPreviewTaskID + [String(previewRetry)] : nil) {
                guard minimalTabVisible else { clearSearchPreviews(); return }
                if previewSearchLimit > 6 && previewBatch.isEmpty {
                    previewSearchLimit = 6
                    return
                }
                await loadSearchPreviews()
            }
            .onDisappear { clearSearchPreviews() }
            .sheet(item: $previewSearchSelection) { hit in
                if externalAccepted && approvedCommunityKeys.contains(hit.source.catalogKey) {
                    BBCommunityDetail(item: hit.row.store, focusedEntryID: hit.row.entry.id,
                                      closeSheet: { previewSearchSelection = nil }, radarStore: hit.source)
                        .preferredColorScheme(customScheme)
                }
            }
            .task(id: "\(externalVersion):\(refreshID)") { await refreshLinkedCatalogs() }
    }

    @MainActor private func setApprovedSearchStores(_ stores: [BBVerifiedDirectory.Store]) {
        approvedSearchStores = stores
        let keys = Set(stores.map(\.catalogKey))
        approvedCommunityKeys = keys
        previewSearchCatalogs = previewSearchCatalogs.filter { keys.contains($0.key) }
        if let hit = previewSearchSelection, !keys.contains(hit.source.catalogKey) { previewSearchSelection = nil }
    }

    @MainActor private func clearSearchPreviews() {
        previewSearchCatalogs.removeAll()
        previewSearchLoading = false
        previewIncomplete = false
        matches = nil
    }

    @MainActor private func loadSearchPreviews() async {
        // New batches are user-initiated; never refetch every earlier store on "more".
        let sources = previewBatch
        let keys = Set(searchPreviewTaskID)
        if previewSearchCatalogs.keys.contains(where: { !keys.contains($0) }) { matches = nil }
        previewSearchCatalogs = previewSearchCatalogs.filter { keys.contains($0.key) }
        previewIncomplete = false
        guard !sources.isEmpty else { previewSearchLoading = false; return }
        previewSearchLoading = true
        defer { if !Task.isCancelled { previewSearchLoading = false } }
        for source in sources {
            guard !Task.isCancelled, externalAccepted else { return }
            if let cached = previewSearchCatalogs[source.catalogKey]?.item,
               Date().timeIntervalSince(cached.saved) < 300 { continue }
            // Only load a bounded batch while searching. Additional batches require a tap.
            guard let item = try? await BBVerifiedDirectory.shared.catalog(source, preview: previewSearchLimit == 6),
                  !Task.isCancelled, externalAccepted, approvedCommunityKeys.contains(source.catalogKey)
            else {
                if !Task.isCancelled { previewIncomplete = true }
                continue
            }
            guard searchPreviewTaskID.contains(source.catalogKey) else { return }
            previewSearchCatalogs[source.catalogKey] = nil
            guard let lease = BBPreviewLease(item) else { previewIncomplete = true; continue }
            previewSearchCatalogs[source.catalogKey] = lease
        }
    }

    @MainActor private func refreshLinkedCatalogs() async {
        guard externalAccepted else { return }
        let stores = await BBCommunityCache.shared.list()
        let overrides = BBStoreVisibility.overrides(homeOverrides)
        let paused = BBStoreVisibility.paused(legacyPaused)
        let ids = Set(stores.filter {
            BBStoreVisibility.onHome($0, overrides: overrides, legacyPaused: paused)
        }.map(\.id))
        guard !Task.isCancelled, externalAccepted, !ids.isEmpty else { return }
        if await BBCommunityCache.shared.refreshLinked(ids: ids) {
            NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
        }
    }

    private var store: some View {
        var previous = matches?.key
        previous?.pageSize = limit
        let current = previous == catalogQuery ? matches : nil
        let communityRows = current?.favorites ?? []
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if !externalAccepted { BBExternalStoreNotice { externalNotice = true } }
                    searchBar
                    sources
                    chips
                    if hasSearchText {
                        unifiedSearch(current?.rows ?? [], total: current?.total ?? 0, loading: current == nil)
                    } else if discovery {
                        BBVerifiedHomeHighlights(hiddenCatalogs: hiddenRadarHighlightKeys) { id in
                            AnyView(curated(.init(focusedListingID: id, openSources: openSources))
                                .preferredColorScheme(customScheme))
                        }
                        if externalAccepted && !addedStoreShelfItems.isEmpty { addedStoresShelf }
                    }
                    if !hasSearchText && filter == .favorites && !communityRows.isEmpty {
                        ForEach(communityRows.prefix(limit)) { row in
                            Button { communitySelection = row } label: { BBCommunityListingLabel(row: row) }
                        }
                        if (current?.total ?? 0) > limit {
                            Button(storeLocalized("Ver más resultados", "Show more results")) { limit += 48 }
                                .frame(minHeight: 44)
                        }
                    }
                    if discovery && (bloomEnabled || accretionEnabled) {
                        hero { withAnimation(transition) { proxy.scrollTo("store.grid", anchor: .top) } }
                        if bloomEnabled && !highlights.isEmpty { featured }
                    }
                    if !hasSearchText && (bloomEnabled || accretionEnabled) {
                        gridHeader.id("store.grid")
                        VStack(spacing: 12) { grid(hasCommunityFavorites: filter == .favorites && !communityRows.isEmpty) }
                            .id(filter)
                            .transition(.opacity)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: filter)
                    } else if !hasSearchText && communityRows.isEmpty {
                        Text(enabledCommunityStores.isEmpty ?
                             storeLocalized("Activa un catálogo en Mis catálogos para ver sus apps.",
                                            "Enable a catalog in My catalogs to see its apps.") :
                             storeLocalized("Busca una app o ROM de tus tiendas activas.", "Search for an app or ROM in your enabled stores."))
                            .foregroundStyle(.secondary).padding(.vertical, 20)
                    }
                    if bloomEnabled { Button { collections = true } label: {
                        Label(storeLocalized("Colecciones de BloomBox y ports de iPhone", "BloomBox collections and iPhone ports"),
                              systemImage: "square.stack.3d.up")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 48)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
                    } }
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
                // Reserve room after the last card, not below the ScrollView.
                // The live storefront must keep drawing behind Minimal's Dock.
                .padding(.bottom, minimalInset)
            }
            .clipped()
        }
        .foregroundColor(palette.ink)
        .buttonStyle(.plain)
        .background(palette.background.ignoresSafeArea())
        .accessibilityIdentifier("bloombox.native.store")
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(storeLocalized("BLOOMBOX · TIENDAS", "BLOOMBOX · STORES"))
                    .font(.caption.bold()).tracking(0.6).foregroundStyle(.secondary)
                Text("App Store").font(.system(size: 32, weight: .bold)).tracking(-1)
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            Spacer(minLength: 0)
            Button {
                withAnimation(transition) { customScheme = palette.dark ? .light : .dark }
            } label: {
                Image(systemName: "circle.lefthalf.filled").frame(width: 40, height: 40)
                    .background(palette.surface, in: Circle())
            }
            .accessibilityLabel(storeLocalized("Cambiar tema", "Change theme"))
            if embedded {
                BloomBoxProfileAvatar(profile: BloomBoxProfileStore.active, size: 40)
            } else {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 40, height: 40).background(palette.panel, in: Circle())
                }.accessibilityLabel(storeLocalized("Cerrar", "Close"))
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
            TextField(storeLocalized("Buscar apps, juegos y ROMs…", "Search apps, games and ROMs…"), text: $query)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("store.search")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel(storeLocalized("Borrar", "Clear"))
            }
        }
        .padding(.horizontal, 15).frame(height: 49)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(palette.line))
    }

    private var status: String {
        guard accretionEnabled else { return storeLocalized("Accretion apagado", "Accretion off") }
        switch snapshot.state {
        case .cached: return storeLocalized("Accretion · caché", "Accretion · cached")
        case .fresh: return storeLocalized("Accretion · externo", "Accretion · external")
        case .disabled: return storeLocalized("Accretion desactivado", "Accretion disabled")
        case .unavailable: return loading ? storeLocalized("Cargando Accretion…", "Loading Accretion…") :
            storeLocalized("Accretion no disponible", "Accretion unavailable")
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 6) {
            if dynamicType.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    sourceSummary
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        sourceControls
                    }
                }
            } else {
                HStack(spacing: 4) {
                    sourceSummary
                    Spacer(minLength: 2)
                    sourceControls
                }
            }
            if accretionEnabled && !loading && snapshot.state == .cached {
                Text(storeLocalized("Sin conexión con la fuente. Se muestra la última copia válida.",
                               "Source unavailable. Showing the last valid copy.")).foregroundStyle(.secondary)
            }
            if catalog.lastError != nil {
                Text(storeLocalized("No se pudo actualizar BloomBox.", "BloomBox refresh failed.")).foregroundStyle(.secondary)
            }
        }.font(.caption)
    }

    private var sourceSummary: some View {
        HStack(spacing: 8) {
            if accretionEnabled && loading {
                ProgressView().scaleEffect(0.7).frame(width: 11, height: 11).accessibilityHidden(true)
            } else {
                Circle()
                    .fill(accretionEnabled && snapshot.state == .fresh ? Color.green : Color.secondary)
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if accretionEnabled { Text(BloomBoxL10n.isEnglish && index.externalCount == 1 ? "1 app" : "\(index.externalCount) apps").font(.subheadline.bold()) }
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var sourceControls: some View {
        Button { info = true } label: {
            Image(systemName: "info.circle").font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(storeLocalized("Origen", "Source"))
        .accessibilityIdentifier("store.source")
        Button { refreshID += 1 } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(loading || catalog.refreshing)
        .accessibilityLabel(storeLocalized("Actualizar", "Refresh"))
        .accessibilityIdentifier("store.refresh")
        Button { storeActions = true } label: {
            Label(storeLocalized("Tienda", "Store"), systemImage: "plus")
                .font(.subheadline.bold())
                .foregroundColor(palette.dark ? .black : palette.ink)
                .padding(.horizontal, 17)
                .frame(minHeight: 44)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.dark ? .clear : palette.line))
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(storeLocalized("Opciones de tienda", "Store options"))
        .accessibilityIdentifier("store.actions")
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BBStoreFilter.allCases.filter { ($0 != .bloom || bloomEnabled) && ($0 != .accretion || accretionEnabled) }, id: \.self) { option in
                    Button { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { filter = option } } label: {
                        Text(option.label).font(.system(size: 13, weight: .semibold))
                            .foregroundColor(filter == option ? palette.background : palette.ink)
                            .padding(.horizontal, 16).frame(height: 35)
                            .background(filter == option ? palette.ink : palette.surface, in: Capsule())
                    }
                    .accessibilityAddTraits(filter == option ? .isSelected : [])
                    .accessibilityIdentifier("store.filter." + option.rawValue)
                }
            }
        }
    }

    private func hero(_ explore: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(storeLocalized("DESCUBRE MÁS", "DISCOVER MORE")).font(.caption.bold()).opacity(0.72)
            Text(accretionEnabled && index.externalCount >= 2000 ? storeLocalized("Miles de apps.\nUna sola tienda.", "Thousands of apps.\nOne store.") :
                    storeLocalized("Descubre apps.\nUna sola tienda.", "Discover apps.\nOne store."))
                .font(.system(size: 28, weight: .bold)).tracking(-0.8)
            Text(accretionEnabled && index.externalCount > 0 ?
                 (bloomEnabled ? storeLocalized("BloomBox y Accretion · catálogo externo", "BloomBox and Accretion · external catalog") :
                  storeLocalized("Accretion · catálogo externo", "Accretion · external catalog")) :
                 (bloomEnabled ? storeLocalized("Explora la selección de BloomBox.", "Explore the BloomBox collection.") :
                  storeLocalized("Explora Accretion.", "Explore Accretion.")))
                .font(.caption).opacity(0.76)
            Button(action: explore) {
                Label(storeLocalized("Explorar catálogo", "Explore catalog"), systemImage: "arrow.up.right")
                    .font(.footnote.bold()).foregroundColor(.black)
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .foregroundColor(.white).padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) {
            ZStack {
                RoundedRectangle(cornerRadius: 37).fill(Color.white.opacity(0.075))
                    .frame(width: 175, height: 175).offset(x: 44)
                RoundedRectangle(cornerRadius: 32).stroke(Color.white.opacity(0.16))
                    .frame(width: 124, height: 124)
            }.rotationEffect(.degrees(26)).allowsHitTesting(false)
        }
        .background(Color(white: 0.067))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var featured: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(storeLocalized("Para descubrir", "Discover")).font(.title3.bold())
                Spacer()
                Text("BloomBox").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(highlights) { item in
                        Button { selection = item } label: {
                            HStack(spacing: 10) {
                                BBStoreArtwork(url: item.icon, size: 54)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title).font(.headline)
                                    Text(item.categoryName + " · BloomBox").font(.caption2).foregroundStyle(.secondary)
                                }.lineLimit(1)
                            }
                            .padding(13).frame(width: 215, alignment: .leading)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
                        }
                    }
                }
            }
        }
    }

    private var gridHeader: some View {
        HStack {
            Text(discovery ? storeLocalized("Explorar apps", "Explore apps") : "\(visibleResults.count) apps").font(.title3.bold())
            Spacer()
            Menu {
                Button("A–Z") { reverse = false }
                Button("Z–A") { reverse = true }
            } label: {
                Label(reverse ? "Z–A" : "A–Z", systemImage: "arrow.up.arrow.down")
                    .font(.caption.bold()).padding(9).background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var addedStoresShelf: some View {
        let enabled = Set(enabledCommunityStores.map(\.id))
        return VStack(alignment: .leading, spacing: 10) {
            Text(storeLocalized("Mis tiendas", "My stores")).font(.title3.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(addedStoreShelfItems) { store in
                        Button { addedStoreSelection = store } label: {
                            HStack(spacing: 9) {
                                BBCommunityStoreIcon(design: store.catalog.design, size: 40)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: store.catalog.name).font(.subheadline.bold()).lineLimit(2)
                                    Text(enabled.contains(store.id) ? storeLocalized("Activa", "Enabled") :
                                             storeLocalized("Oculta del catálogo general", "Hidden from the main catalog"))
                                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.leading).padding(10).frame(width: 205).frame(minHeight: 68)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14))
                        }.accessibilityIdentifier("store.myStores." + store.id.uuidString)
                    }
                }
            }
        }.accessibilityIdentifier("store.myStores")
    }

    // Keep the interactive search and favorites paths off the UI thread.
    // Never display a snapshot after its source, approval, filters or consent change.
    private struct CatalogQuery: Equatable, Sendable {
        let search: Search
        let enabled: [UUID]
        let saved: [Date]
        let previews: [String]
        let previewIDs: [UUID]
        var pageSize: Int
        let applied: Search?
        let searching, bloom, accretion, accepted: Bool
    }
    private struct CatalogMatches: Sendable {
        let key: CatalogQuery
        let total: Int
        let favorites: [BBCommunityListing]
        let rows: [UnifiedResult]
    }
    @State private var matches: CatalogMatches?
    private var catalogQuery: CatalogQuery? {
        guard minimalTabVisible, hasSearchText || filter == .favorites else { return nil }
        let stores = enabledCommunityStores
        let keys = searchPreviewTaskID
        return CatalogQuery(search: search, enabled: stores.map(\.id), saved: stores.map(\.saved),
                            previews: keys, previewIDs: keys.compactMap { previewSearchCatalogs[$0]?.item.id }, pageSize: limit,
                            applied: appliedSearch, searching: searching, bloom: bloomEnabled,
                            accretion: accretionEnabled, accepted: externalAccepted)
    }

    @MainActor private func refreshMatches() async {
        guard let request = catalogQuery else { matches = nil; return }
        guard !request.searching, request.applied == request.search else { return }
        let enabledCommunityStores = self.enabledCommunityStores
        let previews = previewBatch
        let leases = previewSearchCatalogs
        let visibleResults = self.visibleResults
        let hasSearchText = self.hasSearchText
        let searchingROMs = self.searchingROMs
        let next = try? await BBStoreWork.run(priority: .userInitiated) { () throws -> CatalogMatches in
            let query = request.search.text
            let filter = request.search.filter
            let favoriteIDs = BBStoreFavorites.read(request.search.favorites)
            var prefix = BBSearchPrefix(limit: request.pageSize, reverse: request.search.reverse)
            var stores = [UUID: BBSubscription]()
            var origins = [UUID: BBVerifiedDirectory.Store]()
            func add(_ store: BBSubscription, _ offset: Int) {
                let entry = store.catalog.apps[offset]
                let id: String
                if let origin = origins[store.id] {
                    id = "preview:" + origin.catalogKey + ":" + entry.id
                } else {
                    id = (store.catalog.isROMStore ? "rom:" : "community:") + store.id.uuidString + ":" + entry.id
                    if filter == .favorites && !favoriteIDs.contains(id) { return }
                }
                prefix.add(.init(id: id, title: entry.name, source: store.id, offset: offset))
            }
            for item in enabledCommunityStores { stores[item.id] = item }
            if (filter == .favorites && !favoriteIDs.isEmpty) || (hasSearchText && filter == .all) {
                BBCommunityListing.matching(enabledCommunityStores, query: query, visit: add)
            }
            if hasSearchText {
                if searchingROMs {
                    BBROMSearchResult.matching(query, activeStores: enabledCommunityStores, visit: add)
                }
                for source in previews {
                    try Task.checkCancellation()
                    guard let item = leases[source.catalogKey]?.item else { continue }
                    stores[item.id] = item
                    origins[item.id] = source
                    if item.catalog.isROMStore {
                        BBROMSearchResult.matching(query, activeStores: [item], visit: add)
                    } else {
                        BBCommunityListing.matching([item], query: query, visit: add)
                    }
                }
                for (offset, item) in visibleResults.enumerated() {
                    try Task.checkCancellation()
                    prefix.add(.init(id: "builtin:" + item.id, title: item.title, source: nil, offset: offset))
                }
            }
            var rows = [UnifiedResult]()
            var favorites = [BBCommunityListing]()
            for hit in try prefix.ordered() {
                try Task.checkCancellation()
                guard let id = hit.source else { rows.append(.builtIn(visibleResults[hit.offset])); continue }
                guard let store = stores[id] else { continue }
                let row = BBCommunityListing(store: store, entry: store.catalog.apps[hit.offset])
                if !hasSearchText { favorites.append(row) }
                else if let origin = origins[id] { rows.append(.preview(SearchPreview(source: origin, row: row))) }
                else if store.catalog.isROMStore, let rom = BBROMSearchResult.row(store, offset: hit.offset) {
                    rows.append(.rom(rom))
                } else { rows.append(.community(row)) }
            }
            return CatalogMatches(key: request, total: prefix.total, favorites: favorites, rows: rows)
        }
        guard !Task.isCancelled, request == catalogQuery else { return }
        matches = next
    }

    private func unifiedSearch(_ results: [UnifiedResult], total: Int, loading: Bool) -> some View {
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(storeLocalized("Resultados", "Results") + " · " + String(total)).font(.title3.bold())
                Spacer()
                Button { reverse.toggle() } label: {
                    Label(reverse ? "Z–A" : "A–Z", systemImage: "arrow.up.arrow.down")
                        .font(.caption.bold()).padding(9).background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            ForEach(results.prefix(limit)) { result in
                switch result {
                case .builtIn(let item):
                    Button { selection = item } label: {
                        BBRecommendationLabel(title: item.title, source: item.source, summary: item.summary,
                                              icon: BBStoreArtwork(url: item.icon, size: 62))
                    }
                case .community(let row):
                    Button { communitySelection = row } label: { BBCommunityListingLabel(row: row) }
                case .rom(let result):
                    Button { romSelection = result } label: {
                        BBCommunityListingLabel(row: BBCommunityListing(store: result.item, entry: result.entry),
                                                sourceOverride: result.item.catalog.name + " · " + result.console.name)
                    }
                case .preview(let hit):
                    Button { previewSearchSelection = hit } label: {
                        BBCommunityListingLabel(row: hit.row,
                            sourceOverride: hit.row.store.catalog.name + " · " + storeLocalized("Vista previa", "Preview"))
                    }
                }
            }
            if loading || searching || previewSearchLoading { ProgressView().frame(maxWidth: .infinity) }
            if !loading && !searching && !previewSearchLoading && results.isEmpty {
                Text(storeLocalized("Sin resultados en los catálogos cargados.", "No results in the loaded catalogs."))
                    .foregroundStyle(.secondary).padding(.vertical, 14)
            }
            if total > limit {
                Button { limit += 48 } label: {
                    Text(storeLocalized("Ver más resultados", "Show more results")).font(.subheadline.bold())
                }
            }
            if previewIncomplete && !previewSearchLoading {
                Button(communityText("Reintentar tiendas pendientes", "Retry missing stores",
                                     portuguese: "Tentar lojas pendentes novamente")) { previewRetry += 1 }
            }
            if unaddedSearchStores.count > 6, !previewBatch.isEmpty {
                let first = previewSearchLimit - 5
                let last = first + previewBatch.count - 1
                Text(communityText("Tiendas en vista previa", "Stores in preview", portuguese: "Lojas em prévia")
                     + " · " + String(first) + "–" + String(last) + " / " + String(unaddedSearchStores.count))
                    .font(.caption)
            }
            if previewSearchLimit > 6 {
                Button(communityText("Tiendas anteriores", "Previous stores", portuguese: "Lojas anteriores")) {
                    previewSearchLimit -= 6
                    limit = 48
                }
            }
            if unaddedSearchStores.count > previewSearchLimit {
                Button { previewSearchLimit += 6; limit = 48 } label: {
                    Text(storeLocalized("Buscar en más tiendas aprobadas", "Search more approved stores")).font(.subheadline.bold())
                }.disabled(previewSearchLoading)
            }
        }.accessibilityIdentifier("store.unifiedSearch")
    }

    @ViewBuilder private func grid(hasCommunityFavorites: Bool = false) -> some View {
        let rows = visibleResults
        if searching || (accretionEnabled && loading && rows.isEmpty) {
            ProgressView().frame(maxWidth: .infinity)
        } else if rows.isEmpty {
            if !hasCommunityFavorites {
                Text(storeLocalized("Sin resultados. Prueba otra categoría.", "No results. Try another category."))
                    .foregroundStyle(.secondary).padding(.vertical, 20)
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 134, maximum: 218), spacing: 12)], spacing: 12) {
                ForEach(rows.prefix(limit)) { item in
                    Button { selection = item } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            BBStoreArtwork(url: item.icon, size: 60)
                            Text(item.title).font(.headline).lineLimit(1)
                            Text(item.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                .frame(minHeight: 30, alignment: .top)
                            Spacer(minLength: 0)
                            Text(item.categoryName).font(.caption2).lineLimit(1).foregroundStyle(.secondary)
                            Text(item.source).font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(palette.panel, in: Capsule())
                        }
                        .multilineTextAlignment(.leading)
                        .padding(13).frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(palette.line))
                    }
                    .accessibilityIdentifier("store.entry." + item.id)
                }
            }
            Text("\(min(limit, rows.count)) / \(rows.count)").font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            if rows.count > limit {
                Button { limit += 48 } label: {
                    Text(storeLocalized("Cargar más apps", "Load more apps")).font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 46).background(palette.surface, in: Capsule())
                }
            }
        }
    }
}

struct BBExternalDetails: View {
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @State private var requestedInstall = false
    @State private var checking = false
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    @AppStorage(BBStoreVisibility.accretionHomeKey) private var accretionPreference = true
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    private var allowed: Bool {
        builtInGate.allows(.accretion) && BBExternalStoreConsent.permits(accretionPreference, version: externalVersion)
    }

    private var approved: BloomBoxAppListing? {
        catalog.listings.first { listing in
            guard let url = listing.verifiedGuestIPA, let digest = listing.sha256 else { return false }
            return item.matchesApprovedPackage(url: url, digest: digest, bundleID: listing.bundleID)
        }
    }

    private var warning: String {
        storeLocalized("Origen externo sin verificar. BloomBox no revisó el código ni se hace responsable del funcionamiento. Una app no confiable puede poner en riesgo tus datos.",
                       "Unverified external source. BloomBox has not reviewed the code and takes no responsibility for its operation. Untrusted apps can put your data at risk.")
    }

    @MainActor private func proceed(_ target: URL) async {
        guard allowed, !checking else { return }
        checking = true
        defer { checking = false }
        // The detail may disappear before the transfer or review. Read live
        // preferences and capture the record, not its SwiftUI state.
        let matchesCurrentSource: @MainActor @Sendable (URL) async -> Bool = { [item, builtInGate] target in
            guard await builtInGate.permitsDownload(.accretion) else { return false }
            let snapshot = await BBStoreRepository.shared.offline()
            let defaults = UserDefaults.standard
            let enabled = defaults.object(forKey: BBStoreVisibility.accretionHomeKey) as? Bool ?? true
            let consent = defaults.integer(forKey: BBExternalStoreConsent.key)
            return !Task.isCancelled && builtInGate.allows(.accretion) &&
                BBExternalStoreConsent.permits(enabled, version: consent) && snapshot.rows.contains {
                    $0.id == item.id && $0.version == item.version && $0.origin == target &&
                    $0.bundle == item.bundle && $0.publisherDigest == item.publisherDigest
                }
        }
        guard await matchesCurrentSource(target), miniImporter != nil,
              BBPublicFetch.valid(target) || (BBDriveROMSource(target) != nil && BBPublicFetch.validWebPage(target)),
              item.publisherDigest != "invalid" else { failed = true; return }
        miniRequest = .init(page: target, name: item.title, bundle: item.bundle, digest: item.publisherDigest,
                            directKind: BBMiniDownloadKind.iOSDownload(target),
                            artwork: item.icon.map { .storeURL($0) },
                            stillAllowed: { await matchesCurrentSource(target) })
    }

    let item: BBStoreRecord
    var offersOriginNavigation = true
    var closeSheet: (() -> Void)? = nil
    @State private var originPresented = false
    @State private var sourceCount: Int?
    @State private var originRows: [BBStoreRecord] = []
    @State private var originSelection: String?
    @State private var detailBackdrop = BBInstallationArtworkColor.fallback
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bbMiniImport) private var miniImporter
    @State private var miniRequest: BBMiniDownloadRequest?
    @State private var confirm = false
    @State private var failed = false
    private var palette: BBStorePalette { BBStorePalette(dark: true) }

    private func close() { if let closeSheet { closeSheet() } else { dismiss() } }

    private var browserAction: (() -> Void)? {
        guard allowed, miniImporter != nil, item.origin?.host != nil else { return nil }
        return {
            requestedInstall = false
            confirm = true
        }
    }

    var body: some View {
        BBInstallationPresentation(title: item.title, author: item.author, iconURL: item.icon,
                                   close: close, onBackdropChange: { detailBackdrop = $0 },
                                   appHeader: BBAppDetailHeader(category: item.categoryName, version: item.version ?? "—",
                                       status: storeLocalized("Sin probar", "Untested"),
                                       source: storeLocalized("Externo", "External"), favoriteID: allowed ? item.id : nil,
                                       openDownload: browserAction, downloadBusy: checking || miniRequest != nil)) {
                if allowed, let target = item.origin, let host = target.host,
                   miniImporter != nil && BBPublicFetch.valid(target) && item.publisherDigest != "invalid" {
                    BBInstallSlide(domain: host, installationStyle: true, detailStyle: true, busy: checking || miniRequest != nil) {
                        requestedInstall = true
                        confirm = true
                    }
                    .disabled(checking)
                }
                BBInstallationOrigin(name: "Accretion", subtitle: storeLocalized("Tienda externa", "External store") +
                                     (sourceCount.map { " · \($0) apps" } ?? ""),
                                     canOpen: offersOriginNavigation && allowed, action: { originPresented = true }, appDetailStyle: true) {
                    Image(systemName: "square.stack.3d.up.fill")
                }.accessibilityIdentifier("store.external.origin")
                if allowed, let host = item.origin?.host { BBAppDetailDomain(host: host) }
                BBAppDetailWarning(message: warning)
                if allowed, BBSigner.current == .bari, BBSigner.supported,
                   builtInGate.allows(.bloomBox), let listing = approved,
                   let id = listing.bundleID, id == item.bundle,
                   let page = BloomProviderPage.catalog(id) {
                    BloomCatalogPageLink(url: page)
                }
                if allowed { externalReviewActions }
                if allowed && !item.screenshots.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(Array(item.screenshots.enumerated()), id: \.offset) { _, url in
                                BBStoreArtwork(url: url, size: 158, screenshot: true)
                            }
                        }
                    }
                }
                Text(storeLocalized("Acerca de esta app", "About this app")).font(.headline)
                Text(item.summary.isEmpty ? storeLocalized("Sin descripción", "No description") : item.summary)
                    .font(.subheadline).lineSpacing(4).foregroundStyle(.secondary)
                if !item.bundle.isEmpty { Text(item.bundle).font(.caption.monospaced()).textSelection(.enabled) }
        }
        .buttonStyle(.plain)
        .foregroundColor(palette.ink)
        .task {
            let snapshot = await BBStoreRepository.shared.offline()
            guard !Task.isCancelled else { return }
            if snapshot.state != .unavailable { sourceCount = snapshot.rows.count; originRows = snapshot.rows }
        }
        .sheet(isPresented: $originPresented, onDismiss: { originSelection = nil }) {
            if allowed {
                BBInstallationCatalogNavigation(selected: originSelection != nil) {

                    BBStoreOriginCatalog(store: BBOriginCatalogStore(id: "accretion", name: "Accretion",
                        provenance: storeLocalized("Tienda externa sin verificar", "Unverified external store"), warning: warning),
                        items: originRows.map { BBOriginCatalogItem(id: $0.id, name: $0.title, category: $0.categoryName) },
                        backdrop: detailBackdrop, onBack: { originPresented = false },
                        onSelect: { originSelection = $0 },
                        storeIcon: { Image(systemName: "square.stack.3d.up.fill") },
                        appIcon: { row in BBStoreArtwork(url: originRows.first(where: { $0.id == row.id })?.icon, size: 48) })
                } detail: {
                    if let id = originSelection, let selected = originRows.first(where: { $0.id == id }) {
                    BBExternalDetails(item: selected, offersOriginNavigation: false,
                                      closeSheet: { originSelection = nil })
                    }
                }
            }
        }
        .bbMiniDownload($miniRequest) { close() }
        .onChange(of: allowed) { value in if !value { confirm = false; miniRequest = nil; originPresented = false; close() } }
        .confirmationDialog("Accretion · " + (item.origin?.host ?? "—"),
                            isPresented: $confirm, titleVisibility: .visible) {
            if allowed, let target = item.origin {
                Button(requestedInstall ? storeLocalized("Instalar bajo mi responsabilidad", "Install at my own risk")
                                        : storeLocalized("Ver descarga bajo mi responsabilidad", "View download at my own risk"),
                       role: .destructive) {
                    Task { await proceed(target) }
                }
            }
            Button(storeLocalized("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(storeLocalized("Fuente externa sin revisar. BloomBox no revisó el código ni se hace responsable del funcionamiento de la app. Una app no confiable puede poner en riesgo tus datos.",
                                "Unreviewed external source. BloomBox has not reviewed the code and takes no responsibility for how this app works. An untrusted app may put your data at risk.") +
                (requestedInstall ? "" : storeLocalized(" La descarga se abrirá dentro de BloomBox.", " The download will open inside BloomBox.")))
        }
    }

    @ViewBuilder private var externalReviewActions: some View {
        if let target = item.origin, target.host != nil, miniImporter != nil,
           approved == nil && BBPackage.isReviewCandidate(target) {
            DisclosureGroup(storeLocalized("Solo revisar sin instalar", "Review without installing")) {
                BBPackageReview(target: target, source: "Accretion", expectedBundle: item.bundle,
                                publisherHash: item.publisherDigest, snapshotID: item.id, builtInSource: .accretion)
            }.font(.caption)
        }
        if failed || item.origin == nil {
            Text(storeLocalized("Enlace de origen no disponible.", "Source link unavailable."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

}

struct BBStoreDetailMetric: View {
    let value: String
    let label: String
    let palette: BBStorePalette

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.footnote.bold()).lineLimit(2).minimumScaleFactor(0.8)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - External catalog opt-in

private struct BBExternalStoreNotice: View {
    static var risks: String {
        storeLocalized(
            "Estas tiendas y sus apps son de terceros. BloomBox no revisa cada descarga ni puede garantizar cómo se usarán tus datos. Una app no confiable puede pedir acceso a información personal, recopilarla o dañar tus archivos. Revisa el origen y los permisos. Continúa solo si estás de acuerdo con asumir esos riesgos.",
            "These stores and apps are provided by third parties. BloomBox does not review every download or guarantee how your data is used. Untrusted apps may request access to personal information, collect it, or damage your files. Check the source and permissions. Proceed only if you agree to take those risks.")
    }

    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(storeLocalized("Tiendas externas", "External stores"), systemImage: "shield.lefthalf.filled")
                .font(.headline)
            Text(storeLocalized("Lee el aviso de privacidad y riesgos para usar catálogos de terceros.",
                                "Read the privacy and risk notice to use third-party catalogs."))
                .font(.subheadline).foregroundStyle(.secondary)
            Button(action: action) {
                Text(storeLocalized("Activar tiendas externas", "Enable external stores"))
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityIdentifier("store.external.optIn")
    }
}

private struct BBStoreChoiceCard: View {
    let title: String
    let type: String
    let symbol: String
    let colors: [Color]
    let count: Int?
    @Binding var enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Toggle(isOn: $enabled) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .leading) {
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: symbol)
                        .font(.system(size: 35, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.leading, 16)
                }
                .frame(height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 15))
                .accessibilityHidden(true)
                Text(title).font(.title3.bold())
                Text(type + " · " + (count.map { $0 == 1 ? "1 app" : "\($0) apps" }
                                     ?? storeLocalized("Conteo no disponible", "Count unavailable")))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .combine)
        }
        .toggleStyle(BBStoreHomeSwitchStyle())
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.76), value: enabled)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct BBWizardStoreChoice: View {
    @Binding var bloom: Bool
    @Binding var accretion: Bool
    @Binding var acknowledged: Bool
    let isPreview: Bool
    let tint: Color
    let onBack: () -> Void
    let onNext: () -> Void

    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    @State private var externalCount: Int?
    @State private var notice = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("08 / 09").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(storeLocalized("¡Elijamos unas tiendas!", "Let’s pick some stores!"))
                    .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(storeLocalized("Cambia tu selección cuando quieras en Administrar tiendas.",
                                    "Change your selection anytime in Manage stores."))
                    .font(.subheadline).foregroundStyle(.secondary)
                BBStoreChoiceCard(title: "BloomBox", type: storeLocalized("Catálogo de BloomBox", "BloomBox catalog"),
                                  symbol: "sparkle", colors: [.indigo, .purple],
                                  count: catalog.lastSync != nil || !catalog.listings.isEmpty ? catalog.listings.count : nil,
                                  enabled: $bloom).disabled(!builtInGate.allows(.bloomBox))
                BBStoreChoiceCard(title: "Accretion", type: storeLocalized("Tienda externa", "External store"),
                                  symbol: "circle.hexagongrid.fill", colors: [.indigo, .blue],
                                  count: externalCount, enabled: Binding(get: { accretion }, set: { enabled in
                    if !enabled { accretion = false }
                    else if acknowledged { accretion = true }
                    else { notice = true }
                })).disabled(!builtInGate.allows(.accretion))
                if !isPreview {
                    BBApprovedStoreSwitches(onConsent: { acknowledged = true })
                }
                Button(action: onNext) {
                    Text(storeLocalized("Continuar", "Continue")).font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).tint(tint)
                Button(storeLocalized("Atrás", "Back"), action: onBack)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.padding(22)
        }
        .alert(storeLocalized("Aviso de privacidad y riesgos", "Privacy and risk notice"), isPresented: $notice) {
            Button(storeLocalized("Entiendo y acepto los riesgos", "I understand and accept the risks")) {
                acknowledged = true
                accretion = true
            }
            Button(storeLocalized("Ahora no", "Not now"), role: .cancel) {}
        } message: { Text(BBExternalStoreNotice.risks) }
        .task {
            let local = await BBStoreRepository.shared.offline()
            if !Task.isCancelled { updateCount(local) }
            if !isPreview && builtInGate.allows(.bloomBox) { await catalog.refreshIfNeeded() }
        }
        .task(id: accretion) {
            guard !isPreview, accretion, acknowledged, builtInGate.allows(.accretion) else { return }
            let latest = await BBStoreRepository.shared.refresh()
            if !Task.isCancelled { updateCount(latest) }
        }
        .accessibilityIdentifier("wizard.storeChoice")
    }

    private func updateCount(_ snapshot: BBStoreRepository.Snapshot) {
        switch snapshot.state {
        case .cached, .fresh, .disabled: externalCount = snapshot.rows.count
        case .unavailable: break
        }
    }
}

private struct BBExternalStoreOptInSheet: View {
    let savedAccretion: Bool
    let accept: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var accretion = false
    @State private var count: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(storeLocalized("Aviso de privacidad y riesgos", "Privacy and risk notice"))
                    .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(BBExternalStoreNotice.risks).foregroundStyle(.secondary)
                BBStoreChoiceCard(title: "Accretion", type: storeLocalized("Tienda externa", "External store"),
                                  symbol: "circle.hexagongrid.fill", colors: [.indigo, .blue],
                                  count: count, enabled: $accretion)
                Text(storeLocalized("Puedes aceptar sin activar Accretion y elegir otras tiendas después.",
                                    "You can accept without enabling Accretion and choose other stores later."))
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    accept(accretion)
                    dismiss()
                } label: {
                    Text(storeLocalized("Entiendo y acepto los riesgos", "I understand and accept the risks"))
                        .multilineTextAlignment(.center).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent)
                Button(storeLocalized("Ahora no", "Not now")) { dismiss() }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.padding(22)
        }
        .onAppear { accretion = savedAccretion }
        .task {
            let local = await BBStoreRepository.shared.offline()
            guard !Task.isCancelled else { return }
            if local.state != .unavailable { count = local.rows.count }
        }
        .accessibilityIdentifier("store.external.agreement")
    }
}

/// The signed directory is first-party metadata. Publisher catalogs are
/// contacted only after a person explicitly opts in and enables that store.
private struct BBApprovedStoreSwitches: View {
    var onConsent: () -> Void = {}
    @AppStorage(BBExternalStoreConsent.key) private var consent = 0
    @AppStorage(BBStoreVisibility.pausedKey) private var legacyPaused = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
    @State private var directory: [BBVerifiedDirectory.Store] = []
    @State private var saved: [BBSubscription] = []
    @State private var edit: Task<Void, Never>?
    @State private var pendingConsent: BBVerifiedDirectory.Store?
    @State private var failed = false
    @State private var limit = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let recommended = directory.filter(\.featured)
            let others = directory.filter { !$0.featured }
            if !recommended.isEmpty {
                Text(storeLocalized("Recomendadas", "Recommended")).font(.headline)
                ForEach(recommended) { row($0) }
            }
            if !others.isEmpty {
                Text(storeLocalized("Otras tiendas aprobadas", "Other approved stores")).font(.headline)
                ForEach(others.prefix(limit)) { row($0) }
                if others.count > limit {
                    Button(storeLocalized("Ver más", "Show more")) { limit += 12 }
                }
            }
        }
        .task {
            saved = await BBCommunityCache.shared.list()
            directory = await BBVerifiedDirectory.shared.cached()
            directory = await BBVerifiedDirectory.shared.refresh(force: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedDirectoryUpdated)) { _ in
            Task { @MainActor in directory = await BBVerifiedDirectory.shared.cached() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
            Task { @MainActor in saved = await BBCommunityCache.shared.list() }
        }
        .onDisappear { edit?.cancel() }
        .alert(storeLocalized("Aviso de privacidad y riesgos", "Privacy and risk notice"),
               isPresented: Binding(get: { pendingConsent != nil }, set: { if !$0 { pendingConsent = nil } }),
               presenting: pendingConsent) { store in
            Button(storeLocalized("Entiendo y acepto los riesgos", "I understand and accept the risks")) {
                pendingConsent = nil
                consent = BBExternalStoreConsent.currentVersion
                onConsent()
                change(store, enabled: true)
            }
            Button(storeLocalized("Cancelar", "Cancel"), role: .cancel) { pendingConsent = nil }
        } message: { _ in Text(BBExternalStoreNotice.risks) }
        .alert(storeLocalized("No se pudo activar la tienda", "Could not enable store"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(storeLocalized("Comprueba la conexión, que la tienda siga aprobada y que tengas espacio para otra tienda.",
                                "Check your connection, that the store is still approved and that you have room for another store."))
        }
    }

    private func existing(_ store: BBVerifiedDirectory.Store) -> BBSubscription? {
        saved.first { $0.radarOrigin?.catalogKey == store.catalogKey }
    }

    private func row(_ store: BBVerifiedDirectory.Store) -> some View {
        Toggle(isOn: Binding(get: {
            guard let current = existing(store), BBExternalStoreConsent.accepted(consent) else { return false }
            return BBStoreVisibility.onHome(current, overrides: BBStoreVisibility.overrides(homeOverrides),
                                            legacyPaused: BBStoreVisibility.paused(legacyPaused))
        }, set: { enabled in
            if enabled && !BBExternalStoreConsent.accepted(consent) { pendingConsent = store }
            else { change(store, enabled: enabled) }
        })) {
            Label(store.name, systemImage: store.featured ? "star.fill" : "storefront")
        }
        .disabled(edit != nil)
    }

    @MainActor private func change(_ store: BBVerifiedDirectory.Store, enabled: Bool) {
        guard edit == nil else { return }
        if !enabled {
            if let current = existing(store) {
                homeOverrides = BBStoreVisibility.settingHome(current.id, enabled: false, in: homeOverrides)
            }
            return
        }
        edit = Task { @MainActor in
            defer { edit = nil }
            do {
                _ = await BBVerifiedDirectory.shared.refresh()
                let item = try await BBVerifiedDirectory.shared.catalog(store, preview: false)
                try Task.checkCancellation()
                try await BBCommunityCache.shared.addReviewedRadar(item, store: store)
                saved = await BBCommunityCache.shared.list()
                guard let current = existing(store), !Task.isCancelled else { return }
                homeOverrides = BBStoreVisibility.settingHome(current.id, enabled: true, in: homeOverrides)
                NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

// MARK: - Shared app installation presentation (UI only)
// Uses the existing bounded artwork loader. Never fetches a package or starts an install.
@MainActor
private enum BBInstallationArtworkColor {
    static let fallback = UIColor(red: 31.0/255, green: 19.0/255, blue: 20.0/255, alpha: 1)
    static let cache: NSCache<NSObject, UIColor> = {
        let cache = NSCache<NSObject, UIColor>()
        cache.countLimit = 128
        return cache
    }()

    private static let accentCache: NSCache<NSObject, UIColor> = {
        let cache = NSCache<NSObject, UIColor>()
        cache.countLimit = 128
        return cache
    }()

    static func accent(for image: UIImage?, key: NSObject) -> UIColor {
        if let cached = accentCache.object(forKey: key) { return cached }
        guard let image = image?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return fallback }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
            return true
        }
        guard drew else { return fallback }
        var weight = 0.0, red = 0.0, green = 0.0, blue = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3])
            guard alpha >= 128 else { continue }
            let r = min(1, Double(pixels[index]) / alpha)
            let g = min(1, Double(pixels[index + 1]) / alpha)
            let b = min(1, Double(pixels[index + 2]) / alpha)
            let high = max(r, max(g, b)), low = min(r, min(g, b))
            let chroma = high - low
            guard chroma >= 0.12, high >= 0.12 else { continue }
            let relevance = chroma * chroma * chroma * alpha / 255
            weight += relevance
            red += r * relevance; green += g * relevance; blue += b * relevance
        }
        guard weight > 0 else {
            accentCache.setObject(fallback, forKey: key)
            return fallback
        }
        let r = red / weight, g = green / weight, b = blue / weight
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        func contrasts(_ scale: Double) -> Bool {
            let luminance = 0.2126 * linear(r * scale) + 0.7152 * linear(g * scale) + 0.0722 * linear(b * scale)
            return 1.05 / (luminance + 0.05) >= 4.5
        }
        var scale = 1.0
        if !contrasts(scale) {
            var low = 0.0, high = 1.0
            for _ in 0..<16 {
                let middle = (low + high) / 2
                if contrasts(middle) { low = middle } else { high = middle }
            }
            scale = low
        }
        let color = UIColor(red: CGFloat(r * scale), green: CGFloat(g * scale), blue: CGFloat(b * scale), alpha: 1)
        accentCache.setObject(color, forKey: key)
        return color
    }

    static func color(for image: UIImage?, key: NSObject) -> UIColor {
        if let hit = cache.object(forKey: key) { return hit }
        guard let cg = image?.cgImage else { return fallback }
        // A tiny, alpha-aware area sample; computed once per artwork identity, not per frame.
        var bytes = [UInt8](repeating: 0, count: 8 * 8 * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 8, height: 8,
                bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return true
        }
        guard drawn else { return fallback }
        var red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            red += Double(bytes[offset]); green += Double(bytes[offset + 1])
            blue += Double(bytes[offset + 2]); alpha += Double(bytes[offset + 3])
        }
        guard alpha > 0 else { return fallback }
        let average = UIColor(red: CGFloat(red / alpha), green: CGFloat(green / alpha),
                              blue: CGFloat(blue / alpha), alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, opacity: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &opacity)
        let result = saturation < 0.08 || brightness < 0.03 ? fallback :
            UIColor(hue: hue, saturation: min(0.55, saturation), brightness: min(0.20, brightness), alpha: 1)
        cache.setObject(result, forKey: key)
        return result
    }
}

struct BBInstallationHeading: View {
    let title: String
    let close: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Capsule().fill(Color.white.opacity(0.30)).frame(width: 36, height: 5)
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                Color.clear.frame(width: 40, height: 40).accessibilityHidden(true)
                Text(title).font(.system(size: 16, weight: .medium)).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                        .frame(width: 40, height: 40).background(Color.white.opacity(0.08), in: Circle())
                }.accessibilityLabel(storeLocalized("Cerrar", "Close"))
            }
        }
    }
}

struct BBInstallationChip: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 6) {
            Text(value).font(.footnote.bold()).multilineTextAlignment(.center).lineLimit(3)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 66).padding(.horizontal, 6).padding(.vertical, 8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct BBInstallationOrigin<Icon: View>: View {
    let name: String
    let subtitle: String
    let canOpen: Bool
    let action: () -> Void
    var appDetailStyle = false
    @ViewBuilder let icon: () -> Icon
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Group {
                    if appDetailStyle { Image(systemName: "square.stack.3d.up").font(.system(size: 20)) }
                    else { icon() }
                }
                    .frame(width: appDetailStyle ? 40 : 42, height: appDetailStyle ? 40 : 42)
                    .background(Color.white.opacity(appDetailStyle ? 0.12 : 0.08), in: Circle())
                    .accessibilityHidden(true)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if canOpen {
                    Text(storeLocalized("Catálogo", "Catalog"))
                        .font((appDetailStyle ? Font.subheadline : .caption).weight(.medium))
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
            }
            .padding(.horizontal, appDetailStyle ? 12 : 14)
            .padding(.vertical, appDetailStyle ? 8 : 14)
            .frame(maxWidth: .infinity, minHeight: appDetailStyle ? 64 : nil, alignment: .leading)
            .background(appDetailStyle ? Color.black.opacity(0.38) : Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: appDetailStyle ? 22 : 20))
            .overlay {
                if appDetailStyle {
                    RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.08)).allowsHitTesting(false)
                }
            }
        }.disabled(!canOpen).buttonStyle(.plain)
    }
}

// App-only storefront layout. ROMs keep their existing presentation.
struct BBAppDetailHeader {
    let category: String
    let version: String
    let status: String
    let source: String
    var favoriteID: String? = nil
    var openDownload: (() -> Void)? = nil
    var downloadBusy = false
}

private struct BBAppDetailSheetCorners: Shape {
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight],
                          cornerRadii: CGSize(width: 32, height: 32)).cgPath)
    }
}

struct BBAppDetailDomain: View {
    let host: String
    var body: some View {
        Label(host, systemImage: "link")
            .font(.subheadline)
            .foregroundStyle(Color(white: 0.75))
            .frame(minHeight: 24)
            .padding(.leading, 8)
            .textSelection(.enabled)
    }
}

struct BBAppDetailWarning: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(Color(red: 240.0 / 255, green: 162.0 / 255, blue: 74.0 / 255))
            .padding(.vertical, 12).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 38.0 / 255, green: 26.0 / 255, blue: 12.0 / 255),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

struct BBInstallationPresentation<Content: View>: View {
    let title: String
    let author: String
    var iconURL: URL? = nil
    var iconData: Data? = nil
    var fallbackSymbol = "app.dashed"
    let close: () -> Void
    var onBackdropChange: ((UIColor) -> Void)? = nil
    var appHeader: BBAppDetailHeader? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var artwork: UIImage?
    @State private var backdrop = BBInstallationArtworkColor.fallback
    @State private var accent = BBInstallationArtworkColor.fallback

    private var heroTint: Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        backdrop.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(uiColor: UIColor(hue: hue, saturation: min(0.55, saturation),
                                     brightness: min(0.42, max(0.28, brightness * 2)), alpha: 1))
    }
    private var artworkKey: NSObject {
        if let iconData { return iconData as NSData }
        return (iconURL?.absoluteString ?? "missing") as NSString
    }

    private var legacyDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                BBInstallationHeading(title: title, close: close)
                ZStack {
                    LinearGradient(colors: [heroTint, Color(uiColor: backdrop), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Group {
                        if let artwork { Image(uiImage: artwork).resizable().scaledToFill() }
                        else { Image(systemName: fallbackSymbol).resizable().scaledToFit().padding(24) }
                    }
                    .frame(width: 100, height: 100)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity).frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                if !author.isEmpty {
                    Text(author).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                content()
            }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
    }

    private func appDetail(_ header: BBAppDetailHeader) -> some View {
        ScrollView {
            VStack(spacing: -40) {
                appCover(header)
                VStack(alignment: .leading, spacing: 14) {
                    appTitle(header.category)
                    HStack(alignment: .top, spacing: 8) {
                        appMetric(header.version, storeLocalized("Versión", "Version"), "tag")
                        appMetric(header.status, storeLocalized("Estado", "Status"), "shield")
                        appMetric(header.source, storeLocalized("Origen", "Source"), "globe")
                    }
                    .padding(.horizontal, 6)
                    content()
                }
                .padding(.horizontal, 16)
                .padding(.top, 26).padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    let shape = BBAppDetailSheetCorners()
                    shape.fill(LinearGradient(stops: [
                        .init(color: sheetTint, location: 0),
                        .init(color: Self.sheetBase, location: 0.62),
                        .init(color: Self.sheetBase, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        shape.stroke(Color.white.opacity(0.14), lineWidth: 2)
                            .mask(alignment: .top) {
                                LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 35).frame(maxHeight: .infinity, alignment: .top)
                            }
                            .clipShape(shape)
                    }
                }
                .overlay(alignment: .top) {
                    Capsule().fill(Color.white.opacity(0.55)).frame(width: 56, height: 4)
                        .padding(.top, 8).accessibilityHidden(true).allowsHitTesting(false)
                }
                .zIndex(1)
            }
        }
    }

    private static var sheetBase: Color { Color(red: 11.0 / 255, green: 9.0 / 255, blue: 9.0 / 255) }

    private var sheetTint: Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard accent.getRed(&r, green: &g, blue: &b, alpha: &a) else { return Self.sheetBase }
        return Color(red: Double(r) * 0.62 + (11.0 / 255) * 0.38,
                     green: Double(g) * 0.62 + (9.0 / 255) * 0.38,
                     blue: Double(b) * 0.62 + (9.0 / 255) * 0.38)
    }

    private func appCover(_ header: BBAppDetailHeader) -> some View {
        GeometryReader { proxy in
            let artSize = max(720, proxy.size.width)
            let tint = Color(uiColor: accent)
            ZStack(alignment: .top) {
                Self.sheetBase
                if let artwork {
                    Image(uiImage: artwork).resizable().scaledToFill()
                        .frame(width: artSize, height: artSize)
                        .clipped().saturation(1.1).blur(radius: 8)
                        .position(x: proxy.size.width / 2, y: 185)
                        .accessibilityHidden(true)
                }
                LinearGradient(stops: [.init(color: tint.opacity(0.60), location: 0),
                                       .init(color: tint.opacity(0.42), location: 0.55),
                                       .init(color: tint.opacity(0.75), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                Group {
                    if let artwork { Image(uiImage: artwork).resizable().scaledToFill() }
                    else { Image(systemName: fallbackSymbol).resizable().scaledToFit().padding(38) }
                }
                .frame(width: 168, height: 168)
                .background(tint, in: RoundedRectangle(cornerRadius: 38, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
                .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 14)
                .position(x: proxy.size.width / 2, y: 190)
                .accessibilityHidden(true)
                HStack(spacing: 8) {
                    coverButton("chevron.left", storeLocalized("Volver", "Back"), action: close)
                    Spacer()
                    if let open = header.openDownload {
                        coverButton("arrow.up.right", storeLocalized("Ver descarga en el navegador", "View download in browser"), action: open)
                            .disabled(header.downloadBusy)
                            .accessibilityIdentifier("store.detail.browser")
                    }
                    if let id = header.favoriteID {
                        BBStoreSave(id: id, installationStyle: true, coverStyle: true)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 24)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .frame(height: 420)
    }

    private func coverButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.40), in: Circle())
        }
        .accessibilityLabel(label)
    }

    private func appTitle(_ category: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Text(author.isEmpty ? storeLocalized("Desarrollador desconocido", "Unknown developer") : author)
                    .font(.subheadline).foregroundStyle(Color(white: 0.77))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            Text(category).font(.system(size: 14)).lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
                .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.35)) }
        }
        .padding(.horizontal, 6)
    }

    private func appMetric(_ value: String, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(value, systemImage: symbol).font(.system(size: 16, weight: .medium))
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(label).font(.footnote).foregroundStyle(Color(white: 0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        Group {
            if let appHeader { appDetail(appHeader).environment(\.colorScheme, .dark) }
            else { legacyDetail }
        }
        .foregroundStyle(.white).buttonStyle(.plain).tint(.white)
        .background {
            if appHeader != nil { Self.sheetBase.ignoresSafeArea() }
            else {
            LinearGradient(stops: [.init(color: Color(uiColor: backdrop), location: 0),
                                   .init(color: .black, location: 0.65)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.hidden)
        // Native bottom safe-area/home indicator is deliberately not recreated.
        .task(id: artworkKey) {
            artwork = nil
            let loaded: UIImage?
            if let iconData { loaded = await BBStoreImages.shared.communityIcon(iconData) }
            else if let iconURL { loaded = await BBStoreImages.shared.thumbnail(iconURL, pixels: 240) }
            else { loaded = nil }
            guard !Task.isCancelled else { return }
            artwork = loaded
            let color = BBInstallationArtworkColor.color(for: loaded, key: artworkKey)
            let nextAccent = appHeader == nil ? nil : BBInstallationArtworkColor.accent(for: loaded, key: artworkKey)
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) {
                backdrop = color
                if let nextAccent { accent = nextAccent }
            }
            onBackdropChange?(color)
        }
    }
}

// Keep catalog search, category and scroll state alive while inspecting an app.
// The selected detail occupies the same sheet; closing it reveals the prior catalog.
struct BBInstallationCatalogNavigation<Catalog: View, Detail: View>: View {
    let selected: Bool
    @ViewBuilder let catalog: () -> Catalog
    @ViewBuilder let detail: () -> Detail
    var body: some View {
        ZStack {
            catalog().opacity(selected ? 0 : 1)
                .allowsHitTesting(!selected).accessibilityHidden(selected)
            if selected { detail().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
}

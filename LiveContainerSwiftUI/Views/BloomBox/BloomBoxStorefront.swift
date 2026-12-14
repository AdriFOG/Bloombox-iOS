import SwiftUI

private func storeLocalized(_ spanish: String, _ english: String) -> String {
    BloomBoxL10n.isEnglish ? english : spanish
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
    @AppStorage("BloomBox.Store.Favorites.v1") private var data = Data()
    private var favorites: Set<String> { BBStoreFavorites.read(data) }

    var body: some View {
        let saved = favorites.contains(id)
        Button {
            data = BBStoreFavorites.toggle(id, in: data)
        } label: {
            Label(saved ? storeLocalized("Guardada", "Saved") : storeLocalized("Guardar", "Save"),
                  systemImage: saved ? "heart.fill" : "heart")
                .font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 46)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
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

    @AppStorage(BBStoreVisibility.bloomKey) private var bloomEnabled = true

    var body: some View {
        if let focusedListingID, bloomEnabled {
            curated(.init(focusedListingID: focusedListingID, openSources: openSources))
        } else {
            BBStoreFront(curated: curated, embedded: embedded, minimalInset: minimalInset, openSources: openSources)
        }
    }
}

struct BBStoreManagement: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @AppStorage("BloomBox.Store.ExternalSuggestions") private var suggestions = true
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomEnabled = true
    @AppStorage(BBStoreVisibility.accretionKey) private var accretionEnabled = true
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @State private var communityStores: [BBSubscription] = []
    @State private var communityRevision = 0
    @AppStorage("BloomBox.Store.Favorites.v1") private var saved = Data()
    @State private var snapshot = BBStoreRepository.Snapshot(rows: [], state: .unavailable)
    @State private var refreshing = false

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Toggle("BloomBox · \(catalog.listings.count)", isOn: $bloomEnabled)
                    if let sync = catalog.lastSync {
                        Text(sync, style: .relative).foregroundStyle(.secondary)
                    }
                    if catalog.lastError != nil {
                        Text(storeLocalized("No se pudo actualizar BloomBox.", "BloomBox refresh failed."))
                    }
                    Toggle("Accretion · \(snapshot.rows.count)", isOn: $accretionEnabled)
                    Text(sourceStatus).font(.footnote).foregroundStyle(.secondary)
                    Button(storeLocalized("Actualizar catálogos", "Refresh catalogs")) {
                        refreshing = true
                        Task { @MainActor in
                            defer { refreshing = false }
                            if bloomEnabled { await catalog.refreshIfNeeded(force: true) }
                            if accretionEnabled {
                                let updated = await BBStoreRepository.shared.refresh()
                                snapshot = updated
                                NotificationCenter.default.post(name: Notification.Name("BloomBoxManagedCatalog"), object: updated)
                                NotificationCenter.default.post(name: Notification.Name("BloomBoxStoreSnapshotChanged"), object: nil)
                            }
                        }
                    }.disabled(refreshing || catalog.refreshing || (!bloomEnabled && !accretionEnabled))
                    if refreshing { ProgressView() }
                } header: { Text(storeLocalized("Catálogos", "Catalogs")) }
                Section {
                    if communityStores.isEmpty {
                        Text(storeLocalized("No has añadido tiendas externas.", "No external stores added yet."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(communityStores) { item in
                        Toggle(isOn: Binding(
                            get: { !BBStoreVisibility.paused(pausedStores).contains(item.id) },
                            set: { pausedStores = BBStoreVisibility.setting(item.id, enabled: $0, in: pausedStores) }
                        )) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.catalog.name)
                                Text(storeLocalized("Externa sin verificar", "Unverified external") + " · \(item.catalog.apps.count)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("store.manage.source." + item.id.uuidString)
                    }
                } header: { Text(storeLocalized("Mis tiendas externas", "My external stores")) }
                  footer: {
                    Text(storeLocalized("Apagar oculta las apps en Tiendas e Inicio sin quitar la fuente ni desinstalar nada.",
                                        "Turning a store off hides its apps in Stores and Home without removing the source or uninstalling anything."))
                }
                Section {
                    Toggle(storeLocalized("Mostrar Accretion en Inicio", "Show Accretion on Home"), isOn: $suggestions)
                        .disabled(!accretionEnabled)
                    Text(storeLocalized("Favoritos guardados", "Saved favorites") + " · \(BBStoreFavorites.read(saved).count)")
                } footer: {
                    Text(storeLocalized("Accretion es una fuente externa sin revisar. Las sugerencias se eligen al azar.",
                                        "Accretion is an unreviewed external source. Suggestions are selected at random."))
                }
            }
            .navigationTitle(storeLocalized("Administrar tienda", "Manage store"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(storeLocalized("Listo", "Done")) { dismiss() }
                }
            }
            .task { snapshot = await BBStoreRepository.shared.offline() }
            .task(id: communityRevision) {
                let stores = await BBCommunityCache.shared.list()
                if !Task.isCancelled { communityStores = stores }
            }
            .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
                communityRevision += 1
            }
        }.navigationViewStyle(.stack)
    }

    private var sourceStatus: String {
        if !accretionEnabled { return storeLocalized("Fuente desactivada", "Source disabled") }
        switch snapshot.state {
        case .fresh: return storeLocalized("Actualizado", "Up to date")
        case .cached: return storeLocalized("Copia local", "Cached copy")
        case .disabled: return storeLocalized("Fuente desactivada", "Source disabled")
        case .unavailable: return storeLocalized("Sin copia disponible", "No copy available")
        }
    }
}

private struct BBStoreFront: View {
    let curated: (BBStoreCuratedRoute) -> AnyView
    let embedded: Bool
    let minimalInset: CGFloat
    let openSources: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("BloomBox.Store.Favorites.v1") private var saved = Data()
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @State private var snapshot = BBStoreRepository.Snapshot(rows: [], state: .unavailable)
    @State private var index = BBStoreIndex(curated: [], external: [])
    @State private var results: [BBStoreRecord] = []
    @State private var highlights: [BBStoreRecord] = []
    @State private var indexRevision = 0
    @State private var sourceRevision = 0
    @State private var refreshID = 0
    @State private var loading = true
    @State private var searching = true
    @State private var query = ""
    @State private var filter = BBStoreFilter.all
    @State private var reverse = false
    @State private var limit = 48
    @State private var selection: BBStoreRecord?
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomEnabled = true
    @AppStorage(BBStoreVisibility.accretionKey) private var accretionEnabled = true
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @State private var community = false
    @State private var communityStores: [BBSubscription] = []
    @State private var communityRevision = 0
    @State private var communityLimit = 12
    @State private var communitySelection: BBCommunityListing?
    @State private var collections = false
    @State private var info = false
    @State private var customScheme: ColorScheme?
    private var palette: BBStorePalette { BBStorePalette(dark: (customScheme ?? scheme) == .dark) }
    private var discovery: Bool { filter == .all && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var transition: Animation? { reduceMotion ? nil : .easeOut(duration: 0.3) }

    private struct Search: Equatable {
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
        store
            .environment(\.colorScheme, customScheme ?? scheme)
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BloomBox.StoreImportReady"))) { _ in
                selection = nil
                if !embedded { dismiss() }
            }
            .sheet(item: $selection) { item in
                if item.external {
                    BBExternalDetails(item: item).preferredColorScheme(customScheme)
                } else {
                    curated(.init(focusedListingID: String(item.id.dropFirst(6)), openSources: openSources))
                        .preferredColorScheme(customScheme)
                }
            }
            .sheet(isPresented: $community) { BBCommunityView() }
            .sheet(item: $communitySelection) { BBCommunityListingSheet(row: $0).preferredColorScheme(customScheme) }
            .onReceive(NotificationCenter.default.publisher(for: .bloomBoxCommunitySubscriptionsChanged)) { _ in
                communityRevision += 1
            }
            .onChange(of: query) { _ in communityLimit = 12 }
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
                guard let updated = note.object as? BBStoreRepository.Snapshot else { return }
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
                }
                sourceRevision += 1
                refreshID += 1
            }
            .onChange(of: pausedStores) { data in
                if let row = communitySelection, BBStoreVisibility.paused(data).contains(row.store.id) {
                    communitySelection = nil
                }
            }
            .onReceive(catalog.$listings) { _ in sourceRevision += 1 }
            .task(id: sourceRevision) { await rebuild() }
            .task(id: search) { await runSearch(search) }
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
        guard !Task.isCancelled else { return }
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
        guard !Task.isCancelled else { return }
        index = updated
        highlights = Array(local.filter(\.featured).prefix(8))
        if highlights.isEmpty { highlights = Array(local.prefix(6)) }
        indexRevision += 1
    }

    @MainActor private func runSearch(_ request: Search) async {
        searching = true
        if !request.text.isEmpty { try? await Task.sleep(nanoseconds: 140_000_000) }
        guard !Task.isCancelled else { return }
        let current = index
        let found = await Task.detached(priority: .userInitiated) {
            current.results(request.text, filter: request.filter,
                            favorites: BBStoreFavorites.read(request.favorites), reverse: request.reverse)
        }.value
        guard !Task.isCancelled, request == search else { return }
        results = found
        limit = 48
        searching = false
    }

    private var store: some View {
        let paused = BBStoreVisibility.paused(pausedStores)
        let available = communityStores.filter { !paused.contains($0.id) }
        let communityRows = filter == .all ? BBCommunityListing.matching(available, query: query, reverse: reverse) : []
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    searchBar
                    sources
                    Button { community = true } label: {
                        Label(storeLocalized("Tiendas externas", "External stores"), systemImage: "folder.badge.plus")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14))
                    }.accessibilityIdentifier("store.community")
                    chips
                    if !communityRows.isEmpty { communityListings(communityRows) }
                    if discovery {
                        hero { withAnimation(transition) { proxy.scrollTo("store.grid", anchor: .top) } }
                        if bloomEnabled && !highlights.isEmpty { featured }
                    }
                    gridHeader.id("store.grid")
                    VStack(spacing: 12) { grid(hasCommunityMatches: !communityRows.isEmpty) }
                        .id(filter)
                        .transition(.opacity)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: filter)
                    if bloomEnabled { Button { collections = true } label: {
                        Label(storeLocalized("Colecciones de BloomBox y ports de iPhone", "BloomBox collections and iPhone ports"),
                              systemImage: "square.stack.3d.up")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 48)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
                    } }
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
            }
            .clipped()
        }
        .foregroundColor(palette.ink)
        .buttonStyle(.plain)
        .padding(.bottom, minimalInset)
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
            TextField(storeLocalized("Buscar aplicaciones, juegos…", "Search apps, games…"), text: $query)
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
        if !accretionEnabled { return storeLocalized("Accretion desactivado", "Accretion disabled") }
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
            HStack(spacing: 6) {
                if loading { ProgressView().scaleEffect(0.7) }
                else { Circle().fill(snapshot.state == .fresh ? Color.green : Color.secondary).frame(width: 7, height: 7) }
                Text("\(index.externalCount) apps").bold()
                Text(status).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button { info = true } label: {
                    Label(storeLocalized("Origen", "Source"), systemImage: "info.circle").font(.caption.bold())
                }
                Button { refreshID += 1 } label: { Image(systemName: "arrow.clockwise").padding(4) }
                    .disabled(loading || catalog.refreshing)
                    .accessibilityLabel(storeLocalized("Actualizar", "Refresh"))
            }
            if !loading && snapshot.state == .cached {
                Text(storeLocalized("Sin conexión con la fuente. Se muestra la última copia válida.",
                               "Source unavailable. Showing the last valid copy.")).foregroundStyle(.secondary)
            }
            if catalog.lastError != nil {
                Text(storeLocalized("No se pudo actualizar BloomBox.", "BloomBox refresh failed.")).foregroundStyle(.secondary)
            }
        }.font(.caption)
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
            Text(index.records.count >= 2000 ? storeLocalized("Miles de apps.\nUna sola tienda.", "Thousands of apps.\nOne store.") :
                    storeLocalized("Descubre apps.\nUna sola tienda.", "Discover apps.\nOne store."))
                .font(.system(size: 28, weight: .bold)).tracking(-0.8)
            Text(index.externalCount > 0 ? storeLocalized("BloomBox y Accretion · catálogo externo", "BloomBox and Accretion · external catalog") :
                    storeLocalized("Explora la selección de BloomBox.", "Explore the BloomBox collection."))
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

    private var visibleResults: [BBStoreRecord] {
        results.filter { $0.external ? accretionEnabled : bloomEnabled }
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

    private func communityListings(_ rows: [BBCommunityListing]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(storeLocalized("Apps de tus tiendas", "Apps from your stores")).font(.title3.bold())
            Text(storeLocalized("Tiendas externas sin verificar", "Unverified external stores"))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(rows.prefix(communityLimit)) { row in
                Button { communitySelection = row } label: { BBCommunityListingLabel(row: row) }
            }
            if rows.count > communityLimit {
                Button { communityLimit += 12 } label: {
                    Text(storeLocalized("Ver más apps externas", "Show more external apps")).font(.subheadline.bold())
                }
            }
        }
        .accessibilityIdentifier("store.community.listings")
    }

    @ViewBuilder private func grid(hasCommunityMatches: Bool) -> some View {
        let rows = visibleResults
        if searching || (accretionEnabled && loading && rows.isEmpty) {
            ProgressView().frame(maxWidth: .infinity)
        } else if rows.isEmpty {
            Text(hasCommunityMatches ?
                 storeLocalized("Sin coincidencias en el catálogo general.", "No matches in the main catalog.") :
                 storeLocalized("Sin resultados. Prueba otra búsqueda o categoría.", "No results. Try another search or category."))
                .foregroundStyle(.secondary).padding(.vertical, 20)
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

    private var approved: BloomBoxAppListing? {
        catalog.listings.first { listing in
            guard let url = listing.verifiedGuestIPA, let digest = listing.sha256 else { return false }
            return item.matchesApprovedPackage(url: url, digest: digest, bundleID: listing.bundleID)
        }
    }

    @State private var transferring = false
    private var warning: String {
        storeLocalized("Accretion · Origen externo sin verificar. BloomBox no revisó el código ni se hace responsable del funcionamiento. Una app no confiable puede poner en riesgo tus datos.",
                       "Accretion · Unverified external source. BloomBox has not reviewed the code and takes no responsibility for its operation. Untrusted apps can put your data at risk.")
    }

    @MainActor private func proceed(_ target: URL, install: Bool) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let snapshot = await BBStoreRepository.shared.offline()
        guard !Task.isCancelled, snapshot.rows.contains(where: {
            $0.id == item.id && $0.origin == target && $0.publisherDigest == item.publisherDigest
        }) else { failed = true; return }
        if install {
            guard let listing = approved else { failed = true; return }
            dismiss()
            DispatchQueue.main.async { listing.requestGuestInstall() }
        } else {
            openURL(target) { accepted in failed = !accepted }
        }
    }

    let item: BBStoreRecord
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @State private var confirm = false
    @State private var failed = false
    private var palette: BBStorePalette { BBStorePalette(dark: scheme == .dark) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").frame(width: 36, height: 36)
                            .background(palette.panel, in: Circle())
                    }.disabled(transferring).accessibilityLabel(storeLocalized("Cerrar", "Close"))
                }
                HStack(spacing: 14) {
                    BBStoreArtwork(url: item.icon, size: 75)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.title2.bold())
                        Text([item.author, item.categoryName].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    metric(item.version ?? "—", storeLocalized("Versión", "Version"))
                    metric("Accretion", storeLocalized("Origen", "Source"))
                    metric(storeLocalized("Sin probar", "Untested"), storeLocalized("Estado", "Status"))
                }
                externalActions
                if !item.screenshots.isEmpty {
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
                Text(item.bundle).font(.caption.monospaced()).textSelection(.enabled)
            }.padding(22)
        }
        .buttonStyle(.plain)
        .foregroundColor(palette.ink)
        .background(palette.background.ignoresSafeArea())
        .interactiveDismissDisabled(transferring)
        .confirmationDialog("Accretion · " + (item.origin?.host ?? "—"),
                            isPresented: $confirm, titleVisibility: .visible) {
            if let target = item.origin {
                Button(requestedInstall ? storeLocalized("Instalar bajo mi responsabilidad", "Install at my own risk")
                                        : storeLocalized("Ver descarga bajo mi responsabilidad", "View download at my own risk"),
                       role: .destructive) {
                    let install = requestedInstall
                    Task { await proceed(target, install: install) }
                }
            }
            Button(storeLocalized("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(storeLocalized("Fuente externa sin revisar. BloomBox no revisó el código ni se hace responsable del funcionamiento de la app. Una app no confiable puede poner en riesgo tus datos.",
                                "Unreviewed external source. BloomBox has not reviewed the code and takes no responsibility for how this app works. An untrusted app may put your data at risk.") +
                (requestedInstall ? "" : storeLocalized(" El navegador puede redirigirte o iniciar la descarga.", " Your browser may redirect or start downloading.")))
        }
    }

    @ViewBuilder private var externalActions: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let target = item.origin, let host = target.host {
                Text(verbatim: host).font(.subheadline.bold()).textSelection(.enabled)
                Text(warning).font(.footnote).foregroundStyle(.secondary)
                if approved != nil {
                    BBInstallSlide(domain: host) {
                        requestedInstall = true
                        confirm = true
                    }
                    .disabled(checking)
                } else if BBPublicFetch.valid(target) {
                    BBStoreImportPanel(item: item, origin: target, busy: $transferring)
                        .id(item.id)
                }
                if !transferring {
                    HStack {
                        BBStoreSave(id: item.id)
                        Spacer()
                        Button {
                            requestedInstall = false
                            confirm = true
                        } label: {
                            Label(storeLocalized("Ver descarga", "View download"), systemImage: "arrow.up.right")
                                .font(.subheadline.bold()).frame(minHeight: 44)
                        }
                        .disabled(checking)
                        .accessibilityIdentifier("store.external.confirm")
                    }
                    if approved == nil && BBPackage.isReviewCandidate(target) {
                        DisclosureGroup(storeLocalized("Solo revisar sin instalar", "Review without installing")) {
                            BBPackageReview(target: target, source: "Accretion", expectedBundle: item.bundle,
                                            publisherHash: item.publisherDigest, snapshotID: item.id)
                        }.font(.caption)
                    }
                }
            } else { BBStoreSave(id: item.id) }
            if failed || item.origin == nil {
                Text(storeLocalized("Enlace de origen no disponible.", "Source link unavailable."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        BBStoreDetailMetric(value: value, label: label, palette: palette)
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

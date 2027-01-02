import SwiftUI
import UIKit
import UniformTypeIdentifiers

func communityText(_ spanish: String, _ english: String) -> String {
    BloomBoxL10n.pick(spanish, english, useEnglish: BloomBoxL10n.isEnglish)
}

func communityText(_ spanish: String, _ english: String, portuguese: String) -> String {
    BloomBoxL10n.isBrazilianPortuguese ? portuguese : communityText(spanish, english)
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

struct BBUnavailableStoreRow: View {
    let id: UUID
    let reload: () -> Void
    @State private var confirm = false
    @State private var failed = false
    @State private var removing = false

    var body: some View {
        VStack(alignment: .leading) {
            Text(communityText("Catálogo no disponible. Revisa el espacio o elimina la copia dañada.",
                               "Catalog unavailable. Check storage or remove the damaged copy.",
                               portuguese: "Catálogo indisponível. Confira o espaço ou remova a cópia danificada."))
            Text(verbatim: id.uuidString).font(.caption)
            Button(communityText("Reintentar", "Retry", portuguese: "Tentar novamente"), action: reload)
                .buttonStyle(.borderless)
            Button(communityText("Quitar tienda", "Remove store", portuguese: "Remover loja"), role: .destructive) {
                confirm = true
            }.buttonStyle(.borderless)
        }
        .disabled(removing)
        .alert(communityText("¿Quitar esta copia?", "Remove this copy?", portuguese: "Remover esta cópia?"),
               isPresented: $confirm) {
            Button(communityText("Quitar", "Remove", portuguese: "Remover"), role: .destructive) {
                removing = true
                Task { @MainActor in
                    defer { removing = false }
                    do { try await BBCommunityRemoval.remove(id); reload() }
                    catch { failed = true }
                }
            }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: { Text(id.uuidString + "\n\n" + BBCommunityRemoval.warning) }
        .alert(communityText("No se pudo quitar la tienda", "Could not remove store", portuguese: "Não foi possível remover a loja"),
               isPresented: $failed) { Button("OK") {} }
    }
}

struct BBCommunityView: View {
    // The native host owns the separate AltStore source browser.
    // Portable community views only emit a navigation intent.
    let openExternalSources: (() -> Void)?
    let externalDirectory: (() -> AnyView)?
    init(openExternalSources: (() -> Void)? = nil, externalDirectory: (() -> AnyView)? = nil) {
        self.openExternalSources = openExternalSources
        self.externalDirectory = externalDirectory
    }
    @AppStorage(BBStoreVisibility.bloomKey) private var builtinBloom = true
    @AppStorage(BBStoreVisibility.accretionHomeKey) private var builtinAccretion = true
    @ObservedObject private var builtinGate = BBBuiltInStoreGate.shared
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
    @State private var items: [BBSubscription] = []
    @State private var unavailable: [UUID] = []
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
                    Label(communityText("Fuentes sin verificar. JSON hasta 100 fichas y 256 KiB. BloomStore hasta 10 000 fichas y 16 MiB.",
                                        "Unverified sources. JSON up to 100 listings and 256 KiB. BloomStore up to 10,000 listings and 16 MiB.",
                                        portuguese: "Fontes não verificadas. JSON até 100 itens e 256 KiB. BloomStore até 10.000 itens e 16 MiB."),
                          systemImage: "exclamationmark.triangle")
                        .textCase(nil)
                }
                Section {
                    Toggle(isOn: Binding(get: { builtinGate.allows(.bloomBox) && builtinBloom },
                                         set: { builtinBloom = $0 })) {
                        Label("BloomBox Store", systemImage: "shippingbox.fill")
                    }.disabled(!builtinGate.allows(.bloomBox))
                    Toggle(isOn: Binding(get: { externalAccepted && builtinGate.allows(.accretion) && builtinAccretion },
                                         set: { builtinAccretion = $0 })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Accretion", systemImage: "link")
                            Text(communityText("Sin verificar", "Unverified", portuguese: "Não verificada"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!externalAccepted || !builtinGate.allows(.accretion))
                } header: {
                    Text(communityText("Catálogos integrados", "Built-in catalogs", portuguese: "Catálogos integrados"))
                }
                if let externalDirectory { externalDirectory() }
                if let openExternalSources {
                    Section {
                        Button(action: openExternalSources) {
                            HStack(spacing: 12) {
                                Image(systemName: "link.badge.plus")
                                    .font(.title2)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(communityText("Fuentes iOS disponibles", "Available iOS sources",
                                                       portuguese: "Fontes iOS disponíveis")).font(.headline)
                                    Text(communityText("Ver catálogos externos disponibles para añadir",
                                                       "Browse external catalogs available to add",
                                                       portuguese: "Ver catálogos externos disponíveis para adicionar"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .disabled(busy || draft != nil)
                        .accessibilityIdentifier("store.community.externalSources")
                    } header: {
                        Text(communityText("Catálogos externos", "External catalogs",
                                           portuguese: "Catálogos externos"))
                    } footer: {
                        Text(communityText("Son fuentes independientes sin verificar. Añádelas individualmente.",
                                           "Independent, unverified sources. Add them individually.",
                                           portuguese: "Fontes independentes não verificadas. Adicione-as individualmente."))
                    }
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
                    let isNew = !items.contains { $0.id == draft.id }
                    Section {
                        info(draft)
                        if let archive = draft.catalog.archive {
                            Text("BloomStore · " + communityText("Revisión", "Revision", portuguese: "Revisão") + " " + String(archive.revision))
                            if let source = draft.source { Text(verbatim: source.absoluteString).font(.caption) }
                        }
                        Text(domains(draft)).font(.caption).textSelection(.enabled)
                        if isNew {
                            Text(communityText("Al guardar, esta tienda aparecerá en Inicio y Tiendas. No se instalará nada.",
                                               "Saving this store will show it in Home and Stores. Nothing will be installed.",
                                               portuguese: "Ao salvar, esta loja aparecerá no Início e em Lojas. Nada será instalado."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        let migrating = draft.migrationDigest != nil
                        if migrating {
                            Text(communityText("Reemplazará el JSON local. Se conservan favoritos y visibilidad. El archivo original no cambia.",
                                               "Replaces the local JSON. Favorites and visibility are kept. The original file is unchanged.",
                                               portuguese: "Substitui o JSON local e mantém favoritos e visibilidade. O arquivo original não muda."))
                        }
                        Button(migrating ? communityText("Confirmar migración", "Confirm migration", portuguese: "Confirmar migração")
                               : isNew ? communityText("Guardar y activar", "Save and enable", portuguese: "Salvar e ativar")
                               : communityText("Guardar cambios", "Save changes", portuguese: "Salvar alterações")) {
                            run {
                                try Task.checkCancellation()
                                guard externalAccepted else { throw BBPublicFetch.Failure.origin }
                                if migrating { try await cache.save(draft, reviewedMigration: true) }
                                else { try await cache.save(draft, activateNew: isNew) }
                                try await reloadInventory()
                                NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
                                self.draft = nil
                                guard items.contains(where: { $0.id == draft.id }) else { message = inventoryError; return }
                                address = ""
                                if isNew, let saved = items.first(where: { $0.id == draft.id }),
                                   BBStoreVisibility.onHome(saved, overrides: BBStoreVisibility.overrides(homeOverrides),
                                                            legacyPaused: BBStoreVisibility.paused(pausedStores)) {
                                    message = communityText("Tienda añadida y activada. Puedes desactivarla en Mis catálogos.",
                                                            "Store added and enabled. You can turn it off in My catalogs.",
                                                            portuguese: "Loja adicionada e ativada. Você pode desativá-la em Meus catálogos.")
                                }
                            }
                        }
                        Button(communityText("Cancelar", "Cancel"), role: .cancel) { self.draft = nil }
                    } header: {
                        Text(communityText("Confirmar tienda y dominios", "Confirm store and domains"))
                    }.disabled(busy)
                }
                Section {
                    ForEach(unavailable, id: \.self) { id in
                        BBUnavailableStoreRow(id: id) {
                            run { try await reloadInventory() }
                        }
                    }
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
            .fileImporter(isPresented: $files, allowedContentTypes: [.json, .bloomStoreCatalog]) { result in
                guard case .success(let file) = result else { return }
                run {
                    let local = items.filter { $0.source == nil }
                    let candidate = try await BBStoreWork.run(priority: .utility) {
                        let access = file.startAccessingSecurityScopedResource()
                        defer { if access { file.stopAccessingSecurityScopedResource() } }
                        return try BBSubscription.localCopy(file, existing: local)
                    }
                    try Task.checkCancellation()
                    draft = candidate
                }
            }
            .confirmationDialog(communityText("¿Consultar este catálogo externo?", "Fetch this external catalog?"),
                isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
                titleVisibility: .visible, presenting: request) { url in
                Button(communityText("Consultar catálogo", "Fetch catalog", portuguese: "Consultar catálogo")) {
                    run {
                        let candidate = try await cache.fetch(url, previous: previous)
                        try Task.checkCancellation()
                        guard externalAccepted else { return }
                        draft = candidate
                    }
                }
                Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
            } message: { url in Text(url.absoluteString) }
            .alert(communityText("¿Quitar tienda?", "Remove store?"),
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing) { item in
                Button(communityText("Quitar", "Remove"), role: .destructive) {
                    run {
                        try await BBCommunityRemoval.remove(item.id)
                        try await reloadInventory()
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
            Task { @MainActor in run { try await reloadInventory() } }
        }
        .task {
            guard externalAccepted else { dismiss(); return }
            do { try await reloadInventory() } catch { message = inventoryError }
            recommendedStores = await BBVerifiedDirectory.shared.cached()
            guard !Task.isCancelled, externalAccepted else { return }
            // Always recheck the published directory when opening Stores;
            // a removed recommendation must not remain solely due to throttling.
            recommendedStores = await BBVerifiedDirectory.shared.refresh(force: true)
        }
        .onChange(of: externalAccepted) { accepted in
            if !accepted { job?.cancel(); dismiss() }
        }
        .onDisappear { job?.cancel() }
    }

    private var inventoryError: String {
        communityText("No se pudo abrir el catálogo. Revisa el espacio o elimina la copia dañada.",
                      "Could not open the catalog. Check storage or remove the damaged copy.",
                      portuguese: "Não foi possível abrir o catálogo. Confira o espaço ou remova a cópia danificada.")
    }

    @MainActor private func reloadInventory() async throws {
        let snapshot = try await cache.snapshot()
        try Task.checkCancellation()
        items = snapshot.items
        unavailable = snapshot.unavailable
    }

    private var addStoreCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(communityText("Añadir tienda", "Add store")).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            TextField(communityText("Enlace JSON o .bstore", "JSON or .bstore link", portuguese: "Link JSON ou .bstore"), text: $address)
                .accessibilityLabel(communityText("URL HTTPS del catálogo", "HTTPS catalog URL", portuguese: "URL HTTPS do catálogo"))
                .autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL)
                .padding(.horizontal, 14).frame(minHeight: 45)
                .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.2)))
            Button {
                previous = nil
                do { request = try BBCommunityCatalog.link(address, feed: true) }
                catch {
                    message = communityText("Usa un enlace HTTPS público .json o .bstore sin parámetros.",
                                            "Use a public HTTPS .json or .bstore link without parameters.",
                                            portuguese: "Use um link HTTPS público .json ou .bstore sem parâmetros.")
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
                                            "Import or refresh failed. Check connectivity, format and limits. The last valid copy is retained.",
                                            portuguese: "Falha ao importar ou atualizar. Confira a rede, o formato e os limites. A última cópia válida foi mantida.")
                }
            }
        }
    }

    private func domains(_ draft: BBSubscription) -> String {
        var hosts = Set(draft.catalog.apps.compactMap { $0.page.host })
        if let design = draft.catalog.design {
            for app in design.apps {
                if let raw = app.romURL, let host = URL(string: raw)?.host { hosts.insert(host) }
            }
            for link in design.creatorLinks ?? [] {
                if let host = URL(string: link.address)?.host { hosts.insert(host) }
            }
        }
        return hosts.sorted().joined(separator: " · ")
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
    var radarStore: BBVerifiedDirectory.Store? = nil
    var offersOriginNavigation = true
    var closeSheet: (() -> Void)? = nil
    var reviewActions: AnyView? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bbMiniImport) private var miniImporter
    @State private var miniRequest: BBMiniDownloadRequest?
    @State private var confirm = false
    @State private var pending: URL?
    @State private var failed = false
    @State private var originStore: BBSubscription?
    @State private var originSelection: String?
    @State private var detailBackdrop = UIColor(red: 31.0/255, green: 19.0/255, blue: 20.0/255, alpha: 1)
    @State private var originUnavailable = false
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }

    private var warning: String {
        communityText("Tienda externa sin revisar. BloomBox no ha revisado esta app.",
                      "Unreviewed external store. BloomBox has not reviewed this app.")
    }

    private var detailWarning: String {
        communityText("Origen externo sin verificar. BloomBox no revisó el código ni se hace responsable del funcionamiento. Una app no confiable puede poner en riesgo tus datos.",
                      "Unverified external source. BloomBox has not reviewed the code and takes no responsibility for its operation. Untrusted apps can put your data at risk.")
    }

    private var browserAction: (() -> Void)? {
        guard row.downloadPage?.host != nil else { return nil }
        return { requestDownload() }
    }

    private func requestDownload() {
        failed = false
        confirm = true
    }

    private func close() { if let closeSheet { closeSheet() } else { dismiss() } }

    var body: some View {
        let category = row.store.catalog.design?.categories.first(where: { $0.id == row.designApp?.category })?.name
            ?? communityText("Sin categoría", "Uncategorized")
        BBInstallationPresentation(title: row.entry.name, author: row.store.catalog.author,
                                   iconData: row.designApp?.iconJPEG,
                                   fallbackSymbol: row.designApp?.icon.rawValue ?? "cube.fill", close: close,
                                   onBackdropChange: { detailBackdrop = $0 },
                                   appHeader: BBAppDetailHeader(category: category, version: row.entry.version,
                                       status: communityText("Sin revisar", "Unreviewed"),
                                       source: communityText("Externo", "External"), favoriteID: "community:" + row.id,
                                       openDownload: browserAction, downloadBusy: pending != nil || miniRequest != nil)) {
                if let host = row.downloadPage?.host, miniImporter != nil && externalAccepted {
                    BBInstallSlide(domain: host, installationStyle: true, detailStyle: true,
                                   busy: pending != nil || miniRequest != nil, action: requestDownload)
                }
                BBInstallationOrigin(name: row.store.catalog.name,
                                     subtitle: communityText("Tienda externa", "External store") + " · \(row.store.catalog.apps.count) apps",
                                     canOpen: externalAccepted && offersOriginNavigation, action: showOrigin, appDetailStyle: true) {
                    BBCommunityStoreIcon(design: row.store.catalog.design, size: 42)
                }.accessibilityIdentifier("store.community.app.openOrigin")
                if let host = row.downloadPage?.host { BBAppDetailDomain(host: host) }
                BBAppDetailWarning(message: detailWarning)
                if let reviewActions { reviewActions }
                if failed {
                    Text(communityText("No se pudo abrir la página.", "Could not open this page.")).font(.footnote)
                }
                if row.downloadPage?.host == nil {
                    Text(communityText("Enlace de descarga no disponible.", "Download link unavailable."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text(communityText("Acerca de esta app", "About this app")).font(.headline)
                Text(verbatim: row.summary ?? communityText("Sin descripción", "No description"))
                    .font(.subheadline).lineSpacing(4).foregroundStyle(.secondary)
        }

        .accessibilityIdentifier("store.community.app." + row.id)
        .confirmationDialog(communityText("¿Abrir descarga en BloomBox?", "Open download in BloomBox?"),
                            isPresented: $confirm, titleVisibility: .visible, presenting: row.downloadPage) { page in
            Button(communityText("Abrir mininavegador", "Open mini browser")) { pending = page }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: { page in
            Text(verbatim: page.absoluteString + "\n" + warning + " " +
                communityText("Revisa el origen antes de descargar.", "Check the source before downloading."))
        }
        .bbMiniDownload($miniRequest) { close() }
        .sheet(item: $originStore, onDismiss: { originSelection = nil }) { store in
            if externalAccepted {
                BBInstallationCatalogNavigation(selected: originSelection != nil) {

                    BBStoreOriginCatalog(store: BBOriginCatalogStore(id: store.id.uuidString, name: store.catalog.name,
                        provenance: communityText("Tienda externa sin verificar", "Unverified external store"), warning: warning),
                        items: store.catalog.apps.map { entry in
                            let app = store.catalog.metadata(entry.id)
                            let category = store.catalog.design?.categories.first { $0.id == app?.category }?.name
                            return BBOriginCatalogItem(id: entry.id, name: entry.name,
                                category: category ?? communityText("Sin categoría", "Uncategorized"))
                        }, backdrop: detailBackdrop, onBack: { originStore = nil }, onSelect: { originSelection = $0 },
                        storeIcon: { BBCommunityStoreIcon(design: store.catalog.design, size: 42) },
                        appIcon: { item in BBCommunityAppIcon(app: store.catalog.listing(item.id), size: 48) })
                } detail: {
                    if let id = originSelection, let entry = store.catalog.apps.first(where: { $0.id == id }) {
                    BBCommunityListingSheet(row: BBCommunityListing(store: store, entry: entry),
                        radarStore: radarStore, offersOriginNavigation: false, closeSheet: { originSelection = nil })
                    }
                }
            }
        }
        .alert(communityText("La tienda de origen no está disponible", "The source store is unavailable"),
               isPresented: $originUnavailable) {
            Button(communityText("Aceptar", "OK"), role: .cancel) {}
        }
        .onChange(of: externalAccepted) { accepted in
            if !accepted { pending = nil; miniRequest = nil; confirm = false; originStore = nil; close() }
        }
        .task(id: pending) {
            guard externalAccepted, let page = pending else { return }
            defer { pending = nil }
            guard await row.store.permitsTransfer(preview: radarStore) else { failed = true; return }
            let valid = await Task.detached(priority: .utility) {
                (try? BBPublicFetch.address(page.host ?? "")) != nil
            }.value
            guard !Task.isCancelled, externalAccepted else { return }
            guard valid, page == row.downloadPage else { failed = true; return }
            guard miniImporter != nil, BBPublicFetch.validWebPage(page) else { failed = true; return }
            miniRequest = .init(page: page, name: row.entry.name,
                                directKind: BBPublicFetch.valid(page) ? BBMiniDownloadKind.infer(url: page) : nil,
                                artwork: row.designApp?.iconJPEG.map { .storeImage($0) },
                                stillAllowed: { [store = row.store, preview = radarStore] in
                                    await store.permitsTransfer(preview: preview)
                                })
        }
    }

    @MainActor private func showOrigin() {
        Task { @MainActor in
            guard externalAccepted else { return }
            let stores = await BBCommunityCache.shared.list()
            guard externalAccepted else { return }
            let current: BBSubscription
            if let saved = stores.first(where: { $0.id == row.store.id }) { current = saved }
            else if let radarStore,
                    let preview = try? await BBVerifiedDirectory.shared.catalog(radarStore, preview: false) {
                guard externalAccepted else { return }
                current = preview
            } else { originUnavailable = true; return }
            if let radar = current.radarOrigin {
                let available = await BBVerifiedDirectory.shared.cached()
                guard externalAccepted, available.contains(where: { $0.catalogKey == radar.catalogKey }) else {
                    originUnavailable = externalAccepted
                    return
                }
            }
            originStore = current
        }
    }

}

struct BBROMSearchResult: Identifiable, Sendable {
    let item: BBSubscription
    let entry: BBCommunityCatalog.Entry
    let console: BBStoreDraft.Category
    var id: String { item.id.uuidString + ":" + entry.id }

    static func matching(_ query: String, activeStores: [BBSubscription]) -> [Self] {
        var matches: [Self] = []
        matching(query, activeStores: activeStores) { item, offset in
            if let result = Self.row(item, offset: offset) { matches.append(result) }
        }
        return matches
    }

    static func row(_ item: BBSubscription, offset: Int) -> Self? {
        guard let design = item.catalog.design,
              let console = design.categories.first(where: { $0.id == design.apps[offset].category }) else { return nil }
        return Self(item: item, entry: item.catalog.apps[offset], console: console)
    }

    static func matching(_ query: String, activeStores: [BBSubscription], visit: (BBSubscription, Int) -> Void) {
        let terms = query.split(whereSeparator: \.isWhitespace)
        for item in activeStores {
            guard item.catalog.isROMStore, let design = item.catalog.design else { continue }
            for (offset, entry) in item.catalog.apps.enumerated() {
                if Task.isCancelled { return }
                let app = design.apps[offset]
                guard let console = design.categories.first(where: { $0.id == app.category }) else { continue }
                let suffix = design.directROM(app, console: console)?.pathExtension ?? ""
                let fields = [entry.name, entry.description, console.name, console.id,
                              suffix, item.catalog.name, item.catalog.author]
                if terms.allSatisfy({ term in
                    fields.contains { $0.range(of: String(term), options: [.caseInsensitive, .diacriticInsensitive]) != nil }
                }) {
                    visit(item, offset)
                }
            }
        }
    }
}

struct BBCommunityDetail: View {
    let item: BBSubscription
    var focusedEntryID: String? = nil
    var closeSheet: (() -> Void)? = nil
    var radarStore: BBVerifiedDirectory.Store? = nil
    var returnToROMCatalog: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var closeSymbol: String { closeSheet == nil ? "chevron.left" : "xmark" }

    private func close() {
        if let closeSheet { closeSheet() } else { dismiss() }
    }

    @Environment(\.openURL) private var openURL
    @Environment(\.bbMiniImport) private var miniImporter
    @State private var miniRequest: BBMiniDownloadRequest?
    @State private var target: URL?
    @State private var failed = false
    @State private var checking = false
    @State private var console: String?
    @State private var selectedROM: BBCommunityCatalog.Entry?
    @State private var showROMOrigin = false
    @State private var radarSaved = false
    @State private var radarVerified = false
    @State private var confirmRadarSave = false
    @State private var savingRadar = false
    @State private var radarSaveFailed = false
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAccepted: Bool { BBExternalStoreConsent.accepted(externalVersion) }

    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency

    var body: some View {
        Group {
            if let focusedEntryID,
               let entry = item.catalog.apps.first(where: { $0.id == focusedEntryID }) {
                if item.catalog.isROMStore {
                    romDetail(entry)
                } else {
                    BBCommunityListingSheet(row: BBCommunityListing(store: item, entry: entry), radarStore: radarStore,
                        closeSheet: close, reviewActions: radarStore == nil ? nil : AnyView(radarPreviewActions))
                }
            } else {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let design = item.catalog.design {
                    BBCommunityBanner(design: design, large: true, close: close, closeSymbol: closeSymbol, radarVerified: radarVerified)
                    if let links = design.creatorLinks, !links.isEmpty { creatorButtons(links) }
                } else {
                    BBCommunityRoundControl(symbol: closeSymbol, inverse: false, action: close)
                    HStack {
                        BBCommunityStoreIcon(design: nil, size: 66)
                        VStack(alignment: .leading) {
                            Text(item.catalog.name).font(.title.bold())
                            Text(item.catalog.author).foregroundStyle(.secondary)
                            BBStoreVerificationBadge(verified: radarVerified).font(.caption)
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
                    metric(item.catalog.isROMStore ? "ROMs" : "Apps") { Text("\(item.catalog.apps.count)") }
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
                    if let archive = item.catalog.archive {
                        BBArchiveRows(catalog: item.catalog, category: nil, total: item.catalog.apps.count) { appCard($0) }
                            .id(archive.digest)
                    } else {
                        ForEach(item.catalog.apps) { entry in appCard(entry) }
                    }
                }
            }.padding(16)
        }
            }
        }
        .background((scheme == .dark ? Color(white: 0.055) : Color(uiColor: .systemGroupedBackground)).ignoresSafeArea())
        .navigationBarHidden(true)
        .sheet(item: $selectedROM) { entry in
            if externalAccepted {
                BBCommunityDetail(item: item, focusedEntryID: entry.id,
                                  closeSheet: { selectedROM = nil }, radarStore: radarStore,
                                  returnToROMCatalog: { selectedROM = nil })
            }
        }
        .sheet(isPresented: $showROMOrigin) {
            if externalAccepted {
                BBCommunityDetail(item: item, closeSheet: { showROMOrigin = false }, radarStore: radarStore)
            }
        }
        .task(id: (radarStore ?? item.radarOrigin)?.catalogKey) {
            await refreshRadarVerification()
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedDirectoryUpdated)) { _ in
            Task { await refreshRadarVerification() }
        }
        .task(id: radarStore?.catalogKey) {
            guard let radarStore, externalAccepted else { return }
            radarSaved = await BBCommunityCache.shared.list().contains { $0.radarOrigin?.catalogKey == radarStore.catalogKey }
        }
        .task(id: savingRadar) {
            guard savingRadar, let radarStore else { return }
            await addRadarStore(radarStore)
        }
        .bbMiniDownload($miniRequest) { close() }
        .onChange(of: externalAccepted) { accepted in
            if !accepted {
                miniRequest = nil; target = nil; confirmRadarSave = false; savingRadar = false
                selectedROM = nil; showROMOrigin = false
                close()
            }
        }
        .confirmationDialog(communityText("¿Añadir esta tienda?", "Add this store?"),
                            isPresented: $confirmRadarSave, titleVisibility: .visible) {
            Button(communityText("Guardar y activar", "Save and enable", portuguese: "Salvar e ativar")) { savingRadar = true }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text("\(item.catalog.name) · \(radarStore?.repository ?? "")\n" +
                 communityText("Se guardará y activará el catálogo en Inicio y Tiendas. No se instalará nada.",
                               "This saves and enables the catalog in Home and Stores. Nothing will be installed.",
                               portuguese: "O catálogo será salvo e ativado no Início e em Lojas. Nada será instalado."))
        }
        .confirmationDialog(communityText("¿Abrir en el navegador?", "Open in browser?"),
            isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
            titleVisibility: .visible, presenting: target) { url in
            Button(communityText("Abrir enlace de la ROM", "Open ROM link")) {
                guard externalAccepted else { return }
                guard BBPublicFetch.validWebPage(url) else { failed = true; return }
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
            Text((url.host ?? "") + "\n" + communityText("El navegador controla las redirecciones. Revisa el destino final.",
                                                         "The browser controls redirects. Check the final destination."))
        }
    }

    private var radarPreviewActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            radarSaveAction
            if let radarStore {
                Button { target = radarStore.repoURL } label: {
                    Label(communityText("Ver en GitHub", "View on GitHub"), systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                }
            }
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
            .accessibilityIdentifier("store.community.save")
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
            if let archive = item.catalog.archive {
                BBArchiveRows(catalog: item.catalog, category: group.id,
                              total: item.catalog.entries(in: group).count) { romRow($0) }
                    .id(archive.digest + group.id)
            } else {
                ForEach(item.catalog.entries(in: group)) { entry in romRow(entry) }
            }
        }
    }

    private func romRow(_ entry: BBCommunityCatalog.Entry) -> some View {
        let app = item.catalog.listing(entry.id)
        return Button { selectedROM = entry } label: {
            HStack(spacing: 12) {
                BBCommunityAppIcon(app: app, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.name).font(.headline)
                    Text(verbatim: entry.description).font(.subheadline)
                        .foregroundStyle(.secondary).lineLimit(3)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background { glass }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("store.community.rom.open." + entry.id)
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

    @MainActor private func refreshRadarVerification() async {
        guard let origin = radarStore ?? item.radarOrigin else { radarVerified = false; return }
        radarVerified = await BBVerifiedDirectory.shared.isOperatorVerified(origin)
    }

    private func romDetail(_ entry: BBCommunityCatalog.Entry) -> some View {
        let design = item.catalog.design
        let app = item.catalog.listing(entry.id)
        let console = design?.categories.first { $0.id == app?.category }
        let download = app.flatMap { app in console.flatMap { design?.romDownloadSource(app, console: $0) } }
        let secondary = app?.romURL.flatMap { try? BBCommunityCatalog.link($0, feed: false) }
        let fallback = [secondary, entry.page].compactMap { $0 }.first(where: { BBDriveROMSource($0) != nil })
            ?? (BBRomFile.link(entry.page.absoluteString) == nil ? entry.page : (secondary ?? entry.page))

        return BBInstallationPresentation(title: entry.name, author: item.catalog.author,
                                          iconData: app?.iconJPEG, fallbackSymbol: app?.icon.rawValue ?? "gamecontroller.fill",
                                          close: close) {
            BBInstallationOrigin(name: item.catalog.name,
                                 subtitle: "\(item.catalog.apps.count) ROMs",
                                 canOpen: externalAccepted, action: {
                if let returnToROMCatalog { returnToROMCatalog() } else { showROMOrigin = true }
            }) { BBCommunityStoreIcon(design: design, size: 42) }
                .accessibilityIdentifier("store.community.rom.openOrigin")
            HStack(alignment: .top, spacing: 8) {
                BBInstallationChip(value: console?.name ?? communityText("Sin consola", "No console"),
                                   label: communityText("Consola", "Console"))
                if !entry.version.isEmpty {
                    BBInstallationChip(value: entry.version, label: communityText("Versión", "Version"))
                }
            }
            Label(communityText("Archivo externo. Revisa el origen antes de descargar.",
                                "External file. Check the source before downloading."), systemImage: "exclamationmark.shield")
                .font(.footnote).foregroundStyle(.orange).padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
            if let console, let download {
                BBRomDownloadButton(subscription: item, radarStore: radarStore,
                                    url: download, console: console, title: entry.name,
                                    artwork: app?.iconJPEG ?? design?.iconJPEG)
            }
            Button {
                target = BBDriveROMSource.browserPage(for: fallback)
            } label: {
                Label(communityText("Abrir enlace de la ROM", "Open ROM link"), systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.disabled(!externalAccepted || checking)
            if failed { Text(communityText("No se pudo abrir la página.", "Could not open this page.")).font(.footnote) }
            Text(communityText("Acerca de este juego", "About this game")).font(.headline)
            BBExpandableDescription(value: entry.description)
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("store.community.rom.detail." + entry.id)
    }

    private func appCard(_ entry: BBCommunityCatalog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let design = item.catalog.design, let app = item.catalog.listing(entry.id) {
                BBCommunityCard(app: app, design: design, prominent: true)
            } else {
                Text(entry.name + " · " + entry.version).font(.headline)
                Text(entry.description).font(.subheadline)
            }
            Button {
                let row = BBCommunityListing(store: item, entry: entry)
                guard externalAccepted, miniImporter != nil, let page = row.downloadPage,
                      BBPublicFetch.validWebPage(page) else { failed = true; return }
                checking = true
                Task { @MainActor in
                    defer { checking = false }
                    guard await item.permitsTransfer(preview: radarStore), externalAccepted else { failed = true; return }
                    miniRequest = .init(page: page, name: entry.name,
                                        directKind: BBPublicFetch.valid(page) ? BBMiniDownloadKind.infer(url: page) : nil,
                                        artwork: row.designApp?.iconJPEG.map { .storeImage($0) },
                                        stillAllowed: { [store = item, preview = radarStore] in
                                            await store.permitsTransfer(preview: preview)
                                        })
                }
            } label: {
                VStack(spacing: 3) {
                    Text(communityText("Ver descarga en BloomBox", "View download in BloomBox"))
                        .font(.subheadline.bold())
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

// Preserve the original consent and source verification for every ROM transfer.
private struct BBRomDownloadButton: View {
    let subscription: BBSubscription
    let radarStore: BBVerifiedDirectory.Store?
    let url: URL
    let console: BBStoreDraft.Category
    let title: String
    let artwork: Data?
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    @State private var confirmation = false
    @State private var job: BloomDownload?
    @State private var reveal = false

    private var allowed: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    private var path: String { "BloomBox → ROMs → " + BBRomFile.folder(console) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let job {
                BloomDownloadRow(job: job, open: nil, reveal: { reveal = true }, remove: {
                    BloomDownloadCenter.shared.remove(job)
                    self.job = nil
                })
            } else {
                Button { confirmation = true } label: {
                    Label(communityText("Descargar en ROMs", "Download to ROMs"), systemImage: "arrow.down.to.line")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        // The dark installation sheet tints its child controls white.
                        .background(Color.white, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .opacity(allowed ? 1 : 0.45)
                .disabled(!allowed)
                .accessibilityIdentifier("store.community.rom.download")
            }
        }
        .confirmationDialog(communityText("Descargar archivo externo", "Download external file"), isPresented: $confirmation,
                            titleVisibility: .visible) {
            Button(communityText("Descargar", "Download"), action: start)
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(url.absoluteString + "\n" + path + "\n" +
                 communityText("BloomBox extraerá ZIP, 7z y RAR en una carpeta nueva. No abrirá el juego.",
                               "BloomBox will extract ZIP, 7z and RAR into a new folder. It won’t open the game."))
        }
        .sheet(isPresented: $reveal) { BloomBoxFilesView(roms: true) }
        .onChange(of: allowed) { value in
            if !value { confirmation = false }
        }
    }

    @MainActor private func start() {
        guard allowed, job == nil else { return }
        let download = BBROMDownload(subscription: subscription, radarStore: radarStore, url: url,
                                     console: console, title: title, artwork: artwork)
        job = BloomDownloadCenter.shared.enqueue(name: title, profile: BloomBoxProfileStore.active.id,
            external: true, artwork: artwork.map { .storeImage($0) },
            describe: download.failureDescription, work: download.run)
    }
}

private struct BBROMDownload {
    let subscription: BBSubscription
    let radarStore: BBVerifiedDirectory.Store?
    let url: URL
    let console: BBStoreDraft.Category
    let title: String
    let artwork: Data?

    static var consent: Bool {
        BBExternalStoreConsent.accepted(UserDefaults.standard.integer(forKey: BBExternalStoreConsent.key))
    }

    @MainActor func run(_ job: BloomDownload) async throws -> BloomDownload.Phase {
        guard Self.consent, BloomBoxProfileStore.active.id == job.profile else { throw BBPublicFetch.Failure.origin }
        if let radarStore = radarStore ?? subscription.radarOrigin {
            // Reconfirm the exact signed preview or the saved subscription.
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
        guard Self.consent, BloomBoxProfileStore.active.id == job.profile else { throw BBPublicFetch.Failure.origin }
        guard await subscription.permitsTransfer(preview: radarStore),
              Self.consent, BloomBoxProfileStore.active.id == job.profile else { throw BBPublicFetch.Failure.origin }
        let progress = job.progress()
        let saved = try await BBPublicFetch.downloadROM(url, console: console) { received, total in
            progress(received, total)
        } publishArchive: { file, name, folder in
            try await BBDownloadArchive.publishROM(file, filename: name, console: folder,
                                                   store: BloomBoxFileStore.romDocuments()) {
                guard await subscription.permitsTransfer(preview: radarStore) else { return false }
                return await MainActor.run { Self.consent && BloomBoxProfileStore.active.id == job.profile }
            }
        } willImport: {
            await job.checking(importing: true)
            guard await subscription.permitsTransfer(preview: radarStore),
                  await MainActor.run(body: { BloomBoxProfileStore.active.id == job.profile }) else {
                throw BBPublicFetch.Failure.origin
            }
        }
        return await Self.finish(saved, documents: LCPath.docPath, title: title, artwork: artwork)
    }

    @MainActor static func finish(_ saved: URL, documents: URL, title: String, artwork: Data?) async -> BloomDownload.Phase {
        let game = await Task.detached(priority: .utility) {
            let game = try? BloomBoxRPGGameLibrary.downloadedGame(at: saved, documents: documents, listingTitle: title)
            if let game, let artwork {
                try? BloomBoxROMStoreArtwork.recordDownload(for: game, documents: documents, icon: artwork)
            }
            return game
        }.value
        NotificationCenter.default.post(name: .bloomBoxROMFilesChanged, object: nil)
        return .rom(saved, game)
    }

    // Avoid retaining the catalog and all its image data in a finished row.
    var failureDescription: (Error) -> String {
        let preview = radarStore != nil
        let drive = BBDriveROMSource(url) != nil
        return { Self.failureMessage($0, preview: preview, drive: drive) }
    }

    private static func failureMessage(_ error: Error, preview: Bool, drive: Bool) -> String {
        switch error {
        case let issue as BBDownloadArchive.Failure:
            return issue.message(english: BloomBoxL10n.isEnglish)
        case BBPublicFetch.Failure.origin where preview:
            return communityText("No se pudo confirmar el origen. Vuelve a abrir la tienda e inténtalo de nuevo.",
                                 "Could not confirm the source. Reopen the store and try again.")
        case BBPublicFetch.Failure.drivePage:
            return communityText("Drive no entregó el archivo directamente. Abre el enlace original y revisa el acceso.",
                                 "Drive did not provide the file directly. Open the original link and check access.")
        case BBPublicFetch.Failure.redirectDenied where drive:
            return communityText("Drive redirigió a otra página. Abre el enlace original y comprueba el acceso.",
                                 "Drive redirected to another page. Check sharing on the original link.")
        case BBPublicFetch.Failure.space:
            return communityText("No hay espacio suficiente para guardar el archivo.", "Not enough space to save the file.")
        default:
            return communityText("No se guardó la ROM. Revisa el enlace directo o abre la página original.",
                                 "The ROM wasn’t saved. Check the direct link or open the original page.")
        }
    }
}

/// The main BloomBox window refreshes stores on foreground entry without
/// delaying launcher rendering or contacting sources before consent.
struct BBStoreStartupRefresh: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(BBExternalStoreConsent.key) private var consent = 0

    func body(content: Content) -> some View {
        let active = scenePhase == .active && BBExternalStoreConsent.accepted(consent)
        content.task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await BBBuiltInStoreGate.shared.refresh(force: true)
        }
        .task(id: active) {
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
        // Cold launch and foreground refreshes must fetch the latest signed list.
        let stores = await BBVerifiedDirectory.shared.refresh(force: true)
        for store in stores.prefix(8) {
            guard !Task.isCancelled, accepted else { return }
            _ = try? await BBVerifiedDirectory.shared.catalog(store, preview: true)
        }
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
                Text(communityText("Tiendas de la comunidad", "Community stores")).font(.title2.bold()).textCase(nil)
            } footer: {
                Text(communityText("Lista publicada por BloomBox. Puedes abrir la tienda sin instalar nada. Las apps y ROMs no están verificadas.",
                                   "List published by BloomBox. You can open a store without installing anything. Apps and ROMs are not verified."))
            }
        }
    }
}


struct BBVerifiedHomeHighlights: View {
    let hiddenCatalogs: Set<String>
    let openBloom: (String) -> AnyView

    private struct Card: Identifiable {
        enum Content {
            case community(BBVerifiedDirectory.HomeTarget, BBCommunityListing?)
            case bloom(BloomBoxAppListing)
            case accretion(BBStoreRecord)
        }
        let id: String
        let content: Content
    }

    @State private var picks: [BBVerifiedDirectory.HomePick] = []
    @State private var communityCards: [String: Card] = [:]
    @State private var accretionRows: [BBStoreRecord] = []
    @State private var selected: Card?
    @State private var revision = 0
    @State private var accretionRevision = 0
    @ObservedObject private var catalog = BloomBoxAppCatalog.shared
    @ObservedObject private var builtInGate = BBBuiltInStoreGate.shared
    @AppStorage(BBStoreVisibility.bloomKey) private var bloomPreference = true
    @AppStorage(BBStoreVisibility.accretionHomeKey) private var accretionPreference = true
    @AppStorage(BBExternalStoreConsent.key) private var externalVersion = 0
    private var externalAllowed: Bool { BBExternalStoreConsent.accepted(externalVersion) }
    private var bloomEnabled: Bool { bloomPreference && builtInGate.allows(.bloomBox) }
    private var accretionEnabled: Bool { externalAllowed && accretionPreference && builtInGate.allows(.accretion) }
    @Environment(\.minimalTabVisible) private var minimalTabVisible
    @State private var loadedHighlightKey: String?
    private var highlightKey: String {
        "\(revision):\(externalVersion):\(hiddenCatalogs.sorted().joined(separator: "|"))"
    }
    private var needsBloom: Bool { bloomEnabled && picks.contains { $0.catalog == .bloomBox } }
    private var needsAccretion: Bool { accretionEnabled && picks.contains { $0.catalog == .accretion } }

    private var visible: [Card] {
        picks.compactMap { pick in
            switch pick.catalog {
            case .bloomBox:
                return pick.builtInListing(catalog.listings, source: .bloomBox, enabled: bloomEnabled, id: \.id)
                    .map { Card(id: pick.id, content: .bloom($0)) }
            case .accretion:
                return pick.builtInListing(accretionRows, source: .accretion, enabled: accretionEnabled, id: \.bundle)
                    .map { Card(id: pick.id, content: .accretion($0)) }
            case nil:
                guard externalAllowed, let card = communityCards[pick.id],
                      case .community(let target, _) = card.content,
                      !hiddenCatalogs.contains(target.store.catalogKey) else { return nil }
                return card
            }
        }
    }

    var body: some View {
        let visible = self.visible
        // Keep the loading task alive even before the first card exists.
        VStack(alignment: .leading, spacing: 0) {
            if !visible.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(communityText("Destacados", "Highlights")).font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 8) {
                            ForEach(visible.prefix(8)) { card in
                                cardView(card).frame(width: 210)
                            }.frame(minHeight: 100)
                        }
                    }
                    .modifier(MinimalHighlightEdges())
                }.accessibilityIdentifier("minimal.community.highlights")
            }
        }
        .task(id: minimalTabVisible ? highlightKey : nil) {
            let key = highlightKey
            guard minimalTabVisible, loadedHighlightKey != key else { return }
            await reload()
            guard !Task.isCancelled, key == highlightKey else { return }
            loadedHighlightKey = key
        }
        .task {
            await builtInGate.refresh()
            // The signed directory itself is a first-party fetch. Its community
            // catalog links are never fetched without consent.
            _ = await BBVerifiedDirectory.shared.refresh()
        }
        .task(id: needsBloom) {
            if needsBloom { await catalog.refreshIfNeeded() }
        }
        .task(id: "\(needsAccretion):\(accretionRevision)") {
            guard needsAccretion else { accretionRows = []; return }
            let snapshot = await BBStoreRepository.shared.offline()
            guard !Task.isCancelled, needsAccretion else { return }
            accretionRows = snapshot.rows
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedDirectoryUpdated)) { _ in revision += 1 }
        .onReceive(NotificationCenter.default.publisher(for: BBStoreRepository.snapshotUpdated)) { _ in accretionRevision += 1 }
        .onChange(of: visible.map(\.id)) { ids in
            if let selected, !ids.contains(selected.id) { self.selected = nil }
        }
        .sheet(item: $selected) { card in
            if let current = self.visible.first(where: { $0.id == card.id }) {
                detail(current)
            }
        }
    }

    @ViewBuilder private func cardView(_ card: Card) -> some View {
        switch card.content {
        case .community(let target, let row):
            if let row {
                Button { selected = card } label: {
                    BBCommunityListingLabel(row: row, sourceOverride: target.store.name)
                }.modifier(MinimalOptionalPress())
            } else {
                BBVerifiedDirectoryLink(store: target.store)
                    .padding(10)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        case .bloom(let listing):
            Button { selected = card } label: {
                BBRecommendationLabel(title: listing.name, source: "BloomBox Store",
                                      summary: listing.localizedDescription(english: BloomBoxL10n.isEnglish),
                                      icon: BBStoreArtwork(url: listing.catalogIcon, size: 48))
            }.modifier(MinimalOptionalPress())
        case .accretion(let row):
            Button { selected = card } label: {
                BBRecommendationLabel(title: row.title,
                                      source: communityText("Accretion · Externa sin revisar", "Accretion · External, unreviewed"),
                                      summary: row.summary, icon: BBStoreArtwork(url: row.icon, size: 48))
            }.modifier(MinimalOptionalPress())
        }
    }

    @ViewBuilder private func detail(_ card: Card) -> some View {
        switch card.content {
        case .community(let target, let row):
            if let row {
                BBCommunityDetail(item: row.store, focusedEntryID: row.entry.id,
                                  closeSheet: { selected = nil }, radarStore: target.store)
            }
        case .bloom(let listing):
            openBloom(listing.id)
        case .accretion(let row):
            BBExternalDetails(item: row)
        }
    }

    @MainActor private func reload() async {
        let directory = BBVerifiedDirectory.shared
        let current = await directory.homePicks()
        guard !Task.isCancelled else { return }
        picks = current
        guard externalAllowed else { communityCards = [:]; return }
        let targets = await directory.homeTargets().filter { !hiddenCatalogs.contains($0.store.catalogKey) }
        guard !Task.isCancelled, externalAllowed else { return }
        let origins = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0.store.catalogKey) })
        communityCards = communityCards.filter { id, card in
            guard case .community(let target, _) = card.content else { return false }
            return origins[id] == target.store.catalogKey
        }
        var resolved: [String: Card] = [:]
        for target in targets.prefix(8) {
            guard !Task.isCancelled, externalAllowed else { return }
            if target.pick.kind == .store {
                resolved[target.id] = Card(id: target.id, content: .community(target, nil))
            } else if let item = try? await directory.catalogForHomeTarget(target),
                      item.catalog.isROMStore == (target.pick.kind == .rom),
                      let entry = item.catalog.apps.first(where: { $0.id == target.pick.entryID }) {
                let row = BBCommunityListing(store: item, entry: entry)
                resolved[target.id] = Card(id: target.id, content: .community(target, row))
            }
        }
        guard !Task.isCancelled, externalAllowed else { return }
        if let selected,
           case .community(let oldTarget, let oldRow) = selected.content {
            if let new = resolved[selected.id], case .community(let target, let row) = new.content,
               target.store.catalogKey == oldTarget.store.catalogKey, row?.store.saved == oldRow?.store.saved {
                // Same verified catalog and entry.
            } else {
                self.selected = nil
            }
        }
        communityCards = resolved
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
        .modifier(MinimalOptionalPress())
        .disabled(checking || !allowed)
        .accessibilityHint(communityText("Abre el catálogo en BloomBox", "Opens the catalog in BloomBox"))
        .task(id: checking) {
            guard checking && allowed else { return }
            await openStore()
        }
        .onDisappear { checking = false }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxVerifiedArtworkUpdated)) { note in
            if note.object as? String == store.id { artworkRevision += 1 }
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

private struct BBArchiveRows<Row: View>: View {
    let catalog: BBCommunityCatalog
    let category: String?
    let total: Int
    let row: (BBCommunityCatalog.Entry) -> Row
    @State private var entries = [BBCommunityCatalog.Entry]()
    @State private var load = true
    @State private var failed = false

    var body: some View {
        ForEach(entries) { entry in row(entry) }
        if failed {
            Text(communityText("No se pudo leer el catálogo. Vuelve a abrirlo.",
                               "Could not read the catalog. Reopen it.",
                               portuguese: "Não foi possível ler o catálogo. Abra-o novamente."))
        } else if entries.count < total && !load {
            Button(communityText("Cargar más fichas", "Load more listings", portuguese: "Carregar mais itens")) {
                load = true
            }.frame(minHeight: 44)
        } else if entries.count < total {
            ProgressView()
                .accessibilityLabel(communityText("Cargando fichas", "Loading listings", portuguese: "Carregando itens"))
                .task(id: entries.count) {
                    let offset = entries.count
                    let snapshot = catalog
                    let filter = category
                    do {
                        let page = try await BBStoreWork.run(priority: .userInitiated) {
                            try snapshot.page(offset: offset, category: filter)
                        }
                        guard !Task.isCancelled, entries.count == offset else { return }
                        if page.isEmpty { failed = true } else { entries += page; load = false }
                    } catch { if !Task.isCancelled { failed = true } }
                }
        }
    }
}

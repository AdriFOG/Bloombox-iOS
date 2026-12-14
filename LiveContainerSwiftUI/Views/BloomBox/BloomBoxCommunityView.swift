import SwiftUI
import UIKit
import UniformTypeIdentifiers

func communityText(_ spanish: String, _ english: String) -> String {
    BloomBoxL10n.isEnglish ? english : spanish
}

struct BBCommunityView: View {
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @Environment(\.dismiss) private var dismiss
    @State private var items: [BBSubscription] = []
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
                Section {
                    Button { files = true } label: {
                        Label(communityText("Importar desde Archivos", "Import from Files"), systemImage: "doc")
                    }
                    TextField(communityText("URL HTTPS del JSON", "HTTPS catalog URL"), text: $address)
                        .autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL)
                    Button(communityText("Revisar origen", "Review source")) {
                        previous = nil
                        do { request = try BBCommunityCatalog.link(address, feed: true) }
                        catch { message = communityText("Usa una URL HTTPS pública que termine en .json, sin parámetros.",
                                                        "Use a public HTTPS URL ending in .json without query parameters.") }
                    }.disabled(address.isEmpty)
                } header: {
                    Text(communityText("Añadir tienda", "Add store"))
                } footer: {
                    Text(communityText("Fuentes independientes sin verificar. Solo fichas y páginas originales. Hasta 100 fichas y 256 KiB por catálogo.",
                                       "Independent, unverified sources. Listings and original pages only. Up to 100 listings and 256 KiB per catalog."))
                }.disabled(busy || draft != nil)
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
                        Group {
                            if BBStoreVisibility.paused(pausedStores).contains(item.id) {
                                VStack(alignment: .leading, spacing: 4) {
                                    info(item)
                                    Text(communityText("Apagada en Administrar tiendas", "Turned off in Manage stores"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                NavigationLink { BBCommunityDetail(item: item) } label: { info(item) }
                            }
                        }
                            .swipeActions {
                                Button(role: .destructive) { removing = item } label: {
                                    Label(communityText("Quitar", "Remove"), systemImage: "trash")
                                }
                                if let source = item.source {
                                    Button { previous = item; request = source } label: {
                                        Label(communityText("Actualizar", "Refresh"), systemImage: "arrow.clockwise")
                                    }.tint(.blue)
                                }
                            }
                    }
                } header: {
                    Text(communityText("Mis tiendas", "My stores"))
                } footer: {
                    Text(communityText("Desliza una tienda para quitarla o actualizar su URL. Las copias locales se pueden leer sin conexión.",
                                       "Swipe to remove a store or refresh its URL. Local copies are available offline."))
                }.disabled(busy || draft != nil)
            }
            .navigationTitle(communityText("Tiendas externas", "External stores"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(communityText("Listo", "Done")) { dismiss() }
                }
            }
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
            .alert(communityText("¿Quitar la copia local?", "Remove local copy?"),
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing) { item in
                Button(communityText("Quitar", "Remove"), role: .destructive) {
                    run {
                        try await cache.remove(item.id)
                        pausedStores = BBStoreVisibility.setting(item.id, enabled: true, in: pausedStores)
                        items = await cache.list()
                        NotificationCenter.default.post(name: .bloomBoxCommunitySubscriptionsChanged, object: nil)
                    }
                }
                Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
            } message: { item in Text(item.catalog.name) }
        }
        .navigationViewStyle(.stack)
        .task { items = await cache.list() }
        .onDisappear { job?.cancel() }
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

    private func info(_ item: BBSubscription) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.catalog.name).font(.headline)
            Text(item.catalog.author + " · \(item.catalog.apps.count)").font(.subheadline)
            Text(item.source?.absoluteString ?? communityText("Archivos · local", "Files · local"))
                .font(.caption).foregroundStyle(.secondary)
            Text(item.saved, style: .date).font(.caption2)
        }
    }
}

struct BBCommunityListingLabel: View {
    let row: BBCommunityListing

    var body: some View {
        HStack(spacing: 10) {
            artwork.frame(width: 38, height: 38)
                .background(Color.secondary.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.entry.name).font(.subheadline.bold()).lineLimit(1)
                Text(row.store.catalog.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var artwork: some View {
        if let bytes = row.designApp?.iconJPEG, let image = UIImage(data: bytes) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Image(systemName: row.designApp?.icon.rawValue ?? "cube.fill")
        }
    }
}

struct BBCommunityListingSheet: View {
    let row: BBCommunityListing
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            BBCommunityDetail(item: row.store, focusedEntryID: row.entry.id)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(communityText("Listo", "Done")) { dismiss() }
                    }
                }
        }.navigationViewStyle(.stack)
    }
}

private struct BBCommunityDetail: View {
    let item: BBSubscription
    var focusedEntryID: String? = nil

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

    var body: some View {
        List {
            if let design = item.catalog.design {
                BBCommunityBanner(design: design)
            } else {
                Text(communityText("Tienda externa sin verificar", "Unverified external store")).font(.headline)
            }
            Text(item.source?.host ?? communityText("Archivos", "Files"))
            if failed { Text(communityText("No se pudo abrir la página.", "Could not open this page.")) }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    if let design = item.catalog.design, let app = design.apps.first(where: { $0.id == entry.id }) {
                        BBCommunityCard(app: app, design: design)
                    } else {
                        Text(entry.name + " · " + entry.version).font(.headline)
                        Text(entry.description).font(.subheadline)
                    }
                    Text(entry.page.host ?? "").font(.caption.bold())
                    Button(communityText("Abrir página original", "Open original page")) { target = entry.page }
                        .buttonStyle(.borderless).disabled(checking)
                }.padding(.vertical, 6)
            }
        }
        .navigationTitle(item.catalog.name)
        .confirmationDialog(communityText("¿Abrir en el navegador?", "Open in browser?"),
            isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
            titleVisibility: .visible, presenting: target) { url in
            Button(communityText("Abrir página original", "Open original page")) {
                checking = true
                failed = false
                Task { @MainActor in
                    defer { checking = false }
                    let valid = await Task.detached(priority: .utility) {
                        (try? BBPublicFetch.address(url.host ?? "")) != nil
                    }.value
                    guard valid else { failed = true; return }
                    openURL(url) { accepted in failed = !accepted }
                }
            }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: { url in
            Text(url.absoluteString + "\n" + communityText("El navegador controla las redirecciones. Revisa el destino final.",
                                                         "The browser controls redirects. Check the final destination."))
        }
    }
}

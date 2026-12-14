import SwiftUI
import UIKit
import UniformTypeIdentifiers

func communityText(_ spanish: String, _ english: String) -> String {
    BloomBoxL10n.isEnglish ? english : spanish
}

struct BBCommunityView: View {
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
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
                        .padding(12)
                        .background(.background, in: RoundedRectangle(cornerRadius: 15))
                    Button(communityText("Revisar origen", "Review source")) {
                        previous = nil
                        do { request = try BBCommunityCatalog.link(address, feed: true) }
                        catch { message = communityText("Usa una URL HTTPS pública que termine en .json, sin parámetros.",
                                                        "Use a public HTTPS URL ending in .json without query parameters.") }
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .tint(scheme == .dark ? .white : .black)
                    .foregroundStyle(scheme == .dark ? .black : .white)
                    .disabled(address.isEmpty)
                } header: {
                    Text(communityText("Añadir tienda", "Add store"))
                } footer: {
                    Text(communityText("Fuentes independientes sin verificar. Solo fichas y páginas originales. Hasta 100 fichas y 256 KiB por catálogo.",
                                       "Independent, unverified sources. Listings and original pages only. Up to 100 listings and 256 KiB per catalog."))
                }
                .listRowBackground(panel)
                .disabled(busy || draft != nil)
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
                            .listRowBackground(panel)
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
            .scrollContentBackground(.hidden)
            .background {
                if reducedTransparency { Color(uiColor: .systemGroupedBackground) }
                else { Rectangle().fill(.ultraThinMaterial).ignoresSafeArea() }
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
        .modifier(BBCommunitySheetBackground(opaque: reducedTransparency))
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

    @ViewBuilder private var panel: some View {
        if reducedTransparency {
            RoundedRectangle(cornerRadius: 20).fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 20).fill(.thinMaterial)
        }
    }

    private func info(_ item: BBSubscription) -> some View {
        HStack(spacing: 14) {
            BBCommunityStoreIcon(design: item.catalog.design, size: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.catalog.name).font(.headline)
                Text(item.catalog.author + " · \(item.catalog.apps.count) apps")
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

    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let design = item.catalog.design {
                    BBCommunityBanner(design: design, large: true)
                    if let links = design.creatorLinks, !links.isEmpty { creatorButtons(links) }
                } else {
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
                HStack(alignment: .top, spacing: 8) {
                    metric(communityText("Apps", "Apps")) { Text("\(entries.count)") }
                    metric(communityText("Actualizada", "Updated")) { Text(item.saved, style: .date) }
                    metric(communityText("Origen", "Source")) {
                        Text(item.source?.host ?? communityText("Local", "Local")).lineLimit(1)
                    }
                }.padding(14).background { glass }
                if failed { Text(communityText("No se pudo abrir la página.", "Could not open this page.")) }
                Text("Apps").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(entries) { entry in appCard(entry) }
            }.padding(16)
        }
        .navigationTitle(item.catalog.name)
        .navigationBarTitleDisplayMode(.inline)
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

    @ViewBuilder private var glass: some View {
        if reducedTransparency {
            RoundedRectangle(cornerRadius: 22).fill(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            RoundedRectangle(cornerRadius: 22).fill(.thinMaterial)
        }
    }

    private func metric<Content: View>(_ title: String, @ViewBuilder value: () -> Content) -> some View {
        VStack(spacing: 4) {
            value().font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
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
                            .background(Color.secondary.opacity(0.17), in: Capsule())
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
                BBCommunityCard(app: app, design: design)
            } else {
                Text(entry.name + " · " + entry.version).font(.headline)
                Text(entry.description).font(.subheadline)
            }
            Button { target = entry.page } label: {
                Label(communityText("Abrir página original", "Open original page"), systemImage: "arrow.up.right")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.secondary.opacity(0.17), in: Capsule())
            }.buttonStyle(.plain).disabled(checking)
            Text(entry.page.host ?? "").font(.caption).foregroundStyle(.secondary)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background { glass }
    }

}

import SwiftUI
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

struct BBCommunityView: View {
    @AppStorage(BBStoreVisibility.pausedKey) private var pausedStores = Data()
    @AppStorage(BBStoreVisibility.homeOverridesKey) private var homeOverrides = Data()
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
                            if BBStoreVisibility.onHome(item, overrides: BBStoreVisibility.overrides(homeOverrides),
                                                       legacyPaused: BBStoreVisibility.paused(pausedStores)) {
                                NavigationLink { BBCommunityDetail(item: item) } label: { info(item) }
                            } else {
                                VStack(alignment: .leading, spacing: 4) {
                                    info(item)
                                    Text(communityText("Apagada · Mis catálogos", "Off · My catalogs"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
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
                    Text(communityText("Mis tiendas", "My stores")).font(.title2.bold()).textCase(nil)
                } footer: {
                    Text(communityText("Desliza una tienda para quitarla o actualizar su URL. Las copias locales se pueden leer sin conexión.",
                                       "Swipe to remove a store or refresh its URL. Local copies are available offline."))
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
            .alert(communityText("¿Quitar la copia local?", "Remove local copy?"),
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing) { item in
                Button(communityText("Quitar", "Remove"), role: .destructive) {
                    run {
                        try await cache.remove(item.id)
                        pausedStores = BBStoreVisibility.setting(item.id, enabled: true, in: pausedStores)
                        homeOverrides = BBStoreVisibility.settingHome(item.id, enabled: nil, in: homeOverrides)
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
            BBCommunityDetail(item: row.store, focusedEntryID: row.entry.id, closeSheet: { dismiss() })
        }.navigationViewStyle(.stack)
    }
}

private struct BBCommunityDetail: View {
    let item: BBSubscription
    var focusedEntryID: String? = nil
    var closeSheet: (() -> Void)? = nil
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
        .background((scheme == .dark ? Color(white: 0.055) : Color(uiColor: .systemGroupedBackground)).ignoresSafeArea())
        .navigationBarHidden(true)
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

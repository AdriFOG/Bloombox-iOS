import SwiftUI
import UniformTypeIdentifiers
import UIKit

extension UTType {
    static let bloomStoreCatalog = UTType(exportedAs: "com.bloombox.store", conformingTo: .zip)
}

struct BBStoreStudio: View {
    @Environment(\.dismiss) private var dismiss
    @State private var editing: BBStoredDraft?
    private let editingExisting: Bool

    init(initialDraft: BBStoredDraft? = nil, newROMStore: Bool = false) {
        var draft = initialDraft ?? BBStoredDraft()
        if initialDraft == nil && newROMStore { draft.content.useROMTemplate() }
        _editing = State(initialValue: draft)
        editingExisting = initialDraft != nil
    }

    var body: some View {
        NavigationView {
            if let editing {
                BBStoreEditor(record: editing, editingExisting: editingExisting || editing.exportedAt != nil) { showDrafts in
                    if showDrafts { self.editing = nil } else { dismiss() }
                }.id(editing.id)
            } else {
                BBStoreShelf { editing = $0 }
            }
        }.navigationViewStyle(.stack)
        .interactiveDismissDisabled(editing != nil)
        .presentationDragIndicator(editing != nil ? .hidden : .automatic)
    }
}

private struct BBStoreShelf: View {
    let open: (BBStoredDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var records: [BBStoredDraft] = []
    @State private var removing: BBStoredDraft?
    @State private var importing = false
    @State private var importTask: Task<Void, Never>?
    @State private var loading = true
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button { open(BBStoredDraft()) } label: {
                    Label(communityText("Crear otra tienda", "Create another store"), systemImage: "plus")
                }
                Button { importing = true } label: {
                    Label(communityText("Editar copia de JSON o .bstore", "Edit JSON or .bstore copy", portuguese: "Editar cópia de JSON ou .bstore"), systemImage: "doc.badge.plus")
                }
            } footer: {
                Text(communityText("Hasta 24 copias locales de 100 fichas y 1 MiB cada una. Tus originales y suscripciones se conservan.",
                                   "Up to 24 local copies of 100 listings and 1 MiB each. Originals and subscriptions are preserved.",
                                   portuguese: "Até 24 cópias locais de 100 itens e 1 MiB cada. Originais e assinaturas são preservados."))
            }.disabled(loading || records.count >= BBStoreDraftLibrary.limit)
            if let message { Text(message).font(.callout) }
            if loading { ProgressView() }
            ForEach(records) { record in
                Button { open(record) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(record.content.name.isEmpty ? communityText("Sin título", "Untitled") : record.content.name)
                            .font(.headline)
                        Text(record.modified, style: .date).font(.footnote)
                        Text("\(record.content.apps.count) apps").font(.caption).foregroundStyle(.secondary)
                    }
                }.swipeActions {
                    Button(role: .destructive) { removing = record } label: {
                        Label(communityText("Eliminar", "Delete"), systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle(communityText("Borradores", "Drafts"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(communityText("Listo", "Done")) { dismiss() }
            }
        }
        .task { await reload() }
        .alert(communityText("¿Eliminar este borrador?", "Delete this draft?"),
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { record in
            Button(communityText("Eliminar", "Delete"), role: .destructive) {
                Task { await reload(removing: record.id) }
            }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        } message: { Text($0.content.name) }
        .onDisappear { importTask?.cancel() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .bloomStoreCatalog]) { result in
            guard case .success(let url) = result else { return }
            importTask?.cancel()
            importTask = Task { @MainActor in
                loading = true
                defer { if !Task.isCancelled { loading = false } }
                do {
                    let copy = try await BBStoreWork.run(priority: .userInitiated) {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return try BBStoredDraft.editableFile(url)
                    }
                    try await BBStoreDraftLibrary.shared.save(copy)
                    try Task.checkCancellation()
                    open(copy)
                } catch {
                    guard !Task.isCancelled else { return }
                    message = communityText("Revisa el archivo y el espacio. El editor admite 100 fichas y 1 MiB por borrador.",
                                            "Check file and storage. The editor accepts 100 listings and 1 MiB per draft.",
                                            portuguese: "Confira o arquivo e o espaço. O editor aceita 100 itens e 1 MiB por rascunho.")
                }
            }
        }
    }

    @MainActor private func reload(removing id: UUID? = nil) async {
        loading = true
        message = nil
        defer { loading = false }
        do {
            if let id {
                try await BBStoreDraftLibrary.shared.remove(id)
                NotificationCenter.default.post(name: .bloomBoxStoreDraftExportsChanged, object: nil)
            }
            records = try await BBStoreDraftLibrary.shared.list()
        } catch { message = communityText("No se pudo acceder a los borradores.", "Could not access drafts.") }
    }
}

private struct BBStoreFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .bloomStoreCatalog] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct BBStoreEditor: View {
    @Environment(\.scenePhase) private var phase
    @State var record: BBStoredDraft
    let editingExisting: Bool
    let finish: (Bool) -> Void
    @State private var exportSnapshot: BBStoredDraft?
    @State private var pane = 0
    @State private var saveTask: Task<Void, Never>?
    @State private var saving = false
    @State private var closing = false
    @State private var failed = false
    @State private var saved = false
    @State private var discard = false
    @State private var photo: Photo?
    @State private var message: String?
    @State private var choosingFormat = false
    @State private var sizeEstimate: String?
    @State private var asArchive = false
    @State private var preparing = false
    @State private var exportTask: Task<Void, Never>?
    @State private var file: BBStoreFile?
    @State private var exporting = false
    @State private var shareURL: URL?
    @State private var sharing = false
    @State private var editMode = EditMode.inactive
    @State private var expanded: String?
    @State private var expandedPreview: String?
    @State private var repairListing: String?
    @State private var scrollToListing: String?
    private enum Photo: Hashable, Identifiable {
        case icon, cover, app(String)
        var id: Self { self }
    }

    private var form: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    BBCommunityBanner(design: record.content)
                    saveStatus
                    Picker(communityText("Editor", "Editor"), selection: $pane) {
                        Text(communityText("Diseño", "Design")).tag(0)
                        Text(record.content.isROMStore ? "ROMs" : "Apps").tag(1)
                        Text(communityText("Vista previa", "Preview")).tag(2)
                    }.pickerStyle(.segmented)
                }
                switch pane {
                case 0: design
                case 1: listings
                default: preview
                }
                delivery
            }
            .task(id: scrollToListing) {
                guard let id = scrollToListing else { return }
                // Give the newly selected tab time to insert its list rows.
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled, pane == 1, scrollToListing == id else { return }
                proxy.scrollTo(id, anchor: .center)
                scrollToListing = nil
            }
        }
        .disabled(closing)
    }

    // This hit target is separate from the form controls and uses the same
    // save-before-close path as the editor's other exits.
    private var closeSwipeArea: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onEnded { value in
                    let movement = value.translation
                    guard movement.height >= 50,
                          movement.height > abs(movement.width) * 1.5 else { return }
                    requestClose()
                })
    }

    private func requestClose() {
        guard !closing, !exporting, !sharing, photo == nil else { return }
        close(toShelf: false)
    }

    @ViewBuilder
    private var editorForm: some View {
        if #available(iOS 17.0, *) {
            form.contentMargins(.top, 0, for: .scrollContent)
        } else {
            // iOS 16 owns the inset-grouped Form's extra top spacing. Avoid
            // global appearance changes or negative offsets into its rows.
            form
        }
    }

    private var storeHeader: some View {
        VStack(spacing: 0) {
            // Only this band recognizes a close swipe, never the action row.
            closeSwipeArea
                .frame(maxWidth: .infinity)
                .frame(height: 21) // 5pt handle + 16pt separation
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(Color.white.opacity(0.30))
                        .frame(width: 36, height: 5)
                        .allowsHitTesting(false)
                }
                .accessibilityRepresentation {
                    Button(communityText("Cerrar editor", "Close editor"), action: requestClose)
                }
            HStack(spacing: 8) {
                headerButton(communityText("Borradores", "Drafts"), icon: "tray.full",
                             background: Color.white.opacity(0.08)) {
                    close(toShelf: true)
                }
                .disabled(closing)
                Spacer(minLength: 0)
                headerButton(communityText("Exportar tienda", "Export store"), icon: "square.and.arrow.up",
                             background: Color(red: 10.0 / 255, green: 132.0 / 255, blue: 1)) {
                    choosingFormat = true
                }
                .disabled(closing || exporting || sharing)
                .accessibilityIdentifier("store.creator.exportToolbar")
                .confirmationDialog(communityText("Formato de exportación", "Export format", portuguese: "Formato de exportação"),
                                    isPresented: $choosingFormat, titleVisibility: .visible) {
                    Button("JSON Legacy (.json)") { asArchive = false; prepare(share: false) }
                    Button("BloomStore (.bstore)") { asArchive = true; prepare(share: false) }
                } message: {
                    Text(communityText("JSON conserva compatibilidad con 5.1 y omite la revisión y el inventario. Los enlaces son públicos.",
                                       "JSON supports 5.1 and omits the revision and inventory. Links are public.",
                                       portuguese: "JSON é compatível com 5.1 e omite a revisão e o inventário. Os links são públicos."))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .padding(.top, 8)
        .background(Color(red: 0.11, green: 0.11, blue: 0.12))
    }

    private func headerButton(_ title: String, icon: String, background: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 9)
            .padding(.horizontal, 14)
            .background(background, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var editor: some View {
        editorForm
        .safeAreaInset(edge: .top, spacing: 0) { storeHeader }
        .toolbar(.hidden, for: .navigationBar)
        .environment(\.editMode, $editMode)
        .onChange(of: pane) { _ in
            editMode = .inactive
            expandedPreview = nil
        }
        .onChange(of: record.content) { _ in queueSave() }
        .onChange(of: phase) { if $0 != .active && saving && !closing { queueSave(immediate: true) } }
    }

    private func picker(_ target: Photo) -> some View {
        let title: String
        switch target {
        case .cover: title = communityText("Encuadrar portada", "Crop banner")
        case .icon: title = communityText("Encuadrar icono", "Crop store icon")
        case .app:
            title = record.content.isROMStore ? communityText("Encuadrar imagen de ROM", "Crop ROM artwork") :
                communityText("Encuadrar icono de app", "Crop app icon")
        }
        return BBStoreArtworkPicker(cover: target == .cover, title: title) { bytes in
            photo = nil
            switch target {
            case .cover: record.content.coverJPEG = bytes
            case .icon: record.content.iconJPEG = bytes
            case .app(let id):
                guard let index = record.content.apps.firstIndex(where: { $0.id == id }) else { return }
                record.content.apps[index].iconJPEG = bytes
            }
        } cancel: {
            photo = nil
        }
    }

    var body: some View {
        editor
        .sheet(item: $photo) { target in picker(target) }
        .disabled(preparing)
        .onDisappear { exportTask?.cancel() }
        .fileExporter(isPresented: $exporting, document: file, contentType: asArchive ? .bloomStoreCatalog : .json,
                      defaultFilename: exportFilename) { result in
            file = nil
            switch result {
            case .success: finishExport(completed: true)
            case .failure:
                finishExport(completed: false)
                message = communityText("No se pudo exportar.", "Could not export.")
            }
        }
        .sheet(isPresented: $sharing, onDismiss: cleanShare) {
            if let shareURL {
                BBStoreShareSheet(url: shareURL) { finishExport(completed: $0) }
            }
        }
        .alert(repairListing == nil ? communityText("Crear tienda", "Create store") :
                    communityText("No se pudo exportar", "Could not export"),
               isPresented: Binding(get: { message != nil }, set: {
                   if !$0 { message = nil; repairListing = nil }
               })) {
            if let id = repairListing {
                Button(communityText("Ir a la ficha", "Open listing")) {
                    pane = 1
                    editMode = .inactive
                    expanded = id
                    scrollToListing = id
                    message = nil
                    repairListing = nil
                }
                Button(communityText("Ahora no", "Not now"), role: .cancel) {
                    message = nil
                    repairListing = nil
                }
            } else {
                Button("OK") { message = nil }
            }
        } message: { Text(message ?? "") }
        .confirmationDialog(communityText("¿Descartar cambios sin guardar?", "Discard unsaved changes?"),
                            isPresented: $discard, titleVisibility: .visible) {
            Button(communityText("Descartar cambios", "Discard changes"), role: .destructive) { finish(true) }
            Button(communityText("Cancelar", "Cancel"), role: .cancel) {}
        }
    }

    @ViewBuilder private var saveStatus: some View {
        if failed {
            Text(communityText("No se guardó. Revisa espacio y límite de 24 borradores. Puedes exportar tu tienda.",
                               "Save failed. Check storage and the 24-draft limit. You can export your store."))
                .font(.footnote)
            Button(communityText("Reintentar", "Try again")) { queueSave(immediate: true) }
            Button(communityText("Salir sin guardar", "Leave without saving"), role: .destructive) { discard = true }
        } else {
            Text(saving ? communityText("Guardando…", "Saving…") :
                (saved ? communityText("Guardado en este dispositivo", "Saved on this device") :
                 communityText("Los cambios se guardan automáticamente.", "Changes save automatically.")))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func queueSave(immediate: Bool = false) {
        saveTask?.cancel()
        record.modified = Date()
        let snapshot = record
        saving = true
        failed = false
        saveTask = Task { @MainActor in
            do {
                if !immediate { try await Task.sleep(nanoseconds: 300_000_000) }
                try await BBStoreDraftLibrary.shared.save(snapshot)
                guard !Task.isCancelled else { return }
                saved = true
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            saving = false
        }
    }

    private func close(toShelf: Bool) {
        guard !closing else { return }
        exportTask?.cancel()
        guard saving || failed else { finish(toShelf); return }
        closing = true
        saveTask?.cancel()
        let snapshot = record
        Task { @MainActor in
            do {
                try await BBStoreDraftLibrary.shared.save(snapshot)
                finish(toShelf)
            } catch {
                saving = false
                failed = true
                closing = false
            }
        }
    }

    @ViewBuilder private var design: some View {
        Section {
            Picker(communityText("Tipo de tienda", "Store type"), selection: Binding(
                get: { record.content.isROMStore },
                set: { roms in
                    if roms { record.content.useROMTemplate() }
                    else { record.content.kind = nil }
                })) {
                Text(communityText("Aplicaciones", "Apps")).tag(false)
                Text("ROMs").tag(true)
            }.pickerStyle(.segmented)
                .accessibilityIdentifier("store.creator.kind")
        } footer: {
            if record.content.isROMStore {
                Text(communityText("Las ROMs se organizan por consola. Publica solo enlaces a contenido que tienes permiso de distribuir. BloomBox exporta las fichas, no los archivos.",
                                   "ROMs are organized by console. Only link to content you have permission to distribute. BloomBox exports listings, not files."))
            }
        }
        Section {
            BBStoreField(title: communityText("Nombre de la tienda", "Store name"), value: $record.content.name, limit: BBStoreDraft.nameLimit)
            BBStoreField(title: communityText("Autor", "Author"), value: $record.content.author, limit: BBStoreDraft.nameLimit)
            BBStoreField(title: communityText("Descripción", "Description"), value: $record.content.description, limit: BBStoreDraft.descriptionLimit, multiline: true)
        } header: { Text(communityText("Identidad", "Identity")) }
        Section {
            if record.content.iconJPEG == nil { BBStoreIconPicker(selection: $record.content.icon) }
            Button { photo = .icon } label: {
                Label(communityText("Foto para el icono", "Choose icon photo"), systemImage: "photo")
            }
            if record.content.iconJPEG != nil {
                Button(communityText("Usar símbolo", "Use symbol")) { record.content.iconJPEG = nil }
            }
            if record.content.coverJPEG == nil {
                Picker(communityText("Portada", "Cover"), selection: $record.content.cover) {
                    Text(communityText("Órbita", "Orbit")).tag(BBStoreDraft.Cover.orbit)
                    Text(communityText("Rayas", "Stripes")).tag(BBStoreDraft.Cover.stripes)
                    Text(communityText("Degradado", "Gradient")).tag(BBStoreDraft.Cover.gradient)
                }.pickerStyle(.menu)
            }
            Button { photo = .cover } label: {
                Label(communityText("Foto de portada", "Choose cover photo"), systemImage: "photo.on.rectangle")
            }
            if record.content.coverJPEG != nil {
                Button(communityText("Usar diseño de portada", "Use cover design")) { record.content.coverJPEG = nil }
            }
            colorPicker(communityText("Color principal", "Primary color"), $record.content.primary)
            colorPicker(communityText("Color secundario", "Secondary color"), $record.content.secondary)
        } header: { Text(communityText("Apariencia", "Appearance")) }
          footer: { Text(communityText("Las fotos se recortan y se incluyen en el archivo público.",
                                       "Photos are cropped and included in the public file.")) }
        creatorLinksEditor
        Button(record.content.isROMStore ? communityText("Editar consolas y ROMs", "Edit consoles and ROMs") :
                communityText("Editar categorías y apps", "Edit categories and apps")) { pane = 1 }
    }

    private var creatorLinksEditor: some View {
        Section {
            ForEach(BBStoreDraft.LinkKind.allCases, id: \.self) { kind in
                Toggle(kind.title, isOn: Binding(
                    get: { link(kind) != nil },
                    set: { enabled in
                        if enabled { setLink(.init(kind: kind, label: kind.title, address: "")) }
                        else {
                            let remaining = (record.content.creatorLinks ?? []).filter { $0.kind != kind }
                            record.content.creatorLinks = remaining.isEmpty ? nil : remaining
                        }
                    }
                ))
                if link(kind) != nil {
                    BBStoreField(title: communityText("Texto del botón", "Button text"),
                                 value: linkField(kind, \.label), limit: BBStoreDraft.buttonLimit)
                    BBStoreField(title: communityText("Enlace HTTPS", "HTTPS link"),
                                 value: linkField(kind, \.address), url: true)
                }
            }
        } header: { Text(communityText("Botones de la tienda", "Store buttons")) }
          footer: { Text(communityText("Opcionales. Usa páginas públicas. Los enlaces no se abren hasta que el usuario los toca.",
                                       "Optional. Use public pages. Links only open when tapped.")) }
    }

    private func link(_ kind: BBStoreDraft.LinkKind) -> BBStoreDraft.CreatorLink? {
        record.content.creatorLinks?.first { $0.kind == kind }
    }

    private func setLink(_ value: BBStoreDraft.CreatorLink) {
        var links = record.content.creatorLinks ?? []
        if let index = links.firstIndex(where: { $0.kind == value.kind }) { links[index] = value }
        else { links.append(value) }
        record.content.creatorLinks = links
    }

    private func linkField(_ kind: BBStoreDraft.LinkKind,
                           _ field: WritableKeyPath<BBStoreDraft.CreatorLink, String>) -> Binding<String> {
        Binding(get: { link(kind)?[keyPath: field] ?? "" }, set: { value in
            guard var entry = link(kind) else { return }
            entry[keyPath: field] = value
            setLink(entry)
        })
    }

    private func colorPicker(_ title: String, _ selection: Binding<BBStoreDraft.Ink>) -> some View {
        Picker(title, selection: selection) {
            ForEach(BBStoreDraft.Ink.allCases, id: \.self) { ink in
                Label { Text(ink.label) } icon: { Image(systemName: "circle.fill").foregroundColor(ink.color) }.tag(ink)
            }
        }.pickerStyle(.menu)
    }

    @ViewBuilder private var listings: some View {
        Button {
            expanded = nil
            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
        } label: {
            Label(editMode.isEditing ? communityText("Terminar edición", "Finish editing") :
                  communityText("Reordenar o eliminar", "Reorder or delete"), systemImage: "list.bullet")
        }
        Section {
            ForEach($record.content.categories) { $group in
                BBStoreField(title: record.content.isROMStore ? communityText("Consola", "Console") :
                             communityText("Categoría", "Category"), value: $group.name, limit: BBStoreDraft.categoryLimit)
            }.onDelete { indices in
                let ids = indices.map { record.content.categories[$0].id }
                for id in ids { record.content.removeCategory(id) }
            }.onMove { record.content.categories.move(fromOffsets: $0, toOffset: $1) }
            if !editMode.isEditing {
                Button { record.content.categories.append(.init()) } label: {
                    Label(record.content.isROMStore ? communityText("Añadir consola", "Add console") :
                          communityText("Añadir categoría", "Add category"), systemImage: "plus")
                }.disabled(record.content.categories.count >= 24)
            }
        } header: {
            Text((record.content.isROMStore ? communityText("Consolas", "Consoles") :
                  communityText("Categorías", "Categories")) + " · \(record.content.categories.count)/24")
        } footer: {
            Text(record.content.isROMStore ?
                 communityText("Si quitas una consola, reasigna sus ROMs antes de exportar.", "If you remove a console, reassign its ROMs before exporting.") :
                 communityText("Al eliminar una categoría, sus apps quedan sin categoría.",
                               "Deleting a category leaves its apps uncategorized."))
        }
        Section {
            ForEach($record.content.apps) { $app in
                let key = app.id
                DisclosureGroup(isExpanded: Binding(get: { expanded == key },
                                                     set: { expanded = $0 ? key : nil })) {
                    BBStoreAppFields(app: $app, categories: record.content.categories,
                                     roms: record.content.isROMStore, choosePhoto: { photo = .app(key) })
                } label: {
                    BBCommunityCard(app: app, design: record.content,
                                    descriptionLineLimit: record.content.isROMStore && expanded != key ? 3 : nil)
                }
                .id(key)
            }.onDelete { indices in
                expanded = nil
                record.content.apps.remove(atOffsets: indices)
            }.onMove { record.content.apps.move(fromOffsets: $0, toOffset: $1) }
            if !editMode.isEditing {
                Button {
                    var item = BBStoreDraft.App()
                    if record.content.isROMStore { item.icon = .game }
                    record.content.apps.append(item)
                    expanded = item.id
                } label: {
                    Label(record.content.isROMStore ? communityText("Añadir ROM", "Add ROM") :
                          communityText("Añadir app", "Add app"), systemImage: "plus.circle")
                }.disabled(record.content.apps.count >= 100)
                .accessibilityIdentifier("store.creator.addApp")
            }
        } header: { Text((record.content.isROMStore ? "ROMs" : "Apps") + " · \(record.content.apps.count)/100") }
    }

    @ViewBuilder private var preview: some View {
        if let links = record.content.creatorLinks, !links.isEmpty {
            Section(communityText("Botones de la tienda", "Store buttons")) {
                ForEach(links) { row in
                    Label(row.label.isEmpty ? row.kind.title : row.label, systemImage: row.kind.symbol)
                }
            }
        }
        Section {
            if record.content.apps.isEmpty {
                Text(record.content.isROMStore ? communityText("Añade una ROM para ver su ficha.", "Add a ROM to preview its listing.") :
                     communityText("Añade una app para ver sus fichas aquí.", "Add an app to preview its listing."))
            }
            if record.content.isROMStore {
                ForEach(record.content.categories) { console in
                    let group = record.content.apps.filter { $0.category == console.id }
                    if !group.isEmpty {
                        Text(console.name).font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(group) { previewCard($0) }
                    }
                }
                let unassigned = record.content.apps.filter { $0.category.isEmpty }
                if !unassigned.isEmpty {
                    Text(communityText("Falta elegir consola", "Choose a console")).font(.headline)
                    ForEach(unassigned) { previewCard($0) }
                }
            } else {
                ForEach(record.content.apps) { previewCard($0) }
            }
        } header: { Text(communityText("Vista previa", "Preview")) }
    }

    @ViewBuilder private func previewCard(_ app: BBStoreDraft.App) -> some View {
        if record.content.isROMStore {
            DisclosureGroup(isExpanded: Binding(get: { expandedPreview == app.id },
                                                 set: { expandedPreview = $0 ? app.id : nil })) {
                previewDestination(app)
            } label: {
                BBCommunityCard(app: app, design: record.content,
                                descriptionLineLimit: expandedPreview == app.id ? nil : 3)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                BBCommunityCard(app: app, design: record.content)
                previewDestination(app)
            }
        }
    }

    private func previewDestination(_ app: BBStoreDraft.App) -> some View {
        Text((try? record.content.listingDestination(app))?.host ??
             communityText("Falta un enlace HTTPS válido", "Enter a valid HTTPS link"))
            .font(.caption.bold())
    }

    @State private var additionalCatalog = false
    @State private var catalogSuffix = ""
    private var exportFilename: String {
        asArchive ? String(jsonFilename.dropLast(5)) + ".bstore" : jsonFilename
    }
    private var jsonFilename: String {
        guard additionalCatalog else { return BBStoreDraft.filename }
        let suffix = catalogSuffix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return suffix.isEmpty ? record.content.additionalFilename : "bloombox-store-" + suffix + ".json"
    }

    private var delivery: some View {
        Section {
            Picker(communityText("Formato de exportación", "Export format", portuguese: "Formato de exportação"),
                   selection: $asArchive) {
                Text("JSON Legacy").tag(false)
                Text("BloomStore (.bstore)").tag(true)
            }.accessibilityIdentifier("store.creator.format")
            if pane == 2 {
                Text(communityText("Tamaño estimado", "Estimated size", portuguese: "Tamanho estimado") + " · " + (sizeEstimate ?? "—"))
                    .font(.footnote)
                    .task(id: asArchive) {
                        sizeEstimate = nil
                        let snapshot = record
                        let format = asArchive
                        let count = try? await BBStoreWork.run(priority: .utility) {
                            try snapshot.prepareExport(archive: format).bytes.count
                        }
                        if let count, !Task.isCancelled {
                            sizeEstimate = ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
                        }
                    }
            }
            if preparing { ProgressView() }
            Toggle(communityText("Tienda adicional del repositorio", "Additional store in this repository"),
                   isOn: $additionalCatalog)
            if additionalCatalog {
                TextField(communityText("Sufijo opcional, p. ej. indie", "Optional suffix, e.g. indie"),
                          text: $catalogSuffix)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Button { prepare(share: false) } label: {
                Label(communityText("Guardar en Archivos", "Save to Files"), systemImage: "folder")
            }.accessibilityIdentifier("store.creator.export")
            Button { prepare(share: true) } label: {
                Label(communityText("Compartir catálogo", "Share catalog", portuguese: "Compartilhar catálogo"), systemImage: "square.and.arrow.up")
            }
        } header: { Text(exportFilename).textCase(nil) }
          footer: {
            if asArchive {
                Text(communityText("Para BloomBox 5.2. Usa enlaces HTTPS públicos sin secretos. Las páginas admiten anclas simples. Se crea una copia sin publicar.",
                                   "For BloomBox 5.2. Use public HTTPS links without secrets. Web pages accept simple anchors. Saves an unpublished copy.",
                                   portuguese: "Para BloomBox 5.2. Use links HTTPS públicos sem segredos. Páginas aceitam âncoras simples. Salva uma cópia sem publicar."))
            } else {
                if record.importedRevision != nil {
                    Text(communityText("JSON omite la revisión y el inventario. El archivo original se conserva.",
                                       "JSON omits the revision and inventory. The original is preserved.",
                                       portuguese: "JSON omite a revisão e o inventário. O original é preservado."))
                }
                Text(communityText("Para publicar, sube este JSON a la raíz de tu repositorio público (hasta seis tiendas por repositorio) y añade el tema bloombox-store manualmente. BloomBox no publica ni conecta tu cuenta.",
                               "To publish, upload this JSON to the root of your public repository (up to six stores per repository) and add the bloombox-store topic yourself. BloomBox does not publish or connect to your account."))
            }
          }
    }

    private func prepare(share: Bool) {
        guard !closing, !exporting, !sharing else { return }
        guard BBStoreDraft.validManifestFilename(jsonFilename) else {
            message = communityText("Usa hasta 40 letras sin acentos, números o guiones. Empieza y termina con una letra o un número.",
                                    "Use up to 40 unaccented letters, digits, or hyphens. Start and end with a letter or digit.")
            return
        }
        guard !preparing else { return }
        preparing = true
        let snapshot = record
        let archive = asArchive
        exportTask = Task { @MainActor in
            defer { preparing = false }
            await deliver(snapshot, archive: archive, share: share)
        }
    }

    @MainActor private func deliver(_ snapshot: BBStoredDraft, archive: Bool, share: Bool) async {
        do {
            let (bytes, receipt) = try await BBStoreWork.run(priority: .userInitiated) {
                try snapshot.prepareExport(archive: archive)
            }
            guard !closing, !Task.isCancelled, archive == asArchive, snapshot.content == record.content else { return }
            exportSnapshot = receipt
            if share {
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
                let url = directory.appendingPathComponent(exportFilename)
                shareURL = url
                try bytes.write(to: url, options: .atomic)
                sharing = true
            } else {
                file = BBStoreFile(data: bytes)
                exporting = true
            }
        } catch is CancellationError { return }
        catch let problem as BBStoreDraft.Problem {
            switch problem {
            case .summary(let n):
                showListingProblem(n, fallback: problem.hint, detail: communityText(
                    "Revisa la descripción de esta ficha (máximo 300 caracteres), no la de la tienda.",
                    "Check this listing’s description (maximum 300 characters), not the store description."))
            case .page(let n):
                showListingProblem(n, fallback: problem.hint, detail: record.content.isROMStore ? communityText(
                    "Añade un enlace HTTPS válido a la ROM o a su página de descarga. Con un enlace válido basta.",
                    "Add a valid HTTPS link to the ROM or its download page. One valid link is enough.") : communityText(
                    "Usa una URL HTTPS válida a la página de descarga o al archivo IPA o APK.",
                    "Use a valid HTTPS URL to the download page or the IPA or APK file."))
            case .archiveLink(let n):
                showListingProblem(n, fallback: problem.hint, detail: communityText(
                    "BloomStore requiere un enlace HTTPS público, sin credenciales ni parámetros privados. Se permiten anclas simples en las páginas web.",
                    "BloomStore requires a public HTTPS link without credentials or private parameters. Simple anchors are allowed on web pages.",
                    portuguese: "BloomStore exige um link HTTPS público, sem credenciais nem parâmetros privados. Âncoras simples são permitidas em páginas web."))
            case .romDownload(let n):
                showListingProblem(n, fallback: problem.hint, detail: communityText(
                    "Revisa el segundo enlace: debe ser una URL HTTPS válida.",
                    "Check the second link: it must use a valid HTTPS URL."))
            default:
                repairListing = nil
                message = problem.hint
            }
        } catch {
            cleanShare()
            message = communityText("Revisa los enlaces públicos, el formato y el espacio disponible.",
                                    "Check public links, format and available storage.",
                                    portuguese: "Confira os links públicos, o formato e o espaço disponível.")
        }
    }

    private func showListingProblem(_ n: Int, fallback: String, detail: String) {
        guard n > 0, record.content.apps.indices.contains(n - 1) else {
            repairListing = nil
            message = fallback
            return
        }
        let item = record.content.apps[n - 1]
        let label = record.content.isROMStore ? "ROM" : "App"
        let title = item.name.isEmpty ? "\(label) \(n)" : "\(label) · \(item.name)"
        repairListing = item.id
        message = title + "\n" + detail
    }

    private func finishExport(completed: Bool) {
        guard let snapshot = exportSnapshot else { return }
        exportSnapshot = nil
        guard completed else { return }
        record.importedRevision = snapshot.importedRevision
        Task { @MainActor in
            do {
                try await BBStoreDraftLibrary.shared.markExported(snapshot)
                NotificationCenter.default.post(name: .bloomBoxStoreDraftExportsChanged, object: nil)
            } catch {
                message = communityText("El archivo se exportó, pero no se pudo guardar el acceso a edición.",
                                        "The file was exported, but the edit shortcut could not be saved.")
            }
        }
    }

    private func cleanShare() {
        if let shareURL { try? FileManager.default.removeItem(at: shareURL.deletingLastPathComponent()) }
        shareURL = nil
    }
}

private struct BBStoreShareSheet: UIViewControllerRepresentable {
    let url: URL
    let completed: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, success, _, _ in
            DispatchQueue.main.async { completed(success) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct BBStoreField: View {
    let title: String
    @Binding var value: String
    var limit: Int? = nil
    var multiline = false
    var url = false
    var downloadLink = false
    @State private var directDrive: URL?

    private func recognizeDrive(_ text: String) {
        let original = BBExternalCatalog.link(text.trimmingCharacters(in: .whitespacesAndNewlines))
        directDrive = original.flatMap { BBDriveROMSource($0) == nil ? nil : resolveDriveURL($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            if multiline {
                TextEditor(text: $value).frame(minHeight: 78).accessibilityLabel(title)
            } else if url {
                TextField(title, text: $value).keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
            } else {
                TextField(title, text: $value)
            }
            if downloadLink && directDrive != nil {
                Text(communityText("BloomBox intentará descargar este archivo de Drive sin abrir la página.",
                                   "BloomBox will try to download this Drive file without opening its page."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let limit {
                Text(communityText("\(value.count)/\(limit) caracteres", "\(value.count)/\(limit) characters"))
                    .font(.caption).foregroundStyle(value.count > limit ? Color.red : Color.secondary)
            }
        }
        .onAppear { if downloadLink { recognizeDrive(value) } }
        .onChange(of: value) { if downloadLink { recognizeDrive($0) } }
    }
}

private struct BBStoreIconPicker: View {
    @Binding var selection: BBStoreDraft.Icon
    var body: some View {
        Picker(communityText("Icono", "Icon"), selection: $selection) {
            ForEach(BBStoreDraft.Icon.allCases, id: \.self) { item in
                Label(item.label, systemImage: item.rawValue).tag(item)
            }
        }.pickerStyle(.menu)
    }
}

private struct BBStoreAppFields: View {
    @Binding var app: BBStoreDraft.App
    let categories: [BBStoreDraft.Category]
    let roms: Bool
    let choosePhoto: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BBStoreField(title: roms ? communityText("Nombre de la ROM", "ROM name") :
                         communityText("Nombre de la app", "App name"), value: $app.name, limit: BBStoreDraft.nameLimit)
            BBStoreField(title: roms ? communityText("Versión (opcional)", "Version (optional)") :
                         communityText("Versión", "Version"), value: $app.version, limit: BBStoreDraft.versionLimit)
            if app.iconJPEG == nil { BBStoreIconPicker(selection: $app.icon) }
            Button(action: choosePhoto) {
                Label(roms ? communityText("Foto para la ROM", "Choose ROM artwork") :
                      communityText("Foto para el icono de la app", "Choose app icon photo"), systemImage: "photo")
            }.buttonStyle(.borderless).accessibilityIdentifier("store.creator.appIconPhoto")
            if app.iconJPEG != nil {
                Button(communityText("Usar símbolo", "Use symbol")) { app.iconJPEG = nil }
                    .buttonStyle(.borderless)
            }
            Text(communityText("La foto se incluye al exportar la tienda.",
                               "The photo is included when you export this store."))
                .font(.footnote).foregroundStyle(.secondary)
            Picker(roms ? communityText("Consola", "Console") : communityText("Categoría", "Category"), selection: $app.category) {
                Text(roms ? communityText("Elige una consola", "Choose a console") :
                     communityText("Sin categoría", "Uncategorized")).tag("")
                ForEach(categories) { Text($0.name).tag($0.id) }
            }.pickerStyle(.menu)
            BBStoreField(title: roms ? communityText("Descripción de la ROM", "ROM description") :
                         communityText("Descripción de la app", "App description"), value: $app.description, limit: BBStoreDraft.descriptionLimit, multiline: true)
            BBStoreField(title: roms ? communityText("Enlace HTTPS a la página o ROM", "HTTPS page or ROM link") :
                         communityText("Enlace de descarga HTTPS", "HTTPS download link"), value: $app.pageURL,
                         url: true, downloadLink: true)
            if roms {
                BBStoreField(title: communityText("Segundo enlace HTTPS (opcional)", "Second HTTPS link (optional)"),
                             value: Binding(get: { app.romURL ?? "" }, set: { app.romURL = $0.isEmpty ? nil : $0 }),
                             url: true, downloadLink: true)
                Text(communityText("Un enlace basta: pega la página de descarga o el archivo de la ROM. Puedes añadir otro enlace si quieres.",
                                   "One link is enough: paste the download page or the ROM file URL. A second link is optional."))
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(communityText("Pega la página de descarga o un enlace directo al archivo IPA o APK.",
                                   "Paste the download page or a direct link to the IPA or APK file."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 8)
    }
}

private extension BBStoreDraft.Problem {
    var hint: String {
        switch self {
        case .name: return communityText("Revisa el nombre de la tienda.", "Check the store name.")
        case .author: return communityText("Revisa el autor.", "Check the author.")
        case .description: return communityText("Revisa «Identidad → Descripción»: escribe de 1 a 300 caracteres.", "Check Identity → Description: enter 1–300 characters.")
        case .appCount: return communityText("Incluye entre 1 y 100 apps.", "Include 1 to 100 apps.")
        case .categoryCount: return communityText("Elige hasta 24 categorías.", "Choose up to 24 categories.")
        case .category(let n): return communityText("Categoría \(n) vacía, repetida o inválida.", "Category \(n) is empty, duplicated or invalid.")
        case .resource: return communityText("Revisa las fotos.", "Check the photos.")
        case .creatorLinks: return communityText("Revisa el texto y la URL HTTPS de los botones. YouTube y GitHub requieren sus dominios oficiales.",
                                                "Check the button labels and HTTPS URLs. YouTube and GitHub require their official domains.")
        case .appName(let n): return communityText("App \(n) · Revisa el nombre.", "App \(n) · Check the name.")
        case .version(let n): return communityText("App \(n) · Revisa la versión.", "App \(n) · Check the version.")
        case .summary(let n): return communityText("App \(n) · Revisa la descripción (máximo 300 caracteres).", "App \(n) · Check the description (maximum 300 characters).")
        case .page(let n): return communityText("App \(n) · Revisa que el enlace de descarga use HTTPS.", "App \(n) · Check that the download link uses HTTPS.")
        case .archiveLink(let n): return communityText("Ficha \(n) · Revisa el enlace público de BloomStore.", "Listing \(n) · Check the public BloomStore link.", portuguese: "Item \(n) · Confira o link público do BloomStore.")
        case .romDownload(let n): return communityText("ROM \(n) · Revisa que el segundo enlace use HTTPS.",
                                                          "ROM \(n) · Check that the second link uses HTTPS.")
        case .group(let n): return communityText("App \(n) · Revisa la categoría.", "App \(n) · Check the category.")
        case .size: return communityText("El JSON supera 256 KiB. Reduce fotos o fichas.", "The JSON exceeds 256 KiB. Reduce photos or listings.")
        }
    }
}

import SwiftUI

/// Host-independent Home app menu. It only sees actions and display state:
/// LiveContainer/SideStore model ownership remains with the caller's adapter.
struct BloomBoxHomeContextMenu: View {
    struct Folder: Identifiable {
        let id: String
        let name: String
    }

    struct State {
        let isRunning: Bool
        let isSigning: Bool
        let isSideStore: Bool
        let englishUI: Bool
        let isFavorite: Bool
        let isInDock: Bool
        let dockHasSpace: Bool
        let isInFolder: Bool
        let networkBlocked: Bool
        let simultaneousAudioEnabled: Bool
        let pageIndices: [Int]
        let folders: [Folder]
        let categories: [String]
        let mediaTag: BloomBoxMediaTag
        var menuOrder: [String] = BloomBoxContextMenuPreferences.iosItems
    }

    struct Actions {
        let launch: () -> Void
        let launchJIT: (() -> Void)?
        let editHome: () -> Void
        let rename: () -> Void
        let changeIcon: () -> Void
        let toggleFavorite: () -> Void
        let moveToHome: () -> Void
        let moveToDock: () -> Void
        let moveToPage: (Int) -> Void
        let newPage: () -> Void
        let newFolder: () -> Void
        let moveToFolder: (String) -> Void
        let removeFromFolder: () -> Void
        let setCategory: (String?) -> Void
        let newCategory: () -> Void
        let setMediaTag: (BloomBoxMediaTag) -> Void
        let toggleNetwork: () -> Void
        let toggleSimultaneousAudio: () -> Void
        let addTweak: () -> Void
        let settings: () -> Void
        let uninstall: () -> Void
        let removeFromHome: () -> Void
    }

    let state: State
    let actions: Actions

    var body: some View {
        ForEach(state.menuOrder, id: \.self) { item in
            menuItem(item)
        }
    }

    @ViewBuilder private func menuItem(_ item: String) -> some View {
        switch item {
        case "launch":
            Button(state.englishUI ? "Launch" : "Abrir", systemImage: "play.fill", action: actions.launch)
                .disabled(state.isRunning || state.isSigning)
        case "launchJIT":
            if let jit = actions.launchJIT {
                Button(state.englishUI ? "Launch with JIT" : "Abrir con JIT", systemImage: "bolt.fill", action: jit)
                    .disabled(state.isSideStore)
            }
        case "edit":
            Button(state.englishUI ? "Edit Home Screen" : "Editar escritorio", systemImage: "square.grid.3x3", action: actions.editHome)
        case "rename":
            Button(state.englishUI ? "Rename" : "Renombrar", systemImage: "pencil", action: actions.rename)
        case "icon":
            Button(state.englishUI ? "Change app icon" : "Cambiar icono", systemImage: "photo", action: actions.changeIcon)
        case "favorite":
            Button(state.isFavorite ? (state.englishUI ? "Unfavorite" : "Quitar favorito") : (state.englishUI ? "Favorite" : "Favorito"), systemImage: "star", action: actions.toggleFavorite)
        case "dock":
            if state.isInDock {
                Button(state.englishUI ? "Remove from Dock" : "Sacar del Dock", systemImage: "rectangle.bottomthird.inset.filled", action: actions.moveToHome)
            } else if state.dockHasSpace {
                Button(state.englishUI ? "Add to Dock" : "Añadir al Dock", systemImage: "rectangle.bottomthird.inset.filled", action: actions.moveToDock)
            }
        case "page":
            Menu(state.englishUI ? "Move to Page" : "Mover a página", systemImage: "rectangle.on.rectangle") {
                ForEach(state.pageIndices, id: \.self) { index in
                    Button("\(state.englishUI ? "Page" : "Página") \(index + 1)") { actions.moveToPage(index) }
                }
                Button(state.englishUI ? "New Page" : "Nueva página", action: actions.newPage)
            }
        case "folder":
            Menu(state.englishUI ? "Folder" : "Carpeta", systemImage: "folder") {
                Button(state.englishUI ? "New Folder" : "Nueva carpeta", action: actions.newFolder)
                ForEach(state.folders) { folder in
                    Button(folder.name) { actions.moveToFolder(folder.id) }
                }
                if state.isInFolder {
                    Button(state.englishUI ? "Move out of Folder" : "Sacar de carpeta", action: actions.removeFromFolder)
                }
            }
        case "labels":
            Menu(state.englishUI ? "Labels" : "Etiquetas", systemImage: "tag.fill") {
                ForEach(BloomBoxMediaTag.allCases) { tag in
                    Button {
                        actions.setMediaTag(tag)
                    } label: {
                        Label(tag == .automatic ? (state.englishUI ? "Automatic" : "Automático")
                              : tag == .music ? (state.englishUI ? "Music" : "Música")
                              : tag == .video ? "Video"
                              : (state.englishUI ? "Not media" : "No es multimedia"),
                              systemImage: state.mediaTag == tag ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
        case "category":
            Menu(state.englishUI ? "Category" : "Categoría", systemImage: "tag") {
                ForEach(state.categories, id: \.self) { name in
                    Button(name) { actions.setCategory(name) }
                }
                Button(state.englishUI ? "New Category…" : "Nueva categoría…", action: actions.newCategory)
                Button(state.englishUI ? "Uncategorized" : "Sin categoría") { actions.setCategory(nil) }
            }
        case "audio":
            Button(state.simultaneousAudioEnabled
                   ? (state.englishUI ? "Disable simultaneous audio" : "Desactivar audio simultáneo")
                   : (state.englishUI ? "Allow simultaneous audio" : "Permitir audio simultáneo"),
                   systemImage: state.simultaneousAudioEnabled ? "speaker.wave.2.fill" : "speaker.wave.2",
                   action: actions.toggleSimultaneousAudio)
                .disabled(state.isRunning || state.isSigning)
        case "network":
            Button(state.networkBlocked ? (state.englishUI ? "Allow Internet" : "Permitir Internet") : (state.englishUI ? "Block Internet (experimental)" : "Bloquear Internet (experimental)"),
                   systemImage: state.networkBlocked ? "wifi" : "wifi.slash", action: actions.toggleNetwork)
                .disabled(state.isRunning)
        case "tweak":
            Button(state.englishUI ? "Add Tweak" : "Añadir Tweak", systemImage: "square.and.arrow.down.on.square", action: actions.addTweak)
                .disabled(state.isSigning)
        case "settings":
            Button(state.englishUI ? "LiveContainer Settings" : "Ajustes de LiveContainer", systemImage: "gearshape", action: actions.settings)
        case "uninstall":
            Button(state.englishUI ? "Uninstall app" : "Desinstalar app", systemImage: "trash", role: .destructive, action: actions.uninstall)
                .disabled(state.isRunning || state.isSigning)
        case "home":
            Button(state.englishUI ? "Remove from Home Screen" : "Quitar del escritorio", systemImage: "minus.circle", role: .destructive, action: actions.removeFromHome)
        default: EmptyView()
        }
    }
}

/// Separate persisted menu order and visibility for each launcher. Unknown IDs
/// are ignored, newly introduced actions are appended, and old installs retain defaults.
struct BloomBoxContextMenuPreferences: Codable {
    static let iosItems = ["launch", "launchJIT", "edit", "rename", "icon", "favorite", "dock", "page", "folder", "labels", "category", "audio", "network", "tweak", "settings", "uninstall", "home", "orientation"]
    static let novaItems = ["launch", "home", "folder", "jit", "launchJIT", "rename", "icon", "favorite", "network", "audio", "tweak", "settings", "orientation", "uninstall", "dock", "page"]

    var order: [String]
    var hidden: Set<String>

    static func read(_ raw: String, nova: Bool) -> Self {
        let items = nova ? novaItems : iosItems
        let decoded = (try? JSONDecoder().decode(Self.self, from: Data(raw.utf8)))
            ?? Self(order: items, hidden: [])
        var seen = Set<String>()
        let ordered = (decoded.order + items).filter { items.contains($0) && seen.insert($0).inserted }
        return Self(order: ordered, hidden: decoded.hidden.intersection(Set(items)))
    }

    var visible: [String] { order.filter { !hidden.contains($0) } }

    var encoded: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func label(_ item: String, english: Bool) -> String {
        let titles: [String: (String, String)] = [
            "launch": ("Open app", "Abrir aplicación"),
            "launchJIT": ("Launch with JIT", "Abrir con JIT"),
            "jit": ("Enable / disable JIT", "Activar / desactivar JIT"),
            "edit": ("Edit Home", "Editar escritorio"),
            "rename": ("Rename", "Cambiar nombre"),
            "icon": ("App icon", "Personalizar icono"),
            "favorite": ("Favorite", "Favorito"),
            "dock": ("Dock", "Dock"),
            "page": ("Move to page", "Mover a página"),
            "folder": ("Folders", "Carpetas"),
            "labels": ("Labels", "Etiquetas"),
            "category": ("Category", "Categoría"),
            "audio": ("Simultaneous audio", "Audio simultáneo"),
            "network": ("Internet access", "Acceso a internet"),
            "tweak": ("Add tweak", "Añadir tweak"),
            "settings": ("App settings", "Información y ajustes de app"),
            "uninstall": ("Uninstall", "Desinstalar"),
            "home": ("Add / remove from Home", "Añadir / quitar del escritorio"),
            "orientation": ("Orientation", "Orientación")
        ]
        guard let title = titles[item] else { return item }
        return english ? title.0 : title.1
    }
}

struct BloomBoxContextMenuSettings: View {
    @AppStorage private var ios: String
    @AppStorage private var nova: String
    @State private var editingNova = false
    let english: Bool

    init(defaults: UserDefaults, english: Bool) {
        _ios = AppStorage(wrappedValue: "", "BloomBoxContextMenuIOSV1", store: defaults)
        _nova = AppStorage(wrappedValue: "", "BloomBoxContextMenuNovaV1", store: defaults)
        self.english = english
    }

    private var preferences: BloomBoxContextMenuPreferences {
        BloomBoxContextMenuPreferences.read(editingNova ? nova : ios, nova: editingNova)
    }

    private func save(_ value: BloomBoxContextMenuPreferences) {
        if editingNova { nova = value.encoded } else { ios = value.encoded }
    }

    private func move(_ item: String, by offset: Int) {
        var value = preferences
        guard let index = value.order.firstIndex(of: item), value.order.indices.contains(index + offset) else { return }
        value.order.swapAt(index, index + offset)
        save(value)
    }

    var body: some View {
        Form {
            Picker(english ? "Launcher" : "Interfaz", selection: $editingNova) {
                Text("iOS Launcher").tag(false)
                Text("Nova Launcher").tag(true)
            }.pickerStyle(.segmented)
            Section {
                ForEach(preferences.order, id: \.self) { item in
                    HStack {
                        Toggle(BloomBoxContextMenuPreferences.label(item, english: english), isOn: Binding(
                            get: { !preferences.hidden.contains(item) },
                            set: { enabled in
                                var value = preferences
                                if enabled { value.hidden.remove(item) } else { value.hidden.insert(item) }
                                save(value)
                            }))
                        Button { move(item, by: -1) } label: { Image(systemName: "chevron.up").padding(5) }
                            .buttonStyle(.borderless)
                            .disabled(preferences.order.first == item)
                            .accessibilityLabel(english ? "Move up" : "Subir")
                        Button { move(item, by: 1) } label: { Image(systemName: "chevron.down").padding(5) }
                            .buttonStyle(.borderless)
                            .disabled(preferences.order.last == item)
                            .accessibilityLabel(english ? "Move down" : "Bajar")
                    }
                }
            } header: {
                Text(english ? "Visible actions and order" : "Opciones visibles y orden")
            } footer: {
                Text(english ? "Only actions available for the selected app are shown." : "Solo aparecen las opciones compatibles con cada aplicación.")
            }
            Button(english ? "Restore default menu" : "Restaurar menú predeterminado") {
                if editingNova { nova = "" } else { ios = "" }
            }
        }
        .navigationTitle(english ? "Context menu" : "Menú contextual")
        .navigationBarTitleDisplayMode(.inline)
    }
}

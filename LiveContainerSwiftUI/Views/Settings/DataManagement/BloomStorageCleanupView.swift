import SwiftUI

struct BloomStorageCleanupView: View {
    typealias Item = BloomStorageCleanup.Entry
    typealias Kind = BloomStorageCleanup.Kind
    var trashRoot: String? = nil
    var initialName: String? = nil
    var clearIcons: (() -> Void)? = nil
    let didChange: () async -> Void
    @State private var items: [Item] = []
    @State private var selected = Set<UUID>()
    @State private var networking = false
    @State private var icons = false
    @State private var networkSize = 0
    @State private var working = true
    @State private var confirming = false
    @State private var result = ""

    private var chosen: [Item] { items.filter { selected.contains($0.id) } }
    private var size: String {
        format(chosen.reduce(Int64(networking ? networkSize : 0)) { $0 + $1.bytes })
    }
    private func format(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    var body: some View {
        BloomSettingsForm {
            Section {
                if working { ProgressView("Revisando archivos…") }
                if !result.isEmpty { Text(result).font(.callout) }
                Button("Liberar espacio · \(size)") { confirming = true }
                    .disabled(working || (selected.isEmpty && !networking && !icons))
                    .accessibilityIdentifier("bloombox.storage.cleanup.confirm")
            } footer: {
                Text("Tamaño estimado. Las copias recientes se conservan al menos seis horas. La papelera puede incluir partidas guardadas.")
            }
            if !working {
                if trashRoot == nil {
                    Section("Cachés") {
                        Toggle("Caché de red · \(format(Int64(networkSize)))", isOn: $networking)
                        if clearIcons != nil { Toggle("Regenerar iconos de apps", isOn: $icons) }
                        group(.cache, title: "Caché de noticias")
                    }
                    Section("Archivos temporales") { group(.temporary, title: "Temporales de BloomBox") }
                    Section("Carpetas vacías") { group(.empty, title: "Carpetas de Archivos") }
                }
                Section("Papelera") {
                    group(.trash, title: "Vaciar papelera")
                        .accessibilityIdentifier("bloombox.storage.trash.all")
                    ForEach(items.filter { $0.kind == .trash }) { item in
                        Toggle(isOn: binding([item])) {
                            Text(item.name)
                            Text("\(item.folder[1]) · \(format(item.bytes))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Liberar espacio")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload(first: true) }
        .confirmationDialog("¿Eliminar la selección? · \(size)", isPresented: $confirming, titleVisibility: .visible) {
            Button("Eliminar definitivamente", role: .destructive) {
                working = true
                Task { await clean() }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(chosen.contains { $0.kind == .trash }
                 ? "Los elementos elegidos de la papelera y sus partidas se perderán. No se puede deshacer."
                 : "Solo se limpiarán las categorías seleccionadas. Los iconos se regeneran al usarlos.")
        }
    }

    private func binding(_ entries: [Item]) -> Binding<Bool> {
        let ids = Set(entries.map(\.id))
        return Binding(get: { !ids.isEmpty && ids.isSubset(of: selected) }, set: { value in
            if value { selected.formUnion(ids) } else { selected.subtract(ids) }
        })
    }

    private func group(_ kind: Kind, title: String) -> some View {
        let entries = items.filter { $0.kind == kind }
        let bytes = entries.reduce(Int64(0)) { $0 + $1.bytes }
        return Toggle("\(title) (\(entries.count)) · \(format(bytes))", isOn: binding(entries))
            .disabled(entries.isEmpty)
    }

    @MainActor private func reload(first: Bool) async {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let entries = await Task.detached(priority: .utility) { BloomStorageCleanup.plan(home: home) }.value
        if let trashRoot {
            items = entries.filter { $0.kind == .trash && $0.folder[1] == trashRoot }
        } else { items = entries }
        if first, let initialName {
            selected = Set(items.filter { $0.name == initialName }.map(\.id))
        }
        networkSize = URLCache.shared.currentDiskUsage
        working = false
    }

    @MainActor private func clean() async {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let targets = chosen
        if icons { clearIcons?() }
        if networking { URLCache.shared.removeAllCachedResponses() }
        let failed = await Task.detached(priority: .utility) {
            targets.filter { !BloomStorageCleanup.remove($0, home: home) }.count
        }.value
        result = failed == 0 ? "Limpieza terminada." : "No se pudieron limpiar \(failed) elementos. Revisa la lista actualizada."
        selected.removeAll()
        networking = false
        icons = false
        await didChange()
        await reload(first: false)
    }
}

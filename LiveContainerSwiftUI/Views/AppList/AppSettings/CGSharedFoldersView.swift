import SwiftUI

struct CGSharedFoldersView: View {
    @ObservedObject var container: LCContainer
    let bundleID: String
    @State private var grants: [String: String] = [:]
    @State private var choosing = false
    @State private var pending: String?
    @State private var problem: String?
    private var en: Bool { BloomBoxL10n.isEnglish }
    private var storageKey: String {
        BloomBoxRPGLegacyLaunch.grantKey(bundleID: bundleID, container: container.folderName)
    }
    private func alias(_ path: String) -> String {
        "BloomBox " + path.replacingOccurrences(of: "/", with: " - ")
    }

    /// Uses the existing user-managed permission record; does not change
    /// ContainerGuard or iOS restrictions. Only explicit RetroArch launch routes call it.
    @MainActor static func retroArchInitialGrant(container: LCContainer, bundleID: String) -> [String: String]? {
        guard bundleID.lowercased() == BloomBoxRetroArchLibrary.guestBundleID,
              container.appIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame,
              container.containerGuardEnabled, container.storageBookMark == nil,
              LCSharedUtils.getContainerUsingLCScheme(withFolderName: container.folderName) == nil else { return nil }

        let key = BloomBoxRPGLegacyLaunch.grantKey(bundleID: bundleID, container: container.folderName)
        guard let initial = BloomBoxRPGLegacyLaunch.initialRetroArchROMGrant(
            savedValue: UserDefaults.standard.object(forKey: key)
        ) else { return nil }

        let root = BloomBoxRPGGameLibrary.folder
        let fm = FileManager.default
        let folder = LCPath.docPath.appendingPathComponent(root, isDirectory: true)
        let shortcut = container.containerURL.appendingPathComponent("Documents/BloomBox " + root)
        if let link = try? fm.destinationOfSymbolicLink(atPath: shortcut.path) {
            guard link.hasPrefix("/"),
                  URL(fileURLWithPath: link).standardizedFileURL.resolvingSymlinksInPath().path ==
                    folder.standardizedFileURL.resolvingSymlinksInPath().path else { return nil }
        } else if fm.fileExists(atPath: shortcut.path) {
            return nil
        }
        if !fm.fileExists(atPath: folder.path) {
            guard (try? fm.destinationOfSymbolicLink(atPath: folder.path)) == nil,
                  (try? fm.createDirectory(at: folder, withIntermediateDirectories: false)) != nil else { return nil }
        }
        guard CGFolderBrowser.valid(root) else { return nil }
        return initial
    }

    @MainActor static func saveRetroArchInitialGrant(_ grant: [String: String], container: LCContainer, bundleID: String) {
        guard let current = retroArchInitialGrant(container: container, bundleID: bundleID), current == grant else { return }
        let key = BloomBoxRPGLegacyLaunch.grantKey(bundleID: bundleID, container: container.folderName)
        UserDefaults.standard.set(current, forKey: key)
    }

    var body: some View {
        List {
            Section {
                Button { choosing = true } label: {
                    Label(en ? "Add folder" : "Añadir carpeta", systemImage: "folder.badge.plus")
                }
                .disabled(!container.containerGuardEnabled || grants.count >= 24)
            } footer: {
                Text(en ? "Choose a folder or just one console. Subfolders are included. Shortcuts appear in the app’s Documents folder on the next launch. No games are copied." :
                     "Elige una carpeta o una sola consola. Se incluyen sus subcarpetas. Los accesos aparecen en Documents de la app al volver a abrirla. No se copian juegos.")
            }
            if !grants.isEmpty {
                Section {
                    ForEach(grants.keys.sorted(), id: \.self) { path in
                        grantRow(path)
                    }
                } header: {
                    Text(container.name)
                } footer: {
                    Text(en ? "These permissions are enforced by ContainerGuard inside the app process. Keep it on. Revoking access does not delete your original files." :
                         "ContainerGuard aplica estos permisos dentro del proceso. Mantenlo activo. Revocar un permiso conserva los archivos originales.")
                }
            }
        }
        .navigationTitle(en ? "Shared folders" : "Carpetas compartidas")
        .onAppear { grants = UserDefaults.standard.dictionary(forKey: storageKey) as? [String:String] ?? [:] }
        .sheet(isPresented: $choosing) {
            CGFolderBrowser { path in
                choosing = false
                save(path, "read")
            }
        }
        .alert(en ? "Allow changes?" : "¿Permitir cambios?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { path in
            Button(en ? "Allow" : "Permitir", role: .destructive) { save(path, "write") }
            Button(en ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: { path in
            Text(en ? "The app can edit and delete original files in \(path)." : "La app podrá editar y borrar los archivos originales de \(path).")
        }
        .alert("ContainerGuard", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    private func grantRow(_ path: String) -> some View {
        let writable = grants[path] == "write"
        return VStack(alignment: .leading, spacing: 6) {
            Label(path, systemImage: "folder.fill").font(.headline)
            Text("Documents/" + alias(path)).font(.caption).foregroundStyle(.secondary)
            if !CGFolderBrowser.valid(path) {
                Text(en ? "Folder unavailable" : "Carpeta no disponible").foregroundStyle(.orange)
            }
            Menu {
                Button(en ? "Read only" : "Solo lectura") { save(path, "read") }
                Button(en ? "Read and write" : "Lectura y escritura") { pending = path }
                Divider()
                Button(en ? "Revoke access" : "Revocar acceso", role: .destructive) { save(path, nil) }
            } label: {
                Label(writable ? (en ? "Read and write" : "Lectura y escritura") : (en ? "Read only" : "Solo lectura"),
                      systemImage: writable ? "pencil" : "lock.fill")
                Image(systemName: "chevron.down").font(.caption)
            }.buttonStyle(.borderless)
        }.padding(.vertical, 4)
    }

    private func save(_ path: String, _ mode: String?) {
        guard LCSharedUtils.getContainerUsingLCScheme(withFolderName: container.folderName) == nil else {
            problem = "lc.container.inUse".loc
            return
        }
        var next = grants
        if mode != nil {
            guard container.containerGuardEnabled, CGFolderBrowser.valid(path), !bundleID.isEmpty,
                  grants[path] != nil || grants.count < 24 else {
                problem = en ? "Folder unavailable." : "Carpeta no disponible."
                return
            }
            let key = path.lowercased()
            for other in grants.keys where other != path {
                let name = other.lowercased()
                if key.hasPrefix(name + "/") || name.hasPrefix(key + "/") ||
                    alias(path).lowercased() == alias(other).lowercased() {
                    problem = en ? "Revoke the overlapping folder first." : "Revoca primero el permiso de la carpeta que se superpone."
                    return
                }
            }
            let shortcut = container.containerURL.appendingPathComponent("Documents").appendingPathComponent(alias(path))
            let fm = FileManager.default
            if fm.fileExists(atPath: shortcut.path) || (try? fm.destinationOfSymbolicLink(atPath: shortcut.path)) != nil {
                guard let dest = try? fm.destinationOfSymbolicLink(atPath: shortcut.path),
                      dest.hasSuffix("/Documents/./" + path) else {
                    problem = en ? "A file already uses this shortcut name." : "Ya existe un archivo con el nombre del acceso."
                    return
                }
            }
        }
        next[path] = mode
        UserDefaults.standard.set(next, forKey: storageKey)
        grants = next
    }
}

private struct CGFolderBrowser: View {
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path = ""
    @State private var children: [String] = []
    @State private var errorText: String?
    private var en: Bool { BloomBoxL10n.isEnglish }
    static let roots = ["ROMs", "BIOS", "Saves", "BloomBox Files", "Manzana Files"]

    static func valid(_ path: String) -> Bool {
        let parts = path.components(separatedBy: "/")
        guard roots.contains(parts.first ?? ""), path.utf16.count <= 210,
              path.replacingOccurrences(of: "/", with: " - ").utf8.count <= 240, path.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        var url = LCPath.docPath
        for part in parts {
            guard !part.isEmpty, !part.hasPrefix(".") else { return false }
            url.appendPathComponent(part, isDirectory: true)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType == .typeDirectory else { return false }
        }
        return true
    }

    var body: some View {
        NavigationView {
            List {
                if !path.isEmpty {
                    Section {
                        Button { choose(path) } label: {
                            Label(en ? "Share this folder" : "Compartir esta carpeta", systemImage: "checkmark.circle.fill")
                        }
                    } header: { Text(path) } footer: {
                        Text(en ? "Read only by default." : "Solo lectura por defecto.")
                    }
                }
                Section {
                    ForEach(children, id: \.self) { name in
                        Button { enter(name) } label: {
                            HStack {
                                Label(name, systemImage: "folder")
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text(en ? "Folders" : "Carpetas") }
            }
            .navigationTitle(en ? "Choose folder" : "Elegir carpeta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !path.isEmpty {
                        Button(en ? "Back" : "Atrás") { path = path.split(separator: "/").dropLast().joined(separator: "/") }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(en ? "Cancel" : "Cancelar") { dismiss() }
                }
            }
            .onAppear { reload() }
            .onChange(of: path) { _ in reload() }
            .alert("ContainerGuard", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorText ?? "") }
        }.navigationViewStyle(.stack)
    }

    private func enter(_ name: String) {
        let candidate = path.isEmpty ? name : path + "/" + name
        if path.isEmpty && !Self.valid(candidate) {
            do {
                try FileManager.default.createDirectory(at: LCPath.docPath.appendingPathComponent(name), withIntermediateDirectories: false)
            } catch { errorText = error.localizedDescription; return }
        }
        if Self.valid(candidate) { path = candidate }
    }
    private func reload() {
        if path.isEmpty {
            children = ["ROMs", "BIOS", "Saves", BloomBoxFileStore.preferredRoot(in: LCPath.docPath).lastPathComponent]
            return
        }
        children = []
        guard Self.valid(path) else { return }
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: LCPath.docPath.appendingPathComponent(path), includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
            children = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && Self.valid(path + "/" + $0.lastPathComponent) }
                .map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        } catch { errorText = error.localizedDescription }
    }
}

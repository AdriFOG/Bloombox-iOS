import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

// Legacy LiveContainer file-management adapter. This screen belongs alongside
// the native tweak folder tools, not in the host-independent BloomBox UI layer.

// Installed-tweak management. The catalogue is used only for metadata and
// verified updates; the list itself is built from files already on this iPhone.
struct BloomBoxInstalledTweak: Identifiable {
    let id: String  // exact filename, including extension
    let name: String
    let version: String
    let bytes: Int64
    let level: Int
    let description: String
    let linkedAppIDs: Set<String>
    let updateAvailable: Bool
    let catalogueEntry: BloomBoxTweakEntry?

    var symbol: String {
        switch level {
        case 3: return "exclamationmark.shield.fill"
        case 2: return "bandage.fill"
        default: return "puzzlepiece.extension.fill"
        }
    }
    var tint: Color {
        switch level {
        case 3: return .red
        case 2: return .orange
        default: return .gray
        }
    }
}

@MainActor
enum BloomBoxInstalledTweaks {
    private static let fm = FileManager.default

    // This is outside LCPath.tweakPath: the legacy loader traverses tweak
    // folders recursively, so archives must never be stored there.
    static var library: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BloomBoxInstalledTweaks", isDirectory: true)
    }
    private static var associationsURL: URL {
        library.appendingPathComponent("associations.json")
    }
    private static var versionsURL: URL {
        library.appendingPathComponent("installed-versions.json")
    }
    private static func readVersions() -> [String: String] {
        guard let data = try? Data(contentsOf: versionsURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }
    private static func recordVersion(_ entry: BloomBoxTweakEntry) throws {
        var versions = readVersions()
        versions[entry.assetName] = entry.version
        try JSONEncoder().encode(versions).write(to: versionsURL, options: .atomic)
    }

    // Called only after TweakStore has verified SHA-256 and signed the guest.
    static func recordInstalled(_ entry: BloomBoxTweakEntry, from file: URL, for app: LCAppModel) throws {
        guard entry.isInstallable, isValidName(entry.assetName), normalFile(file) else {
            throw "No se puede archivar este tweak."
        }
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        let staging = library.appendingPathComponent(UUID().uuidString)
        try fm.copyItem(at: file, to: staging)
        let master = library.appendingPathComponent(entry.assetName)
        let backup = library.appendingPathComponent(entry.assetName + ".install-backup")
        do {
            guard !fm.fileExists(atPath: backup.path) else {
                throw "Existe un respaldo pendiente de la biblioteca."
            }
            if fm.fileExists(atPath: master.path) { try fm.moveItem(at: master, to: backup) }
            try fm.moveItem(at: staging, to: master)
            try recordVersion(entry)
            var associations = readAssociations()
            var assigned = Set(associations[entry.assetName] ?? [])
            assigned.insert(appID(app))
            associations[entry.assetName] = Array(assigned).sorted()
            try writeAssociations(associations)
            if fm.fileExists(atPath: backup.path) { try? fm.removeItem(at: backup) }
        } catch {
            try? fm.removeItem(at: staging)
            if fm.fileExists(atPath: backup.path) {
                try? fm.removeItem(at: master)
                try? fm.moveItem(at: backup, to: master)
            }
            throw error
        }
    }

    /// Accept exactly one reviewed artifact, without modifying a guest or its receipts.
    static func keepReviewed(_ review: BloomDebInspector.Review, name: String,
                             catalogue: [BloomBoxTweakEntry]) throws {
        let normalized = name.lowercased()
        guard isValidName(name), review.components.contains(where: { $0.name == name }),
              normalFile(review.folder.appendingPathComponent(name)),
              !catalogue.contains(where: { $0.assetName.lowercased() == normalized }),
              !readAssociations().keys.contains(where: { $0.lowercased() == normalized }),
              !readVersions().keys.contains(where: { $0.lowercased() == normalized })
        else { throw BloomDebInspector.Problem.conflict }
        try review.keep(name, in: library)
    }

    static func appID(_ app: LCAppModel) -> String {
        let relative = app.appInfo.relativeBundlePath ?? ""
        return relative.isEmpty ? app.bundleIdentifier : relative
    }

    static func accessibleApps(_ model: SharedModel) -> [LCAppModel] {
        let all = model.apps + (model.isHiddenAppUnlocked ? model.hiddenApps : [])
        var seen = Set<String>()
        return all.filter { app in
            !(app.appInfo is BuiltInSideStoreAppInfo) &&
            !app.uiIsLocked &&
            seen.insert(appID(app)).inserted
        }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." &&
        !name.contains("/") && !name.contains("\\") &&
        !name.hasSuffix(".disabled") &&
        (name.lowercased().hasSuffix(".dylib") || name.lowercased().hasSuffix(".framework")) &&
        name != "TweakLoader.dylib"
    }

    private static func normalFile(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey])
        return values?.isSymbolicLink == false &&
            (values?.isRegularFile == true || values?.isDirectory == true)
    }

    static func folder(_ app: LCAppModel) -> URL? {
        guard let name = app.uiTweakFolder, !name.isEmpty,
              name != ".", name != "..", !name.contains("/"),
              !name.contains("\\") else { return nil }
        let root = app.uiIsShared ? LCPath.lcGroupTweakPath : LCPath.tweakPath
        return root.appendingPathComponent(name, isDirectory: true)
    }

    static func file(_ app: LCAppModel, named name: String) -> URL? {
        guard isValidName(name), let folder = folder(app) else { return nil }
        return folder.appendingPathComponent(name)
    }

    private static func readAssociations() -> [String: [String]] {
        guard let data = try? Data(contentsOf: associationsURL) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }

    private static func writeAssociations(_ value: [String: [String]]) throws {
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: associationsURL, options: .atomic)
    }

    private static func size(of url: URL) -> Int64 {
        if let size = (try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber,
           url.pathExtension.lowercased() != "framework" { return size.int64Value }
        guard let walk = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in walk {
            let attr = try? child.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if attr?.isRegularFile == true { total += Int64(attr?.fileSize ?? 0) }
        }
        return total
    }

    static func list(apps: [LCAppModel], catalogue: [BloomBoxTweakEntry]) -> [BloomBoxInstalledTweak] {
        try? fm.createDirectory(at: library, withIntermediateDirectories: true)
        var linked: [String: Set<String>] = [:]
        let associations = readAssociations()
        let versions = readVersions()
        var candidates = Set<String>()

        if let stored = try? fm.contentsOfDirectory(at: library, includingPropertiesForKeys: nil) {
            for url in stored where isValidName(url.lastPathComponent) && normalFile(url) {
                candidates.insert(url.lastPathComponent)
            }
        }
        for app in apps {
            guard let directory = folder(app),
                  let children = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            else { continue }
            for child in children where isValidName(child.lastPathComponent) && normalFile(child) {
                let name = child.lastPathComponent
                candidates.insert(name)
                linked[name, default: []].insert(appID(app))
                let archived = library.appendingPathComponent(name)
                if !fm.fileExists(atPath: archived.path) {
                    // Preserve a master copy before an app is ever unlinked.
                    try? fm.copyItem(at: child, to: archived)
                }
            }
        }
        return candidates.sorted().compactMap { name in
            let archived = library.appendingPathComponent(name)
            let source = normalFile(archived) ? archived : apps.compactMap { file($0, named: name) }
                .first(where: { fm.fileExists(atPath: $0.path) && normalFile($0) })
            guard let source else { return nil }
            let entry = catalogue.first(where: { $0.assetName == name && $0.isInstallable })
            // A legacy guest may have a real copy without any historical
            // receipt. Never hide that on-disk assignment just because an
            // unrelated app already established metadata for this tweak.
            let savedIDs = Set(associations[name] ?? []).union(linked[name] ?? [])
            let level = min(3, max(1, entry?.alertLevel ?? 1))
            return BloomBoxInstalledTweak(
                id: name,
                name: entry?.name ?? URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent,
                version: versions[name] ?? "—",
                bytes: size(of: source),
                level: level,
                description: entry?.localizedDescription(english: false) ?? "Tweak descargado para tus aplicaciones.",
                linkedAppIDs: savedIDs,
                updateAvailable: entry.map { published in
                    versions[name].map { $0.compare(published.version, options: .numeric) == .orderedAscending } ?? false
                } ?? false,
                catalogueEntry: entry
            )
        }
    }

    // A guest's tweakFolder may also belong to another guest. Copy it before
    // editing, then change only this guest's pointer after successful signing.
    // Shared with the real TweakStore installer so it never mutates a legacy
    // tweak directory that could belong to another guest.
    static func isolatedFolder(for app: LCAppModel) throws -> (url: URL, name: String) {
        let root = app.uiIsShared ? LCPath.lcGroupTweakPath : LCPath.tweakPath
        let name = "BloomBoxManaged-" + UUID().uuidString
        let destination = root.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        if let old = folder(app), fm.fileExists(atPath: old.path) {
            guard normalFile(old) else { throw "La carpeta de tweaks no es segura." }
            if let walk = fm.enumerator(at: old, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
                for case let child as URL in walk {
                    if (try? child.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                        throw "La carpeta contiene enlaces y no se puede copiar con seguridad."
                    }
                }
            }
            try fm.copyItem(at: old, to: destination)
        } else {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        }
        return (destination, name)
    }

    static func setApplied(_ tweak: BloomBoxInstalledTweak, to desired: Set<String>, apps: [LCAppModel], sharedModel: SharedModel) async throws {
        let current = tweak.linkedAppIDs
        let changed = current.symmetricDifference(desired)
        let affected = apps.filter { changed.contains(appID($0)) }
        let missing = changed.subtracting(Set(affected.map(appID)))
        guard missing.isEmpty else {
            throw "Desbloquea las aplicaciones protegidas antes de modificar sus tweaks."
        }
        guard !affected.contains(where: { $0.isAppRunning }) else {
            throw "Cierra las aplicaciones afectadas antes de cambiar sus tweaks."
        }
        let master = library.appendingPathComponent(tweak.id)
        guard normalFile(master), fm.fileExists(atPath: master.path) else {
            throw "No se encontró una copia del tweak. Vuelve a instalarlo desde TweakStore."
        }
        var associations = readAssociations()
        var applied = current
        for app in affected {
            let next = try isolatedFolder(for: app)
            do {
                let output = next.url.appendingPathComponent(tweak.id)
                if desired.contains(appID(app)) {
                    if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
                    try fm.copyItem(at: master, to: output)
                } else if fm.fileExists(atPath: output.path) {
                    try fm.removeItem(at: output)
                }
                try await LCUtils.signTweaks(tweakFolderUrl: next.url, force: true) { _ in }
                let old = folder(app)
                var updated = applied
                if desired.contains(appID(app)) {
                    updated.insert(appID(app))
                } else {
                    updated.remove(appID(app))
                }
                associations[tweak.id] = Array(updated).sorted()
                // Persist first. If this fails, leave the old app folder intact.
                try writeAssociations(associations)
                app.uiTweakFolder = next.name
                if desired.contains(appID(app)) {
                    app.uiDontInjectTweakLoader = false
                    app.uiDontLoadTweakLoader = false
                }
                applied = updated
                if !app.uiIsShared && !sharedModel.tweakFolderNames.contains(next.name) {
                    sharedModel.tweakFolderNames.append(next.name)
                }
                // Only our own former managed folders are cleaned up; never
                // remove a user-created or a shared folder.
                if let old, old.lastPathComponent.hasPrefix("BloomBoxManaged-"),
                   !apps.contains(where: { other in
                       appID(other) != appID(app) && folder(other) == old
                   }) {
                    try? fm.removeItem(at: old)
                }
            } catch {
                try? fm.removeItem(at: next.url)
                throw error
            }
        }
        // A first edit can also establish the saved assignment list.
        associations[tweak.id] = Array(applied).sorted()
        try writeAssociations(associations)
    }

    static func reapply(_ tweak: BloomBoxInstalledTweak, apps: [LCAppModel], sharedModel: SharedModel) async throws -> Int {
        let active = tweak.linkedAppIDs
        guard !active.isEmpty else { return 0 }
        let master = library.appendingPathComponent(tweak.id)
        guard normalFile(master) else { throw "No existe el archivo descargado del tweak." }
        let targets = apps.filter { active.contains(appID($0)) }
        guard active.isSubset(of: Set(targets.map(appID))) else {
            throw "Desbloquea las apps ocultas o protegidas que usan este tweak antes de reaplicarlo o actualizarlo."
        }
        guard !targets.contains(where: { $0.isAppRunning }) else {
            throw "Cierra las aplicaciones afectadas antes de reaplicar."
        }
        for app in targets {
            let dest = try isolatedFolder(for: app)
            do {
                let output = dest.url.appendingPathComponent(tweak.id)
                if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
                try fm.copyItem(at: master, to: output)
                try await LCUtils.signTweaks(tweakFolderUrl: dest.url, force: true) { _ in }
                let old = folder(app)
                app.uiTweakFolder = dest.name
                app.uiDontInjectTweakLoader = false
                app.uiDontLoadTweakLoader = false
                if !app.uiIsShared && !sharedModel.tweakFolderNames.contains(dest.name) {
                    sharedModel.tweakFolderNames.append(dest.name)
                }
                if let old, old.lastPathComponent.hasPrefix("BloomBoxManaged-"),
                   !apps.contains(where: { appID($0) != appID(app) && folder($0) == old }) {
                    try? fm.removeItem(at: old)
                }
            } catch {
                try? fm.removeItem(at: dest.url)
                throw error
            }
        }
        return targets.count
    }

    static func update(_ tweak: BloomBoxInstalledTweak, apps: [LCAppModel], sharedModel: SharedModel) async throws {
        guard let entry = tweak.catalogueEntry, entry.isInstallable,
              entry.assetName == tweak.id,
              let url = URL(string: entry.downloadURL) else { throw "Actualización no disponible." }
        var request = URLRequest(url: url)
        request.timeoutInterval = 35
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode),
              (8_192...10_000_000).contains(data.count),
              Array(data.prefix(8)) == [0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0, 0, 0x01] else {
            throw "El archivo descargado no es una biblioteca ARM64 válida."
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == entry.sha256 else { throw "El archivo no coincide con la firma SHA-256 del catálogo." }
        let master = library.appendingPathComponent(tweak.id)
        let backup = library.appendingPathComponent(tweak.id + ".backup")
        guard !fm.fileExists(atPath: backup.path) else { throw "Hay un respaldo pendiente del tweak." }
        if fm.fileExists(atPath: master.path) { try fm.moveItem(at: master, to: backup) }
        do {
            try data.write(to: master, options: .atomic)
            LCParseMachO((master.path as NSString).utf8String, false) { path, header, _, _ in
                LCPatchAddRPath(path, header)
            }
            _ = try await reapply(tweak, apps: apps, sharedModel: sharedModel)
            try recordVersion(entry)
            try? fm.removeItem(at: backup)
        } catch {
            try? fm.removeItem(at: master)
            if fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: master) }
            throw error
        }
    }

    static func delete(_ tweak: BloomBoxInstalledTweak, apps: [LCAppModel],
                       sharedModel: SharedModel) async throws {
        // Never delete from a legacy folder in place: another guest may share
        // that folder. Every affected app receives its own signed copy first.
        let impacted = apps.filter { app in
            tweak.linkedAppIDs.contains(appID(app)) ||
            (file(app, named: tweak.id).map { fm.fileExists(atPath: $0.path) } ?? false)
        }
        guard !impacted.contains(where: { $0.isAppRunning }) else {
            throw "Cierra las aplicaciones afectadas antes de eliminar el tweak."
        }
        var associations = readAssociations()
        var applied = tweak.linkedAppIDs
        for app in impacted {
            guard let previous = folder(app), fm.fileExists(atPath: previous.path) else {
                applied.remove(appID(app))
                continue
            }
            let next = try isolatedFolder(for: app)
            do {
                let target = next.url.appendingPathComponent(tweak.id)
                if fm.fileExists(atPath: target.path) {
                    guard normalFile(target) else { throw "Se detectó un enlace no permitido." }
                    try fm.removeItem(at: target)
                }
                try await LCUtils.signTweaks(tweakFolderUrl: next.url, force: true) { _ in }
                var nextApplied = applied
                nextApplied.remove(appID(app))
                associations[tweak.id] = Array(nextApplied).sorted()
                try writeAssociations(associations)
                app.uiTweakFolder = next.name
                if !app.uiIsShared && !sharedModel.tweakFolderNames.contains(next.name) {
                    sharedModel.tweakFolderNames.append(next.name)
                }
                applied = nextApplied
                if previous.lastPathComponent.hasPrefix("BloomBoxManaged-"),
                   !apps.contains(where: {
                       appID($0) != appID(app) && folder($0) == previous
                   }) {
                    try? fm.removeItem(at: previous)
                }
            } catch {
                try? fm.removeItem(at: next.url)
                throw error
            }
        }
        // Only remove the master after every affected guest is re-signed.
        // Never silently leave a hidden, locked guest with an active copy.
        guard applied.isEmpty else {
            throw "Desbloquea las aplicaciones que aún usan este tweak antes de borrarlo."
        }
        let master = library.appendingPathComponent(tweak.id)
        if fm.fileExists(atPath: master.path) { try fm.removeItem(at: master) }
        associations.removeValue(forKey: tweak.id)
        try writeAssociations(associations)
        var versions = readVersions()
        versions.removeValue(forKey: tweak.id)
        try JSONEncoder().encode(versions).write(to: versionsURL, options: .atomic)
    }
}

struct BloomBoxMyTweaksView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @ObservedObject private var catalog = BloomBoxTweakCatalog.shared
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var search = ""
    @State private var installed: [BloomBoxInstalledTweak] = []
    @State private var selected: BloomBoxInstalledTweak?
    @State private var showStore = false

    private var apps: [LCAppModel] { BloomBoxInstalledTweaks.accessibleApps(sharedModel) }
    private var filtered: [BloomBoxInstalledTweak] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return installed }
        return installed.filter {
            $0.name.localizedCaseInsensitiveContains(q) ||
            String($0.level) == q || "nivel \($0.level)" == q
        }
    }
    private var columns: [GridItem] {
        dynamicType.isAccessibilitySize ? [GridItem(.flexible())] :
            [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    }
    private func reload() {
        installed = BloomBoxInstalledTweaks.list(apps: apps, catalogue: catalog.entries)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(BloomBoxL10n.t("Mis tweaks")).font(.largeTitle.bold())
                    let megabytes = String(format: "%.1f", Double(installed.reduce(Int64(0)) { $0 + $1.bytes }) / 1_000_000)
                    let count = installed.count
                    Text(BloomBoxL10n.isEnglish
                         ? "\(count) \(count == 1 ? "tweak" : "tweaks") · \(megabytes) MB total"
                         : "\(count) tweaks · \(megabytes) MB en total")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                BloomDebImportButton(catalogue: catalog.entries, didKeep: reload)
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Buscar por nombre o nivel", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("Limpiar búsqueda")
                    }
                }
                .padding(13)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
                if filtered.isEmpty {
                    VStack(spacing: 15) {
                        Image(systemName: "puzzlepiece.extension").font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text(BloomBoxL10n.t(installed.isEmpty ? "Aún no tienes tweaks descargados" : "Ningún tweak coincide con la búsqueda"))
                            .font(.headline).multilineTextAlignment(.center)
                        if installed.isEmpty {
                            Button("Ir a TweakStore") { showStore = true }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filtered) { tweak in
                            Button { selected = tweak } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    Image(systemName: tweak.symbol)
                                        .font(.title2.bold())
                                        .foregroundStyle(.white)
                                        .frame(width: 53, height: 53)
                                        .background(tweak.tint, in: RoundedRectangle(cornerRadius: 16))
                                    Text(tweak.name).font(.headline).foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Text(BloomBoxL10n.isEnglish ? "Applied to \(appCountLabel(tweak.linkedAppIDs.count))" : "Aplicado a \(tweak.linkedAppIDs.count) apps")
                                        .font(.caption).foregroundStyle(.secondary)
                                    if tweak.updateAvailable {
                                        Text("Actualización")
                                            .font(.caption2.bold()).foregroundStyle(.purple)
                                    }
                                    Spacer(minLength: 0)
                                    HStack {
                                        Text(BloomBoxL10n.isEnglish ? "Level \(tweak.level)" : "Nivel \(tweak.level)")
                                            .font(.caption2.bold())
                                            .foregroundStyle(tweak.tint)
                                        Spacer()
                                        Text(String(format: "%.1f MB", Double(tweak.bytes) / 1_000_000))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(15)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: 211)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(BloomBoxL10n.isEnglish ? "\(tweak.name), level \(tweak.level), applied to \(appCountLabel(tweak.linkedAppIDs.count))" : "\(tweak.name), nivel \(tweak.level), aplicado a \(tweak.linkedAppIDs.count) apps")
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(BloomBoxProfileThemeBackdrop())
        .navigationTitle(BloomBoxL10n.t("Mis tweaks"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .task { await catalog.refreshIfNeeded(); reload() }
        .sheet(item: $selected, onDismiss: reload) { tweak in
            BloomBoxMyTweakDetail(
                tweak: tweak, apps: apps, sharedModel: sharedModel,
                didChange: reload
            )
        }
        .sheet(isPresented: $showStore, onDismiss: reload) {
            BloomBoxTweakStore(apps: apps, focusedApp: nil)
                .environmentObject(sharedModel)
        }
    }
}

private struct BloomDebImportButton: View {
    let catalogue: [BloomBoxTweakEntry]
    let didKeep: () -> Void
    @State private var picking = false
    @State private var review: BloomDebInspector.Review?
    @State private var worker: Task<BloomDebInspector.Review, Error>?
    @State private var message: String?
    @State private var chosen = ""

    var body: some View {
        HStack {
            Button { picking = true } label: {
                Label(BloomBoxL10n.t("Importar .deb"), systemImage: "shippingbox")
            }
            .buttonStyle(.borderedProminent)
            .disabled(worker != nil)
            .accessibilityIdentifier("bloombox.my-tweaks.deb")
            if worker != nil {
                ProgressView()
                Button(BloomBoxL10n.t("Cancelar")) { worker?.cancel() }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "deb") ?? .data]) { result in
            do { inspect(try result.get()) }
            catch { if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription } }
        }
        .sheet(item: $review) { package in
            NavigationView {
                BloomSettingsForm {
                    Section {
                        Text(verbatim: package.package).font(.headline)
                        Text(verbatim: package.version + " · " + package.architecture)
                        if let deps = package.dependencies {
                            Text(BloomBoxL10n.t("Dependencias declaradas"))
                            Text(verbatim: deps).font(.caption)
                        }
                    }
                    Section {
                        ForEach(package.components) { item in
                            Button {
                                chosen = item.name
                            } label: {
                                HStack {
                                    Image(systemName: chosen == item.name ? "checkmark.circle.fill" : "circle")
                                    Text(verbatim: item.name)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))
                                        .font(.caption)
                                }
                            }
                        }
                    }
                    Section {
                        Text(BloomBoxL10n.t("Origen sin verificar. Solo se guardará el componente elegido, inactivo. No se instalarán dependencias ni se aplicarán filtros."))
                            .font(.footnote)
                        Button(BloomBoxL10n.t("Guardar en Mis tweaks")) {
                            do {
                                try BloomBoxInstalledTweaks.keepReviewed(package, name: chosen, catalogue: catalogue)
                                review = nil
                                didKeep()
                            } catch {
                                review = nil
                                message = BloomBoxL10n.t("No se guardó el componente. Comprueba el nombre y el espacio disponible.")
                            }
                        }.disabled(chosen.isEmpty)
                        .accessibilityIdentifier("bloombox.my-tweaks.keep")
                    }
                }
                .navigationTitle(BloomBoxL10n.t("Revisar paquete"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(BloomBoxL10n.t("Cancelar")) { review = nil }
                    }
                }
            }.navigationViewStyle(.stack)
        }
        .alert(BloomBoxL10n.t("Importar .deb"), isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
        .onDisappear { worker?.cancel() }
    }

    private func inspect(_ file: URL) {
        guard worker == nil else { return }
        chosen = ""
        let task = Task.detached(priority: .userInitiated) {
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            return try BloomDebInspector.inspect(file)
        }
        worker = task
        Task {
            defer { worker = nil }
            do {
                let result = try await task.value
                if !task.isCancelled { review = result }
            } catch is CancellationError {
                return
            } catch BloomDebInspector.Problem.limit {
                message = BloomBoxL10n.t("El paquete supera los límites de tamaño o cantidad de archivos.")
            } catch {
                message = BloomBoxL10n.t("Paquete no compatible o inseguro. Solo se admiten bibliotecas y frameworks simples de iOS arm64 sin scripts ni enlaces.")
            }
        }
    }
}

private struct BloomBoxMyTweakDetail: View {
    let tweak: BloomBoxInstalledTweak
    let apps: [LCAppModel]
    let sharedModel: SharedModel
    let didChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Set<String> = []
    @State private var busy = false
    @State private var status: String?
    @State private var error: String?
    @State private var pendingRequiredApp: String?
    @State private var showRequiredWarning = false
    @State private var pendingLevel2App: String?
    @State private var showLevel2Warning = false
    @State private var showDelete = false

    private var activeNames: String {
        let names = apps.filter { tweak.linkedAppIDs.contains(BloomBoxInstalledTweaks.appID($0)) }
            .map(\.displayName)
        return names.isEmpty ? BloomBoxL10n.t("ninguna app") : names.joined(separator: ", ")
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    HStack(spacing: 14) {
                        Image(systemName: tweak.symbol)
                            .font(.title.bold()).foregroundStyle(.white)
                            .frame(width: 65, height: 65)
                            .background(tweak.tint, in: RoundedRectangle(cornerRadius: 19))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(tweak.name).font(.title2.bold())
                            Text(BloomBoxL10n.isEnglish ? "Level \(tweak.level)" : "Nivel \(tweak.level)")
                                .font(.caption.bold()).foregroundStyle(tweak.tint)
                        }
                    }
                    Text(tweak.description).foregroundStyle(.secondary)
                    Text(BloomBoxL10n.t("Versión") + ": \(tweak.version) · \(String(format: "%.1f", Double(tweak.bytes) / 1_000_000)) MB")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Aplicar a aplicaciones").font(.headline).padding(.top, 8)
                    VStack(spacing: 0) {
                        ForEach(apps, id: \.self) { app in
                            let id = BloomBoxInstalledTweaks.appID(app)
                            let enabled = draft.contains(id)
                            Button {
                                if enabled, tweak.level == 3,
                                   tweak.catalogueEntry?.applies(to: app) == true {
                                    pendingRequiredApp = id
                                    showRequiredWarning = true
                                } else if !enabled && tweak.level == 2 {
                                    pendingLevel2App = id
                                    showLevel2Warning = true
                                } else {
                                    if enabled { draft.remove(id) } else { draft.insert(id) }
                                }
                            } label: {
                                HStack(spacing: 11) {
                                    Image(systemName: "app.fill")
                                        .frame(width: 37, height: 37)
                                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 11))
                                    Text(app.displayName).foregroundStyle(.primary)
                                    Spacer(minLength: 5)
                                    Circle().fill(enabled ? Color.green : Color.red)
                                        .frame(width: 9, height: 9)
                                    Text(BloomBoxL10n.t(enabled ? "Activo" : "Inactivo"))
                                        .font(.caption.bold())
                                        .foregroundStyle(enabled ? .green : .red)
                                }
                                .padding(13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                            if app != apps.last { Divider().padding(.leading, 14) }
                        }
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
                    Text("Los cambios se aplican juntos al tocar Listo. Cierra las apps que vayas a modificar.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let status {
                        Label(BloomBoxL10n.t(status), systemImage: "checkmark.circle.fill")
                            .font(.footnote).foregroundStyle(.green)
                    }
                    if busy { ProgressView("Aplicando cambios…") }
                    if tweak.updateAvailable {
                        Button {
                            Task { await performUpdate() }
                        } label: {
                            Label("Actualizar tweak", systemImage: "arrow.down.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy)
                    }
                    Button {
                        Task { await reapply() }
                    } label: {
                        Label("Reaplicar en apps activas", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(busy)
                    Divider()
                    Button(role: .destructive) { showDelete = true } label: {
                        Label("Eliminar tweak", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(busy)
                }
                .padding(19)
            }
            .background(BloomBoxProfileThemeBackdrop())
            .navigationTitle(tweak.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { Task { await saveAndDismiss() } }.disabled(busy)
                }
            }
            .interactiveDismissDisabled()
            .confirmationDialog("Tweak requerido", isPresented: $showRequiredWarning, titleVisibility: .visible) {
                Button("Desactivar de todos modos", role: .destructive) {
                    if let id = pendingRequiredApp { draft.remove(id) }
                    pendingRequiredApp = nil
                }
                Button("Cancelar", role: .cancel) { pendingRequiredApp = nil }
            } message: {
                Text("Esta app requiere el tweak de nivel 3. Si lo quitas podría dejar de funcionar.")
            }
            .confirmationDialog("Parche de nivel 2", isPresented: $showLevel2Warning, titleVisibility: .visible) {
                Button("Aplicar parche") {
                    if let id = pendingLevel2App { draft.insert(id) }
                    pendingLevel2App = nil
                }
                Button("Cancelar", role: .cancel) { pendingLevel2App = nil }
            } message: {
                Text("Este parche puede modificar el comportamiento de la aplicación. ¿Quieres activarlo?")
            }
            .confirmationDialog(BloomBoxL10n.isEnglish ? "Delete \(tweak.name)" : "Eliminar \(tweak.name)", isPresented: $showDelete, titleVisibility: .visible) {
                Button("Eliminar tweak y sus archivos", role: .destructive) {
                    Task { await delete() }
                }
                Button("Cancelar", role: .cancel) { }
            } message: {
                if BloomBoxL10n.isEnglish {
                    Text(tweak.linkedAppIDs.isEmpty
                         ? "This tweak is not applied to any apps. Delete it?"
                         : "Remove this tweak from \(activeNames) and delete the downloaded file?")
                } else {
                    Text(tweak.linkedAppIDs.isEmpty
                     ? "Este tweak no está aplicado a ninguna app. ¿Seguro deseas borrarlo?"
                     : "Está aplicado en \(activeNames). ¿Seguro deseas borrarlo? Se quitará de esas apps y se borrará el archivo descargado.")
                }
            }
            .alert("No se pudo completar", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("Aceptar", role: .cancel) { error = nil }
            } message: {
                Text(BloomBoxL10n.t(error ?? ""))
            }
            .onAppear { draft = tweak.linkedAppIDs }
        }
        .navigationViewStyle(.stack)
    }

    @MainActor private func saveAndDismiss() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await BloomBoxInstalledTweaks.setApplied(tweak, to: draft, apps: apps, sharedModel: sharedModel)
            didChange()
            dismiss()
        } catch { self.error = error.localizedDescription; didChange() }
    }
    @MainActor private func reapply() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            // Save the current selection first, then reapply what was saved.
            try await BloomBoxInstalledTweaks.setApplied(tweak, to: draft, apps: apps, sharedModel: sharedModel)
            let latest = BloomBoxInstalledTweaks.list(apps: apps, catalogue: BloomBoxTweakCatalog.shared.entries)
                .first(where: { $0.id == tweak.id }) ?? tweak
            let count = try await BloomBoxInstalledTweaks.reapply(latest, apps: apps, sharedModel: sharedModel)
            status = BloomBoxL10n.isEnglish ? "Tweak reapplied to \(appCountLabel(count)). Restart the affected apps." : "Tweak reaplicado en \(count) apps. Reinicia las apps afectadas."
            didChange()
        } catch { self.error = error.localizedDescription; didChange() }
    }
    @MainActor private func performUpdate() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await BloomBoxInstalledTweaks.setApplied(tweak, to: draft, apps: apps, sharedModel: sharedModel)
            let latest = BloomBoxInstalledTweaks.list(apps: apps, catalogue: BloomBoxTweakCatalog.shared.entries)
                .first(where: { $0.id == tweak.id }) ?? tweak
            try await BloomBoxInstalledTweaks.update(latest, apps: apps, sharedModel: sharedModel)
            status = "Actualización instalada y aplicada a las apps activas."
            didChange()
        } catch { self.error = error.localizedDescription; didChange() }
    }
    @MainActor private func delete() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await BloomBoxInstalledTweaks.delete(tweak, apps: apps, sharedModel: sharedModel)
            didChange()
            dismiss()
        } catch { self.error = error.localizedDescription; didChange() }
    }
}


private func appCountLabel(_ count: Int) -> String {
    count == 1 ? "1 app" : "\(count) apps"
}

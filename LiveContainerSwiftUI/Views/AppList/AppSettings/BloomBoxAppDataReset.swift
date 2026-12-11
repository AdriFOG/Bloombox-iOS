import Foundation
import Security

/// Resets only app-owned LiveContainer data. The IPA, tweaks, host settings
/// and external/shared App Groups are intentionally outside the deletion scope.
enum BloomBoxAppDataReset {
    struct Target: Sendable {
        let folderName: String
        let url: URL
    }

    struct Plan: Sendable {
        let bundleID: String
        let targets: [Target]
    }

    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    @MainActor
    static func plan(for app: LCAppModel, installedApps: [LCAppModel]) throws -> Plan {
        func require(_ condition: Bool, _ reason: String) throws {
            if !condition { throw Failure(reason: reason) }
        }
        try require(!(app.appInfo is BuiltInSideStoreAppInfo),
                    "Por seguridad no se pueden restablecer los datos del SideStore integrado.")
        try require(!app.isAppRunning && !app.isSigningInProgress &&
                    !app.isDataBackupInProgress,
                    "Cierra la aplicación y termina las copias o firmas antes de borrar sus datos.")
        try require(!app.uiContainers.isEmpty,
                    "Esta app todavía no tiene un contenedor de datos. Ábrela una vez.")
        let fm = FileManager.default
        var seen = Set<String>()
        var targets: [Target] = []
        for container in app.uiContainers {
            let folder = container.folderName
            try require(!folder.isEmpty && folder != "." && folder != ".." &&
                        !folder.contains("/") && !folder.contains("\\"),
                        "El contenedor tiene una ruta de datos no válida.")
            try require(container.storageBookMark == nil && container.resolvedContainerURL == nil,
                        "Esta app usa almacenamiento externo. Restablécelo manualmente desde su ubicación.")
            try require(LCSharedUtils.getContainerUsingLCScheme(withFolderName: folder) == nil,
                        "Cierra todas las ventanas y los procesos de la app antes de continuar.")
            let root = container.isShared ? LCPath.lcGroupDataPath : LCPath.dataPath
            let base = root.standardizedFileURL.resolvingSymlinksInPath()
            let expected = base.appendingPathComponent(folder, isDirectory: true)
            let actual = container.containerURL.standardizedFileURL.resolvingSymlinksInPath()
            try require(expected == actual && actual.deletingLastPathComponent() == base,
                        "La ruta de datos no pertenece al almacenamiento administrado por BloomBox.")
            let uniqueID = actual.path
            try require(seen.insert(uniqueID).inserted, "La app tiene contenedores duplicados.")
            try require(fm.fileExists(atPath: actual.path),
                        "Falta el contenedor \(folder). Abre la app para recrearlo antes de restablecerla.")
            let infoURL = actual.appendingPathComponent("LCContainerInfo.plist")
            var isDirectory: ObjCBool = false
            try require(fm.fileExists(atPath: infoURL.path, isDirectory: &isDirectory) && !isDirectory.boolValue,
                        "No se puede identificar de forma segura el contenedor \(folder).")
            let properties = try infoURL.resourceValues(forKeys: [.isSymbolicLinkKey])
            try require(properties.isSymbolicLink != true,
                        "Los metadatos del contenedor no pueden ser un enlace simbólico.")
            let owner = (NSDictionary(contentsOf: infoURL) as? [String: Any])?["appIdentifier"] as? String
            try require(owner == app.bundleIdentifier,
                        "El contenedor \(folder) no pertenece exclusivamente a esta aplicación.")
            for other in installedApps where other !== app {
                try require(!other.uiContainers.contains(where: {
                    $0.containerURL.standardizedFileURL.resolvingSymlinksInPath() == actual ||
                    $0.folderName == folder
                }), "Otra aplicación también utiliza el contenedor \(folder). No se borrará.")
            }
            targets.append(Target(folderName: folder, url: actual))
        }
        return Plan(bundleID: app.bundleIdentifier, targets: targets)
    }

    /// Move data into a private staging folder, preserving LCContainerInfo.plist.
    /// A file-operation failure restores the original files before touching
    /// credentials; a keychain failure also attempts a filesystem rollback.
    static func perform(_ plan: Plan) throws {
        let fm = FileManager.default
        struct Stage {
            let target: Target
            let url: URL
        }
        var stages: [Stage] = []
        func restore(_ stages: [Stage]) {
            for stage in stages.reversed() {
                guard let contents = try? fm.contentsOfDirectory(at: stage.url,
                                                                  includingPropertiesForKeys: nil,
                                                                  options: []) else { continue }
                var fullyRestored = true
                for item in contents {
                    let original = stage.target.url.appendingPathComponent(item.lastPathComponent)
                    guard !fm.fileExists(atPath: original.path) else {
                        fullyRestored = false
                        continue
                    }
                    do { try fm.moveItem(at: item, to: original) }
                    catch { fullyRestored = false }
                }
                // Never delete staged user files if restoring them fails.
                // Leaving them under the container permits manual recovery.
                if fullyRestored { try? fm.removeItem(at: stage.url) }
            }
        }

        do {
            for target in plan.targets {
                // Recheck ownership and canonical path immediately before the
                // operation, not only when the confirmation dialog was opened.
                guard target.url.resolvingSymlinksInPath() == target.url else {
                    throw Failure(reason: "La ruta del contenedor cambió. No se borraron los datos.")
                }
                let infoURL = target.url.appendingPathComponent("LCContainerInfo.plist")
                let values = try infoURL.resourceValues(forKeys: [.isSymbolicLinkKey])
                let metadata = NSDictionary(contentsOf: infoURL) as? [String: Any]
                guard values.isSymbolicLink != true,
                      (metadata?["appIdentifier"] as? String) == plan.bundleID else {
                    throw Failure(reason: "No se pudo volver a validar el contenedor \(target.folderName).")
                }
                // Snapshot BEFORE creating the staging directory. Enumerating
                // afterwards can include that directory, causing Foundation to
                // attempt to move ".BloomBoxReset-..." inside itself.
                let entries = try fm.contentsOfDirectory(at: target.url,
                                                          includingPropertiesForKeys: nil,
                                                          options: [])
                // A previous interrupted reset may still hold recoverable user
                // files. Never sweep that folder into a new reset and delete it.
                guard !entries.contains(where: { $0.lastPathComponent.hasPrefix(".BloomBoxReset-") }) else {
                    throw Failure(reason: "Hay datos pendientes de recuperar de un restablecimiento anterior. Conserva la carpeta .BloomBoxReset y recupera esos archivos antes de intentar de nuevo.")
                }
                let stage = target.url.appendingPathComponent(".BloomBoxReset-" + UUID().uuidString,
                                                             isDirectory: true)
                try fm.createDirectory(at: stage, withIntermediateDirectories: false)
                stages.append(Stage(target: target, url: stage))
                for item in entries {
                    if item.lastPathComponent == "LCContainerInfo.plist" { continue }
                    try fm.moveItem(at: item, to: stage.appendingPathComponent(item.lastPathComponent))
                }
            }
        } catch {
            restore(stages)
            throw error
        }

        do {
            for target in plan.targets {
                // Same exact per-container alias used by LiveContainer's own
                // "Clear Keychain" action. Never delete an entire access group.
                for itemClass in [kSecClassGenericPassword, kSecClassInternetPassword,
                                  kSecClassCertificate, kSecClassKey, kSecClassIdentity] {
                    let status = SecItemDelete([
                        kSecClass as String: itemClass,
                        "alis": target.folderName
                    ] as CFDictionary)
                    guard status == errSecSuccess || status == errSecItemNotFound else {
                        throw Failure(reason: "No se pudo limpiar una credencial de \(target.folderName) (iOS \(status)).")
                    }
                }
            }
        } catch {
            restore(stages)
            throw error
        }
        // Credentials have been removed. If cleanup fails, report it rather
        // than claiming a complete reset while recoverable data is left behind.
        for stage in stages {
            try fm.removeItem(at: stage.url)
        }
    }
}

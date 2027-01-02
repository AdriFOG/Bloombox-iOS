import Foundation
import Security

/// Owner-only wipe used to rehearse a first install.
/// Deletes BloomBox guest data and guest credentials, then asks the existing
/// Lab factory reset to finish private files and onboarding on the next launch.
/// Signing certificates, pairing and the installed BloomBox bundle stay put.
enum BloomBoxStorageFactoryWipe {
    struct Report {
        var removedCredentialFolders: Int
        var notes: [String]
    }

    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    @MainActor
    static func perform(apps: [LCAppModel], hiddenApps: [LCAppModel]) throws -> Report {
        var folders = Set<String>()
        for app in apps + hiddenApps {
            for container in app.appInfo.containers {
                folders.insert(container.folderName)
            }
        }
        folders.formUnion(folderNames(at: LCPath.dataPath))
        if LCPath.lcGroupDataPath.standardizedFileURL.path != LCPath.dataPath.standardizedFileURL.path {
            folders.formUnion(folderNames(at: LCPath.lcGroupDataPath))
        }

        var removed = 0
        for folder in folders.sorted() {
            guard isSafeFolderName(folder) else { continue }
            try removeGuestKeychain(folder: folder)
            removed += 1
        }

        // Apps and preferences are removed by the Lab factory reset after
        // BloomBox is reopened, before guest models load again.
        BloomBoxLabReset.schedule(.factory)

        var notes: [String] = []
        do {
            _ = try LCStorageMaintenance.clearTemporaryFiles()
            _ = try LCStorageMaintenance.clearCacheFiles(apps: apps, hiddenApps: hiddenApps)
        } catch {
            notes.append(BloomBoxL10n.isEnglish
                ? "Temporary files or cache could not be fully deleted: \(error.localizedDescription)"
                : "No se pudieron borrar del todo los temporales o la caché: \(error.localizedDescription)")
        }
        let en = BloomBoxL10n.isEnglish
        notes.append(en
            ? "Close BloomBox completely from the app switcher and open it again to finish deleting apps, files and preferences."
            : "Cierra BloomBox por completo desde el selector de apps y vuelve a abrirlo para terminar de borrar apps, archivos y preferencias.")
        notes.append(en
            ? "The signing certificate, pairing data and the BloomBox app itself are kept so the app can still open."
            : "Se conservan el certificado de firma, el emparejamiento y la propia app BloomBox para que pueda seguir abriéndose.")
        if LiveContainerPreferencesAdapter.hasSharedStorage {
            notes.append(en
                ? "Shared App Group storage was left in place because another app may use it. Private BloomBox data is still removed on the next launch."
                : "El almacenamiento compartido del App Group se dejó intacto porque otra app puede usarlo. Los datos privados de BloomBox sí se borran al volver a abrir.")
        }
        if FileManager.default.fileExists(atPath: LCPath.docPath.appendingPathComponent("SideStore").path) {
            notes.append(en
                ? "Built-in SideStore data stays, because it holds signing and account information needed to run BloomBox."
                : "Los datos de SideStore integrado se conservan porque incluyen la firma y la cuenta necesarias para ejecutar BloomBox.")
        }
        notes.append(en
            ? "iOS can keep some keychain items that this app is not allowed to delete. If a login is still saved after reinstalling, remove BloomBox and install it again after this wipe."
            : "iOS puede conservar algunas entradas del llavero que esta app no puede borrar. Si tras reinstalar sigue habiendo un inicio de sesión, borra BloomBox e instálalo otra vez después de este vaciado.")
        return Report(removedCredentialFolders: removed, notes: notes)
    }

    private static func folderNames(at url: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    }

    private static func isSafeFolderName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
    }

    private static func removeGuestKeychain(folder: String) throws {
        // Same per-container alias used when a guest is removed. Never delete
        // an entire access group, and never delete the host signing items.
        for itemClass in [kSecClassGenericPassword, kSecClassInternetPassword,
                          kSecClassCertificate, kSecClassKey, kSecClassIdentity] {
            let status = SecItemDelete([
                kSecClass as String: itemClass,
                "alis": folder
            ] as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw Failure(reason: BloomBoxL10n.isEnglish
                    ? "Could not delete a saved credential for \(folder) (iOS \(status))."
                    : "No se pudo borrar una credencial guardada de \(folder) (iOS \(status)).")
            }
        }
    }
}

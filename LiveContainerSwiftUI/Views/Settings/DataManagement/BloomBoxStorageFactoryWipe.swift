import Foundation
import Security
import UIKit

/// Owner-only wipe for a fresh-install test.
/// Removes BloomBox user data that survives deleting and reinstalling the app:
/// guest files, embedded SideStore accounts, pairing files, preferences,
/// BloomBox keychain items and BloomBox App Group content.
/// The installed app bundle and its signature stay in place so BloomBox can open.
enum BloomBoxStorageFactoryWipe {
    static let pendingKey = "BloomBoxStorageFactoryWipePendingV1"
    static let statusKey = "BloomBoxStorageFactoryWipeStatusV1"

    struct Report {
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
        for folder in folders.sorted() where isSafeFolderName(folder) {
            try removeGuestKeychain(folder: folder)
        }
        try removeHostKeychain()
        try removePairingFiles()
        try removeOwnedItem(LCPath.docPath.appendingPathComponent("SideStore", isDirectory: true), root: LCPath.docPath)
        clearCookies()

        // Finish on the next launch, before guest models reload the old state.
        UserDefaults.standard.set(true, forKey: pendingKey)
        UserDefaults.standard.removeObject(forKey: statusKey)
        UserDefaults.standard.synchronize()

        let en = BloomBoxL10n.isEnglish
        var notes = [
            en
                ? "Accounts, pairing files and saved credentials were removed. Close BloomBox completely and open it again to finish deleting apps, files and preferences."
                : "Se borraron cuentas, archivos de emparejamiento y credenciales guardadas. Cierra BloomBox por completo y vuelve a abrirlo para terminar de borrar apps, archivos y preferencias."
        ]
        if sharedStoreGroup() {
            notes.append(en
                ? "This install uses a SideStore or AltStore App Group. Files at the root of that group were kept because the store app may own them. BloomBox files inside the group, including the LiveContainer folder, are removed."
                : "Esta instalación usa un App Group de SideStore o AltStore. Se conservaron los archivos de la raíz de ese grupo porque pueden pertenecer a la app de la tienda. Los archivos de BloomBox dentro del grupo, incluida la carpeta LiveContainer, sí se borran.")
        }
        notes.append(en
            ? "The installed BloomBox app and its code signature stay, so the app can open again. iOS itself cannot be asked to delete the app."
            : "La app BloomBox instalada y su firma se conservan para que pueda volver a abrirse. iOS no permite que la app se borre a sí misma.")
        return Report(notes: notes)
    }

    /// Runs before guest models load. A failed wipe is recorded and is not retried in a loop.
    static func prepareForHostStart() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: pendingKey) else { return }
        defaults.removeObject(forKey: pendingKey)
        defaults.synchronize()
        do {
            try finishWipe()
            try verifyWipe()
            defaults.set("ok", forKey: statusKey)
        } catch {
            defaults.set("error:" + error.localizedDescription, forKey: statusKey)
            NSLog("[BloomBoxStorage] Fresh-install wipe stopped: %@", error.localizedDescription)
        }
        defaults.synchronize()
    }

    static func consumeStatus() -> String? {
        let defaults = UserDefaults.standard
        guard let status = defaults.string(forKey: statusKey) else { return nil }
        defaults.removeObject(forKey: statusKey)
        return status
    }

    private static func finishWipe() throws {
        let fm = FileManager.default
        let docs = LCPath.docPath
        for name in ["Applications", "Data", "Tweaks", "BloomBox Files", "Manzana Files",
                     "SideStore", "BloomBoxJIT", "StrataJIT"] {
            try removeOwnedItem(docs.appendingPathComponent(name), root: docs)
        }
        try removePairingFiles()
        if let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first {
            for name in ["Caches", "Cookies", "Cookies2", "HTTPStorages", "WebKit", "SplashBoard"] {
                try removeOwnedItem(library.appendingPathComponent(name), root: library)
            }
            let support = library.appendingPathComponent("Application Support", isDirectory: true)
            for name in ["LiveBoard", "BloomBoxNovaV2", "Manzana", "SideStore", "AltStore"] {
                try removeOwnedItem(support.appendingPathComponent(name), root: support)
            }
            try removeOwnedItem(support.appendingPathComponent("rp_pairing_file.plist"), root: support)
            try removeOwnedItem(support.appendingPathComponent("BloomBoxInstallerPairingHandoff-v1"), root: support)
            try removeOwnedItem(support.appendingPathComponent("BloomBoxInstallerAnisette-v1"), root: support)
            let preferences = library.appendingPathComponent("Preferences", isDirectory: true)
            if fm.fileExists(atPath: preferences.path) {
                for child in (try? fm.contentsOfDirectory(at: preferences, includingPropertiesForKeys: nil)) ?? [] {
                    try removeOwnedItem(child, root: preferences)
                }
            }
        }
        try wipeBloomBoxAppGroup()
        clearPreferences()
        clearCookies()
        try removeHostKeychain()
    }

    private static func verifyWipe() throws {
        let fm = FileManager.default
        let requiredGone = [
            LCPath.docPath.appendingPathComponent("Applications"),
            LCPath.docPath.appendingPathComponent("Data"),
            LCPath.docPath.appendingPathComponent("SideStore"),
            BloomBoxJITPairingStorage().pairingURL,
            BloomBoxJITPairingStorage().installerURL
        ]
        for url in requiredGone where fm.fileExists(atPath: url.path) {
            throw Failure(reason: BloomBoxL10n.isEnglish
                ? "Still present after the reset: \(url.lastPathComponent)."
                : "Sigue presente después del reinicio: \(url.lastPathComponent).")
        }
        if let group = LCSharedUtils.appGroupPath() {
            let live = group.appendingPathComponent("LiveContainer", isDirectory: true)
            if fm.fileExists(atPath: live.path),
               let children = try? fm.contentsOfDirectory(atPath: live.path),
               !children.isEmpty {
                throw Failure(reason: BloomBoxL10n.isEnglish
                    ? "BloomBox App Group files are still present."
                    : "Todavía quedan archivos de BloomBox en el App Group.")
            }
        }
    }

    private static func wipeBloomBoxAppGroup() throws {
        guard let group = LCSharedUtils.appGroupPath() else { return }
        let live = group.appendingPathComponent("LiveContainer", isDirectory: true)
        try removeOwnedItem(live, root: group)
        // Embedded SideStore keeps accounts in the shared group only when no
        // separate store app is installed. Otherwise those files belong to that app.
        guard !sharedStoreGroup() else { return }
        for name in ["SideStore", "AltStore", "Certificates"] {
            try removeOwnedItem(group.appendingPathComponent(name), root: group)
        }
    }

    private static func clearPreferences() {
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        guard let groupID = LCSharedUtils.appGroupID(),
              let groupDefaults = UserDefaults(suiteName: groupID),
              groupID != "Unknown" else { return }
        let keys = groupDefaults.persistentDomain(forName: groupID)?.keys.map { $0 } ?? []
        let wipeStoreKeys = !sharedStoreGroup()
        for key in keys where shouldRemoveGroupKey(key, wipeStoreKeys: wipeStoreKeys) {
            groupDefaults.removeObject(forKey: key)
        }
        groupDefaults.synchronize()
        UserDefaults.standard.set(false, forKey: "BloomBoxWizardInitialCompletedV1")
        UserDefaults.standard.set(0, forKey: "BloomBoxBasicGuideStateV2")
        UserDefaults.standard.set(0, forKey: "BloomBoxBasicGuideStepV2")
    }

    private static func shouldRemoveGroupKey(_ key: String, wipeStoreKeys: Bool) -> Bool {
        let low = key.lowercased()
        if ["bloombox", "liveboard", "manzana", "husk", "lc", "livecontainer"].contains(where: { low.hasPrefix($0) }) {
            return true
        }
        if ["lccertificate", "darkmodeicon"].contains(where: { low.hasPrefix($0) || low == $0 }) {
            return true
        }
        if wipeStoreKeys && ["sidestore", "altstore", "account", "anisette", "pairing"].contains(where: { low.contains($0) }) {
            return true
        }
        return false
    }

    private static func removePairingFiles() throws {
        let storage = BloomBoxJITPairingStorage()
        try storage.remove()
        let extras = [
            storage.sideStoreRemoteURL,
            storage.sideStorePreferencesURL,
            LCPath.docPath.appendingPathComponent("SideStore/Documents/PairingFile_RemoteRP.plist")
        ]
        for url in extras {
            try removeOwnedItem(url, root: LCPath.docPath)
        }
    }

    private static func removeHostKeychain() throws {
        // These items survive deleting and reinstalling BloomBox. The query is
        // limited to keychain classes this app can already access.
        for itemClass in [kSecClassGenericPassword, kSecClassInternetPassword,
                          kSecClassCertificate, kSecClassKey, kSecClassIdentity] {
            let status = SecItemDelete([
                kSecClass: itemClass,
                kSecAttrSynchronizable: kSecAttrSynchronizableAny
            ] as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw Failure(reason: BloomBoxL10n.isEnglish
                    ? "Could not delete BloomBox keychain items (iOS \(status))."
                    : "No se pudieron borrar las entradas del llavero de BloomBox (iOS \(status)).")
            }
        }
    }

    private static func removeGuestKeychain(folder: String) throws {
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

    private static func clearCookies() {
        HTTPCookieStorage.shared.cookies?.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        URLCache.shared.removeAllCachedResponses()
    }

    private static func sharedStoreGroup() -> Bool {
        let group = LCSharedUtils.appGroupID() as String? ?? "Unknown"
        if group.localizedCaseInsensitiveContains("SideStore") || group.localizedCaseInsensitiveContains("AltStore") {
            return true
        }
        return ["sidestore://", "altstore://"].contains { scheme in
            guard let url = URL(string: scheme) else { return false }
            return UIApplication.shared.canOpenURL(url)
        }
    }

    private static func removeOwnedItem(_ url: URL, root: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        let resolvedRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.path == url.standardizedFileURL.path,
              resolved.path.hasPrefix(resolvedRoot.path + "/") else {
            throw Failure(reason: BloomBoxL10n.isEnglish
                ? "Refused to delete a path outside BloomBox storage."
                : "No se borró una ruta fuera del almacenamiento de BloomBox.")
        }
        try fm.removeItem(at: url)
    }

    private static func folderNames(at url: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    }

    private static func isSafeFolderName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
    }
}

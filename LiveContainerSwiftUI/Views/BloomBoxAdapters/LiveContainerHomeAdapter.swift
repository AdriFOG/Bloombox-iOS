import Foundation
import UIKit

/// The only Home-specific translation layer that knows LiveContainer's
/// concrete guest model. Home UI consumes stable keys and value snapshots.
/// Move this adapter with upstream changes; do not copy LC internals into UI.
@MainActor
enum LiveContainerHomeAdapter {
    static var hostNeedsTXMScript: Bool { LCUtils.isTXMScriptRequired() }

    private static func dashboardApps(_ shared: SharedModel) -> [LCAppModel] {
        shared.apps + (shared.isHiddenAppUnlocked ? shared.hiddenApps : [])
    }

    static func dashboardInventoryKey(_ shared: SharedModel) -> [String] {
        [shared.isHiddenAppUnlocked ? "unlocked" : "locked"] +
        dashboardApps(shared).map { app in
            app.bundleIdentifier + ":" + app.uiContainers.map(\.folderName).sorted().joined(separator: ",")
        }.sorted()
    }

    static func dashboardProtection(_ shared: SharedModel) -> (enabled: Int, total: Int) {
        var ids = Set<String>()
        let containers = dashboardApps(shared).flatMap(\.uiContainers).filter {
            ids.insert($0.folderName).inserted
        }
        return (containers.filter(\.containerGuardEnabled).count, containers.count)
    }

    static func isEmbeddedSigner(_ app: LCAppModel) -> Bool {
        app.appInfo is BuiltInSideStoreAppInfo
    }

    static func eligibleGuests(_ apps: [LCAppModel]) -> [LCAppModel] {
        apps.filter { !isEmbeddedSigner($0) }
    }

    static func key(_ app: LCAppModel) -> String {
        // Preserve historical IDs used by Home layouts, folders and themes.
        liveBoardAppKey(app)
    }

    static func visibleKeys(_ apps: [LCAppModel]) -> [String] {
        BloomBoxHomeGuestIndex.keys(
            apps, key: { key($0) }, isEmbeddedSigner: { isEmbeddedSigner($0) }
        )
    }

    static func modelsByKey(_ apps: [LCAppModel]) -> [String: LCAppModel] {
        BloomBoxHomeGuestIndex.firstByKey(
            apps, key: { key($0) }, isEmbeddedSigner: { isEmbeddedSigner($0) }
        )
    }

    static func searchModelsByKey(_ apps: [LCAppModel]) -> [String: LCAppModel] {
        // Search intentionally mirrors the old Home and includes embedded
        // shortcuts, while the actual desktop app map excludes the signer.
        BloomBoxHomeGuestIndex.firstByKey(
            apps, key: { key($0) }, isEmbeddedSigner: { _ in false }
        )
    }

    static func isShared(_ app: LCAppModel) -> Bool {
        app.uiIsShared
    }

    static func snapshot(_ app: LCAppModel, displayName: String) -> BloomBoxHomeGuestSnapshot {
        BloomBoxHomeGuestSnapshot(
            stableKey: key(app),
            bundleIdentifier: app.bundleIdentifier,
            displayName: displayName,
            isShared: isShared(app),
            isRunning: app.isAppRunning,
            isSigning: app.isSigningInProgress,
            isEmbeddedSigner: isEmbeddedSigner(app),
            isNetworkBlocked: app.uiNetworkBlocked
        )
    }

    static func displayName(_ app: LCAppModel, using customization: BloomBoxAppCustomization) -> String {
        customization.name(app)
    }

    static func rename(_ app: LCAppModel, to name: String, using customization: BloomBoxAppCustomization) {
        customization.rename(app, to: name)
    }

    @discardableResult
    static func toggleNetwork(_ app: LCAppModel) -> Bool {
        app.uiNetworkBlocked.toggle()
        return app.uiNetworkBlocked
    }

    static func builtInSignerIcon(dark: Bool) -> UIImage? {
        BuiltInSideStoreAppInfo.shared.iconIsDarkIcon(dark)
    }

    struct InstalledAndroidApp {
        let key: String
        let title: String
        let iconURL: URL
        var icon: UIImage? { BloomMemory.shared.android(iconURL) }
    }

    static func installedAndroidApps(host: LCAppModel, profileID: String) -> [InstalledAndroidApp] {
        let interval = BloomPerformance.begin("AndroidInventory")
        defer { BloomPerformance.end("AndroidInventory", interval) }

        let folder: String?
        if profileID == BloomBoxUserProfile.primaryID {
            folder = host.uiDefaultDataFolder ?? host.appInfo.dataUUID ?? host.uiContainers.first?.folderName
        } else {
            let guestKey = (host.uiIsShared ? "shared/" : "private/") +
                (host.appInfo.relativeBundlePath ?? "") + "/" + host.bundleIdentifier
            folder = BloomBoxProfileStore.mapping(for: profileID, appKey: guestKey)
                ?? host.uiContainers.first(where: {
                    $0.name.hasPrefix("[BloomBox:\(profileID)]") &&
                    $0.appIdentifier == host.bundleIdentifier
                })?.folderName
        }
        guard let folder,
              let container = host.uiContainers.first(where: { $0.folderName == folder }) else {
            return []
        }

        let root = container.containerURL.appendingPathComponent("Documents/TranslationLayer")
        let fm = FileManager.default
        let directories = (try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles])) ?? []
        return directories.compactMap { directory -> InstalledAndroidApp? in
            guard let metadata = try? directory.resourceValues(forKeys: [
                .isDirectoryKey, .isSymbolicLinkKey
            ]), metadata.isDirectory == true, metadata.isSymbolicLink != true,
            let names = try? fm.contentsOfDirectory(atPath: directory.path),
            names.contains(where: { $0.lowercased().hasSuffix(".apk") }) else { return nil }
            let id = directory.lastPathComponent
            let label = (try? String(contentsOf: directory.appendingPathComponent("label.txt"),
                                     encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            return InstalledAndroidApp(
                key: "husk/" + container.folderName + "/" + id,
                title: label.flatMap { $0.isEmpty ? nil : $0 } ?? id,
                iconURL: directory.appendingPathComponent("icon.png"))
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func moduleGuests(_ apps: [LCAppModel], sharedModel: SharedModel) -> [LCAppModel] {
        let showHidden = !LiveContainerPreferencesAdapter.defaults.bool(forKey: "LCStrictHiding")
            || sharedModel.isHiddenAppUnlocked
        return apps + (showHidden ? sharedModel.hiddenApps : [])
    }
    /// Import selected dylibs into this app's assigned tweak folder.
    /// Existing associations stay unchanged, and Files originals remain intact.
    static func installTweakFiles(_ urls: [URL], for app: LCAppModel,
                                  sharedModel: SharedModel) -> String? {
        guard !urls.isEmpty else { return nil }
        let fm = FileManager.default
        let folderName = app.uiTweakFolder ?? ("BloomBox-" + String(UUID().uuidString.prefix(12)))
        let root = isShared(app) ? LCPath.lcGroupTweakPath : LCPath.tweakPath
        let folder = root.appendingPathComponent(folderName, isDirectory: true)
        var imported = 0
        var failures: [String] = []

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let name = url.lastPathComponent
                guard url.isFileURL, !name.isEmpty, name != ".", name != "..",
                      !name.contains("/"), !name.contains("\\") else {
                    throw CocoaError(.fileReadInvalidFileName)
                }
                let dylib = name.lowercased().hasSuffix(".dylib")
                let framework = name.lowercased().hasSuffix(".framework")
                guard dylib || framework else {
                    throw NSError(domain: "BloomBox.Tweaks", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Solo admite .dylib y .framework"])
                }
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                let destination = folder.appendingPathComponent(name)
                guard !fm.fileExists(atPath: destination.path) else {
                    throw NSError(domain: "BloomBox.Tweaks", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "Ya existe \(name) en la carpeta de la app"])
                }
                try fm.copyItem(at: url, to: destination)
                if dylib {
                    LCParseMachO((destination.path as NSString).utf8String, false) { path, header, _, _ in
                        LCPatchAddRPath(path, header)
                    }
                }
                imported += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if imported > 0 {
            if app.uiTweakFolder == nil { app.uiTweakFolder = folderName }
            if !isShared(app) && !sharedModel.tweakFolderNames.contains(folderName) {
                sharedModel.tweakFolderNames.append(folderName)
            }
        }
        return failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

}

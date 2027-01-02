import Foundation
import Security

/// File and keychain operations already used by Data Management.
/// Callers must confirm with the user before invoking a deletion.
enum LCStorageMaintenance {
    struct Outcome {
        var cleanedCount: Int
        var message: String?
    }

    static func clearTemporaryFiles() throws -> Outcome {
        let fm = FileManager.default
        let tmpDirectory = fm.temporaryDirectory
        let tmpItems = try fm.contentsOfDirectory(at: tmpDirectory, includingPropertiesForKeys: nil)
        if tmpItems.isEmpty {
            return Outcome(cleanedCount: 0, message: "lc.settings.noTmpToClean".loc)
        }
        for item in tmpItems {
            try fm.removeItem(at: item)
        }
        return Outcome(cleanedCount: tmpItems.count, message: "lc.settings.cleanTmpComplete".loc)
    }

    @MainActor
    static func clearCacheFiles(apps: [LCAppModel], hiddenApps: [LCAppModel]) throws -> Outcome {
        let fm = FileManager.default
        var allApps = apps + hiddenApps
        if UserDefaults.sideStoreExist() {
            allApps.append(LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared))
        }

        var cleanedCount = 0
        for app in allApps {
            for container in app.uiContainers {
                let guestCachePath = container.containerURL.appendingPathComponent("Library/Caches")
                if fm.fileExists(atPath: guestCachePath.path) {
                    let cacheItems = try fm.contentsOfDirectory(at: guestCachePath, includingPropertiesForKeys: nil)
                    for item in cacheItems {
                        try fm.removeItem(at: item)
                    }
                    cleanedCount += 1
                }
            }
        }
        if let lcCaches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
           fm.fileExists(atPath: lcCaches.path) {
            let cacheItems = try fm.contentsOfDirectory(at: lcCaches, includingPropertiesForKeys: nil)
            for item in cacheItems {
                try fm.removeItem(at: item)
            }
            cleanedCount += 1
        }

        if cleanedCount == 0 {
            return Outcome(cleanedCount: 0, message: "lc.settings.noCacheToClean".loc)
        }
        return Outcome(cleanedCount: cleanedCount, message: "lc.settings.cleanCacheComplete".loc)
    }

    @MainActor
    static func unusedDataFolders(apps: [LCAppModel], hiddenApps: [LCAppModel], folderNames: [String]) -> [String] {
        var folderNameToAppDict: [String: LCAppModel] = [:]
        for app in apps {
            for container in app.appInfo.containers {
                folderNameToAppDict[container.folderName] = app
            }
        }
        for app in hiddenApps {
            for container in app.appInfo.containers {
                folderNameToAppDict[container.folderName] = app
            }
        }
        return folderNames.filter { folderNameToAppDict[$0] == nil }
    }

    static func deleteUnusedFolders(_ folders: [String]) throws {
        let fm = FileManager()
        for folder in folders {
            try fm.removeItem(at: LCPath.dataPath.appendingPathComponent(folder))
            LCUtils.removeAppKeychain(dataUUID: folder)
        }
    }

    /// Existing Data Management keychain cleanup. Scoped to this process's
    /// keychain classes; callers must confirm because sessions can be lost.
    static func removeAccessibleKeychain() -> String? {
        var failure: String?
        [kSecClassGenericPassword, kSecClassInternetPassword, kSecClassCertificate, kSecClassKey, kSecClassIdentity].forEach {
            let status = SecItemDelete([
                kSecClass: $0,
                kSecAttrSynchronizable: kSecAttrSynchronizableAny
            ] as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                failure = status.description
            }
        }
        return failure
    }

    @MainActor
    static func moveDanglingFolders(apps: [LCAppModel], hiddenApps: [LCAppModel]) throws -> (Int, Int) {
        let fm = FileManager()
        var appDataFoldersInUse: Set<String> = []
        var tweakFoldersInUse: Set<String> = []
        for app in apps where app.appInfo.isShared {
            for container in app.appInfo.containers {
                appDataFoldersInUse.update(with: container.folderName)
            }
            if let folder = app.appInfo.tweakFolder {
                tweakFoldersInUse.update(with: folder)
            }
        }
        for app in hiddenApps where app.appInfo.isShared {
            for container in app.appInfo.containers {
                appDataFoldersInUse.update(with: container.folderName)
            }
            if let folder = app.appInfo.tweakFolder {
                tweakFoldersInUse.update(with: folder)
            }
        }

        var movedDataFolderCount = 0
        let sharedDataFolders = try fm.contentsOfDirectory(atPath: LCPath.lcGroupDataPath.path)
        for sharedDataFolder in sharedDataFolders {
            if appDataFoldersInUse.contains(sharedDataFolder) {
                continue
            }
            try fm.moveItem(at: LCPath.lcGroupDataPath.appendingPathComponent(sharedDataFolder),
                            to: LCPath.dataPath.appendingPathComponent(sharedDataFolder))
            movedDataFolderCount += 1
        }

        var movedTweakFolderCount = 0
        let sharedTweakFolders = try fm.contentsOfDirectory(atPath: LCPath.lcGroupTweakPath.path)
        for tweakFolderInUse in sharedTweakFolders {
            if tweakFoldersInUse.contains(tweakFolderInUse) || tweakFolderInUse == "TweakLoader.dylib" {
                continue
            }
            try fm.moveItem(at: LCPath.lcGroupTweakPath.appendingPathComponent(tweakFolderInUse),
                            to: LCPath.tweakPath.appendingPathComponent(tweakFolderInUse))
            movedTweakFolderCount += 1
        }
        return (movedDataFolderCount, movedTweakFolderCount)
    }

    static func moveAppGroupFolderFromAppGroupToPrivate() throws {
        let fm = FileManager()
        if !fm.fileExists(atPath: LCPath.appGroupPath.path) {
            try fm.createDirectory(atPath: LCPath.appGroupPath.path, withIntermediateDirectories: true)
        }
        if !fm.fileExists(atPath: LCPath.lcGroupAppGroupPath.path) {
            try fm.createDirectory(atPath: LCPath.lcGroupAppGroupPath.path, withIntermediateDirectories: true)
        }
        let privateFolderContents = try fm.contentsOfDirectory(at: LCPath.appGroupPath, includingPropertiesForKeys: nil)
        let sharedFolderContents = try fm.contentsOfDirectory(at: LCPath.lcGroupAppGroupPath, includingPropertiesForKeys: nil)
        if privateFolderContents.count > 0 {
            throw MaintenanceError("lc.settings.appGroupExistPrivate".loc)
        }
        for file in sharedFolderContents {
            try fm.moveItem(at: file, to: LCPath.appGroupPath.appendingPathComponent(file.lastPathComponent))
        }
    }

    static func moveAppGroupFolderFromPrivateToAppGroup() throws {
        let fm = FileManager()
        if !fm.fileExists(atPath: LCPath.appGroupPath.path) {
            try fm.createDirectory(atPath: LCPath.appGroupPath.path, withIntermediateDirectories: true)
        }
        if !fm.fileExists(atPath: LCPath.lcGroupAppGroupPath.path) {
            try fm.createDirectory(atPath: LCPath.lcGroupAppGroupPath.path, withIntermediateDirectories: true)
        }
        let privateFolderContents = try fm.contentsOfDirectory(at: LCPath.appGroupPath, includingPropertiesForKeys: nil)
        let sharedFolderContents = try fm.contentsOfDirectory(at: LCPath.lcGroupAppGroupPath, includingPropertiesForKeys: nil)
        if sharedFolderContents.count > 0 {
            throw MaintenanceError("lc.settings.appGroupExist Shared".loc)
        }
        for file in privateFolderContents {
            try fm.moveItem(at: file, to: LCPath.lcGroupAppGroupPath.appendingPathComponent(file.lastPathComponent))
        }
    }

    struct MaintenanceError: LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { reason }
    }
}

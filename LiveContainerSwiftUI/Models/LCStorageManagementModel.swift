import Foundation
import Combine

struct LCAppStorageItem: Identifiable {
    let id: UUID

    let appModel: LCAppModel
    let bundleSize: Int64?
    let containersSize: Int64

    let totalSize: Int64

    let containerDetails: [LCAppStorageContainerItem]
}

struct LCAppStorageContainerItem: Identifiable {
    let id: UUID
    let name: String
    let size: Int64
    let isExternalContainer: Bool
}

struct LCStorageTemporaryEntry: Identifiable {
    let name: String
    let size: Int64
    var id: String { name }
}

struct LCStorageBreakdown {
    let totalSize: Int64
    let appBundleSize: Int64
    let containersSize: Int64
    let temporaryFilesSize: Int64
    let appGroupSize: Int64
    let tweaksSize: Int64
    let otherSize: Int64
    // Installed BloomBox bundle lives outside Documents; it must not be counted as app data.
    let hostBundleSize: Int64
    let temporaryEntries: [LCStorageTemporaryEntry]
    let scannedAt: Date

    let appItems: [LCAppStorageItem]

    // Location sizes shown on "Otros archivos". These can overlap the ring
    // categories, so they are never added again to the displayed total.
    let privateContainerSize: Int64
    let sharedContainerSize: Int64
    let sharedContainerSeparate: Bool
    let librarySize: Int64
    let cacheSize: Int64
    // Residual inside Documents / the app group after apps, containers,
    // App Group data and tweaks. This is what used to hide inside "Otro".
    let unidentifiedSize: Int64

    var displayedTotalSize: Int64 { totalSize + hostBundleSize }
    var bloomBoxSize: Int64 { hostBundleSize }
    var yourAppsSize: Int64 { appBundleSize + containersSize }
    var otherFilesSize: Int64 { max(0, displayedTotalSize - bloomBoxSize - yourAppsSize) }
}

@MainActor
final class LCStorageManagementModel: ObservableObject {
    @Published var breakdown: LCStorageBreakdown?
    @Published var isCalculating = false
    @Published var errorInfo: String?

    func refresh(apps: [LCAppModel], hiddenApps: [LCAppModel]) async {
        guard !isCalculating else {
            return
        }

        isCalculating = true
        defer { isCalculating = false }
        errorInfo = nil

        do {
            breakdown = try await Self.calculateBreakdown(apps: apps, hiddenApps: hiddenApps)
        } catch {
            // Keep the last real measurement. Never replace it with zeros.
            errorInfo = error.localizedDescription
        }
    }

    private enum StorageCategory {
        case appBundle
        case containers
        case temporaryFiles
        case appGroup
        case tweaks
    }

    nonisolated private static func calculateBreakdown(apps: [LCAppModel], hiddenApps: [LCAppModel]) async throws -> LCStorageBreakdown {
        var allApps: [LCAppModel]
        if DataManager.shared.model.isHiddenAppUnlocked {
            allApps = apps + hiddenApps
        } else {
            allApps = apps
        }
        
        if UserDefaults.sideStoreExist() {
            allApps.append(LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared))
        }

        // Show per-app bundle usage only when every installed app has a reliable bundle path.
        let appItems = try await calculateAppItems(
            from: allApps
        )

        var sizesByCategory: [StorageCategory: Int64] = [:]
        
        let knownRoots = uniquePaths([LCPath.docPath, LCPath.lcGroupDocPath])
        let bundleRoots = uniquePaths([LCPath.bundlePath, LCPath.lcGroupBundlePath])
        let containerRoots = uniquePaths([LCPath.dataPath, LCPath.lcGroupDataPath])
        let appGroupRoots = uniquePaths([LCPath.appGroupPath, LCPath.lcGroupAppGroupPath])
        let tweakRoots = uniquePaths([LCPath.tweakPath, LCPath.lcGroupTweakPath])
        
        
        sizesByCategory[.appBundle] = 0
        sizesByCategory[.containers] = 0
        
        for appItem in appItems {
            if !(appItem.appModel.appInfo is BuiltInSideStoreAppInfo) {
                sizesByCategory[.appBundle]! += appItem.bundleSize ?? 0
            }
            
            for containerDetail in appItem.containerDetails {
                if containerDetail.isExternalContainer {
                    continue
                }
                sizesByCategory[.containers]! += containerDetail.size
            }
        }

        let temporaryEntries = try await calculateTemporaryEntries()
        sizesByCategory[.temporaryFiles] = temporaryEntries.reduce(0) { $0 + $1.size }

        try await withThrowingTaskGroup(of: (StorageCategory, Int64).self) { group in

            group.addTask(priority: .utility) {
                (.appGroup, try await calculateCombinedSize(of: appGroupRoots))
            }

            group.addTask(priority: .utility) {
                // Surface tweaks as a top-level bucket so managed tweak storage does not disappear into Other.
                (.tweaks, try await calculateCombinedSize(of: tweakRoots))
            }

            for try await (category, size) in group {
                sizesByCategory[category] = size
            }
        }

        let appBundleSize = sizesByCategory[.appBundle] ?? 0
        let containersSize = sizesByCategory[.containers] ?? 0
        let temporaryFilesSize = sizesByCategory[.temporaryFiles] ?? 0
        let appGroupSize = sizesByCategory[.appGroup] ?? 0
        let tweaksSize = sizesByCategory[.tweaks] ?? 0
        let knownRootsSize = try await calculateCombinedSize(of: knownRoots)
        let hostBundleSize = try await calculateSize(at: Bundle.main.bundleURL)
        var librarySize: Int64 = 0
        if let libraryPath = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first {
            librarySize = try await calculateSize(at: libraryPath)
        }
        // Other is the residual after explicit categories are removed from the known storage roots, plus loose root-level files.
        let residualOtherSize = knownRootsSize - appBundleSize - containersSize - appGroupSize - tweaksSize
        let otherSize = residualOtherSize + librarySize
        let privateContainerSize = try await calculateSize(at: LCPath.docPath)
        let sharedSeparate = LCPath.lcGroupDocPath.standardizedFileURL.path != LCPath.docPath.standardizedFileURL.path
        let sharedContainerSize = sharedSeparate ? try await calculateSize(at: LCPath.lcGroupDocPath) : 0
        let cacheSize = try await calculateCacheSize(apps: appItems)

        return LCStorageBreakdown(
            totalSize: appBundleSize + containersSize + temporaryFilesSize + appGroupSize + tweaksSize + otherSize,
            appBundleSize: appBundleSize,
            containersSize: containersSize,
            temporaryFilesSize: temporaryFilesSize,
            appGroupSize: appGroupSize,
            tweaksSize: tweaksSize,
            otherSize: otherSize,
            hostBundleSize: hostBundleSize,
            temporaryEntries: temporaryEntries,
            scannedAt: Date(),
            appItems: appItems,
            privateContainerSize: privateContainerSize,
            sharedContainerSize: sharedContainerSize,
            sharedContainerSeparate: sharedSeparate,
            librarySize: librarySize,
            cacheSize: cacheSize,
            unidentifiedSize: residualOtherSize
        )
    }

    // Same folders that "Limpiar caché" deletes: host Library/Caches and each
    // guest Library/Caches. The size is informational; those bytes already sit
    // inside containers or Library and are not added again to the total.
    nonisolated private static func calculateCacheSize(apps: [LCAppStorageItem]) async throws -> Int64 {
        var total: Int64 = 0
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            total += try await calculateSize(at: caches)
        }
        for app in apps {
            for container in app.appModel.uiContainers {
                if container.bookmarkResolved {
                    _ = container.containerURL.startAccessingSecurityScopedResource()
                }
                let cacheURL = container.containerURL.appendingPathComponent("Library/Caches", isDirectory: true)
                total += try await calculateSize(at: cacheURL)
                if container.bookmarkResolved {
                    container.containerURL.stopAccessingSecurityScopedResource()
                }
            }
        }
        return total
    }

    nonisolated private static func calculateAppItem(
        from input: LCAppModel,
    ) async throws -> LCAppStorageItem {
        var containerDetails: [LCAppStorageContainerItem] = []
        containerDetails.reserveCapacity(input.uiContainers.count)

        var containersSize: Int64 = 0
        for container in input.uiContainers {
            if container.bookmarkResolved {
                let _ = container.containerURL.startAccessingSecurityScopedResource()
            }
            
            let size = try await calculateSize(at: container.containerURL)
            
            if container.bookmarkResolved {
                container.containerURL.stopAccessingSecurityScopedResource()
            }
            
            if container.storageBookMark == nil {
                containersSize += size
            }
            containerDetails.append(
                LCAppStorageContainerItem(
                    id: UUID(),
                    name: container.name,
                    size: size,
                    isExternalContainer: container.storageBookMark != nil
                )
            )
        }


        // Unlike ordinary guests, SideStore's persistent data is in Documents/SideStore,
        // not in an LCContainer. Show the actual data instead of an empty row.
        if input.appInfo is BuiltInSideStoreAppInfo {
            let sideStoreURL = LCPath.docPath.appendingPathComponent("SideStore", isDirectory: true)
            let sideStoreBytes = try await calculateSize(at: sideStoreURL)
            containersSize += sideStoreBytes
            containerDetails.append(LCAppStorageContainerItem(
                id: UUID(), name: "Datos de SideStore", size: sideStoreBytes,
                isExternalContainer: false
            ))
        }

        let bundleSize: Int64?
        if let bundlePath = input.appInfo.bundlePath() {
            bundleSize = try await calculateSize(at: URL(fileURLWithPath: bundlePath))
        } else {
            bundleSize = nil
        }
        
        let totalSize: Int64
        if input.appInfo is BuiltInSideStoreAppInfo {
            totalSize = containersSize
        } else {
            totalSize = (bundleSize ?? 0) + containersSize
        }

        return LCAppStorageItem(
            id: UUID(),
            appModel: input,
            bundleSize: bundleSize,
            containersSize: containersSize,
            totalSize: totalSize,
            containerDetails: containerDetails
        )
    }

    nonisolated private static func calculateAppItems(
        from inputs: [LCAppModel]
    ) async throws -> [LCAppStorageItem] {
        var appItems: [LCAppStorageItem] = []
        appItems.reserveCapacity(inputs.count)

        // Disk scans are expensive: limit concurrent guests so the diagnostic
        // screen does not flood the file system when many apps are installed.
        try await withThrowingTaskGroup(of: LCAppStorageItem.self) { group in
            var remaining = inputs.makeIterator()
            for _ in 0..<min(inputs.count, 3) {
                if let input = remaining.next() {
                    group.addTask(priority: .utility) {
                        try await calculateAppItem(from: input)
                    }
                }
            }
            while let item = try await group.next() {
                appItems.append(item)
                if let input = remaining.next() {
                    group.addTask(priority: .utility) {
                        try await calculateAppItem(from: input)
                    }
                }
            }
        }

        return appItems.sorted {
            if $0.totalSize == $1.totalSize {
                return ($0.appModel.displayName).localizedCaseInsensitiveCompare($1.appModel.displayName) == .orderedAscending
            }
            return $0.totalSize > $1.totalSize
        }
    }

    // List the *same* temp-root contents that contribute to the displayed total.
    // A later cleanup may correctly report zero: /tmp is volatile and this is a snapshot.
    nonisolated private static func calculateTemporaryEntries() async throws -> [LCStorageTemporaryEntry] {
        let directory = FileManager.default.temporaryDirectory
        let children = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: []
        )
        var entries: [LCStorageTemporaryEntry] = []
        entries.reserveCapacity(children.count)
        for url in children {
            try Task.checkCancellation()
            let size = try await calculateSize(at: url)
            entries.append(LCStorageTemporaryEntry(name: url.lastPathComponent, size: size))
        }
        return entries.sorted { $0.size > $1.size }
    }

    nonisolated private static func calculateCombinedSize(of urls: [URL]) async throws -> Int64 {
        try await withThrowingTaskGroup(of: Int64.self) { group in
            for url in uniquePaths(urls) {
                group.addTask(priority: .utility) {
                    try await calculateSize(at: url)
                }
            }

            var totalSize: Int64 = 0
            for try await size in group {
                totalSize += size
            }
            return totalSize
        }
    }

    nonisolated private static func uniquePaths(_ urls: [URL]) -> [URL] {
        var seenPaths = Set<String>()
        var uniqueURLs: [URL] = []

        for url in urls {
            let standardizedPath = url.standardizedFileURL.path
            guard seenPaths.insert(standardizedPath).inserted else {
                continue
            }
            uniqueURLs.append(url)
        }

        return uniqueURLs
    }

    nonisolated private static func calculateSize(at url: URL) async throws -> Int64 {
        let fileManager = FileManager.default
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ]
        // An entry in /tmp can be a regular file, not only a folder.
        // FileManager.enumerator(at:) does not enumerate the root regular file.
        if let fileValues = try? url.resourceValues(forKeys: resourceKeys) {
            if fileValues.isSymbolicLink == true { return 0 }
            if fileValues.isRegularFile == true {
                return Int64(fileValues.totalFileAllocatedSize
                    ?? fileValues.fileAllocatedSize
                    ?? fileValues.fileSize ?? 0)
            }
        }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [],
            errorHandler: nil
        ) else {
            return 0
        }

        var totalSize: Int64 = 0
        for case let fileURL as URL in enumerator {
            try Task.checkCancellation()

            let resourceValues = try fileURL.resourceValues(forKeys: resourceKeys)
            guard resourceValues.isRegularFile == true else {
                continue
            }

            let fileSize = resourceValues.totalFileAllocatedSize
                ?? resourceValues.fileAllocatedSize
                ?? resourceValues.fileSize
                ?? 0
            totalSize += Int64(fileSize)
        }

        return totalSize
    }
}

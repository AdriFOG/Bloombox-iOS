import Foundation
import Combine

struct LCAppStorageItem: Identifiable {
    let id = UUID()
    let appModel: LCAppModel
    let bundleSize: Int64
}

struct LCStorageBreakdown {
    let totals: BloomStorageTotals
    let scannedAt: Date
    let appItems: [LCAppStorageItem]
    var hostBundleSize: Int64 { totals[.host] }
    var totalSize: Int64 { totals.total - hostBundleSize }
}

@MainActor
final class LCStorageManagementModel: ObservableObject {
    @Published var breakdown: LCStorageBreakdown?
    @Published var isCalculating = false
    @Published var errorInfo: String?

    func refresh(apps: [LCAppModel], hiddenApps: [LCAppModel]) async {
        guard !isCalculating else { return }
        isCalculating = true
        defer { isCalculating = false }
        errorInfo = nil
        breakdown = nil

        do {
            let group = LCPath.lcGroupDocPath
            // LCPath falls back to Documents without group access. Never enumerate
            // the group root, its siblings or a user-selected external bookmark.
            let authorized = group != LCPath.docPath && group.lastPathComponent == "LiveContainer"
                ? group.deletingLastPathComponent() : nil
            let scan = try await Self.measure(group: authorized)
            try Task.checkCancellation()
            let visible = DataManager.shared.model.isHiddenAppUnlocked ? apps + hiddenApps : apps
            let items = visible.compactMap { app -> LCAppStorageItem? in
                guard !(app.appInfo is BuiltInSideStoreAppInfo),
                      let leaf = app.appInfo.relativeBundlePath,
                      let size = scan.packages[(app.uiIsShared ? "shared/" : "local/") + leaf]
                else { return nil }
                return LCAppStorageItem(appModel: app, bundleSize: size)
            }.sorted { $0.bundleSize > $1.bundleSize }
            breakdown = LCStorageBreakdown(totals: scan.totals, scannedAt: Date(), appItems: items)
        } catch is CancellationError {
            return
        } catch {
            errorInfo = "No se pudo completar el análisis. Vuelve a intentarlo."
        }
    }

    nonisolated private static func measure(group: URL?) async throws -> BloomStorageScan {
        try BloomStorageScan.measure(home: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
                                     host: Bundle.main.bundleURL, authorizedGroup: group)
    }
}

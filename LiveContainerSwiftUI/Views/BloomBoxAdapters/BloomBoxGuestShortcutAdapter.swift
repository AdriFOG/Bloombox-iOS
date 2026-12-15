import Foundation

// LiveContainer-specific guest lookup and URL scheme stay at the host boundary.
extension BBGuestShortcut {
    static func eligible(_ app: LCAppModel) -> Bool {
        !(app.appInfo is BuiltInSideStoreAppInfo) && !app.uiIsHidden &&
            !app.bundleIdentifier.isEmpty && app.appInfo.relativeBundlePath?.hasSuffix(".app") == true
    }

    static func make(_ app: LCAppModel) -> Self {
        Self(id: UUID(), profile: BloomBoxProfileStore.active.id, key: liveBoardAppKey(app),
             bundle: app.bundleIdentifier, title: app.displayName)
    }

    func resolve(_ apps: [LCAppModel]) -> LCAppModel? {
        guard profile == BloomBoxProfileStore.active.id else { return nil }
        let matches = apps.filter { Self.eligible($0) && liveBoardAppKey($0) == key && $0.bundleIdentifier == bundle }
        guard matches.count == 1, let app = matches.first, let path = app.appInfo.bundlePath(),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return app
    }

    func register() -> URL? {
        guard let scheme = LCUtils.appUrlScheme() else { return nil }
        return register(scheme: scheme)
    }

    static func target(_ url: URL) -> Self? {
        guard let scheme = LCUtils.appUrlScheme() else { return nil }
        return target(url, scheme: scheme)
    }
}

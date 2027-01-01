import SwiftUI

extension BBStoreManagement {
    @MainActor init() {
        self.init(openSources: {
            DataManager.shared.model.selectedTab = .sources
        })
    }
}

extension BloomBoxAppStore {
    init(apps: [LCAppModel], focusedListingID: String? = nil, embedded: Bool = false,
         minimalInset: CGFloat = 0, openSources: @escaping () -> Void) {
        self.init(curated: { route in
            AnyView(BloomBoxCuratedCollection(apps: apps, focusedListingID: route.focusedListingID,
                                               openSources: route.openSources))
        }, focusedListingID: focusedListingID, embedded: embedded, minimalInset: minimalInset, openSources: openSources,
                    externalDirectory: { AnyView(BBCommunityIOSSourceSection()) })
    }
}

extension BloomBoxMinimalView {
    init(apps: [LCAppModel], launch: @escaping (LCAppModel) -> Void,
         openInterface: @escaping () -> Void, openTool: @escaping (String) -> Void,
         openGameBox: @escaping () -> Void,
         manage: @escaping (LCAppModel) -> Void, shortcut: ((LCAppModel) -> Void)?,
         uninstall: @escaping (LCAppModel) -> Void, androidMenu: @escaping (String) -> AnyView,
         openModule: ((BloomBoxModulesPanel.Destination) -> Void)?,
         androidApps: [LiveContainerHomeAdapter.InstalledAndroidApp],
         launchAndroid: @escaping (String) -> Void) {
        let guests = apps.map { app in
            let addShortcut: (() -> Void)? = shortcut.flatMap { action in
                guard BBGuestShortcut.eligible(app) else { return nil }
                return { action(app) }
            }
            // Keep the menu action visible for ordinary guests. The existing confirmation
            // handles shared apps, and the uninstall handler rechecks app state before removal.
            let canRequestUninstall = !(app.appInfo is BuiltInSideStoreAppInfo)
            return BBMinimalGuest(key: liveBoardAppKey(app), displayName: app.displayName,
                icon: { dark in AnyView(LiveBoardIconImage(app: app, dark: dark)) },
                launch: { launch(app) }, manage: { manage(app) }, shortcut: addShortcut,
                uninstall: canRequestUninstall ? { uninstall(app) } : nil)
        }
        self.init(apps: guests, openInterface: openInterface, openTool: openTool, openGameBox: openGameBox,
                  storefront: { inset in AnyView(BloomBoxAppStore(apps: apps, embedded: true, minimalInset: inset, openSources: { openTool("sources") })) },
                  modules: { sharedModel, inset in
                      AnyView(BloomBoxModulesPanel(apps: LiveContainerHomeAdapter.moduleGuests(apps, sharedModel: sharedModel),
                                                  embeddedInMinimal: true, minimalInset: inset) { openModule?($0) })
                  }, recommendations: { community in AnyView(BloomBoxMinimalRecommendations(apps: apps, community: community)) },
                  openBloomHighlight: { id in
                      AnyView(BloomBoxAppStore(apps: apps, focusedListingID: id, openSources: { openTool("sources") }))
                  }, androidMenu: androidMenu, androidApps: androidApps, launchAndroid: launchAndroid)
    }
}

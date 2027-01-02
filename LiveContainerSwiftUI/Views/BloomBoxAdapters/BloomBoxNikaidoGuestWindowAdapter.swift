import Foundation
import UIKit

/// Host-specific window ownership check for Nikaido Studio.
/// Keep MultitaskManager out of the portable GameBox UI.
@MainActor
enum BloomBoxNikaidoGuestWindowAdapter {
    static func isUsing(container: String) -> Bool {
        !container.isEmpty && MultitaskManager.isUsing(container: container)
    }
    static var launcherCovered: Bool {
        MultitaskDockManager.shared.windowHostingView.bloomBoxLauncherCovered
    }

    static func coverage(from notification: Notification) -> Bool? {
        (notification.object as? VirtualWindowsHostView)?.bloomBoxLauncherCovered
    }

    struct RecentWindow {
        let id: String
        let name: String
        let running: Bool
        let minimized: Bool
    }

    static func recentWindows() -> [RecentWindow] {
        let manager = MultitaskDockManager.shared
        let windows = manager.windowHostingView.subviews
        let byView = Dictionary(manager.apps.compactMap { app in
            app.view.map { (ObjectIdentifier($0), app) }
        }, uniquingKeysWith: { first, _ in first })
        return windows.reversed().compactMap { view in
            guard let app = byView[ObjectIdentifier(view)],
                  let controller = view._viewDelegate() as? DecoratedAppSceneViewController else { return nil }
            return RecentWindow(id: app.appUUID, name: app.appName,
                                running: controller.appSceneVC?.isAppRunning == true, minimized: view.isHidden)
        }
    }

    static func bringToFront(_ id: String) {
        _ = MultitaskDockManager.shared.bringMultitaskViewToFront(uuid: id)
    }
}

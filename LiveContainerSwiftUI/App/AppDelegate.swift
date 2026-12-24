import UIKit
import SwiftUI
import Intents

@objc class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        LiveBoardOrientation.mask
    }

        
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? ) -> Bool {
        // Arm a locally persisted recovery trail before any guest is opened.
        BloomBoxCrashJournal.shared.beginHostSession()
        BloomBoxUpdater.registerBackgroundRefresh()
        if #available(iOS 13.0, *) { BloomBoxMetricKitSink.shared.start() }
        application.shortcutItems = nil
        UserDefaults.standard.removeObject(forKey: "LCNeedToAcquireJIT")
        
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            BloomBoxCrashJournal.shared.wentToBackground()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            // Fix launching app if user opens JIT waiting dialog and kills the app. Won't trigger normally.
            if DataManager.shared.model.isJITModalOpen && !UserDefaults.standard.bool(forKey: "LCKeepSelectedWhenQuit"){
                UserDefaults.standard.removeObject(forKey: "selected")
                UserDefaults.standard.removeObject(forKey: "selectedContainer")
            }
        }
        
        // allow new scene pop up as a new fullscreen window
        if let original = class_getInstanceMethod(
                UIApplication.self,
                #selector(UIApplication.requestSceneSessionActivation(_:userActivity:options:errorHandler:))),
           let hook = class_getInstanceMethod(
                UIApplication.self,
                #selector(UIApplication.hook_requestSceneSessionActivation(_:userActivity:options:errorHandler:))) {
            method_exchangeImplementations(original, hook)
        } else {
            BloomBoxCrashJournal.shared.record("host.scene_swizzle.unavailable")
        }

        // remove symbol caches if user upgraded iOS
        if let lastIOSBuildVersion = LCUtils.appGroupUserDefault.string(forKey: "LCLastIOSBuildVersion"),
           let currentVersion = UIDevice.current.buildVersion,
           lastIOSBuildVersion == currentVersion {
            
        } else {
            LCUtils.appGroupUserDefault.removeObject(forKey: "symbolOffsetCache")
            LCUtils.appGroupUserDefault.setValue(UIDevice.current.buildVersion, forKey: "LCLastIOSBuildVersion")
        }
        
        return true
    }
    
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
    
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        switch intent {
        case is ViewAppIntent: return ViewAppIntentHandler()
        default:
            return nil
        }
    }
}

class SceneDelegate: NSObject, UIWindowSceneDelegate, ObservableObject { // Make SceneDelegate conform ObservableObject
    var window: UIWindow?
    @Published private(set) var startupConnected = false
    @Published var startupShortcutURL: URL?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        self.window = (scene as? UIWindowScene)?.keyWindow
        // Only an explicit, canonical shortcut to a visible current-profile guest
        // can opt into the cold-start path. Keep onboarding/recovery on the normal root.
        if connectionOptions.urlContexts.count == 1,
           let url = connectionOptions.urlContexts.first?.url,
           UserDefaults.standard.bool(forKey: "BloomBoxWizardInitialCompletedV1"),
           !BloomBoxCrashJournal.shared.previousInterrupted,
           let target = BBGuestShortcut.target(url),
           target.resolve(DataManager.shared.model.apps) != nil {
            startupShortcutURL = url
        }
        startupConnected = true
    }
    
}


@objc extension UIApplication {
    
    func hook_requestSceneSessionActivation(
        _ sceneSession: UISceneSession?,
        userActivity: NSUserActivity?,
        options: UIScene.ActivationRequestOptions?,
        errorHandler: ((any Error) -> Void)? = nil
    ) {
        var newOptions = options
        if newOptions == nil {
            newOptions = UIScene.ActivationRequestOptions()
        }
        let fullscreen = self.keyWindow.map { UIScreen.main.bounds == $0.bounds } ?? false
        newOptions?._setRequestFullscreen(fullscreen)
        self.hook_requestSceneSessionActivation(sceneSession, userActivity: userActivity, options: newOptions, errorHandler: errorHandler)
    }
    
}

public class ViewAppIntentHandler: NSObject, ViewAppIntentHandling
{
    public func provideAppOptionsCollection(for intent: ViewAppIntent, with completion: @escaping (INObjectCollection<App>?, Error?) -> Void)
    {
        completion(INObjectCollection(items:[]), nil)
    }
}

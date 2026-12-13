//
//  MultitaskAppWindow.swift
//  LiveContainer
//
//  Created by s s on 2025/5/17.
//
import SwiftUI

@available(iOS 16.1, *)
struct MultitaskAppInfo {
    var displayName: String
    var dataUUID: String
    var bundleId: String
    let profileID: String

    init(displayName: String, dataUUID: String, bundleId: String) {
        self.displayName = displayName
        self.dataUUID = dataUUID
        self.bundleId = bundleId
        self.profileID = BloomBoxProfileStore.active.id
    }
}

@available(iOS 16.1, *)
@objc class MultitaskWindowManager: NSObject {
    @Environment(\.openWindow) static var openWindow
    static var appDict: [String: MultitaskAppInfo] = [:]
    
    @objc class func openAppWindow(displayName: String, dataUUID: String, bundleId: String, pidCallback: ((NSNumber, Error?) -> Void)?) {
        DataManager.shared.model.enableMultipleWindow = true
        DataManager.shared.model.pidCallback = pidCallback
        appDict[dataUUID] = MultitaskAppInfo(displayName: displayName, dataUUID: dataUUID, bundleId: bundleId)
        openWindow(id: "appView", value: dataUUID)
        NotificationCenter.default.post(name: MultitaskAppWindow.reopenRequested, object: dataUUID)
    }
    
    @objc class func openExistingAppWindow(dataUUID: String) -> Bool {
        for a in appDict {
            if a.value.dataUUID == dataUUID {
                openWindow(id: "appView", value: a.key)
                return true
            }
        }
        return false
    }
}

@available(iOS 16.1, *)
struct AppSceneViewSwiftUI: UIViewControllerRepresentable {
    @Binding var show: Bool
    let bundleId: String
    let dataUUID: String
    let initSize: CGSize
    let onAppInitialize: (Int32, Error?) -> Void
    
    class Coordinator: NSObject, AppSceneViewControllerDelegate {
        let onExit: () -> Void
        let onAppInitialize: (Int32, Error?) -> Void
        init(onAppInitialize: @escaping (Int32, Error?) -> Void, onExit: @escaping () -> Void) {
            self.onAppInitialize = onAppInitialize
            self.onExit = onExit
        }
        
        func appSceneVCAppDidExit(_: AppSceneViewController!) {
            onExit()
        }
        
        func appSceneVC(_ vc: AppSceneViewController!, didInitializeWithError error: (any Error)!) {
            DispatchQueue.main.async {
                (vc.view.window?.windowScene?.statusBarManager as? LCStatusBarManager)?.nativeWindowViewController = vc
            }
            onAppInitialize(vc.pid, error)
        }
        
        func appSceneVCWillActivateScene(_ vc: AppSceneViewController!) {
            vc.updateSettings { settings in
                guard let settings else { return }
                let defaultInsets = vc.view.window?.safeAreaInsets ?? .zero
                settings.peripheryInsets = defaultInsets
                settings.safeAreaInsetsPortrait = defaultInsets
                settings.deviceOrientation = UIDevice.current.orientation
                let orientation = vc.view.window?.windowScene?.interfaceOrientation ??
                    UIApplication.shared.statusBarOrientation
                settings.setInterfaceOrientation(orientation)
                let size = BloomBoxGuestSceneGeometry.size(
                    vc.view.bounds.size, landscape: orientation.isLandscape)
                settings.setFrame(CGRect(origin: .zero, size: size))
            }
            // fix live resize
            vc.contentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        }
        
        func appSceneVC(_ vc: AppSceneViewController!, didUpdateFrom settings: UIMutableApplicationSceneSettings!, transitionContext context: Any!, lifecycleActionType actionType: UInt32) {
            settings.interruptionPolicy = 0
            //settings.peripheryInsets = vc.view.window?.safeAreaInsets ?? .zero
            vc.presenter.scene.updateSettings(settings, withTransitionContext: context, completion: nil)
            // Not sure what actionType 2 is, but it's only set when this scene enters foreground, so we can pass URL scheme here
            if actionType == 2, let launchUrl = UserDefaults.standard.string(forKey: "launchAppUrlScheme") {
                UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
                vc.openURLScheme(launchUrl)
            }
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onAppInitialize: onAppInitialize, onExit: {
            show = false
        })
    }
    
    func makeUIViewController(context: Context) -> UIViewController {
        return AppSceneViewController(bundleId: bundleId, dataUUID: dataUUID, delegate: context.coordinator)
    }
    
    func updateUIViewController(_ vc: UIViewController, context _: Context) {
        if let vc = vc as? AppSceneViewController {
            if !show {
                vc.terminate()
            }
        }
    }
}

@available(iOS 16.1, *)
struct MultitaskAppWindow: View {
    @State var show = true
    @State var pid = 0
    @State var appInfo: MultitaskAppInfo? = nil
    @State var errorMessage: String? = nil
    @State private var hasScheduledAutoClose = false
    @State private var didRequestManualClose = false
    @State private var retrying = false
    @State private var retryError = false
    static let reopenRequested = Notification.Name("BloomBox.Multitask.ReopenRequested")
    private var en: Bool { BloomBoxL10n.isEnglish }
    @EnvironmentObject var sceneDelegate: SceneDelegate
    @Environment(\.openWindow) var openWindow
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("LCSkipTerminatedScreen", store: LCUtils.appGroupUserDefault) var skipTerminatedScreen = false
    let pub = NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)
    init(id: String) {
        guard let appInfo = MultitaskWindowManager.appDict[id] else {
            return
        }
        _appInfo = State(initialValue: appInfo)
    }
    
    var body: some View {
        let isVirtualWindowMode = multitaskMode == .virtualWindow
        Group {
            if show, let appInfo {
                GeometryReader { geometry in
                    AppSceneViewSwiftUI(show: $show, bundleId: appInfo.bundleId, dataUUID: appInfo.dataUUID, initSize: geometry.size,
                                        onAppInitialize: { pid, error in
                        DispatchQueue.main.async {
                            if error == nil {
                                self.pid = Int(pid)
                            } else {
                                self.errorMessage = error?.localizedDescription
                                self.show = false
                            }
                            DataManager.shared.model.pidCallback?(NSNumber(value: pid), error)
                            DataManager.shared.model.pidCallback = nil
                        }
                    })
                    .background(.black)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .ignoresSafeArea(.all, edges: .all)
                .navigationTitle(Text("\(appInfo.displayName) - \(String(pid))"))
                .onReceive(pub) { out in
                    if let scene1 = sceneDelegate.window?.windowScene, let scene2 = out.object as? UIWindowScene, scene1 == scene2 {
                        show = false
                    }
                }
            
            } else if skipTerminatedScreen && isVirtualWindowMode, appInfo != nil, errorMessage == nil {
                Color.clear
                    .ignoresSafeArea(.all, edges: .all)
                    .onAppear {
                        guard !didRequestManualClose else { return }
                        if let appInfo {
                            MultitaskRelaunchManager.scheduleRelaunchIfNeeded(bundleId: appInfo.bundleId, dataUUID: appInfo.dataUUID, isManualTermination: false)
                        }
                        if !hasScheduledAutoClose {
                            hasScheduledAutoClose = true
                            DispatchQueue.main.async {
                                requestSceneDestruction(isManual: false)
                            }
                        }
                    }
            } else {
                Group {
                    if let appInfo { recovery(for: appInfo) }
                    else { Color.clear }
                }.onAppear {
                    // appInfo == nil indicates this is the first scene opened in this launch. We don't want this so we open lc's main scene and close this view
                    // however lc's main view may already be starting in another scene so we wait a bit before opening the main view
                    // also we have to keep the view open for a little bit otherwise lc will be killed by iOS
                    if appInfo == nil {
                        if DataManager.shared.model.mainWindowOpened {
                            requestSceneDestruction()
                        } else {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                if !DataManager.shared.model.mainWindowOpened {
                                    openWindow(id: "Main")
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    requestSceneDestruction()
                                }
                            }
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.reopenRequested)) { event in
            guard !show, retrying, let appInfo, let dataUUID = event.object as? String,
                  dataUUID == appInfo.dataUUID, appInfo.profileID == BloomBoxProfileStore.active.id,
                  let updated = MultitaskWindowManager.appDict[dataUUID],
                  updated.bundleId == appInfo.bundleId, updated.profileID == appInfo.profileID else { return }
            pid = 0
            errorMessage = nil
            retryError = false
            show = true
        }
    }

    private func recovery(for app: MultitaskAppInfo) -> some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 16) {
                    BloomRecoveryMascot().frame(width: 104, height: 104).accessibilityHidden(true)
                    Text(en ? "The app closed" : "La app se cerró")
                        .font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: app.displayName)
                        .font(.subheadline).foregroundStyle(Color.white.opacity(0.75))
                    if retryError {
                        Text(en ? "Couldn’t reopen this app in the original profile." :
                                "No se pudo reabrir la app en su perfil original.")
                            .font(.footnote)
                    }
                    Button {
                        openWindow(id: "Main")
                        requestSceneDestruction(isManual: true)
                    } label: {
                        Text(en ? "Back to menu" : "Volver al menú")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(Color.black).background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(retrying)
                    Button {
                        guard !retrying else { return }
                        retrying = true
                        retryError = false
                        Task { @MainActor in
                            defer { retrying = false }
                            do { try await MultitaskRelaunchManager.reopen(app) }
                            catch { retryError = true }
                        }
                    } label: {
                        Text(retrying ? (en ? "Opening…" : "Abriendo…") : (en ? "Reopen app" : "Reabrir app"))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(retrying || app.profileID != BloomBoxProfileStore.active.id)
                    if let errorMessage, !errorMessage.isEmpty {
                        Button(en ? "Copy details" : "Copiar detalles") {
                            UIPasteboard.general.setItems([["public.utf8-plain-text": errorMessage]],
                                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
                        }
                        .font(.footnote).frame(minHeight: 44)
                    }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white)
                .frame(maxWidth: 340)
                .frame(maxWidth: .infinity)
                .padding(24)
                .frame(minHeight: viewport.size.height)
            }
        }
        .background(Color.black.ignoresSafeArea())
    }
    
    private func requestSceneDestruction(isManual: Bool = false) {
        if isManual {
            didRequestManualClose = true
        }
        guard let session = sceneDelegate.window?.windowScene?.session else { return }
        UIApplication.shared.requestSceneSessionDestruction(session, options: nil) { error in
            print(error)
        }
    }
}

private struct BloomRecoveryMascot: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 23)
                .fill(LinearGradient(colors: [Color(red: 0.63, green: 0.29, blue: 0.91),
                                              Color(red: 0.28, green: 0.08, blue: 0.65)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Ellipse().fill(Color(red: 0.56, green: 0.81, blue: 0.25))
                .frame(width: 25, height: 12).rotationEffect(.degrees(34)).offset(x: -14, y: -23)
            Ellipse().fill(Color(red: 0.66, green: 0.87, blue: 0.31))
                .frame(width: 27, height: 12).rotationEffect(.degrees(-32)).offset(x: 14, y: -24)
            Ellipse().fill(Color(red: 0.52, green: 0.76, blue: 0.28))
                .frame(width: 65, height: 48).offset(x: 2, y: 6)
            Ellipse().fill(Color(white: 0.97))
                .frame(width: 57, height: 48).offset(x: -2, y: 6)
            HStack(spacing: 10) {
                Capsule().frame(width: 7, height: 13).rotationEffect(.degrees(13))
                Capsule().frame(width: 7, height: 13).rotationEffect(.degrees(-13))
            }.foregroundStyle(Color(white: 0.12)).offset(x: -3, y: 2)
            Path { path in
                path.move(to: CGPoint(x: 1, y: 5))
                path.addQuadCurve(to: CGPoint(x: 11, y: 5), control: CGPoint(x: 6, y: -1))
            }.stroke(Color(white: 0.12), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
             .frame(width: 12, height: 6).offset(x: -3, y: 15)
        }
    }
}

@objcMembers
class MultitaskRelaunchManager: NSObject {
    private enum RetryFailure: Error { case originalContainerUnavailable }

    @available(iOS 16.1, *)
    @nonobjc @MainActor static func reopen(_ info: MultitaskAppInfo) async throws {
        guard info.profileID == BloomBoxProfileStore.active.id,
              let app = lookupAppModel(bundleId: info.bundleId),
              app.uiContainers.contains(where: { $0.folderName == info.dataUUID }) else {
            throw RetryFailure.originalContainerUnavailable
        }
        try await app.runApp(multitask: true, containerFolderName: info.dataUUID)
    }

    private static var pendingKeys: Set<String> = []
    private static let pendingLock = NSLock()
    
    static func scheduleRelaunchIfNeeded(bundleId: String, dataUUID: String, isManualTermination: Bool) {
        let defaults = LCUtils.appGroupUserDefault
        let multitaskMode = MultitaskMode(rawValue: defaults.integer(forKey: "LCMultitaskMode")) ?? .virtualWindow
        guard defaults.bool(forKey: "LCSkipTerminatedScreen"),
              defaults.bool(forKey: "LCRestartTerminatedApp"),
              multitaskMode == .virtualWindow,
              !isManualTermination else { return }
        
        let key = "\(bundleId)#\(dataUUID)"
        guard markPendingIfNeeded(key: key) else { return }
        
        Task {
            defer { clearPending(key: key) }
            try? await Task.sleep(nanoseconds: 500_000_000)
            await relaunchApp(bundleId: bundleId, dataUUID: dataUUID)
        }
    }
    
    private static func markPendingIfNeeded(key: String) -> Bool {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        if pendingKeys.contains(key) {
            return false
        }
        pendingKeys.insert(key)
        return true
    }
    
    private static func clearPending(key: String) {
        pendingLock.lock()
        pendingKeys.remove(key)
        pendingLock.unlock()
    }
    
    private static func relaunchApp(bundleId: String, dataUUID: String) async {
        guard let appModel = await MainActor.run(body: { lookupAppModel(bundleId: bundleId) }),
              appModel.appInfo.lastLaunched.distance(to: .now) > 2
        else {
            return
        }
        
        do {
            try await appModel.runApp(multitask: true, containerFolderName: dataUUID)
        } catch {
            print("Failed to restart \(bundleId): \(error)")
        }
    }
    
    @MainActor private static func lookupAppModel(bundleId: String) -> LCAppModel? {
        let sharedModel = DataManager.shared.model
        if let app = sharedModel.apps.first(where: { $0.appInfo.relativeBundlePath == bundleId }) {
            return app
        }
        return sharedModel.hiddenApps.first(where: { $0.appInfo.relativeBundlePath == bundleId })
    }
}

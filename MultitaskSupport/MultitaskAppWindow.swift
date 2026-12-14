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
    var onAppExit: ((Date) -> Void)? = nil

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
            if let onAppExit { onAppExit(Date()) } else { show = false }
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
    @State private var termination: BloomGuestTermination?
    @State private var launchAttempt = UUID()
    @State private var hasScheduledAutoClose = false
    @State private var didRequestManualClose = false
    @State private var retrying = false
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
        let attempt = launchAttempt
        Group {
            if show, let appInfo {
                GeometryReader { geometry in
                    AppSceneViewSwiftUI(show: $show, bundleId: appInfo.bundleId, dataUUID: appInfo.dataUUID, initSize: geometry.size,
                                        onAppInitialize: { pid, error in
                        let timestamp = Date()
                        DispatchQueue.main.async {
                            guard attempt == launchAttempt, !didRequestManualClose else { return }
                            if let error {
                                recordTermination(.reportedError, at: timestamp, attempt: attempt, error: error)
                            } else if show {
                                self.pid = Int(pid)
                            }
                            DataManager.shared.model.pidCallback?(NSNumber(value: pid), error)
                            DataManager.shared.model.pidCallback = nil
                        }
                    }, onAppExit: { timestamp in
                        DispatchQueue.main.async {
                            recordTermination(.exitObserved, at: timestamp, attempt: attempt)
                        }
                    })
                    .background(.black)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .ignoresSafeArea(.all, edges: .all)
                .navigationTitle(Text("\(appInfo.displayName) - \(String(pid))"))
                .onReceive(pub) { out in
                    if let scene1 = sceneDelegate.window?.windowScene, let scene2 = out.object as? UIWindowScene, scene1 == scene2 {
                        recordTermination(.sceneDisconnected, at: Date(), attempt: attempt)
                    }
                }

            } else if skipTerminatedScreen && isVirtualWindowMode, appInfo != nil, termination?.error == nil {
                Color.clear
                    .ignoresSafeArea(.all, edges: .all)
                    .onAppear {
                        guard !didRequestManualClose else { return }
                        if !hasScheduledAutoClose {
                            hasScheduledAutoClose = true
                            DispatchQueue.main.async {
                                guard attempt == launchAttempt, !show, !didRequestManualClose,
                                      termination?.error == nil else {
                                    hasScheduledAutoClose = false
                                    return
                                }
                                if let appInfo {
                                    MultitaskRelaunchManager.scheduleRelaunchIfNeeded(
                                        bundleId: appInfo.bundleId, dataUUID: appInfo.dataUUID, isManualTermination: false)
                                }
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
            launchAttempt = UUID()
            termination = nil
            hasScheduledAutoClose = false
            retrying = false
            show = true
        }
    }

    private func recordTermination(_ kind: BloomGuestTermination.Kind, at timestamp: Date,
                                   attempt: UUID, error: Error? = nil) {
        guard attempt == launchAttempt, !didRequestManualClose else { return }
        if var existing = termination {
            if let error {
                // The extension can report its error just after the exit notification.
                existing.kind = .reportedError
                existing.error = BloomGuestTermination.SafeError(error)
                termination = existing
            }
        } else {
            termination = BloomGuestTermination(observedAt: timestamp, kind: kind,
                                                error: error.map { BloomGuestTermination.SafeError($0) })
        }
        show = false
    }

    private func recovery(for app: MultitaskAppInfo) -> some View {
        BloomGuestRecoveryScreen(app: app, termination: termination, onRestarted: {}, onHome: {
            openWindow(id: "Main")
            requestSceneDestruction(isManual: true)
        }, retrying: $retrying)
        .id(launchAttempt)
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

// Both real UIKit virtual windows and the separate SwiftUI WindowGroup use this screen.
@available(iOS 16.1, *)
private struct BloomGuestRecoveryScreen: View {
    let app: MultitaskAppInfo
    let termination: BloomGuestTermination?
    let onRestarted: () -> Void
    let onHome: () -> Void
    @State private var copiedLog = false
    @Binding var retrying: Bool
    @State private var retryError = false
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 14) {
                    BloomRecoveryMascot()
                        .frame(width: 150, height: 150)
                        .accessibilityHidden(true)
                        .modifier(BloomRecoveryEntrance(delay: 0))
                    VStack(spacing: 7) {
                        Text(en ? "Oops! Bloom bit a cable" : "¡Ups! Bloom mordió un cable")
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(en ? "The app closed unexpectedly." : "La app se cerró inesperadamente.")
                            .font(.subheadline)
                            .foregroundStyle(Color(white: 0.68))
                    }
                    .modifier(BloomRecoveryEntrance(delay: 0.08))
                    Button {
                        guard !retrying else { return }
                        retrying = true
                        retryError = false
                        Task { @MainActor in
                            defer { retrying = false }
                            do {
                                try await MultitaskRelaunchManager.reopen(app)
                                onRestarted()
                            } catch { retryError = true }
                        }
                    } label: {
                        Text(retrying ? (en ? "Restarting…" : "Reiniciando…")
                             : (en ? "Restart app" : "Reiniciar app"))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(Color.black)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(BloomRecoveryPress())
                    .disabled(retrying || app.profileID != BloomBoxProfileStore.active.id)
                    .accessibilityIdentifier("bloom.recovery.restart")
                    .modifier(BloomRecoveryEntrance(delay: 0.14))

                    if retryError {
                        Text(en ? "Couldn’t reopen this app in the original profile."
                             : "No se pudo reabrir la app en su perfil original.")
                            .font(.footnote)
                            .foregroundStyle(Color(red: 1, green: 0.54, blue: 0.52))
                    }

                    Button {
                        onHome()
                    } label: {
                        Text(en ? "Close and return to Home" : "Cerrar y volver al inicio")
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color(white: 0.17), in: Capsule())
                    }
                    .buttonStyle(BloomRecoveryPress())
                    .disabled(retrying)
                    .accessibilityIdentifier("bloom.recovery.home")
                    .modifier(BloomRecoveryEntrance(delay: 0.19))

                    recoveryTerminal(for: app)
                        .padding(.top, 8)
                        .modifier(BloomRecoveryEntrance(delay: 0.25))
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white)
                .font(.headline)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 22)
                .frame(minHeight: viewport.size.height)
            }
        }
        .background(Color(red: 12 / 255, green: 12 / 255, blue: 14 / 255).ignoresSafeArea())
        .onChange(of: termination?.error?.code) { _ in copiedLog = false }
    }

    private func recoveryTerminal(for app: MultitaskAppInfo) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                HStack(spacing: 5) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25))
                }
                .frame(width: 38, height: 10)
                .accessibilityHidden(true)
                Text(verbatim: "crash.log")
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(copiedLog ? (en ? "Copied" : "Copiado") : (en ? "Copy log" : "Copiar log")) {
                    let safeText = BloomGuestTermination.report(termination, appName: nil, english: en)
                    UIPasteboard.general.setItems([["public.utf8-plain-text": safeText]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
                    copiedLog = true
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.60, green: 0.78, blue: 1))
                .frame(minHeight: 44)
                .accessibilityIdentifier("bloom.recovery.copyLog")
            }
            .padding(.horizontal, 12)
            .background(Color(white: 0.17))
            ScrollView(.vertical, showsIndicators: true) {
                Text(verbatim: BloomGuestTermination.report(termination, appName: app.displayName, english: en))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color(white: 0.84))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .accessibilityIdentifier("bloom.recovery.log")
            }
            .frame(height: 132)
            .background(Color(white: 0.085))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.17), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

}

@available(iOS 16.1, *)
@MainActor @objc final class BloomGuestRecoveryContext: NSObject, ObservableObject {
    fileprivate let app: MultitaskAppInfo
    @Published fileprivate var termination: BloomGuestTermination?

    @objc(initWithDisplayName:dataUUID:bundleId:)
    init(displayName: String, dataUUID: String, bundleId: String) {
        self.app = MultitaskAppInfo(displayName: displayName, dataUUID: dataUUID, bundleId: bundleId)
        super.init()
    }

    @objc(recordError:)
    func recordError(_ error: NSError) {
        if let current = termination {
            termination = BloomGuestTermination(observedAt: current.observedAt, kind: .reportedError,
                                                error: .init(error))
        } else {
            termination = BloomGuestTermination(observedAt: Date(), kind: .reportedError, error: .init(error))
        }
    }

    @objc(makeControllerWithObservedAt:onRestarted:onHome:)
    func makeController(observedAt: Date, onRestarted: @escaping () -> Void,
                        onHome: @escaping () -> Void) -> UIViewController {
        if termination == nil {
            termination = BloomGuestTermination(observedAt: observedAt, kind: .exitObserved, error: nil)
        }
        return UIHostingController(rootView: BloomUIKitRecoveryHost(
            context: self, onRestarted: onRestarted, onHome: onHome))
    }
}

@available(iOS 16.1, *)
private struct BloomUIKitRecoveryHost: View {
    @ObservedObject var context: BloomGuestRecoveryContext
    let onRestarted: () -> Void
    let onHome: () -> Void
    @State private var retrying = false

    var body: some View {
        BloomGuestRecoveryScreen(app: context.app, termination: context.termination,
                                 onRestarted: onRestarted, onHome: onHome, retrying: $retrying)
    }
}

fileprivate struct BloomGuestTermination {
    enum Kind {
        case exitObserved, sceneDisconnected, reportedError

        func text(english: Bool) -> String {
            switch self {
            case .exitObserved: return english ? "Guest exit reported" : "Cierre de la app reportado"
            case .sceneDisconnected: return english ? "Guest window disconnected" : "Ventana de la app desconectada"
            case .reportedError: return english ? "Guest process reported an error" : "El proceso de la app devolvió un error"
            }
        }
    }

    struct SafeError {
        let domain: String?
        let code: Int

        init(_ error: Error) {
            let source = error as NSError
            // Never put localizedDescription, userInfo, or arbitrary domains in a shareable log.
            let allowed = [NSCocoaErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain,
                           NSMachErrorDomain, NSURLErrorDomain, "LiveProcess", "BloomBox.LiveProcess",
                           "NSExtensionErrorDomain"]
            domain = allowed.contains(source.domain) ? source.domain : nil
            code = source.code
        }

        func text(english: Bool) -> String {
            if let domain { return "\(domain) (\(code))" }
            return english ? "Code \(code) (domain withheld)" : "Código \(code) (dominio oculto)"
        }
    }

    let observedAt: Date
    var kind: Kind
    var error: SafeError?

    static func report(_ record: Self?, appName: String?, english: Bool) -> String {
        let unavailable = english ? "Not available" : "No disponible"
        // The local screen shows the name; a name can be user-supplied and is not put on the pasteboard.
        let name = appName.map {
            $0.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) &&
                                      !CharacterSet.newlines.contains($0) }
                .prefix(120).map { String($0) }.joined()
        } ?? (english ? "Withheld from copied log" : "Omitida del log copiado")
        let timestamp = record.map { ISO8601DateFormatter().string(from: $0.observedAt) } ?? unavailable
        return [
            "app: \(name.isEmpty ? unavailable : name)",
            "\(english ? "observed at" : "detectado"): \(timestamp)",
            "\(english ? "event" : "evento"): \(record?.kind.text(english: english) ?? unavailable)",
            "error: \(record?.error?.text(english: english) ?? unavailable)",
            "\(english ? "exit code / signal" : "código de salida / señal"): \(unavailable)",
            "\(english ? "crash trace" : "traza de crash"): \(unavailable)"
        ].joined(separator: "\n")
    }
}

private struct BloomRecoveryEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    let delay: Double

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion || visible ? 1 : 0)
            .offset(y: reduceMotion || visible ? 0 : 22)
            .scaleEffect(reduceMotion || visible ? 1 : 0.94)
            .onAppear {
                if reduceMotion { visible = true }
                else {
                    withAnimation(.spring(response: 0.48, dampingFraction: 0.66).delay(delay)) {
                        visible = true
                    }
                }
            }
    }
}

private struct BloomRecoveryPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct BloomRecoveryMascot: View {
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "BloomBoxCrashMascot", withExtension: "png"),
               let mascot = UIImage(contentsOfFile: url.path) {
                Image(uiImage: mascot).resizable().scaledToFit()
            } else {
                Image(systemName: "bolt.slash.circle")
                    .resizable().scaledToFit()
                    .padding(28)
                    .foregroundStyle(Color(white: 0.75))
            }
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

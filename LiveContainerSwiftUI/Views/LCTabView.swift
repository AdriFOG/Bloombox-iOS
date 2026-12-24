//
//  TabView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/8/21.
//

import Foundation
import SwiftUI
import Combine

struct LCTabView: View {
    @State var errorShow = false
    @State var crashReportShow = false
    @State var errorInfo = ""
    
    @EnvironmentObject var sharedModel : SharedModel
    @EnvironmentObject var sceneDelegate: SceneDelegate
    @State var shouldToggleMainWindowOpen = false
    @Environment(\.scenePhase) var scenePhase
    @StateObject var downloadHelper = DownloadHelper()

    let pub = NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)
    
    // The incoming URL is available from the scene connection before the launcher
    // is constructed. Only the normal branch mounts the desktop and store refresh.
    @ViewBuilder private var startupContent: some View {
        if let url = sceneDelegate.startupShortcutURL {
            LCAppListView(directShortcut: url, onDirectShortcutFinished: {
                if sceneDelegate.startupShortcutURL == url {
                    sceneDelegate.startupShortcutURL = nil
                }
            })
        } else if sceneDelegate.startupConnected {
            LiveBoardRootView()
                .modifier(BloomBoxMainBar())
                .modifier(BBStoreStartupRefresh())
        } else {
            Color.black.ignoresSafeArea()
        }
    }

    var body: some View {
        startupContent
        .downloadAlert(helper: downloadHelper)
        .environmentObject(downloadHelper)
        .alert("lc.common.error".loc, isPresented: $errorShow){
            if LCUtils.bloomBoxIsJITLessCertificateError(errorInfo) {
                Button(LCUtils.bloomBoxJITLessRepairLabel) {
                    Task { @MainActor in
                        // User pressed Fix; reuse the existing same-team import.
                        let success = LCUtils.bloomBoxImportBundledJITLessCertificate(replaceExisting: true)
                        // Wait for the system error alert to dismiss before reporting.
                        do { try await Task.sleep(nanoseconds: 450_000_000) }
                        catch { return }
                        guard !errorShow else { return }
                        errorInfo = LCUtils.bloomBoxJITLessRepairResult(success)
                        errorShow = true
                    }
                }
                Button(BloomBoxL10n.isEnglish ? "Open settings" : "Abrir ajustes") {
                    sharedModel.selectedTab = .settings
                }
            }
            Button("lc.common.ok".loc, action: {
            })
            Button("lc.common.copy".loc, action: {
                copyError()
            })
        } message: {
            Text(errorInfo)
        }
        .sheet(isPresented: $crashReportShow) {
            NavigationView {
                ScrollView {
                    Text(errorInfo)
                        .font(.system(size: 12).monospaced())
                        .fixedSize(horizontal: false, vertical: false)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if #available(iOS 16.0, *) {
                            if let log = UserDefaults.lcShared().url(forKey: "LC32BitTranslationLayerLogFile") {
                                ShareLink(item: log)
                            } else {
                                ShareLink(item: errorInfo)
                            }
                        } else {
                            Button("lc.common.copy".loc) {
                                copyError()
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("lc.common.ok".loc, action: {
                            crashReportShow = false
                        })
                    }
                }
                .navigationTitle("lc.common.error".loc)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            closeDuplicatedWindow()
            // Allow the Home animation to complete before displaying
            // noncritical errors carried over from the previous guest launch.
            Task {
                do { try await Task.sleep(nanoseconds: 10_000_000_000) }
                catch { return }
                checkLastLaunchError()
            }
            checkTeamId()
            checkAndSaveBundleId()
            checkGetTaskAllow()
            checkPrivateContainerBookmark()
            Task.detached(priority: .utility) {
                if BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.cleanupKey) {
                    BloomBoxTemporaryStorage.cleanupIfNeeded()
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task.detached(priority: .utility) {
                    if BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.cleanupKey) {
                    BloomBoxTemporaryStorage.cleanupIfNeeded()
                }
                }
            }
        }
        // Foreground sessions can exceed the threshold without relaunching.
        // The inexpensive scan runs at most every ten minutes and never
        // blocks Home, guest playback, or active downloads.
        .onReceive(Timer.publish(every: 600, on: .main, in: .common).autoconnect()) { _ in
            guard scenePhase == .active else { return }
            Task.detached(priority: .utility) {
                if BloomBoxAutomaticPolicy.enabled(BloomBoxAutomaticPolicy.cleanupKey) {
                    BloomBoxTemporaryStorage.cleanupIfNeeded()
                }
            }
        }
        .onReceive(pub) { out in
            if let scene1 = sceneDelegate.window?.windowScene, let scene2 = out.object as? UIWindowScene, scene1 == scene2 {
                if shouldToggleMainWindowOpen {
                    DataManager.shared.model.mainWindowOpened = false
                }
            }
        }
        .onOpenURL { url in
            // UIKit and SwiftUI can both deliver the cold-start URL.
            guard sceneDelegate.startupShortcutURL != url else { return }
            dispatchURL(url: url)
        }
    }
    
    func dispatchURL(url: URL) {
        repeat {
            if let scheme = LCUtils.appUrlScheme(),
               let delivery = BloomBoxRetroArchLibrary.delivery(url, appScheme: scheme) {
                BloomBoxRetroArchLibrary.trace("host-received", transport: delivery.transport)
                guard let data = LCUtils.appGroupUserDefault.data(forKey: BloomBoxRetroArchLibrary.requestKey),
                      let pending = try? JSONDecoder().decode(BloomBoxRetroArchLibrary.Pending.self, from: data)
                else {
                    BloomBoxRetroArchLibrary.trace("no-pending-request", transport: delivery.transport)
                    return
                }
                guard pending.scope.profileID == BloomBoxProfileStore.active.id,
                      pending.accepts(scope: pending.scope, scheme: scheme, now: Date())
                else {
                    BloomBoxRetroArchLibrary.trace("request-stale-or-profile-changed", transport: delivery.transport)
                    return
                }
                sharedModel.selectedTab = .apps
                break
            }
            if BloomBoxMeloNXLibrary.acceptsCallback(url, appScheme: LCUtils.appUrlScheme()) {
                guard url.absoluteString.utf8.count <= BloomBoxMeloNXLibrary.maxURLBytes,
                      let data = LCUtils.appGroupUserDefault.data(forKey: BloomBoxMeloNXLibrary.requestKey),
                      let pending = try? JSONDecoder().decode(BloomBoxMeloNXLibrary.Pending.self, from: data),
                      pending.source == BloomBoxMeloNXLibrary.callbackProvider(url),
                      pending.isCurrent(profileID: BloomBoxProfileStore.active.id, now: Date())
                else { return }
                sharedModel.selectedTab = .apps
                break
            }
            if url.host == "bb-guest", url.scheme == LCUtils.appUrlScheme() {
                sharedModel.selectedTab = .apps
                break
            }
            if url.isFileURL {
                sharedModel.selectedTab = .apps
                break
            }
            if url.scheme?.lowercased() == "sidestore" {
                sharedModel.selectedTab = .apps
                break
            }
            
            // Keep the legacy scheme working even if a signing tool drops the BloomBox alias.
            if url.absoluteString == "bloombox://install-mediabloom" ||
                url.absoluteString == "livecontainer://install-mediabloom" {
                sharedModel.selectedTab = .apps
                break
            }
            if url.scheme?.lowercased() == "bloombox" { return }

            guard let host = url.host?.lowercased() else {
                return
            }
            
            switch host {
            case "livecontainer-launch", "install", "open-web-page", "open-url":
                sharedModel.selectedTab = .apps
            case "certificate":
                sharedModel.selectedTab = .settings
            case "source":
                sharedModel.selectedTab = .sources
            default:
                return
            }
            
        } while(false)

        sharedModel.deepLink = url
    }
    
    func closeDuplicatedWindow() {
        if let session = sceneDelegate.window?.windowScene?.session, DataManager.shared.model.mainWindowOpened {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil) { e in
                print(e)
            }
        } else {
            shouldToggleMainWindowOpen = true
        }
        DataManager.shared.model.mainWindowOpened = true
    }
    
    func checkLastLaunchError() {
        var errorStr = UserDefaults.standard.string(forKey: "error")
        
        if errorStr == nil && UserDefaults.standard.bool(forKey: "SigningInProgress") {
            errorStr = "lc.signer.crashDuringSignErr".loc
            UserDefaults.standard.removeObject(forKey: "SigningInProgress")
        }
        
        guard let errorStr else {
            return
        }
        UserDefaults.standard.removeObject(forKey: "error")
        if errorStr.hasPrefix("JITLess mode is required") || errorStr.hasPrefix("JITLess needs a signing certificate") {
            errorInfo = LCUtils.bloomBoxJITLessSetupMessage
            errorShow = true
            return
        }
        errorInfo = errorStr
        crashReportShow = true
    }
    
    func copyError() {
        UIPasteboard.general.string = errorInfo
    }
    
    func checkTeamId() {
        if let certificateTeamId = UserDefaults.standard.string(forKey: "LCCertificateTeamId") {
            if DataManager.shared.model.multiLCStatus != 2 {
                return
            }
            
            guard let primaryLCTeamId = Bundle.main.infoDictionary?["PrimaryLiveContainerTeamId"] as? String else {
                print("Unable to find PrimaryLiveContainerTeamId")
                return
            }
            if certificateTeamId != primaryLCTeamId {
                errorInfo = "lc.settings.multiLC.teamIdMismatch".loc
                errorShow = true
                return
            }
            return
        }
        
        guard let currentTeamId = LCSharedUtils.teamIdentifier() else {
            print("Failed to determine team id.")
            return
        }
        
        if DataManager.shared.model.multiLCStatus == 2 {
            guard let primaryLCTeamId = Bundle.main.infoDictionary?["PrimaryLiveContainerTeamId"] as? String else {
                print("Unable to find PrimaryLiveContainerTeamId")
                return
            }
            if currentTeamId != primaryLCTeamId {
                errorInfo = "lc.settings.multiLC.teamIdMismatch".loc
                errorShow = true
                return
            }
        }
        UserDefaults.standard.set(currentTeamId, forKey: "LCCertificateTeamId")
    }
    
    func checkAndSaveBundleId() {
        if DataManager.shared.model.multiLCStatus == 2 {
            let scheme = UserDefaults.lcAppUrlScheme() ?? ""
            LCUtils.appGroupUserDefault.set(Bundle.main.bundleIdentifier, forKey: "LCBundleID.\(scheme)")
        }
        
        if UserDefaults.standard.bool(forKey: "LCBundleIdChecked") {
            return
        }
        
        let task = SecTaskCreateFromSelf(nil)
        guard let value = SecTaskCopyValueForEntitlement(task, "application-identifier" as CFString, nil), let appIdentifier = value.takeRetainedValue() as? String else {
            errorInfo = "Unable to determine application-identifier"
            errorShow = true
            return
        }
        
        guard let bundleId = Bundle.main.bundleIdentifier else {
            return
        }
        
        var correctBundleId = ""
        if appIdentifier.count > 11 {
            let startIndex = appIdentifier.index(appIdentifier.startIndex, offsetBy: 11)
            correctBundleId = String(appIdentifier[startIndex...])
        }
        
        if(bundleId != correctBundleId) {
            errorInfo = "lc.settings.bundleIdMismatch %@ %@".localizeWithFormat(bundleId, correctBundleId)
            errorShow = true
        }
        UserDefaults.standard.set(true, forKey: "LCBundleIdChecked")
    }
    
    func checkGetTaskAllow() {
        let task = SecTaskCreateFromSelf(nil)
        guard let value = SecTaskCopyValueForEntitlement(task, "get-task-allow" as CFString, nil), (value.takeRetainedValue() as? NSNumber)?.boolValue ?? false else {
            errorInfo = "lc.settings.notDevCert".loc
            errorShow = true
            return
        }
    }
    
    func checkPrivateContainerBookmark() {
        if sharedModel.multiLCStatus == 2 {
            return
        }
        if LCUtils.appGroupUserDefault.object(forKey: "LCLaunchExtensionPrivateDocBookmark") != nil {
            return
        }
        
        guard let bookmark = LCUtils.bookmark(for: LCPath.docPath) else {
            errorInfo = "Failed to create bookmark for Documents folder?"
            errorShow = true
            return
        }
        LCUtils.appGroupUserDefault.set(bookmark, forKey: "LCLaunchExtensionPrivateDocBookmark")
    }
}

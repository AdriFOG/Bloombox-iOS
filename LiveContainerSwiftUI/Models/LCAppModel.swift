import Foundation

protocol LCAppModelDelegate {
    func closeNavigationView()
    func changeAppVisibility(app : LCAppModel)
    @MainActor func didFailToLaunchSideStore(_ message: String)
    @MainActor func approveEmulatorLaunch(app: LCAppModel, forceJIT: Bool?) async -> Bool
    func jitLaunch(appName: String, classicMode: UInt) async
    func jitLaunch(withScript script: String, appName: String, classicMode: UInt) async
    func jitLaunch(withPID pid: Int, withScript script: String?, appName: String) async
    func showRunWhenMultitaskAlert() async -> Bool?
    @MainActor func showJITLessRepairAlert() async -> Bool?
}

extension LCAppModelDelegate {
    @MainActor func showJITLessRepairAlert() async -> Bool? { nil }
    @MainActor func approveEmulatorLaunch(app: LCAppModel, forceJIT: Bool?) async -> Bool { true }
    @MainActor func didFailToLaunchSideStore(_ message: String) {
        NSLog("[BloomBox] SideStore launch failed: %@", message)
    }
}

class LCAppModel: ObservableObject, Hashable {
    
    @Published var appInfo : LCAppInfo
    
    @Published var isAppRunning = false
    @Published var isDataBackupInProgress = false
    @Published var isSigningInProgress = false
    @Published var signProgress = 0.0
    
    @Published var uiIsJITNeeded : Bool {
        didSet {
            appInfo.isJITNeeded = uiIsJITNeeded
        }
    }
    @Published var uiHelperProcessesSupport : Bool {
        didSet {
            appInfo.helperProcessesSupport = uiHelperProcessesSupport
        }
    }
    @Published var uiClassicMode : Bool {
        didSet {
            appInfo.classicMode = uiClassicMode
        }
    }
    @Published var uiIsHidden : Bool
    @Published var uiIsLocked : Bool
    @Published var uiIsShared : Bool
    @Published var uiDefaultDataFolder : String?
    @Published var uiContainers : [LCContainer]
    @Published var uiSelectedContainer : LCContainer?
    @Published var uiIs32bit : Bool
    @Published var uiIs32bitEmulator : Bool
    @Published var uiTweakFolder : String? {
        didSet {
            appInfo.tweakFolder = uiTweakFolder
        }
    }
    @Published var uiDoSymlinkInbox : Bool {
        didSet {
            appInfo.doSymlinkInbox = uiDoSymlinkInbox
        }
    }
    @Published var uiUseLCBundleId : Bool {
        didSet {
            appInfo.doUseLCBundleId = uiUseLCBundleId
        }
    }
    
    @Published var uiFixFilePickerNew : Bool {
        didSet {
            appInfo.fixFilePickerNew = uiFixFilePickerNew
        }
    }
    @Published var uiFixLocalNotification : Bool {
        didSet {
            appInfo.fixLocalNotification = uiFixLocalNotification
        }
    }
    
    @Published var uiFixBackgroundTaskIdentifiers : Bool {
        didSet {
            appInfo.fixBackgroundTaskIdentifiers = uiFixBackgroundTaskIdentifiers
        }
    }

    @Published var uiHideLiveContainer : Bool {
        didSet {
            appInfo.hideLiveContainer = uiHideLiveContainer
        }
    }
    @Published var uiNetworkBlocked: Bool {
        didSet {
            appInfo.networkBlocked = uiNetworkBlocked
        }
    }
    @Published var uiTweakLoaderInjectFailed : Bool
    @Published var uiDontInjectTweakLoader : Bool {
        didSet {
            appInfo.dontInjectTweakLoader = uiDontInjectTweakLoader
        }
    }
    @Published var uiDontLoadTweakLoader : Bool {
        didSet {
            appInfo.dontLoadTweakLoader = uiDontLoadTweakLoader
        }
    }
    @Published var uiOrientationLock : LCOrientationLock {
        didSet {
            appInfo.orientationLock = uiOrientationLock
        }
    }
    @Published var uiSelectedLanguage : String {
        didSet {
            appInfo.selectedLanguage = uiSelectedLanguage
        }
    }
    
    @Published var uiDontSign : Bool {
        didSet {
            appInfo.dontSign = uiDontSign
        }
    }
    
    @Published var jitLaunchScriptJs: String? {
        didSet {
            appInfo.jitLaunchScriptJs = jitLaunchScriptJs
        }
    }
    
    @Published var uiSelected32BitEmulator : String {
        didSet {
            appInfo.selected32BitEmulator = uiSelected32BitEmulator
        }
    }
    
    @Published var uiSpoofSDKVersion : Bool {
        didSet {
            appInfo.spoofSDKVersion = uiSpoofSDKVersion
        }
    }
    
    @Published var uiRemark : String {
        didSet {
            appInfo.remark = uiRemark
        }
    }
    
    @Published var uiIsMultitaskModeSpecificed : MultitaskSpecified {
        didSet {
            appInfo.multitaskSpecified = uiIsMultitaskModeSpecificed;
        }
    }
    
    public var bundleIdentifier: String {
        get {
            return appInfo.bundleIdentifier() ?? "?"
        }
    }
    
    public var version: String {
        get {
            return appInfo.version() ?? "?"
        }
    }
    
    public var displayName: String {
        get {
            return appInfo.displayName() ?? "?"
        }
    }
    
    public var shouldLaunchInMultitaskMode : Bool {
        get {
            if #available(iOS 16.0, *) {
                return uiIsMultitaskModeSpecificed == .yes ||
                (uiIsMultitaskModeSpecificed == .default && UserDefaults.standard.bool(forKey: "LCLaunchInMultitaskMode"))
            } else {
                return false
            }
        }
    }
    
    @Published var supportedLanguages : [String]?
    
    var delegate : LCAppModelDelegate?
    
    init(appInfo : LCAppInfo, delegate: LCAppModelDelegate? = nil) {
        self.appInfo = appInfo
        self.delegate = delegate

        if !appInfo.isLocked && appInfo.isHidden {
            appInfo.isLocked = true
        }
        
        self.uiIsJITNeeded = appInfo.isJITNeeded
        self.uiHelperProcessesSupport = appInfo.helperProcessesSupport
        self.uiClassicMode = appInfo.classicMode
        self.uiIsHidden = appInfo.isHidden
        self.uiIsLocked = appInfo.isLocked
        self.uiIsShared = appInfo.isShared
        self.uiSelectedLanguage = appInfo.selectedLanguage ?? ""
        self.uiDefaultDataFolder = appInfo.dataUUID
        self.uiContainers = appInfo.containers
        self.uiTweakFolder = appInfo.tweakFolder
        self.uiDoSymlinkInbox = appInfo.doSymlinkInbox
        self.uiOrientationLock = appInfo.orientationLock
        self.uiIsMultitaskModeSpecificed = appInfo.multitaskSpecified
        self.uiUseLCBundleId = appInfo.doUseLCBundleId
        self.uiFixFilePickerNew = appInfo.fixFilePickerNew
        self.uiFixLocalNotification = appInfo.fixLocalNotification
        self.uiFixBackgroundTaskIdentifiers = appInfo.fixBackgroundTaskIdentifiers
        self.uiHideLiveContainer = appInfo.hideLiveContainer
        self.uiNetworkBlocked = appInfo.networkBlocked
        self.uiDontInjectTweakLoader = appInfo.dontInjectTweakLoader
        self.uiTweakLoaderInjectFailed = appInfo.info()["LCTweakLoaderCantInject"] as? Bool ?? false
        self.uiDontLoadTweakLoader = appInfo.dontLoadTweakLoader
        self.uiDontSign = appInfo.dontSign
        self.jitLaunchScriptJs = appInfo.jitLaunchScriptJs
        self.uiSelected32BitEmulator = appInfo.selected32BitEmulator ?? ""
        self.uiSpoofSDKVersion = appInfo.spoofSDKVersion
        self.uiRemark = appInfo.remark ?? ""
        self.uiIs32bit = appInfo.is32bit
        self.uiIs32bitEmulator = appInfo.is32bitEmulator
        for container in uiContainers {
            if container.folderName == uiDefaultDataFolder {
                self.uiSelectedContainer = container;
                break
            }
        }
    }
    
    static func == (lhs: LCAppModel, rhs: LCAppModel) -> Bool {
        return lhs === rhs
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
    
    // You should let LCAppModel.runApp to decide whether to run in multitask mode, but you may override the multitask parameter if necessary
    func ensurePrimaryContainer() {
        if uiContainers.isEmpty {
            let newName = NSUUID().uuidString
            let newContainer = LCContainer(folderName: newName, name: newName, isShared: uiIsShared)
            uiContainers.append(newContainer)
            if uiSelectedContainer == nil {
                uiSelectedContainer = newContainer;
            }
            appInfo.containers = uiContainers;
            newContainer.makeLCContainerInfoPlist(appIdentifier: appInfo.bundleIdentifier()!, keychainGroupId: Int.random(in: 0..<SharedModel.keychainAccessGroupCount))
            appInfo.dataUUID = newName
            uiDefaultDataFolder = newName
        }
    }

    /// A launcher shortcut must not silently replace the host or open another instance.
    @MainActor
    func launchRetroArchInBloomBox(container: String? = nil, gameURL: URL? = nil) async throws {
        try await runApp(multitask: true, containerFolderName: container,
                         urlStr: gameURL?.absoluteString, forceJIT: false, requiresBloomBoxSession: true)
    }

    @MainActor
    static func configureBloomBoxGuestSession() {
        let defaults = LCUtils.appGroupUserDefault
        defaults.set(MultitaskMode.virtualWindow.rawValue, forKey: "LCMultitaskMode")
        UserDefaults.standard.set(true, forKey: "LCLaunchMultitaskMaximized")
        defaults.set(true, forKey: "LCMaxOneAppOnStage")
        if defaults.object(forKey: "LCMultitaskBottomWindowBar") == nil {
            defaults.set(true, forKey: "LCMultitaskBottomWindowBar")
        }
    }

    func runApp(multitask: Bool? = nil, containerFolderName : String? = nil, bundleIdOverride : String? = nil,
                urlStr : String? = nil, forceJIT: Bool? = nil, requiresBloomBoxSession: Bool = false) async throws {
        let key = appInfo is BuiltInSideStoreAppInfo ? "" : (appInfo.relativeBundlePath ?? "")
        let inspection = BloomBoxInspectorStore.begin(key: key, name: appInfo.displayName() ?? "App")
        do {
            try await runAppInspected(multitask: multitask, containerFolderName: containerFolderName,
                bundleIdOverride: bundleIdOverride, urlStr: urlStr, forceJIT: forceJIT,
                requiresBloomBoxSession: requiresBloomBoxSession, inspection: inspection)
            BloomBoxInspectorStore.record(inspection, "host.request.returned")
        } catch {
            BloomBoxInspectorStore.record(inspection, "host.request.failed")
            throw error
        }
    }

    private func runAppInspected(multitask: Bool?, containerFolderName: String?, bundleIdOverride: String?,
                                 urlStr: String?, forceJIT: Bool?, requiresBloomBoxSession: Bool,
                                 inspection: String?) async throws {
        if isDataBackupInProgress {
            throw "Espera a que termine la copia de datos antes de abrir esta app."
        }
        if isAppRunning {
            throw "Esta app ya está iniciándose. Si quedó congelada, cierra su ventana de LiveProcess antes de reintentar."
        }
        // Check before signing, writing launch state or activating JIT.
        // The bundled signing engine must remain reachable for recovery.
#if !targetEnvironment(simulator)
        if #available(iOS 26.0, *), !(appInfo is BuiltInSideStoreAppInfo) {
            let ready = await MainActor.run {
                LCUtils.bloomBoxImportBundledJITLessCertificate()
            }
            if !ready {
                if BBSigner.current == .bari {
                    let message = await MainActor.run { LCUtils.bloomBoxJITLessSetupMessage }
                    throw message
                }
                guard let confirmed = await delegate?.showJITLessRepairAlert() else {
                    let message = await MainActor.run { LCUtils.bloomBoxJITLessSetupMessage }
                    throw message
                }
                guard confirmed else { return }
                // No launch state has been written yet. The explicit action
                // uses the same team-validated importer as Security settings.
                let recovered = await MainActor.run {
                    LCUtils.bloomBoxImportBundledJITLessCertificate(replaceExisting: true)
                }
                guard recovered else {
                    let message = await MainActor.run { LCUtils.bloomBoxJITLessRepairResult(false) }
                    throw message
                }
                guard !isDataBackupInProgress, !isAppRunning, !Task.isCancelled else { return }
            }
        }
#endif
        // Applies to normal launches, library launches, and deep links.
        if await delegate?.approveEmulatorLaunch(app: self, forceJIT: forceJIT) == false { return }

        BloomBoxInspectorStore.record(inspection, "host.container.resolve")
        ensurePrimaryContainer()
        // Resolve BloomBox's active profile before any launch path (Home,
        // GameBox, guest list or deep link). Profile 1 keeps its existing
        // default container; other profiles get separate containers on demand.
        // Explicit container deep links retain their original target.
        let usageProfile = BloomBoxProfileStore.active.id
        let resolvedContainerName = try BloomBoxProfileContainerAdapter.containerForLaunch(
            app: self, explicitlyRequested: containerFolderName
        )
        if let resolvedContainerName {
            uiSelectedContainer = uiContainers.first {
                $0.folderName == resolvedContainerName
            } ?? uiSelectedContainer
        }
        let currentDataFolder = resolvedContainerName ?? uiSelectedContainer?.folderName
        // Persist pending review before handing execution to a guest. This does
        // not read keychain items, change group IDs or authorize extra access.
        try BloomBoxKeychainReviewAdapter.record(app: appInfo, containers: uiContainers)
        
        // The profile is selected from the installed guest, never its display name.
        let guestBundle = Bundle(path: appInfo.bundlePath())
        let melonProfile = BloomBoxMeloNXProfile.matches(
            bundleID: appInfo.bundleIdentifier(),
            version: guestBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        let defaults = LCUtils.appGroupUserDefault
        // Built-in SideStore is not installed inside Documents/Applications and has
        // no relativeBundlePath. Bridging that Objective-C IUO to a nonoptional
        // String used to trigger a Swift nil-unwrapping trap on SideStore launch.
        let bundledSideStore = appInfo is BuiltInSideStoreAppInfo
        let guestAppKey = bundledSideStore ? "" : (appInfo.relativeBundlePath ?? "")
        let guestPolicy = bundledSideStore
            ? BloomBoxJITGuestPolicy.Mode.automatic
            : BloomBoxJITGuestPolicy.mode(for: guestAppKey, defaults: defaults)
        if guestPolicy == .disabled && forceJIT == true {
            throw "El JIT está desactivado para esta app en Módulos > Experimental. Cambia la política de la app para usar Launch with JIT."
        }
        let builtInProvider = defaults.integer(forKey: "LCJITEnablerType") == JITEnablerType.BuiltIn.rawValue
        // New global Built-in JIT switch is ON by default for existing installs.
        // It gates the next JIT launch, never kills a running guest or alters
        // external StikDebug providers. The recording preview is UI-only.
        let integratedJITAllowed = !builtInProvider ||
            defaults.object(forKey: "BloomBoxJITMainEnabled") == nil ||
            defaults.bool(forKey: "BloomBoxJITMainEnabled")
        if !integratedJITAllowed && forceJIT == true {
            throw "Activa JIT en Módulos > JIT > Habilitar JIT antes de iniciar esta app con Built-in JIT."
        }
        let wantsJIT = integratedJITAllowed && BloomBoxJITGuestPolicy.wantsJIT(
            automatic: !bundledSideStore && (appInfo.isJITNeeded || appInfo.is32bit || melonProfile),
            forced: bundledSideStore ? false : forceJIT, mode: guestPolicy)
        let experimentSelected = BloomBoxJITGuestPolicy.shouldTryMeloNXScript(
            appKey: guestAppKey,
            isMeloNX26: melonProfile,
            enabled: defaults.bool(forKey: BloomBoxMeloNXProfile.crossAppExperimentKey),
            defaults: defaults)
        let launchScript = BloomBoxMeloNXProfile.scriptForLaunch(
            custom: jitLaunchScriptJs,
            isMeloNX26: melonProfile,
            isBuiltInProvider: builtInProvider,
            jitRequested: wantsJIT,
            crossAppExperiment: experimentSelected,
            universalScript: builtInProvider && wantsJIT ? LCUtils.base64EncodedUniversalJITScript() : nil)
        let classicMode = appInfo.defaultClassicMode
        let builtInJIT = builtInProvider && wantsJIT
        // Do not silently grant LiveProcess access to a private guest.
        if BloomBoxJITLaunchGuard.lacksLiveProcessAccess(
            builtInJIT: builtInJIT, shared: uiIsShared,
            privateDataAllowed: UserDefaults.standard.bool(forKey: "LCSharePrivateDataWithLiveProcess")) {
            throw "Husk tiene datos privados y Built-in JIT usa LiveProcess. En Módulos > JIT > Habilitar JIT puedes permitir voluntariamente el acceso a datos privados (afecta a TODAS las apps privadas), o elegir StikDebug. No se cambiaron tus permisos."
        }
        if builtInJIT && classicMode != 0 {
            throw "Built-in JIT requires normal compatibility mode. Turn off Classic Mode for this app, then retry."
        }
        let preferredMultitask = classicMode == 0 ? (multitask ?? shouldLaunchInMultitaskMode) : false
        // Keep the JIT target alive in a full-screen guest when normal presentation is requested.
        let fullScreenJIT = builtInJIT && !preferredMultitask
        let multitask = preferredMultitask || fullScreenJIT
        BloomBoxInspectorStore.record(inspection, wantsJIT ? "host.jit.requested" : "host.jit.not_requested")
        BloomBoxInspectorStore.record(inspection, multitask ? "host.liveprocess.selected" : "host.direct.selected")
        
        if requiresBloomBoxSession {
            guard #available(iOS 16.0, *), preferredMultitask, !wantsJIT, let currentDataFolder else {
                throw BloomBoxL10n.isEnglish
                    ? "RetroArch needs a valid container and Classic Mode off to stay inside BloomBox."
                    : "Para abrir RetroArch dentro de BloomBox, usa un contenedor válido y desactiva Classic Mode."
            }
            // Do not stage the URL globally for an existing guest. Only the
            // live scene belonging to the resolved container receives it.
            if MultitaskManager.isUsing(container: currentDataFolder) {
                try await MainActor.run {
                    guard UserDefaults.standard.string(forKey: "launchAppUrlScheme") == nil,
                          MultitaskDockManager.shared.bringMultitaskViewToFront(uuid: currentDataFolder),
                          urlStr.map({ AppSceneViewController.bloomBoxSendURL($0, toContainer: currentDataFolder) }) ?? true else {
                        throw BloomBoxL10n.isEnglish
                            ? "RetroArch’s window is not ready in BloomBox. Close that session before retrying."
                            : "La ventana de RetroArch no está lista en BloomBox. Cierra esa sesión antes de reintentar."
                    }
                }
                return
            }
            guard LCSharedUtils.getContainerUsingLCScheme(withFolderName: currentDataFolder) == nil else {
                throw BloomBoxL10n.isEnglish
                    ? "Close the other RetroArch session before opening it inside BloomBox."
                    : "Cierra la otra sesión de RetroArch antes de abrirlo dentro de BloomBox."
            }
        }

        if !requiresBloomBoxSession, MultitaskManager.isMultitasking() || multitask,
           let currentDataFolder {
            if wantsJIT && MultitaskManager.isUsing(container: currentDataFolder) {
                throw "Esta app ya tiene una ventana abierta. Ciérrala antes de solicitar una sesión JIT nueva."
            }
            if await bringExistingMultitaskWindowIfNeeded(dataUUID: currentDataFolder, urlScheme: urlStr) {
                return
            }
            
        }
        
        // this is rerouted to bringing app to front, so not needed here?
//        if(MultitaskManager.isUsing(container: uiSelectedContainer!.folderName)) {
//            throw "lc.container.inUse".loc + "\n MultiTask"
//        }
        
        // Closing a JIT guest can leave LiveProcess alive briefly while iOS
        // tears down its scene and releases the shared-container lock. Retry
        // only until the lock is actually released; NEVER steal a live lock
        // or start a second guest against data still owned by another process.
        if wantsJIT, let fn = currentDataFolder,
           LCSharedUtils.getContainerUsingLCScheme(withFolderName: fn) != nil {
            for _ in 0..<16 {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 250_000_000)
                if LCSharedUtils.getContainerUsingLCScheme(withFolderName: fn) == nil { break }
            }
        }

        // if the selected container is in use (either other lc or multitask), open the host lc associated with it
        if
            !requiresBloomBoxSession,
            let fn = uiSelectedContainer?.folderName,
            var runningLC = LCSharedUtils.getContainerUsingLCScheme(withFolderName: fn)
        {
            if wantsJIT {
                throw "Otro LiveContainer está usando los datos de esta app. Cierra esa sesión antes de volver a solicitar JIT."
            }
            runningLC = (runningLC as NSString).deletingPathExtension
            
            var openURLComp = URLComponents()
            openURLComp.scheme = runningLC
            if let urlStr {
                openURLComp.host = "open-url"
                openURLComp.queryItems = [
                    URLQueryItem(name: "url", value: Data(urlStr.utf8).base64EncodedString())
                ]
            }
            if await UIApplication.shared.canOpenURL(openURLComp.url!) {
                await UIApplication.shared.open(openURLComp.url!)
                return
            }
        }
        
        // find a free lc to run non-multitasking shared app. If none, ask user if they want to terminate all multitasking apps
        if MultitaskManager.isMultitasking() && !multitask {
            if self.uiIsShared {
                var freeScheme: String? = nil
                LCUtils.forEachInstalledLC(isFree: true) { scheme, shouldBreak in
                    freeScheme = scheme
                    shouldBreak = true
                }
                if let freeScheme {
                    LCUtils.appGroupUserDefault.set(freeScheme, forKey: "LCLaunchExtensionScheme")
                    LCUtils.appGroupUserDefault.set(self.appInfo.relativeBundlePath, forKey: "LCLaunchExtensionBundleID")
                    LCUtils.appGroupUserDefault.set(uiSelectedContainer?.folderName, forKey: "LCLaunchExtensionContainerName")
                    if let urlStr {
                        LCUtils.appGroupUserDefault.set(urlStr, forKey: "LCLaunchExtensionLaunchURL")
                    }
                    LCUtils.appGroupUserDefault.set(Date.now, forKey: "LCLaunchExtensionLaunchDate")
                    var launchURLComp = URLComponents()
                    launchURLComp.scheme = freeScheme
                    launchURLComp.host = "livecontainer-launch"
                    var queryItems: [URLQueryItem] = []
                    if let bundlePath = self.appInfo.relativeBundlePath {
                        queryItems.append(URLQueryItem(name: "bundle-name", value: bundlePath))
                    }
                    if let folderName = uiSelectedContainer?.folderName {
                        queryItems.append(URLQueryItem(name: "container-folder-name", value: folderName))
                    }
                    
                    launchURLComp.queryItems = queryItems
                    
                    if let url = launchURLComp.url {
                        await UIApplication.shared.open(url)
                    } else {
                        throw "Unable to build URL from launchURLComp???"
                    }
                    return
                }
            }
            
            guard let ans = await delegate?.showRunWhenMultitaskAlert(), ans else {
                return
            }
        }
        
        await MainActor.run {
            isAppRunning = true
        }
        defer {
            Task { await MainActor.run {
                isAppRunning = false
            }}
        }
        BloomBoxInspectorStore.record(inspection, "host.sign.begin")
        try await signApp(force: false)
        BloomBoxInspectorStore.record(inspection, "host.sign.completed")
        if requiresBloomBoxSession, let currentDataFolder {
            // Signing is asynchronous: another window may have opened meanwhile.
            try await MainActor.run {
                guard !MultitaskManager.isUsing(container: currentDataFolder),
                      LCSharedUtils.getContainerUsingLCScheme(withFolderName: currentDataFolder) == nil,
                      uiSelectedContainer?.folderName == currentDataFolder else {
                    throw BloomBoxL10n.isEnglish
                        ? "The RetroArch session changed while opening. Try again from BloomBox."
                        : "La sesión de RetroArch cambió mientras se abría. Inténtalo de nuevo desde BloomBox."
                }
                Self.configureBloomBoxGuestSession()
            }
        }
        BloomBoxInspectorStore.arm(inspection, selected: bundleIdOverride ?? appInfo.relativeBundlePath,
                                   useShared: multitask)
        
        if let bundleIdOverride {
            UserDefaults.standard.set(bundleIdOverride, forKey: "selected")
        } else {
            UserDefaults.standard.set(self.appInfo.relativeBundlePath, forKey: "selected")
        }
        if let urlStr {
            UserDefaults.standard.setValue(urlStr, forKey: "launchAppUrlScheme")
        } else if requiresBloomBoxSession {
            UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
        }
        UserDefaults.standard.set(uiSelectedContainer?.folderName, forKey: "selectedContainer")
        
        BloomMemory.shared.trim(.launch)
        var jitNeeded = wantsJIT
#if targetEnvironment(simulator)
        jitNeeded = false
#endif
        if jitNeeded {
            if multitask, #available(iOS 17.4, *) {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    LCUtils.launchMultitaskGuestApp(appInfo.displayName(), fullScreen: fullScreenJIT) { pidNumber, error in
                        if let error {
                            continuation.resume(throwing: error)
                            return
                        }
                        guard let pidNumber = pidNumber else {
                            continuation.resume(throwing: "Failed to obtain PID from LiveProcess")
                            return
                        }
                        BloomBoxInspectorStore.record(inspection, "host.liveprocess.pid_received")
                        Task {
                            if let scriptData = launchScript, !scriptData.isEmpty {
                                await self.delegate?.jitLaunch(withPID: pidNumber.intValue, withScript: scriptData, appName: self.appInfo.displayName())
                            } else {
                                await self.delegate?.jitLaunch(withPID: pidNumber.intValue, withScript: nil, appName: self.appInfo.displayName())
                            }
                            continuation.resume()
                        }
                    }
                }
            } else {
                // Non-multitask JIT flow remains unchanged
                if let scriptData = launchScript, !scriptData.isEmpty {
                    await delegate?.jitLaunch(withScript: scriptData, appName: self.appInfo.displayName(), classicMode: classicMode)
                } else {
                    await delegate?.jitLaunch(appName: self.appInfo.displayName(), classicMode: classicMode)
                }
            }
        } else if multitask, #available(iOS 16.0, *) {
            do {
                try await LCUtils.launchMultitaskGuestApp(appInfo.displayName())
            } catch {
                if requiresBloomBoxSession, let urlStr,
                   UserDefaults.standard.string(forKey: "launchAppUrlScheme") == urlStr {
                    UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
                }
                throw error
            }
        } else {
            if #available(iOS 26.0, *), FileManager.default.fileExists(atPath: "\(appInfo.bundlePath()!)/Frameworks/MetalANGLE.framework/MetalANGLE") {
                let fileContents = "\(appInfo.bundlePath()!)/Frameworks/MetalANGLE.framework/MetalANGLE".data(using: .utf8)
                let fileURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("preloadLibraries.txt")
                try fileContents?.write(to: fileURL)
            }
            BloomBoxInspectorStore.record(inspection, "host.direct.handoff")
            LCSharedUtils.launchToGuestApp(withClassicMode: classicMode)
        }
        
        // Record the launch time
        appInfo.lastLaunched = Date()
        await MainActor.run {
            if !self.uiIsHidden { MinimalUsage.record(liveBoardAppKey(self), profile: usageProfile) }
        }

        await MainActor.run {
            isAppRunning = false
        }
    }
    
    func forceResign() async throws {
        if isAppRunning {
            return
        }
        isAppRunning = true
        defer {
            Task{ await MainActor.run {
                self.isAppRunning = false
            }}

        }
        try await signApp(force: true)
    }
    
    func signApp(force: Bool = false) async throws {
        var signError : String? = nil
        var signSuccess = false
        var observation: NSKeyValueObservation?
        defer {
            observation?.invalidate()
            Task{ await MainActor.run {
                self.isSigningInProgress = false
            }}
        }
        
        await withUnsafeContinuation({ c in
            appInfo.patchExecAndSignIfNeed(completionHandler: { success, error in
                signError = error;
                signSuccess = success;
                c.resume()
            }, progressHandler: { signProgress in
                guard let signProgress else {
                    return
                }
                self.isSigningInProgress = true
                observation?.invalidate()
                observation = signProgress.observe(\.fractionCompleted) { [weak self] progress, _ in
                    let fraction = progress.fractionCompleted
                    DispatchQueue.main.async { [weak self] in
                        self?.signProgress = fraction
                    }
                }
            }, forceSign: force)
        })
        if let signError {
            if !signSuccess {
                throw signError.loc
            }
        }
        
        // sign its tweak
        guard let tweakFolder = appInfo.tweakFolder else {
            return
        }
        
        let tweakFolderUrl : URL
        if(appInfo.isShared) {
            tweakFolderUrl = LCPath.lcGroupTweakPath.appendingPathComponent(tweakFolder)
        } else {
            tweakFolderUrl = LCPath.tweakPath.appendingPathComponent(tweakFolder)
        }
        try await LCUtils.signTweaks(tweakFolderUrl: tweakFolderUrl, force: force) { p in
            Task{ await MainActor.run {
                self.isSigningInProgress = true
            }}
        }
        
        // sign global tweak
        try await LCUtils.signTweaks(tweakFolderUrl: LCPath.tweakPath, force: force) { p in
            Task{ await MainActor.run {
                self.isSigningInProgress = true
            }}
        }
    }

    func setLocked(newLockState: Bool) async {
        // if locked state in appinfo already match with the new state, we just the change
        if appInfo.isLocked == newLockState {
            return
        }
        
        if newLockState {
            appInfo.isLocked = true
        } else {
            // authenticate before cancelling locked state
            do {
                let result = try await LCUtils.authenticateUser()
                if !result {
                    uiIsLocked = true
                    return
                }
            } catch {
                uiIsLocked = true
                return
            }
            
            // auth pass, we need to cancel app's lock and hidden state
            appInfo.isLocked = false
            if appInfo.isHidden {
                await toggleHidden()
            }
        }
    }
    
    func toggleHidden() async {
        delegate?.closeNavigationView()
        if appInfo.isHidden {
            appInfo.isHidden = false
            uiIsHidden = false
        } else {
            appInfo.isHidden = true
            uiIsHidden = true
        }
        delegate?.changeAppVisibility(app: self)
    }
    
    func loadSupportedLanguages() throws {
        guard supportedLanguages == nil else { return }
        guard let path = appInfo.bundlePath(), !path.isEmpty else {
            supportedLanguages = []
            return
        }
        supportedLanguages = BloomBoxGuestLanguageCatalog.detect(
            in: URL(fileURLWithPath: path, isDirectory: true))
    }
    
    private func bringExistingMultitaskWindowIfNeeded(dataUUID: String, urlScheme: String?) async -> Bool {
        guard #available(iOS 16.0, *) else { return false }
        return await MainActor.run {
            if let urlScheme {
                UserDefaults.standard.setValue(urlScheme, forKey: "launchAppUrlScheme")
            }
            var found = false
            if #available(iOS 16.1, *) {
                found = MultitaskWindowManager.openExistingAppWindow(dataUUID: dataUUID)
            }
            if !found {
                found = MultitaskDockManager.shared.bringMultitaskViewToFront(uuid: dataUUID)
            }
            if let urlScheme, !found  {
                UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
            }
            return found
        }
    }
}

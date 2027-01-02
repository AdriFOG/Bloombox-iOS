//
//  LiveContainerSwiftUIApp.swift
//  LiveContainer
//
//  Created by s s on 2025/5/16.
//
import SwiftUI
import os.signpost
import MetricKit

// Host only. No sampling loop, guest identifiers or raw diagnostic payloads.
enum BloomPerformance {
    static let log = OSLog(subsystem: "org.bloombox.performance", category: .pointsOfInterest)
    static func begin(_ name: StaticString) -> OSSignpostID? {
        guard log.signpostsEnabled else { return nil }
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        return id
    }
    static func end(_ name: StaticString, _ id: OSSignpostID?) {
        guard let id else { return }
        os_signpost(.end, log: log, name: name, signpostID: id)
    }
    @MainActor static var start: TimeInterval?
    @MainActor static var ready: TimeInterval?
    @MainActor static func appeared() {
        guard let start, let ready else { return }
        let now = ProcessInfo.processInfo.systemUptime
        self.start = nil
        os_signpost(.event, log: log, name: "HostRootAppeared")
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        DispatchQueue.global(qos: .utility).async {
            guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
                  FileManager.default.fileExists(atPath: dir.appendingPathComponent("BloomPerformance.enabled").path)
            else { return }
            let values: [String: Any] = [
                "build": Bundle.main.object(forInfoDictionaryKey: "BloomBoxReleaseTag") as? String ?? "unknown",
                "unixTime": Date().timeIntervalSince1970, "thermalState": thermal,
                "hostInitMs": (ready - start) * 1000, "initToRootAppearMs": (now - start) * 1000
            ]
            do {
                let data = try JSONSerialization.data(withJSONObject: values, options: .sortedKeys)
                try data.write(to: dir.appendingPathComponent("BloomPerformance-start.json"), options: .atomic)
            } catch { os_log("Startup summary unavailable", log: log, type: .error) }
        }
    }
    static func recordMetrics(_ payloads: [MXMetricPayload]) {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              FileManager.default.fileExists(atPath: dir.appendingPathComponent("BloomPerformance.enabled").path)
        else { return }
        for p in payloads {
            let cpu = p.cpuMetrics?.cumulativeCPUTime.converted(to: .seconds).value ?? -1
            let ram = p.memoryMetrics?.peakMemoryUsage.converted(to: .bytes).value ?? -1
            os_log("MetricKit window %{public}.0f–%{public}.0f CPU s %{public}.3f peak bytes %{public}.0f",
                   log: BloomPerformance.log, type: .default,
                   p.timeStampBegin.timeIntervalSince1970, p.timeStampEnd.timeIntervalSince1970, cpu, ram)
        }
    }
}

@main
struct LiveContainerSwiftUIApp : SwiftUI.App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("BloomBoxPreferredLanguage", store: LCUtils.appGroupUserDefault)
    private var preferredLanguage = "system"

    // Apply the selected language across the entire app, including sheets,
    // the widget gallery, modules, settings and accessibility labels.
    private var bloomBoxLocale: Locale {
        switch preferredLanguage {
        case "en": return Locale(identifier: "en")
        case "es": return Locale(identifier: "es_MX")
        case "pt-BR": return Locale(identifier: "pt_BR")
        default: return Locale(identifier: Locale.preferredLanguages.first ?? "en")
        }
    }
    
    init() {
        BloomPerformance.start = ProcessInfo.processInfo.systemUptime
        let interval = BloomPerformance.begin("HostInit")
        defer {
            BloomPerformance.ready = ProcessInfo.processInfo.systemUptime
            BloomPerformance.end("HostInit", interval)
        }
        // Apply only a confirmed, private reset, before any guest models
        // or launcher layout are read from disk.
        BloomBoxLabReset.prepareForHostStart()
        BloomBoxStorageFactoryWipe.prepareForHostStart()
        let fm = FileManager()
        var tempAppDataFolderNames : [String] = []
        var tempTweakFolderNames : [String] = []
        
        var tempApps: [LCAppModel] = []
        var tempArm32EmuApps: [LCAppModel] = []
        var tempHiddenApps: [LCAppModel] = []
        var tempURLSchemes: Set<String>? = DataManager.shared.model.multiLCStatus != 2 ? Set() : nil

        do {
            // load apps
            try fm.createDirectory(at: LCPath.bundlePath, withIntermediateDirectories: true)
            let appDirs = try fm.contentsOfDirectory(atPath: LCPath.bundlePath.path)
            for appDir in appDirs {
                if !appDir.hasSuffix(".app") {
                    continue
                }
                guard let newApp = LCAppInfo(bundlePath: "\(LCPath.bundlePath.path)/\(appDir)") else {
                    // Leave incomplete bundles untouched so they can be
                    // recovered; one bad IPA must never crash the launcher.
                    NSLog("[BloomBox] Skipping unreadable private guest bundle: %@", appDir)
                    continue
                }
                newApp.relativeBundlePath = appDir
                newApp.isShared = false
                let model = LCAppModel(appInfo: newApp)
                if newApp.isHidden {
                    tempHiddenApps.append(model)
                } else {
                    tempApps.append(model)
                    tempURLSchemes?.formUnion((newApp.urlSchemes() as? [String]) ?? [])
                }
                if newApp.is32bitEmulator {
                    tempArm32EmuApps.append(model)
                }
            }
            if LCPath.lcGroupDocPath != LCPath.docPath {
                try fm.createDirectory(at: LCPath.lcGroupBundlePath, withIntermediateDirectories: true)
                let appDirsShared = try fm.contentsOfDirectory(atPath: LCPath.lcGroupBundlePath.path)
                for appDir in appDirsShared {
                    if !appDir.hasSuffix(".app") {
                        continue
                    }
                    guard let newApp = LCAppInfo(bundlePath: "\(LCPath.lcGroupBundlePath.path)/\(appDir)") else {
                        NSLog("[BloomBox] Skipping unreadable shared guest bundle: %@", appDir)
                        continue
                    }
                    newApp.relativeBundlePath = appDir
                    newApp.isShared = true
                    let model = LCAppModel(appInfo: newApp)
                    if newApp.isHidden {
                        tempHiddenApps.append(model)
                    } else {
                        tempApps.append(model)
                        tempURLSchemes?.formUnion((newApp.urlSchemes() as? [String]) ?? [])
                    }
                    if newApp.is32bitEmulator {
                        tempArm32EmuApps.append(model)
                    }
                }
            }
            // load document folders
            try fm.createDirectory(at: LCPath.dataPath, withIntermediateDirectories: true)
            let dataDirs = try fm.contentsOfDirectory(atPath: LCPath.dataPath.path)
            for dataDir in dataDirs {
                let dataDirUrl = LCPath.dataPath.appendingPathComponent(dataDir)
                if !dataDirUrl.hasDirectoryPath {
                    continue
                }
                tempAppDataFolderNames.append(dataDir)
            }
            
            // load tweak folders
            try fm.createDirectory(at: LCPath.tweakPath, withIntermediateDirectories: true)
            let tweakDirs = try fm.contentsOfDirectory(atPath: LCPath.tweakPath.path)
            for tweakDir in tweakDirs {
                let tweakDirUrl = LCPath.tweakPath.appendingPathComponent(tweakDir)
                if !tweakDirUrl.hasDirectoryPath {
                    continue
                }
                let folderName = tweakDir.hasSuffix(".disabled") ? String(tweakDir.dropLast(".disabled".count)) : tweakDir
                tempTweakFolderNames.append(folderName)
            }
        } catch {
            NSLog("[LC] error:\(error)")
        }
        
        DataManager.shared.model.apps = tempApps
        DataManager.shared.model.arm32EmuApps = tempArm32EmuApps
        DataManager.shared.model.hiddenApps = tempHiddenApps
        DataManager.shared.model.appDataFolderNames = tempAppDataFolderNames
        DataManager.shared.model.tweakFolderNames = tempTweakFolderNames
        if let tempURLSchemes {
            let store: UserDefaults = UserDefaults.lcShared()
            let saved = store.stringArray(forKey: "LCGuestURLSchemes")
            if saved?.count != tempURLSchemes.count || Set(saved ?? []) != tempURLSchemes {
                store.set(Array(tempURLSchemes), forKey: "LCGuestURLSchemes")
            }
        }
    }
    
    var body: some Scene {
        WindowGroup(id: "Main") {
            LCTabView()
                .onAppear { BloomPerformance.appeared() }
                .modifier(BBStoreStartupRefresh())
                .environment(\.locale, bloomBoxLocale)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .environmentObject(DataManager.shared.model)
                .environmentObject(LCAppSortManager.shared)
        }
        
        if UIApplication.shared.supportsMultipleScenes, #available(iOS 16.1, *) {
            WindowGroup(id: "appView", for: String.self) { $id in
                if let id {
                    MultitaskAppWindow(id: id)
                        .environment(\.locale, bloomBoxLocale)
                }
            }

        }
    }
    
}

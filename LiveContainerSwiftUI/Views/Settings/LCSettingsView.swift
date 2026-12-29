//
//  LCSettingsView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/8/21.
//

import Foundation
import SwiftUI

enum JITEnablerType : Int, CaseIterable, Identifiable {
    var id: Int { rawValue }
    case SideJITServer = 0
    case StikJIT = 1
    case JITStreamerEBLegacy = 2
    case StikJITLC = 3
    case StosDebug = 5
    case StosDebugLC = 6
    case BuiltIn = 7
    
    var displayName: String {
        switch self {
        case .BuiltIn: "Built-in JIT (Local VPN)"
        case .StikJIT: "StikDebug"
        case .StikJITLC: "StikDebug (Another LiveContainer/Multitask)"
        case .StosDebug: "StosDebug"
        case .StosDebugLC: "StosDebug (Another LiveContainer/Multitask)"
        case .JITStreamerEBLegacy: "JitStreamer-EB (Relaunch)"
        case .SideJITServer: "SideJITServer/JITStreamer 2.0"
        }
    }
}

struct LCSettingsView: View {
    @Environment(\.scenePhase) private var performancePhase
    @State var errorShow = false
    @State var errorInfo = ""
    @State var successShow = false
    @State var successInfo = ""

    @State private var certificateDataFound = false
    
    @StateObject private var certificateImportAlert = YesNoHelper()
    @StateObject private var certificateRemoveAlert = YesNoHelper()
    @StateObject private var certificateImportFileAlert = AlertHelper<URL>()
    @State private var pendingCertificate: URL?
    @State private var askCertificatePassword = false
    @State private var guestPassword = ""
    
    @AppStorage("LCFrameShortcutIcons") var frameShortIcon = false
    @AppStorage("LCSwitchAppWithoutAsking") var silentSwitchApp = false
    @AppStorage("LCOpenWebPageWithoutAsking") var silentOpenWebPage = false
    @AppStorage("LCDontSignApp", store: LCUtils.appGroupUserDefault) var dontSignApp = false
    @AppStorage("LCStrictHiding", store: LCUtils.appGroupUserDefault) var strictHiding = false
    @AppStorage("dynamicColors", store: LCUtils.appGroupUserDefault) var dynamicColors = true
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) var darkModeIcon = false
    
    @AppStorage("LCSideJITServerAddress", store: LCUtils.appGroupUserDefault) var sideJITServerAddress : String = ""
    @AppStorage("LCDeviceUDID", store: LCUtils.appGroupUserDefault) var deviceUDID: String = ""
    @AppStorage("LCJITEnablerType", store: LCUtils.appGroupUserDefault) var JITEnabler: JITEnablerType = .SideJITServer
    
    @State var store : Store = .Unknown
    
    @AppStorage("LCLoadTweaksToSelf") var injectToLCItelf = false
    @AppStorage("LCIgnoreJITOnLaunch") var ignoreJITOnLaunch = false
    @AppStorage("LCSelected32BitEmulator", store: LCUtils.appGroupUserDefault) var selected32BitEmulator : String = ""
    @AppStorage("LCKeepSelectedWhenQuit") var keepSelectedWhenQuit = false
    @AppStorage("LCWaitForDebugger") var waitForDebugger = false
    @AppStorage("LCSharePrivateDataWithLiveProcess") var sharePrivateDataWithLiveProcess = false
    @AppStorage("BKNoWatchdogs") var disableLiveProcessWatchdog = false
    
    @EnvironmentObject private var sharedModel : SharedModel
    @ObservedObject private var updater = BloomBoxUpdater.shared
    
    @State private var labTaps = 0
    @State private var lastLabTap = Date.distantPast
    @State private var showBloomBoxLab = false
    @State private var showExperimentalSettings = false
    
    
    private let openPersonalization: ((String) -> Void)?
    private let canOpenThemes: Bool
    private let onClose: (() -> Void)?
    @State private var showAccounts: Bool
    init(openPersonalization: ((String) -> Void)? = nil, canOpenThemes: Bool = false, onClose: (() -> Void)? = nil, startInAdvanced: Bool = false, startInAccounts: Bool = false) {
        _showAccounts = State(initialValue: startInAccounts)
        self.openPersonalization = openPersonalization
        self.canOpenThemes = canOpenThemes
        self.onClose = onClose
        _settingsCategory = State(initialValue: startInAdvanced ? .advanced : nil)
        _certificateDataFound = State(initialValue: LCUtils.bloomBoxJITLessCertificatePresent)
        _store = State(initialValue: LCUtils.store())
    }
    
    private enum SettingsCategory: Hashable {
        case appearance, applications, updates, security, advanced, diagnostics, about
        var title: String {
            let english = BloomBoxL10n.isEnglish
            switch self {
            case .appearance: return BloomBoxL10n.pick("Personalización", "Personalization", useEnglish: english)
            case .applications: return BloomBoxL10n.pick("Aplicaciones", "Applications", useEnglish: english)
            case .updates: return BloomBoxL10n.pick("Actualizaciones", "Updates", useEnglish: english)
            case .security: return BloomBoxL10n.pick("Seguridad", "Security", useEnglish: english)
            case .advanced: return BloomBoxL10n.pick("Configuración avanzada", "Advanced settings", useEnglish: english)
            case .diagnostics: return BloomBoxL10n.pick("Diagnóstico", "Diagnostics", useEnglish: english)
            case .about: return BloomBoxL10n.pick("Acerca de BloomBox", "About BloomBox", useEnglish: english)
            }
        }
    }
    @State private var settingsCategory: SettingsCategory?

    @AppStorage(BloomBoxProfileStore.activeKey, store: LiveContainerPreferencesAdapter.defaults)
    private var activeProfileID = BloomBoxUserProfile.primaryID
    @AppStorage(BloomBoxProfileStore.profilesKey, store: LiveContainerPreferencesAdapter.defaults)
    private var profilesData = Data()
    @Environment(\.colorScheme) private var settingsScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var settingsProfile: BloomBoxUserProfile {
        let profiles = (try? JSONDecoder().decode([BloomBoxUserProfile].self, from: profilesData)) ?? []
        return profiles.first(where: { $0.id == activeProfileID })
            ?? profiles.first(where: { $0.id == BloomBoxUserProfile.primaryID })
            ?? .initial
    }


    private func glassCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return content()
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(settingsScheme == .dark ? Color.black.opacity(0.22) : Color.white.opacity(0.13)))
            }
            .overlay(shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.7).allowsHitTesting(false))
    }

    private func settingsRow(_ title: String, icon: String, subtitle: String? = nil) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 38, height: 38)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func categoryRow(_ category: SettingsCategory, _ icon: String, _ es: String, _ en: String) -> some View {
        Button {
            settingsCategory = category
        } label: {
            settingsRow(category.title, icon: icon, subtitle: BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish))
        }.buttonStyle(.plain)
    }

    private var settingsDivider: some View {
        Divider().padding(.leading, 65).padding(.trailing, 14)
    }

    private var profileRow: some View {
        let profile = settingsProfile
        let accent = BloomBoxWizardPalette.color(profile.accentHex)
        return HStack(spacing: 14) {
            BloomBoxProfileAvatar(profile: profile, size: 66)
                .overlay(Circle().strokeBorder(accent.opacity(0.65), lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.name).font(.title2.weight(.bold)).foregroundStyle(.primary)
                Text(BloomBoxL10n.pick("Seguridad y perfil local", "Security and local profile", useEnglish: BloomBoxL10n.isEnglish))
                    .font(.subheadline).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(15)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Matches Credits' 8-second rainbow border, including reduced-motion
    /// and background pausing. Keep the existing account destinations intact.
    private var accountCard: some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion || performancePhase == .background)) { context in
            let angle = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) * 45
            let rainbow = AngularGradient(colors: [.pink, .purple, .blue, .cyan, .green, .yellow, .pink],
                                          center: .center, angle: .degrees(angle))
            glassCard {
                    Button { settingsCategory = .security } label: { profileRow }
                        .buttonStyle(.plain)
            }
            .overlay(shape.strokeBorder(rainbow, lineWidth: 1.5).allowsHitTesting(false))
        }
        .accessibilityIdentifier("bloombox.settings.account.rgb")
    }

    private var creditsCard: some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return NavigationLink {
            BloomBoxCreditsView()
        } label: {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion || performancePhase == .background)) { context in
                let angle = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) * 45
                let rainbow = AngularGradient(colors: [.pink, .purple, .blue, .cyan, .green, .yellow, .pink],
                                              center: .center, angle: .degrees(angle))
                HStack(spacing: 13) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(rainbow)
                        .frame(width: 38, height: 38)
                        .accessibilityHidden(true)
                    Text(BloomBoxL10n.pick("Créditos", "Credits", useEnglish: BloomBoxL10n.isEnglish))
                        .font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 48)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(rainbow, lineWidth: 1.5).allowsHitTesting(false))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bloombox.settings.credits")
    }

    private var releaseDetailsFooter: some View {
        let english = BloomBoxL10n.isEnglish
        let releaseTag = updater.installedTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundleVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
        let version = !releaseTag.isEmpty ? releaseTag : (bundleVersion.isEmpty ? "—" : "v" + bundleVersion)
        let date = updater.installedDate
        let dateLabel = BloomBoxL10n.pick("Compilación", "Built", useEnglish: english)

        return VStack(spacing: 4) {
            Text("BloomBox " + version)
                .font(.footnote.weight(.medium))
            if let date {
                Text(dateLabel + ": " + date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
            } else {
                Text(BloomBoxL10n.pick("Fecha de lanzamiento no disponible", "Release date unavailable", useEnglish: english))
                    .font(.caption)
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bloombox.settings.version-release")
        // Preserve the existing five-tap Lab entry without an About button.
        .onTapGesture {
            let now = Date()
            if now.timeIntervalSince(lastLabTap) > 1.5 { labTaps = 0 }
            lastLabTap = now
            labTaps += 1
            if labTaps >= 5 {
                sharedModel.developerMode = true
                labTaps = 0
                settingsCategory = .about
                showBloomBoxLab = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        }
    }

    private var mainSettings: some View {
        ScrollView {
            VStack(spacing: 16) {
                accountCard
                NavigationLink(isActive: $showAccounts) {
                    Form {
                        NavigationLink { BloomBoxProfileManagementView() } label: {
                            Label(BloomBoxL10n.pick("Administrar perfiles", "Manage profiles", useEnglish: BloomBoxL10n.isEnglish), systemImage: "person.2")
                        }
                    }.navigationTitle(BloomBoxL10n.pick("Perfiles locales", "Local profiles", useEnglish: BloomBoxL10n.isEnglish))
                } label: {
                    Label(BloomBoxL10n.pick("Perfiles locales", "Local profiles", useEnglish: BloomBoxL10n.isEnglish), systemImage: "person.2.fill")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                glassCard {
                    VStack(spacing: 0) {
                        if appearanceLauncher != "gamebox" || openPersonalization != nil {
                            launcherAppearanceShortcut(inMain: true)
                            settingsDivider
                        }
                        categoryRow(.appearance, "paintpalette", "Temas, apariencia e interfaces", "Themes, appearance and interfaces")
                        settingsDivider
                        categoryRow(.applications, "square.stack", "Aplicaciones en BloomBox", "Apps in BloomBox")
                        settingsDivider
                        NavigationLink {
                            LCStorageManagementView()
                        } label: {
                            settingsRow(
                                BloomBoxL10n.pick("Almacenamiento", "Storage", useEnglish: BloomBoxL10n.isEnglish),
                                icon: "externaldrive.fill",
                                subtitle: BloomBoxL10n.pick("BloomBox y apps", "BloomBox and apps", useEnglish: BloomBoxL10n.isEnglish)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bloombox.settings.storage.open")
                        settingsDivider
                        NavigationLink {
                            BloomBoxMyTweaksView()
                        } label: {
                            settingsRow(BloomBoxL10n.t("Mis tweaks"), icon: "puzzlepiece.extension.fill",
                                        subtitle: BloomBoxL10n.t("Administrar tweaks instalados por aplicación"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bloombox.settings.my-tweaks")
                        settingsDivider
                        categoryRow(.updates, "arrow.triangle.2.circlepath", "Firma e instalación externas", "External signing and installation")
                        settingsDivider
                        categoryRow(.security, "checkmark.shield", "Seguridad y privacidad", "Security and privacy")
                        settingsDivider
                        categoryRow(.advanced, "cpu", "JIT, contenedores y almacenamiento", "JIT, containers and storage")
                        settingsDivider
                        categoryRow(.diagnostics, "wrench.and.screwdriver", "BloomBox Inspector y registros", "BloomBox Inspector and logs")
                        settingsDivider
                        Button {
                            NotificationCenter.default.post(name: BloomBoxTourEvents.center, object: nil)
                        } label: {
                            settingsRow(BloomBoxL10n.pick("Centro de aprendizaje", "Learning center", useEnglish: BloomBoxL10n.isEnglish), icon: "graduationcap.fill")
                        }.buttonStyle(.plain)
                    }
                }
                creditsCard
                releaseDetailsFooter
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
    }
    @AppStorage(BloomBoxLaunchPreferences.primaryKey, store: LCUtils.appGroupUserDefault)
    private var barLauncher = "ios"
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault)
    private var barMode = "ios"

    private var appearanceLauncher: String {
        if barMode == "gamebox" { return "gamebox" }
        return barLauncher == "minimal" ? "minimal" : "ios"
    }

    @ViewBuilder private func launcherAppearanceShortcut(inMain: Bool) -> some View {
        let en = BloomBoxL10n.isEnglish
        switch appearanceLauncher {
        case "minimal":
            let title = BloomBoxL10n.pick("Apariencia de Minimal", "Minimal appearance", useEnglish: en)
            NavigationLink {
                Form { minimalAppearanceRows }
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                if inMain {
                    settingsRow(title, icon: "rectangle.grid.2x2",
                                subtitle: BloomBoxL10n.pick("Barra superior, Dock y BloomFlow", "Top bar, Dock and BloomFlow", useEnglish: en))
                } else {
                    Label(title, systemImage: "rectangle.grid.2x2")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bloombox.settings.minimal-appearance")
        case "gamebox":
            if let openPersonalization {
                let title = BloomBoxL10n.pick("Apariencia de GameBox", "GameBox appearance", useEnglish: en)
                Button { openPersonalization("gamebox-appearance") } label: {
                    if inMain {
                        settingsRow(title, icon: "gamecontroller",
                                    subtitle: BloomBoxL10n.pick("Temas y vistas previas de GameBox", "GameBox themes and previews", useEnglish: en))
                    } else {
                        Label(title, systemImage: "gamecontroller")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bloombox.settings.gamebox-appearance")
            }
        default:
            let title = BloomBoxL10n.pick("Apariencia del iPhone", "iPhone appearance", useEnglish: en)
            NavigationLink {
                BloomBoxIPhoneAppearanceView()
            } label: {
                if inMain {
                    settingsRow(title, icon: "iphone",
                                subtitle: BloomBoxL10n.pick("Previsualiza Dock, búsqueda y cajón", "Preview Dock, search and app drawer", useEnglish: en))
                } else {
                    Label(title, systemImage: "iphone")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(inMain ? "bloombox.settings.iphone-appearance" : "bloombox.appearance.ios.preview")
        }
    }

    @ViewBuilder private var minimalAppearanceRows: some View {
        NavigationLink { BloomBoxTopBarSettings(launcher: "minimal") } label: {
            Label(BloomBoxL10n.pick("Barra superior", "Top bar", useEnglish: BloomBoxL10n.isEnglish),
                  systemImage: "rectangle.topthird.inset.filled")
        }
        .accessibilityIdentifier("bloombox.appearance.topbar")
        NavigationLink { BloomBoxMinimalDockSettings() } label: {
            Label("Dock · Minimal", systemImage: "dock.rectangle")
        }
        NavigationLink { BloomFlowSettingsView() } label: {
            Label("BloomFlow", systemImage: "sparkles")
        }
        .accessibilityIdentifier("bloombox.appearance.bloomflow")
    }

    @ViewBuilder private var appearanceSettings: some View {
                if appearanceLauncher != "gamebox" || openPersonalization != nil {
                    Section { launcherAppearanceShortcut(inMain: false) }
                }
                Section {
                    NavigationLink { BloomBoxClassicBarSettings() } label: {
                        Label(BloomBoxL10n.t("Barrita clásica"), systemImage: "capsule")
                    }.accessibilityIdentifier("bloombox.appearance.classic-bar")
                }
                if BloomNotchHostView.isAvailableInRelease {
                    Section {
                        NavigationLink {
                            BloomNotchSettingsView()
                        } label: {
                            Label(BloomBoxL10n.pick("Navegación en juegos", "Game navigation", useEnglish: BloomBoxL10n.isEnglish),
                                  systemImage: "rectangle.topthird.inset.filled")
                        }
                        .accessibilityIdentifier("bloombox.appearance.game-navigation")
                    }
                }
                if appearanceLauncher == "ios" {
                    Section {
                        NavigationLink { BloomBoxTopBarSettings(launcher: "ios") } label: {
                            Label(BloomBoxL10n.pick("Barra superior", "Top bar", useEnglish: BloomBoxL10n.isEnglish),
                                  systemImage: "rectangle.topthird.inset.filled")
                        }
                        .accessibilityIdentifier("bloombox.appearance.topbar")
                    }
                }
                if let openPersonalization {
                    Section {
                        Button { openPersonalization("interface") } label: {
                            Label(BloomBoxL10n.pick("Interfaz", "Interface", useEnglish: BloomBoxL10n.isEnglish), systemImage: "rectangle.3.group")
                        }
                        if canOpenThemes {
                            Button { openPersonalization("themes") } label: {
                                Label(BloomBoxL10n.pick("Tienda de temas", "Theme Store", useEnglish: BloomBoxL10n.isEnglish), systemImage: "paintpalette")
                            }
                        }
                    }
                }
                Section{
                    Toggle(isOn: $dynamicColors) {
                        Text("lc.settings.dynamicColors".loc)
                    }
                    if #available(iOS 18.0, *) {
                        Toggle(isOn: $darkModeIcon) {
                            Text("lc.settings.darkModeIcon".loc)
                        }
                    }
                    
                } header: {
                    Text("lc.settings.interface".loc)
                } footer: {
                    Text("lc.settings.dynamicColors.desc".loc)
                }
                Section{
                    Toggle(isOn: $frameShortIcon) {
                        Text("lc.settings.FrameIcon".loc)
                    }
                } header: {
                    Text("lc.common.miscellaneous".loc)
                } footer: {
                    Text("lc.settings.FrameIconDesc".loc)
                }
    }

    private var installedBloomBoxApps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BloomBoxL10n.pick("En BloomBox", "In BloomBox", useEnglish: BloomBoxL10n.isEnglish)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            glassCard {
            let guests = LiveContainerHomeAdapter.eligibleGuests(LiveContainerHomeAdapter.moduleGuests(sharedModel.apps, sharedModel: sharedModel))
                .filter { !$0.uiIsLocked || sharedModel.isHiddenAppUnlocked }
                .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            if guests.isEmpty {
                Text(BloomBoxL10n.pick("No hay apps instaladas", "No apps installed", useEnglish: BloomBoxL10n.isEnglish)).foregroundStyle(.secondary)
            }
            ForEach(guests, id: \.self) { app in
                if app != guests.first { Divider() }
                NavigationLink {
                    LCAppSettingsView(model: app)
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if let image = LiveBoardIconStore.image(app, dark: darkModeIcon) {
                                Image(uiImage: image).resizable().scaledToFit()
                            } else {
                                Image(systemName: "app.fill").foregroundStyle(.tint)
                            }
                        }.frame(width: 43, height: 43).clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(LiveBoardAppCustomization.shared.name(app)).font(.body.weight(.medium))
                            Text(app.bundleIdentifier).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }.foregroundStyle(.primary).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let husk = guests.first(where: { $0.bundleIdentifier == "com.husk.app" }) {
                ForEach(LiveContainerHomeAdapter.installedAndroidApps(host: husk, profileID: settingsProfile.id), id: \.key) { apk in
                    Divider()
                    NavigationLink {
                        LCAppSettingsView(model: husk)
                    } label: {
                        HStack(spacing: 12) {
                            Group {
                                if let icon = apk.icon { Image(uiImage: icon).resizable().scaledToFit() }
                                else { Image(systemName: "app.fill").foregroundStyle(.tint) }
                            }.frame(width: 43, height: 43).clipShape(RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(apk.title).font(.body.weight(.medium))
                                Text(BloomBoxL10n.pick("Android · Ajustes de Husk", "Android · Husk settings", useEnglish: BloomBoxL10n.isEnglish))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }.foregroundStyle(.primary).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            }
        }
    }

    @ViewBuilder private var securitySettings: some View {
                if sharedModel.multiLCStatus != 2 {
                    Section{
                        if !certificateDataFound {
                            Button {
                                Task{ await importCertificate() }
                            } label: {
                                Text("lc.settings.importCertificate".loc)
                            }
                        } else {
                            Button {
                                Task{ await removeCertificate() }
                            } label: {
                                Text("lc.settings.removeCertificate".loc)
                            }
                        }
                        if #available(iOS 26.0, *), !certificateDataFound {
                            Text(LCUtils.bloomBoxJITLessSetupMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        
                        NavigationLink {
                            LCJITLessDiagnoseView()
                        } label: {
                            Text("lc.settings.jitlessDiagnose".loc)
                        }

                    } header: {
                        Text("lc.settings.jitLess".loc)
                    } footer: {
                        Text("lc.settings.jitLessDesc".loc)
                    }
                }
                Section {
                    Toggle(isOn: $silentSwitchApp) {
                        Text("lc.settings.silentSwitchApp".loc)
                    }
                } footer: {
                    Text("lc.settings.silentSwitchAppDesc".loc)
                }
                
                Section {
                    Toggle(isOn: $silentOpenWebPage) {
                        Text("lc.settings.silentOpenWebPage".loc)
                    }
                } footer: {
                    Text("lc.settings.silentOpenWebPageDesc".loc)
                }
                
                if sharedModel.isHiddenAppUnlocked {
                    Section {
                        Toggle(isOn: $strictHiding) {
                            Text("lc.settings.strictHiding".loc)
                        }
                    } footer: {
                        Text("lc.settings.strictHidingDesc".loc)
                    }
                }
                
                Section {
                    Toggle(isOn: $dontSignApp) {
                        Text("lc.settings.dontSign".loc)
                    }
                } footer: {
                    Text("lc.settings.dontSignDesc".loc)
                }
    }
    @ViewBuilder private var advancedSettings: some View {
                if (store != .Unknown && store != .ADP) || LCUtils.isAppGroupAltStoreLike() {
                    Section{
                        NavigationLink {
                            LCMultiLCManagementView()
                        } label: {
                            if sharedModel.multiLCStatus == 0 {
                                Text("lc.settings.multiLC".loc)
                            } else if sharedModel.multiLCStatus == 2 {
                                Text("lc.settings.multiLCIsSecond".loc)
                            }
                            
                        }
                        .disabled(sharedModel.multiLCStatus == 2)
                        
                        if(sharedModel.multiLCStatus == 2) {
                            NavigationLink {
                                LCJITLessDiagnoseView()
                            } label: {
                                Text("lc.settings.jitlessDiagnose".loc)
                            }
                        }
                    } footer: {
                        Text("lc.settings.multiLCDesc".loc)
                    }
                }
                
                if #available(iOS 16.1, *) {
                    Section {
                        NavigationLink {
                            LCMultitaskSettingView()
                        } label: {
                            Text("lc.appBanner.multitask".loc)
                        }
                    } footer: {
                        Text("lc.settings.multitaskDesc".loc)
                    }
                }
                
                Section {
                    if JITEnabler == .SideJITServer || JITEnabler == .JITStreamerEBLegacy {
                        HStack {
                            Text("lc.settings.JitAddress".loc)
                            Spacer()
                            TextField(JITEnabler == .SideJITServer ? "http://x.x.x.x:8080" : "http://[fd00::]:9172", text: $sideJITServerAddress)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    if JITEnabler == .SideJITServer {
                        HStack {
                            Text("lc.settings.JitUDID".loc)
                            Spacer()
                            TextField("", text: $deviceUDID)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Picker(selection: $JITEnabler) {
                        ForEach(JITEnablerType.allCases) { enablerType in
                            Text(enablerType.displayName).tag(enablerType)
                        }
                    } label: {
                        Text("lc.settings.jitEnabler".loc)
                    }

                } header: {
                    Text("JIT")
                } footer: {
                    Text("lc.settings.JitDesc".loc)
                }
                Section {
                    Picker(selection: $selected32BitEmulator) {
                        ForEach(sharedModel.arm32EmuApps, id: \.self) { app in
                            Text("lc.common.none".loc).tag("")
                            Text(app.appInfo.displayName()).tag(app.appInfo.relativeBundlePath!)
                        }
                    } label: {
                        Text("lc.settings.selected32BitEmulator".loc)
                    }
                }
                Section {
                    if sharedModel.multiLCStatus != 2 {
                        NavigationLink {
                            LCStorageManagementView()
                        } label: {
                            Text("lc.settings.storageManagement".loc)
                        }
                    }
                    NavigationLink {
                        LCDataManagementView()
                    } label: {
                        Text("lc.settings.dataManagement".loc)
                    }
                }
                Section(BloomBoxL10n.pick("Experimental", "Experimental", useEnglish: BloomBoxL10n.isEnglish)) {
                    Button {
                        showExperimentalSettings = true
                    } label: {
                        Label(BloomBoxL10n.pick("Herramientas experimentales", "Experimental tools", useEnglish: BloomBoxL10n.isEnglish),
                              systemImage: "flask.fill")
                    }
                    .accessibilityIdentifier("bloombox.settings.experimental.open")
                }
    }

    @ViewBuilder private var diagnosticSettings: some View {
                Section {
                    NavigationLink {
                        BloomBoxInspectorView(apps: LiveContainerDiagnosticsAdapter.inspectorApps(sharedModel.apps))
                    } label: {
                        Label("BloomBox Inspector", systemImage: "magnifyingglass")
                    }
                }
    }
    @ViewBuilder private var aboutSettings: some View {
                Section {
                    NavigationLink {
                        BloomBoxCreditsView()
                    } label: {
                        Label(BloomBoxL10n.pick("Créditos y agradecimientos", "Credits and acknowledgments", useEnglish: BloomBoxL10n.isEnglish),
                              systemImage: "heart.text.square")
                    }
                    .accessibilityIdentifier("bloombox.settings.about.credits")
                } header: {
                    Text("lc.settings.about".loc)
                } footer: {
                    Text("lc.settings.warning".loc)
                }
                VStack{
                    Text(LCUtils.getVersionInfo())
                        .foregroundStyle(.gray)
                        .onTapGesture {
                            let now = Date()
                            if now.timeIntervalSince(lastLabTap) > 1.5 { labTaps = 0 }
                            lastLabTap = now
                            labTaps += 1
                            if labTaps >= 5 {
                                sharedModel.developerMode = true
                                labTaps = 0
                                showBloomBoxLab = true
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            }
                        }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .background(Color(UIColor.systemGroupedBackground))
                    .listRowInsets(EdgeInsets())
                
                if sharedModel.developerMode {
                    Section {
                        Toggle(isOn: $injectToLCItelf) {
                            Text("lc.settings.injectLCItself".loc)
                        }
                        Toggle(isOn: $ignoreJITOnLaunch) {
                            Text("Skip JIT When Launching Apps")
                        }
                        Toggle(isOn: $keepSelectedWhenQuit) {
                            Text("Keep Selected App on Quit")
                        }
                        Toggle(isOn: $waitForDebugger) {
                            Text("Wait For Debugger")
                        }
                        Toggle(isOn: $sharePrivateDataWithLiveProcess) {
                            Text("Allow LiveProcess to Access Private Data")
                        }
                        Toggle(isOn: $disableLiveProcessWatchdog) {
                            Text("Disable LiveProcess watchdog termination")
                        }
                        Button {
                            exportDyld()
                        } label: {
                            Text("Export Dyld")
                        }
                        Button {
                            exportMainBundle()
                        } label: {
                            Text("Export Main Bundle")
                        }
                        Button {
                            resetSymbolOffsets()
                        } label: {
                            Text("Reset Symbol Offsets")
                        }
                        Button {
                            presentFLEXOverlay()
                        } label: {
                            Text("Show FLEX Overlay")
                        }
                        .disabled(NSClassFromString("FLEXManager") == nil)
                    } header: {
                        Text("Developer Settings")
                    } footer: {
                        Text("lc.settings.injectLCItselfDesc".loc)
                    }
                }
    }

    private var categoryForm: AnyView {
        switch settingsCategory {
        case .appearance: return AnyView(Form { appearanceSettings })
        case .applications: return AnyView(ScrollView { installedBloomBoxApps.padding() })
        case .updates: return AnyView(BloomBoxUpdateView(ownsBackdrop: false))
        case .security: return AnyView(Form { securitySettings })
        case .advanced: return AnyView(Form { advancedSettings })
        case .diagnostics: return AnyView(Form { diagnosticSettings })
        case .about: return AnyView(Form { aboutSettings })
        case nil: return AnyView(mainSettings)
        }
    }

    private var settingsPage: some View {
        categoryForm
            .id(settingsCategory)
            .modifier(BloomBoxSettingsBackground())
            .navigationBarTitle(settingsCategory?.title ?? "lc.tabView.settings".loc, displayMode: .inline)
            .navigationBarItems(leading: settingsBackButton, trailing: settingsCloseButton)
    }

    @ViewBuilder private var settingsCloseButton: some View {
        if let onClose {
            Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: BloomBoxL10n.isEnglish), action: onClose)
        }
    }

    @ViewBuilder private var settingsBackButton: some View {
        if settingsCategory != nil {
            Button { settingsCategory = nil } label: {
                Label(BloomBoxL10n.pick("Ajustes", "Settings", useEnglish: BloomBoxL10n.isEnglish), systemImage: "chevron.left")
            }
        }
    }

    private var pageWithResultAlerts: some View {
        settingsPage
            .alert("lc.common.error".loc, isPresented: $errorShow){
            } message: {
                Text(errorInfo)
            }
            .alert("lc.common.success".loc, isPresented: $successShow){
            } message: {
                Text(successInfo)
            }
    }

    private var pageWithCertificateAlerts: some View {
        pageWithResultAlerts
            .alert("lc.settings.importCertificate".loc, isPresented: $certificateImportAlert.show) {
                Button {
                    certificateImportAlert.close(result: true)
                } label: {
                    Text("lc.common.ok".loc)
                }

                Button("lc.common.cancel".loc, role: .cancel) {
                    certificateImportAlert.close(result: false)
                }
            } message: {
                Text("lc.settings.importCertificateDesc".loc)
            }
            .alert("lc.settings.removeCertificate".loc, isPresented: $certificateRemoveAlert.show) {
                Button(role: .destructive) {
                    certificateRemoveAlert.close(result: true)
                } label: {
                    Text("lc.common.ok".loc)
                }

                Button("lc.common.cancel".loc, role: .cancel) {
                    certificateRemoveAlert.close(result: false)
                }
            } message: {
                Text("lc.settings.removeCertificateDesc".loc)
            }
    }

    private var pageWithImporters: some View {
        pageWithCertificateAlerts
            .betterFileImporter(isPresented: $certificateImportFileAlert.show, types: [.p12], multiple: false, callback: { fileUrls in
                certificateImportFileAlert.close(result: fileUrls.first)
            }, onDismiss: {
                certificateImportFileAlert.close(result: nil)
            })
            .alert("lc.settings.importCertificateInputPassword".loc, isPresented: $askCertificatePassword) {
                SecureField("P12", text: $guestPassword)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("OK") {
                    if let url = pendingCertificate { saveCertificate(url, password: guestPassword) }
                    guestPassword = ""
                    pendingCertificate = nil
                }
                Button("lc.common.cancel".loc, role: .cancel) {
                    guestPassword = ""
                    pendingCertificate = nil
                }
            }
    }

    var body: some View {
        NavigationView {
            pageWithImporters
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(isPresented: $showBloomBoxLab) {
            BloomBoxLabView()
        }
        .sheet(isPresented: $showExperimentalSettings) {
            BloomBoxModulesPanel(
                apps: LiveContainerHomeAdapter.moduleGuests(sharedModel.apps, sharedModel: sharedModel),
                initialModule: .experimental
            ) { destination in
                showExperimentalSettings = false
                switch destination {
                case .tweaks: sharedModel.selectedTab = .tweaks
                case .apps: settingsCategory = .applications
                case .interface, .desktop, .wallpaper:
                    if let openPersonalization { openPersonalization("interface") }
                    else { settingsCategory = .appearance }
                case .jit, .settings:
                    settingsCategory = .advanced
                }
            }
            .environmentObject(sharedModel)
            .modifier(BloomBoxModulesSheetBackground())
        }
        .onAppear() {
            certificateDataFound = LCUtils.bloomBoxJITLessCertificatePresent
        }
    }
    
    func openGitHub() {
        UIApplication.shared.open(URL(string: "https://github.com/LiveContainer/LiveContainer")!)
    }
    
    func openGitHub2() {
        UIApplication.shared.open(URL(string: "https://github.com/hugeBlack")!)
    }
    
    func openTwitter() {
        UIApplication.shared.open(URL(string: "https://twitter.com/khanhduytran0")!)
    }

    
    func exportMainBundle() {
        let url = Bundle.main.bundleURL
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            let destinationURL = documentsURL.appendingPathComponent(url.lastPathComponent)
            try fileManager.copyItem(at: url, to: destinationURL)
            print("Successfully copied main bundle to Documents.")
        } catch {
            print("Error copying main bundle \(error)")
        }
    }
    
    func resetSymbolOffsets() {
        LCUtils.appGroupUserDefault.removeObject(forKey: "symbolOffsetCache")
    }
    
    func presentFLEXOverlay() {
        let manager = (NSClassFromString("FLEXManager") as? NSObject.Type)?.perform(NSSelectorFromString("sharedManager"))
            .takeUnretainedValue() as? NSObject
        manager?.perform(NSSelectorFromString("showExplorer"))
    }
    
    func importCertificate() async {
        guard let doImport = await certificateImportAlert.open(), doImport else {
            return
        }
        guard let certificateURL = await certificateImportFileAlert.open() else {
            return
        }
        pendingCertificate = certificateURL
        guestPassword = ""
        askCertificatePassword = true
    }

    private func saveCertificate(_ url: URL, password: String) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let team = LCUtils.getCertTeamId(withKeyData: data, password: password),
              !team.isEmpty, team == LCSharedUtils.teamIdentifier() else {
            errorInfo = "lc.settings.invalidCertError".loc
            errorShow = true
            return
        }
        guard LCSharedUtils.saveGuestCertificate(data, password: password) else {
            certificateKeychainError()
            return
        }
        LCUtils.appGroupUserDefault.set(Date(), forKey: "LCCertificateUpdateDate")
        certificateDataFound = true
    }

    func removeCertificate() async {
        guard await certificateRemoveAlert.open() == true else { return }
        guard LCSharedUtils.removeGuestCertificate() else {
            certificateKeychainError()
            return
        }
        LCUtils.appGroupUserDefault.removeObject(forKey: "LCCertificateUpdateDate")
        certificateDataFound = false
    }

    private func certificateKeychainError() {
        errorInfo = BloomBoxL10n.pick("No se pudo modificar el llavero. Comprueba el grupo de apps y la firma externa.",
                                     "Could not update Keychain. Check the app group and external signature.",
                                     useEnglish: BloomBoxL10n.isEnglish)
        errorShow = true
    }

    func exportDyld() {
        let url = URL(fileURLWithPath: "/usr/lib/dyld")
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            let destinationURL = documentsURL.appendingPathComponent(url.lastPathComponent)
            try fileManager.copyItem(at: url, to: destinationURL)
            print("Successfully copied dyld to Documents.")
        } catch {
            print("Error copying dyld \(error)")
        }
    }
    
}


private struct BloomBoxSettingsBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollContentBackground(.hidden)
                .background(BloomBoxUpdateBackdrop().ignoresSafeArea())
                .toolbarBackground(.hidden, for: .navigationBar)
        } else {
            content.background(BloomBoxUpdateBackdrop().ignoresSafeArea())
        }
    }
}

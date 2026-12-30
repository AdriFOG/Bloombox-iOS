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
    case SideStore = 4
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
        case .SideStore: "SideStore"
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
    @StateObject private var certificateImportFromBuiltInSideStoreAlert = YesNoHelper()
    @StateObject private var certificateRemoveAlert = YesNoHelper()
    @StateObject private var certificateImportFileAlert = AlertHelper<URL>()
    @StateObject private var certificateImportPasswordAlert = InputHelper()
    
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
    
    @State private var isViewAppeared = false
    @State private var labTaps = 0
    @State private var lastLabTap = Date.distantPast
    @State private var showBloomBoxLab = false
    @State private var showExperimentalSettings = false
    @State private var bloomSignOpening = false
    
    let storeName = LCUtils.getStoreName()
    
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

    @AppStorage(BBSigner.key) private var selectedSigner = ""
    private var usesBari: Bool { selectedSigner == BBSigner.bari.rawValue }
    private var accountAvailable: Bool {
        (usesBari || UserDefaults.sideStoreExist()) && sharedModel.multiLCStatus != 2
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
                Text(accountAvailable
                     ? (BloomBoxL10n.pick("Cuenta Apple, firma y perfil", "Apple Account, signing and profile", useEnglish: BloomBoxL10n.isEnglish))
                     : (BloomBoxL10n.pick("Firma y seguridad", "Signing and security", useEnglish: BloomBoxL10n.isEnglish)))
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
                if accountAvailable {
                    NavigationLink {
                        BloomBoxAppleAccountView(accentHex: settingsProfile.accentHex,
                            isPreview: false, onBack: nil, onNext: nil, profile: settingsProfile)
                    } label: { profileRow }
                    .buttonStyle(.plain)
                } else {
                    Button { settingsCategory = .security } label: { profileRow }
                        .buttonStyle(.plain)
                }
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
        let releaseDate = updater.releases.first { $0.id == releaseTag }?.published_at
        let date = releaseDate ?? updater.installedDate
        let dateLabel = releaseDate != nil
            ? (BloomBoxL10n.pick("Lanzamiento", "Released", useEnglish: english))
            : (BloomBoxL10n.pick("Compilación", "Built", useEnglish: english))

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
                glassCard { BBSignerSettings() }
                NavigationLink(isActive: $showAccounts) {
                    Form {
                        NavigationLink { BloomBoxProfileManagementView() } label: {
                            Label(BloomBoxL10n.pick("Administrar perfiles", "Manage profiles", useEnglish: BloomBoxL10n.isEnglish), systemImage: "person.2")
                        }
                        if accountAvailable {
                            NavigationLink {
                                BloomBoxAppleAccountView(accentHex: settingsProfile.accentHex, isPreview: false,
                                    onBack: nil, onNext: nil, profile: settingsProfile)
                            } label: {
                                Label(BloomBoxL10n.pick("Cuenta Apple", "Apple account", useEnglish: BloomBoxL10n.isEnglish), systemImage: "person.crop.circle")
                            }
                        }
                    }.navigationTitle(BloomBoxL10n.pick("Cuentas", "Accounts", useEnglish: BloomBoxL10n.isEnglish))
                } label: {
                    Label(BloomBoxL10n.pick("Cuentas", "Accounts", useEnglish: BloomBoxL10n.isEnglish), systemImage: "person.2.fill")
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
                        categoryRow(.applications, "square.stack", "Apps instaladas, firma y renovación", "Installed apps, signing and renewal")
                        settingsDivider
                        NavigationLink {
                            LCStorageManagementView()
                        } label: {
                            settingsRow(
                                BloomBoxL10n.pick("Almacenamiento", "Storage", useEnglish: BloomBoxL10n.isEnglish),
                                icon: "externaldrive.fill",
                                subtitle: BloomBoxL10n.pick("BloomBox, SideStore y apps", "BloomBox, SideStore and apps", useEnglish: BloomBoxL10n.isEnglish)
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
                        categoryRow(.updates, "arrow.triangle.2.circlepath", "Stable, Beta y Nightly", "Stable, Beta and Nightly")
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
    private func bloomSignRoute(_ mode: BloomBoxAccountPolicy.Destination, _ es: String, _ en: String, _ icon: String) -> some View {
        Button {
            guard accountAvailable, !bloomSignOpening else { return }
            bloomSignOpening = true
            Task { @MainActor in
                defer { bloomSignOpening = false }
                do { try await BloomBoxAppleAccount.open(mode: mode.rawValue) }
                catch {
                    errorInfo = BloomBoxL10n.pick("No se pudo abrir el motor de firma.", "Could not open the signing engine.", useEnglish: BloomBoxL10n.isEnglish)
                    errorShow = true
                }
            }
        } label: {
            HStack {
                Label(BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish), systemImage: icon)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
            }
        }
        .disabled(bloomSignOpening)
        .accessibilityIdentifier("bloombox.bloomsign.route." + mode.rawValue)
    }

    private var installedBloomBoxApps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BloomBoxL10n.pick("En BloomBox", "In BloomBox", useEnglish: BloomBoxL10n.isEnglish)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            BloomSignGlassCard(accentHex: settingsProfile.accentHex) {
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
                if usesBari && accountAvailable {
                    Section("BariStore") {
                        BBPanelLink("Cuenta Apple", "person.crop.circle", "account")
                        BBPanelLink("Certificados de Apple", "key", "certs")
                        BBPanelLink("Certificados y perfiles propios", "doc.badge.gearshape", "enterprises")
                    }
                } else if accountAvailable {
                    Section("BloomSign") {
                        NavigationLink {
                            BloomBoxAppleAccountView(accentHex: settingsProfile.accentHex, isPreview: false, onBack: nil, onNext: nil, profile: settingsProfile)
                        } label: {
                            Label(BloomBoxL10n.pick("Cuenta Apple y estado de firma", "Apple account and signing status", useEnglish: BloomBoxL10n.isEnglish), systemImage: "person.crop.circle")
                        }
                        NavigationLink {
                            BloomSignManagementView(certificates: true)
                        } label: {
                            Label(BloomBoxL10n.pick("Certificados locales", "Local certificates", useEnglish: BloomBoxL10n.isEnglish), systemImage: "key")
                        }
                    }
                }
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
                        if UserDefaults.sideStoreExist() || store == .AltStore || store == .SideStore {
                            Button {
                                Task{ await importCertificateFromSideStore() }
                            } label: {
                                let name = UserDefaults.sideStoreExist() ? "SideStore" : storeName
                                Text(BloomBoxL10n.isEnglish
                                     ? (certificateDataFound ? "Refresh certificate from " : "Import certificate from ") + name
                                     : (certificateDataFound ? "Actualizar certificado de " : "Importar certificado de ") + name)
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
                if usesBari && accountAvailable {
                    Section("BariStore") {
                        BBPanelLink("Emparejamiento", "network", "pairing")
                        BBPanelLink("VPN local", "link", "loopback")
                        BBPanelLink("Anisette", "server.rack", "anisette")
                    }
                } else if accountAvailable {
                    Section(BloomBoxL10n.pick("Conexión de firma", "Signing connection", useEnglish: BloomBoxL10n.isEnglish)) {
                        NavigationLink {
                            BloomSignNativePreferencesView(keys: [.localVPN], heading: BloomBoxL10n.pick("Conexión de firma", "Signing connection", useEnglish: BloomBoxL10n.isEnglish), showPairing: true)
                        } label: {
                            Label(BloomBoxL10n.pick("Conexión y emparejamiento", "Connection and pairing", useEnglish: BloomBoxL10n.isEnglish), systemImage: "network")
                        }
                        NavigationLink {
                            BloomSignManagementView(certificates: false)
                        } label: {
                            Label(BloomBoxL10n.pick("Servidores Anisette", "Anisette servers", useEnglish: BloomBoxL10n.isEnglish), systemImage: "network")
                        }
                    }
                }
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
    // Only injected into the existing BloomBox Lab sheet; never part of normal settings.
    private var bloomSignLabSettings: some View {
        Form {
            Section(BloomBoxL10n.pick("Aplicaciones y preferencias", "Applications and preferences", useEnglish: BloomBoxL10n.isEnglish)) {
                NavigationLink {
                    BloomSignNativeAppsView(showAdvancedActions: true)
                } label: {
                    Label(BloomBoxL10n.pick("Apps, respaldos y restauración", "Apps, backups and restore", useEnglish: BloomBoxL10n.isEnglish), systemImage: "externaldrive")
                }
                NavigationLink {
                    BloomSignSourcesView()
                } label: {
                    Label(BloomBoxL10n.pick("Repositorios", "Sources", useEnglish: BloomBoxL10n.isEnglish), systemImage: "square.grid.2x2")
                }
                NavigationLink {
                    BloomSignNativePreferencesView(keys: [.autoLaunch, .customizeAppID, .customizeProfile, .customizeName, .customizeIcon, .reviewEntitlements], heading: BloomBoxL10n.pick("Instalación", "Installation", useEnglish: BloomBoxL10n.isEnglish))
                } label: {
                    Label(BloomBoxL10n.pick("Preferencias de instalación", "Installation preferences", useEnglish: BloomBoxL10n.isEnglish), systemImage: "slider.horizontal.3")
                }
                NavigationLink {
                    BloomSignNativePreferencesView(keys: [.backgroundRefresh, .cellularRefresh, .keepScreenAwake], heading: BloomBoxL10n.pick("Preferencias de renovación", "Refresh preferences", useEnglish: BloomBoxL10n.isEnglish))
                } label: {
                    Label(BloomBoxL10n.pick("Preferencias de renovación", "Refresh preferences", useEnglish: BloomBoxL10n.isEnglish), systemImage: "slider.horizontal.3")
                }
            }
            Section(BloomBoxL10n.pick("Firma y cuenta", "Signing and account", useEnglish: BloomBoxL10n.isEnglish)) {
                NavigationLink {
                    BloomSignSigningAssetsView()
                } label: {
                    Label(BloomBoxL10n.pick("Administrar certificados y perfiles", "Manage signing assets", useEnglish: BloomBoxL10n.isEnglish), systemImage: "doc.badge.gearshape")
                }
                NavigationLink {
                    BloomSignDeveloperInventoryView()
                } label: {
                    Label(BloomBoxL10n.pick("Certificados, perfiles y dispositivos", "Certificates, profiles and devices", useEnglish: BloomBoxL10n.isEnglish), systemImage: "checkmark.seal")
                }
                Text(BloomBoxL10n.isEnglish ? "Read-only account inventory; changes and backups still require recovery." : "Consulta de cuenta en modo lectura; cambios y respaldos aún requieren recuperación.")
                    .font(.caption).foregroundStyle(.secondary)
                NavigationLink {
                    BloomSignNativePreferencesView(keys: [.localAnisette, .disableAnisetteRotation], heading: "Anisette")
                } label: {
                    Label("Anisette", systemImage: "server.rack")
                }
            }
            Section("BloomSign") {
                NavigationLink {
                    Form {
                        Section {
                            Text(BloomBoxL10n.isEnglish ? "Temporary access to the original embedded engine for operations not yet implemented in BloomBox. These actions will open its interface." : "Acceso temporal al motor integrado para operaciones aún no implementadas en BloomBox. Estas acciones abrirán su interfaz.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Section(BloomBoxL10n.pick("Recuperación", "Recovery", useEnglish: BloomBoxL10n.isEnglish)) {
                            bloomSignRoute(.manage, "Cuenta y ajustes originales", "Original account and settings", "gearshape")
                            bloomSignRoute(.sources, "Repositorios", "Sources", "square.grid.2x2")
                            bloomSignRoute(.certificates, "Certificados", "Certificates", "checkmark.seal")
                            bloomSignRoute(.profiles, "Perfiles", "Profiles", "doc")
                            bloomSignRoute(.devices, "Dispositivos y App IDs", "Devices and App IDs", "iphone")
                            bloomSignRoute(.pairing, "Importar pairing", "Import pairing", "link")
                            bloomSignRoute(.anisette, "Servidores Anisette", "Anisette servers", "server.rack")
                            bloomSignRoute(.connection, "Conexión avanzada", "Advanced connection", "network")
                            bloomSignRoute(.discovery, "Descubrimiento de red", "Network discovery", "wifi")
                            bloomSignRoute(.jit, "Servidor JIT del motor", "Signer JIT server", "bolt")
                            bloomSignRoute(.backups, "Respaldos", "Backups", "externaldrive")
                            bloomSignRoute(.customizations, "Personalización de firma", "Signing customizations", "slider.horizontal.3")
                            bloomSignRoute(.diagnostics, "Diagnóstico original", "Original diagnostics", "stethoscope")
                        }
                    }.navigationTitle(BloomBoxL10n.pick("Recuperación del motor", "Engine recovery", useEnglish: BloomBoxL10n.isEnglish))
                } label: {
                    Label(BloomBoxL10n.pick("Recuperación del motor", "Engine recovery", useEnglish: BloomBoxL10n.isEnglish), systemImage: "wrench.and.screwdriver")
                }
            }
        }
        .navigationTitle("BloomSign")
        .navigationBarTitleDisplayMode(.inline)
        .alert("lc.common.error".loc, isPresented: $errorShow) { } message: { Text(errorInfo) }
    }

    @ViewBuilder private var diagnosticSettings: some View {
                if usesBari && accountAvailable {
                    Section("BariStore") {
                        BBPanelLink("Diagnóstico de BariStore", "stethoscope", "help")
                    }
                } else if accountAvailable {
                    Section("BloomSign") {
                        Label(BloomSignSourceAdapter.available ? (BloomBoxL10n.pick("Motor de firma disponible", "Signing engine available", useEnglish: BloomBoxL10n.isEnglish)) : (BloomBoxL10n.pick("Motor de firma no disponible", "Signing engine unavailable", useEnglish: BloomBoxL10n.isEnglish)), systemImage: "shield.lefthalf.filled")
                        Text(BloomBoxL10n.isEnglish ? "Local engine status only. Account and device connection must be checked separately." : "Estado local del motor. La cuenta y la conexión del dispositivo se comprueban por separado.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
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
                            export()
                        } label: {
                            Text("Export Cert")
                        }
                        Button {
                            exportDyld()
                        } label: {
                            Text("Export Dyld")
                        }
                        Button {
                            Task { await nukeSideStore() }
                        } label: {
                            Text("Nuke SideStore")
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
        case .applications:
            if usesBari {
                return AnyView(ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        BBSigningAccess()
                        NavigationLink("Gestionar apps y firmas") { BBBariTools() }
                        installedBloomBoxApps
                    }.padding()
                })
            }
            return AnyView(BloomSignNativeAppsView(dashboard: true, guestContent: AnyView(installedBloomBoxApps), accentHex: settingsProfile.accentHex))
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
            .alert("lc.settings.importCertFromBuiltinSideStore".loc, isPresented: $certificateImportFromBuiltInSideStoreAlert.show) {
                Button {
                    certificateImportFromBuiltInSideStoreAlert.close(result: true)
                } label: {
                    Text("lc.common.ok".loc)
                }
                Button("lc.common.cancel".loc, role: .cancel) {
                    certificateImportFromBuiltInSideStoreAlert.close(result: false)
                }
            } message: {
                Text("lc.settings.importCertFromBuiltinSideStoreDesc".loc)
            }
    }

    private var pageWithImporters: some View {
        pageWithCertificateAlerts
            .betterFileImporter(isPresented: $certificateImportFileAlert.show, types: [.p12], multiple: false, callback: { fileUrls in
                certificateImportFileAlert.close(result: fileUrls.first)
            }, onDismiss: {
                certificateImportFileAlert.close(result: nil)
            })
            .textFieldAlert(
                isPresented: $certificateImportPasswordAlert.show,
                title: "lc.settings.importCertificateInputPassword".loc,
                text: $certificateImportPasswordAlert.initVal,
                placeholder: "",
                action: { newText in
                    certificateImportPasswordAlert.close(result: newText)
                },
                actionCancel: {_ in
                    certificateImportPasswordAlert.close(result: nil)
                    certificateImportPasswordAlert.show = false
                }
            )
    }

    var body: some View {
        NavigationView {
            pageWithImporters
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(isPresented: $showBloomBoxLab) {
            BloomBoxLabView(signingTools: accountAvailable ? (usesBari ? AnyView(BBBariTools()) : AnyView(bloomSignLabSettings)) : nil)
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
                case .sidestore:
                    if UserDefaults.sideStoreExist() { LCUtils.openSideStore() }
                case .jit, .settings:
                    settingsCategory = .advanced
                }
            }
            .environmentObject(sharedModel)
            .modifier(BloomBoxModulesSheetBackground())
        }
        .onAppear() {
            certificateDataFound = LCUtils.bloomBoxJITLessCertificatePresent
            if !isViewAppeared {
                guard sharedModel.selectedTab == .settings, let link = sharedModel.deepLink else { return }
                sharedModel.deepLink = nil
                handleURL(url: link)
                isViewAppeared = true
            }
        }
        .onChange(of: sharedModel.deepLink) { link in
            guard sharedModel.selectedTab == .settings, let link else { return }
            sharedModel.deepLink = nil
            handleURL(url: link)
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

    func export() {
        let fileManager = FileManager.default
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        
        // 1. Copy embedded.mobileprovision from the main bundle to Documents
        if let embeddedURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") {
            let destinationURL = documentsURL.appendingPathComponent("embedded.mobileprovision")
            do {
                try fileManager.copyItem(at: embeddedURL, to: destinationURL)
                print("Successfully copied embedded.mobileprovision to Documents.")
            } catch {
                print("Error copying embedded.mobileprovision: \(error)")
            }
        } else {
            print("embedded.mobileprovision not found in the main bundle.")
        }
        
        // 2. Read "certData" from UserDefaults and save to cert.p12 in Documents
        if let certData = LCUtils.certificateData() {
            let certFileURL = documentsURL.appendingPathComponent("cert.p12")
            do {
                try certData.write(to: certFileURL)
                print("Successfully wrote certData to cert.p12 in Documents.")
            } catch {
                print("Error writing certData to cert.p12: \(error)")
            }
        } else {
            print("certData not found in UserDefaults.")
        }
        
        // Keep the certificate password out of Documents and shared exports.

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
        guard let certificatePassword = await certificateImportPasswordAlert.open() else {
            return
        }
        let certificateData : Data
        do {
            certificateData = try Data(contentsOf: certificateURL)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
            return
        }
        
        guard let _ = LCUtils.getCertTeamId(withKeyData: certificateData, password: certificatePassword) else {
            errorInfo = "lc.settings.invalidCertError".loc
            errorShow = true
            return
        }

        LCUtils.appGroupUserDefault.set(certificateData, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(certificatePassword, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(NSDate.now, forKey: "LCCertificateUpdateDate")
        certificateDataFound = true

        UserDefaults.standard.set(LCSharedUtils.appGroupID(), forKey: "LCAppGroupID")
    }
    
    func importCertificateFromSideStore() async {
        if UserDefaults.sideStoreExist() {
            guard let confirmed = await certificateImportFromBuiltInSideStoreAlert.open(), confirmed else { return }
            let imported = await MainActor.run {
                LCUtils.bloomBoxImportBundledJITLessCertificate(replaceExisting: true)
            }
            certificateDataFound = LCUtils.bloomBoxJITLessCertificatePresent
            if !imported {
                errorInfo = BloomBoxL10n.isEnglish
                    ? "No usable certificate for this signing team was found in bundled SideStore. Sign in and finish signing setup, or import the P12 used to sign BloomBox. Your existing certificate has not been replaced."
                    : "No se encontró un certificado utilizable de este equipo de firma en SideStore integrado. Inicia sesión y termina la configuración de firma, o importa el P12 con el que firmaste BloomBox. No se reemplazó tu certificado existente."
                errorShow = true
            }
            return
        }

        let storeScheme : String
        if store == .AltStore {
            storeScheme = "altstore-classic"
        } else {
            storeScheme = "sidestore"
        }
        
        guard let url = URL(string: "\(storeScheme.lowercased())://certificate?callback_template=livecontainer%3A%2F%2Fcertificate%3Fcert%3D%24%28BASE64_CERT%29%26password%3D%24%28PASSWORD%29") else {
            errorInfo = "Failed to initialize certificate import URL."
            errorShow = true
            return
        }
        await UIApplication.shared.open(url)
    }
    func onSideStoreCertificateCallback(certificateData: Data, password: String) {
        LCUtils.appGroupUserDefault.set(certificateData, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(password, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(NSDate.now, forKey: "LCCertificateUpdateDate")
        certificateDataFound = true
    }
    
    func removeCertificate() async {
        guard let doRemove = await certificateRemoveAlert.open(), doRemove else {
            return
        }

        LCUtils.appGroupUserDefault.set(nil, forKey: "LCCertificateData")
        LCUtils.appGroupUserDefault.set(nil, forKey: "LCCertificatePassword")
        LCUtils.appGroupUserDefault.set(nil, forKey: "LCCertificateUpdateDate")
        certificateDataFound = false

        UserDefaults.standard.set(nil, forKey: "LCAppGroupID")
    }
    
    func nukeSideStore() async {
        guard let doRemove = await certificateRemoveAlert.open(), doRemove else {
            return
        }
        do {
            let fm = FileManager.default
            let sidestoreAppGroupURL = LCPath.lcGroupDocPath.deletingLastPathComponent()
            try fm.removeItem(at: sidestoreAppGroupURL.appendingPathComponent("Database"))
            try fm.removeItem(at: sidestoreAppGroupURL.appendingPathComponent("Apps"))
        } catch {
            print("wtf \(error)")
        }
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
    
    func handleURL(url: URL) {
        if url.host == "certificate" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                let queryItems = components.queryItems?.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value } ?? [:]
                guard let encodedCert = queryItems["cert"]?.removingPercentEncoding,
                      let password = queryItems["password"],
                      let certData = Data(base64Encoded: encodedCert)
                else { return }
                
                onSideStoreCertificateCallback(certificateData: certData, password: password)
                
            }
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

import SwiftUI
import Foundation
import Combine
import Network
import Darwin

private struct BloomControlSelectedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var bloomControlSelected: Bool {
        get { self[BloomControlSelectedKey.self] }
        set { self[BloomControlSelectedKey.self] = newValue }
    }
}

/// UI only. Each card opens the same controller used by the classic list.
@MainActor
struct BloomControlDashboard: View {
    let english: Bool
    let ramConfirmed: Bool
    let bottomInset: CGFloat
    let detail: (BloomBoxModulesPanel.Module) -> AnyView
    let openSettings: () -> Void
    let restoreClassic: () -> Void

    @EnvironmentObject private var shared: SharedModel
    @Environment(\.bloomControlSelected) private var selected
    @Environment(\.minimalInstallVisible) private var installing
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @StateObject private var storage = LCStorageManagementModel()
    @State private var visible = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var path: Connection = .checking
    @State private var jitActive = false
    @AppStorage("BloomBoxJITMainEnabled", store: LiveContainerPreferencesAdapter.defaults)
    private var mainJITEnabled = true
    @AppStorage("LCJITEnablerType", store: LiveContainerPreferencesAdapter.defaults)
    private var jitProvider = JITEnablerType.SideJITServer.rawValue
    @State private var protection = Protection.none
    @State private var lastStorageKey: [String] = []
    @State private var storageScan: Task<Void, Never>?
    private var flow = BloomFlowSettingsState()

    init(english: Bool, ramConfirmed: Bool, bottomInset: CGFloat,
         detail: @escaping (BloomBoxModulesPanel.Module) -> AnyView,
         openSettings: @escaping () -> Void,
         restoreClassic: @escaping () -> Void) {
        self.english = english
        self.ramConfirmed = ramConfirmed
        self.bottomInset = bottomInset
        self.detail = detail
        self.openSettings = openSettings
        self.restoreClassic = restoreClassic
    }

    private var foreground: Bool { visible && selected && !installing && scene == .active }
    private var motion: Bool { foreground && !reduceMotion && !lowPower }
    private var ink: Color { scheme == .dark ? .white : Color(red: 0.10, green: 0.08, blue: 0.17) }
    private var secondary: Color { ink.opacity(scheme == .dark ? 0.76 : 0.72) }
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: english) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                header
                pair {
                    tile(.ram, art: .ram, active: ramConfirmed, artworkActive: true, title: "RAM+",
                         subtitle: tr("Memoria ampliada", "Expanded memory"),
                         status: ramConfirmed ? tr("Confirmada", "Confirmed") : tr("Sin confirmar", "Unconfirmed"))
                } right: {
                    tile(.jit, art: .jit, active: mainJITEnabled, title: "JIT",
                         subtitle: tr("Preparación y proveedores", "Setup and providers"),
                         status: jitStatus)
                }
                storageTile
                pair {
                    tile(.connectivity, art: .wifi, active: path.connected,
                         title: tr("Conectividad", "Connectivity"),
                         subtitle: tr("Internet por app", "Per-app internet"),
                         status: connectionText)
                } right: {
                    tile(.privacy, art: .privacy, active: protection.enabled > 0,
                         title: tr("Privacidad", "Privacy"), subtitle: "ContainerGuard",
                         status: protectionText)
                }
                specialTile
                NavigationLink(destination: detail(.bloomMetal)) {
                    HStack(spacing: 12) {
                        Image(systemName: "viewfinder").font(.title).frame(width: 62, height: 60)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("BloomMetal").font(.headline)
                            Text(tr("Filtros y laboratorio MetalFX", "Filters and MetalFX lab"))
                                .font(.footnote).foregroundStyle(secondary)
                        }
                        Spacer(minLength: 2)
                        arrow
                    }
                    .modifier(BloomControlGlass(accent: .mint, lit: false))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bloombox.modules.bloomMetal")
                settingsTile
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            // Leave room for the Dock in the scrolling content, not at the
            // edge of the viewport where it would cut off the background.
            .padding(.bottom, bottomInset)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background {
            let prefs = flow.value
            BloomFlowView(theme: prefs.homeTheme, intensity: prefs.intensity,
                          speed: prefs.speed, visible: foreground)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .foregroundStyle(ink)
        .onAppear { lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled; visible = true }
        .onDisappear { visible = false }
        .task(id: foreground) {
            guard foreground else { return }
            readServiceIndicators()
            await observeNetwork()
        }
        .task(id: StorageRefreshKey(visible: foreground, installed: inventoryKey)) {
            guard foreground, storageScan == nil else { return }
            // An existing measurement can finish while opening its details.
            // The dashboard and details share the result, not a second scan.
            storageScan = Task { @MainActor in
                await refreshStorageIfNeeded()
                storageScan = nil
            }
        }
        .onChange(of: inventoryKey) { _ in if foreground { readProtection() } }
        .onReceive(BloomBoxJITLogStore.shared.$phase.removeDuplicates()) { _ in
            guard foreground else { return }
            readHostJIT()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityIdentifier("bloombox.modules.bloomcontrol")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 12) {
                BloomBoxModulesIcon(size: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("BloomControl").font(.system(.largeTitle, design: .rounded).bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(tr("Centro de control de BloomBox", "BloomBox control center"))
                        .font(.subheadline).foregroundStyle(secondary)
                }
                Spacer(minLength: 0)
                Menu {
                    Button(tr("Usar diseño anterior", "Use classic layout"), action: restoreClassic)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .foregroundStyle(ink)
                .accessibilityLabel(tr("Opciones de Módulos", "Module options"))
            }
            Label(tr("7 herramientas", "7 tools"), systemImage: "square.grid.2x2")
                .font(.caption.weight(.semibold)).foregroundStyle(secondary)
        }
    }

    @ViewBuilder private func pair<L: View, R: View>(@ViewBuilder left: () -> L,
                                                    @ViewBuilder right: () -> R) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 10) { left(); right() }
        } else {
            HStack(alignment: .top, spacing: 10) { left(); right() }
        }
    }

    private func tile(_ module: BloomBoxModulesPanel.Module, art: BloomControlArt, active: Bool,
                      artworkActive: Bool? = nil, title: String, subtitle: String, status: String) -> some View {
        let accent = active ? color(for: art) : secondary
        return NavigationLink(destination: detail(module)) {
            VStack(alignment: .leading, spacing: 5) {
                BloomControlArtwork(kind: art, tint: accent, active: artworkActive ?? active, motion: motion)
                    .frame(height: (art == .ram || art == .jit) ? 77 : 52)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(title).font(.headline.weight(.semibold))
                    Spacer(minLength: 1)
                    arrow
                }
                Text(subtitle).font(.caption).foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(status).font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: (art == .ram || art == .jit) ? 144 : 115,
                   alignment: .topLeading)
            .modifier(BloomControlGlass(accent: accent, lit: active))
        }
        .buttonStyle(MinimalElasticPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(art == .ram
            ? tr("La gráfica es decorativa. Abre RAM+.", "The chart is decorative. Opens RAM+.")
            : tr("Abre los ajustes de esta herramienta.", "Opens this tool’s settings."))
        .accessibilityIdentifier("bloombox.modules.\(module.rawValue)")
    }

    private var storageTile: some View {
        NavigationLink(destination: LCStorageManagementView(model: storage)) {
            VStack(alignment: .leading, spacing: 10) {
                wideTitle("BloomStorage", subtitle: tr("Espacio utilizado", "Storage used"),
                          symbol: "externaldrive.fill", accent: .teal)
                if let snapshot = storage.breakdown {
                    LCBloomControlStorageSummary(breakdown: snapshot, motion: motion)
                } else if storage.errorInfo != nil {
                    Text(tr("No se pudo medir. Abre BloomStorage para actualizar.",
                            "Couldn’t measure storage. Open BloomStorage to refresh."))
                        .font(.caption).foregroundStyle(secondary)
                } else {
                    Text(tr("Preparando medición…", "Preparing measurement…"))
                        .font(.caption).foregroundStyle(secondary)
                }
            }
            .modifier(BloomControlGlass(accent: .teal, lit: true))
        }
        .buttonStyle(MinimalElasticPress())
        .accessibilityIdentifier("bloombox.modules.storage")
    }

    private var specialTile: some View {
        NavigationLink(destination: detail(.specialApps)) {
            HStack(spacing: 12) {
                BloomControlArtwork(kind: .special, tint: color(for: .special), active: true, motion: motion)
                    .frame(width: 62, height: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Apps especiales", "Special apps")).font(.headline)
                    Text(BBSigner.current == .bari ? "BariStore, Husk, RetroArch" : "SideStore, Husk, RetroArch").font(.footnote).foregroundStyle(secondary)
                }
                Spacer(minLength: 2)
                arrow
            }
            .modifier(BloomControlGlass(accent: color(for: .special), lit: true))
        }
        .buttonStyle(MinimalElasticPress())
        .accessibilityIdentifier("bloombox.modules.specialApps")
    }

    private var settingsTile: some View {
        Button(action: openSettings) {
            wideTitle(tr("Ajustes de LiveContainer", "LiveContainer Settings"),
                      subtitle: tr("Apps y contenedores", "Apps and containers"),
                      symbol: "gearshape.fill", accent: secondary)
                .modifier(BloomControlGlass(accent: secondary, lit: false))
        }
        .buttonStyle(MinimalElasticPress())
        .accessibilityIdentifier("bloombox.modules.livecontainer.settings")
    }

    private func wideTitle(_ title: String, subtitle: String, symbol: String, accent: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title3.weight(.medium))
                .foregroundStyle(accent)
                .frame(width: 43, height: 43)
                .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).font(.footnote).foregroundStyle(secondary)
            }
            Spacer(minLength: 2)
            arrow
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
            .foregroundStyle(secondary).accessibilityHidden(true)
    }

    private func color(for kind: BloomControlArt) -> Color {
        let dark = scheme == .dark
        switch kind {
        case .ram: return dark ? Color(red: 0.85, green: 0.67, blue: 1) : Color(red: 0.39, green: 0.17, blue: 0.65)
        case .jit: return dark ? Color(red: 1, green: 0.79, blue: 0.48) : Color(red: 0.53, green: 0.29, blue: 0.05)
        case .wifi: return dark ? Color(red: 0.48, green: 0.93, blue: 0.75) : Color(red: 0.04, green: 0.39, blue: 0.28)
        case .privacy: return dark ? Color(red: 1, green: 0.64, blue: 0.82) : Color(red: 0.62, green: 0.15, blue: 0.39)
        case .special: return dark ? Color(red: 0.52, green: 0.76, blue: 1) : Color(red: 0.16, green: 0.37, blue: 0.65)
        }
    }

    private enum Connection: Equatable, Sendable {
        case checking, offline, wifi, cellular, other
        var connected: Bool { self == .wifi || self == .cellular || self == .other }
    }

    private var connectionText: String {
        switch path {
        case .checking: return tr("Comprobando red", "Checking network")
        case .offline: return tr("Sin conexión", "Offline")
        case .wifi: return tr("Conexión por Wi-Fi", "Wi-Fi connection")
        case .cellular: return tr("Datos móviles", "Cellular data")
        case .other: return tr("Red disponible", "Network available")
        }
    }

    private struct Protection {
        let enabled: Int
        let total: Int
        static let none = Self(enabled: 0, total: 0)
    }
    private var protectionText: String {
        if protection.total == 0 { return tr("Sin contenedores", "No containers") }
        if protection.enabled == 0 { return tr("Desactivado", "Off") }
        return tr("Activo en \(protection.enabled) de \(protection.total)",
                  "On in \(protection.enabled) of \(protection.total)")
    }

    private var inventoryKey: [String] {
        // Include only visible app/container identities, not names or file paths.
        LiveContainerHomeAdapter.dashboardInventoryKey(shared)
    }
    private struct StorageRefreshKey: Equatable { let visible: Bool; let installed: [String] }

    private func readServiceIndicators() {
        readHostJIT()
        readProtection()
    }
    private var jitStatus: String {
        guard mainJITEnabled else {
            return tr("Desactivado para próximos lanzamientos", "Off for future launches")
        }
        if jitActive { return tr("Activo en BloomBox", "Active in BloomBox") }
        if jitProvider == JITEnablerType.BuiltIn.rawValue {
            return tr("Permitido al abrir apps", "Allowed on app launch")
        }
        return tr("No confirmado en BloomBox", "Not confirmed in BloomBox")
    }

    private func readHostJIT() {
        // Read only the current host's runtime flag. Pairing, provider settings
        // and historical logs are not evidence that JIT is currently active.
        // With TXM, the debugger flag alone does not prove executable
        // memory is ready. This dashboard does not infer a guest's state.
        guard !LiveContainerHomeAdapter.hostNeedsTXMScript else { jitActive = false; return }
        var flags: UInt32 = 0
        let result = csops(getpid(), 0, &flags, MemoryLayout<UInt32>.size)
        jitActive = result == 0 && (flags & UInt32(CS_DEBUGGED)) != 0
    }
    private func readProtection() {
        let counts = LiveContainerHomeAdapter.dashboardProtection(shared)
        protection = Protection(enabled: counts.enabled, total: counts.total)
    }
    private func observeNetwork() async {
        path = .checking
        let monitor = NWPathMonitor()
        let updates = AsyncStream<Connection>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            monitor.pathUpdateHandler = { path in
                let value: Connection
                if path.status != .satisfied { value = .offline }
                else if path.usesInterfaceType(.wifi) { value = .wifi }
                else if path.usesInterfaceType(.cellular) { value = .cellular }
                else { value = .other }
                continuation.yield(value)
            }
            continuation.onTermination = { @Sendable _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "com.bloombox.bloomcontrol.network"))
        }
        defer { monitor.cancel() }
        for await value in updates {
            guard !Task.isCancelled else { break }
            path = value
        }
    }
    private func refreshStorageIfNeeded() async {
        let key = inventoryKey
        guard !storage.isCalculating else { return }
        if key == lastStorageKey, let snapshot = storage.breakdown,
           Date().timeIntervalSince(snapshot.scannedAt) < 120 { return }
        await storage.refresh(apps: shared.apps, hiddenApps: shared.hiddenApps)
        if storage.breakdown != nil { lastStorageKey = key }
    }
}

private struct BloomControlGlass: ViewModifier {
    let accent: Color
    let lit: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let material = LinearGradient(colors: [accent.opacity(lit ? (dark ? 0.24 : 0.16) : 0.06),
                                               accent.opacity(lit ? 0.06 : 0.02)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(.thinMaterial)
                    .overlay { shape.fill(material) }
                    .background(dark ? Color.black.opacity(0.36) : Color.white.opacity(0.50), in: shape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay { shape.strokeBorder(accent.opacity(lit ? 0.23 : 0.11)).allowsHitTesting(false).accessibilityHidden(true) }
            .contentShape(shape)
    }
}

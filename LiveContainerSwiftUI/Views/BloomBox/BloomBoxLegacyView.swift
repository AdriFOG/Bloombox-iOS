// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import UserNotifications

/// Presentation only: the host retains ownership of guest launches, installation,
/// profile selection and catalog access. Never simulate a download or a notification.
@MainActor
struct BloomBoxLegacyView: View {
    let profileID: String
    let keys: [String]
    let names: [String: String]
    let installedKeys: [String]
    let icon: (String, CGFloat) -> AnyView
    let launch: (String) -> Void
    let manage: (String) -> Void
    let openShortcut: (BloomBoxNewsShortcut) -> Void
    let openInstall: () -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void
    let openGameBox: () -> Void
    let installInProgress: Bool
    let installProgress: Double
    let installCompleted: Bool
    @ObservedObject private var updater = BloomBoxUpdater.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults) private var language = "system"
    @State private var tab: Page = .home
    @State private var query = ""
    @State private var delivered: [UNNotification] = []
    @State private var readIDs: Set<String> = []
    @State private var allApps = false
    @State private var unreadOnly = false
    @State private var pins: [String] = []
    @State private var activity: [Activity] = []
    @State private var downloadTab: DownloadTab = .activity
    @State private var storeQuery = ""
    @State private var showProfiles = false
    @FocusState private var searching: Bool
    private enum DownloadTab: String, CaseIterable { case activity, updates, installed }
    private struct Activity: Codable, Identifiable {
        let id: String
        let date: Date
        let kind: String
        let detail: String
    }
    private var pinsKey: String { "BloomBoxLegacyPinsV1." + profileID }
    private var activityKey: String { "BloomBoxLegacyActivityV1." + profileID }
    private var pinnedKeys: [String] { pins.filter { installedKeys.contains($0) } }
    private var currentApps: [String] {
        pinnedKeys + installedKeys.filter { !pinnedKeys.contains($0) }
    }
    private var liveActivityCount: Int { (installInProgress ? 1 : 0) + (updater.downloadingTag == nil ? 0 : 1) }
    private func noteID(_ note: UNNotification) -> String {
        "local:" + note.request.identifier + ":" + String(note.date.timeIntervalSince1970)
    }
    private var uniqueDelivered: [UNNotification] {
        delivered.filter { note in
            guard let release = updater.announcedRelease else { return true }
            return !(note.request.identifier.hasPrefix("BloomBoxUpdateAvailable.") &&
                note.request.content.body.hasPrefix(release.id + " · "))
        }
    }
    private func record(_ kind: String, detail: String = "") {
        activity.insert(Activity(id: "event:" + UUID().uuidString, date: Date(), kind: kind, detail: detail), at: 0)
        activity = Array(activity.prefix(50))
        if let data = try? JSONEncoder().encode(activity) { UserDefaults.standard.set(data, forKey: activityKey) }
    }
    private func togglePin(_ key: String) {
        guard installedKeys.contains(key) else { return }
        pins = Array(pinnedKeys.prefix(8))
        if pins.contains(key) { pins.removeAll { $0 == key } }
        else if pins.count < 8 { pins.append(key) }
        UserDefaults.standard.set(pins, forKey: pinsKey)
        UISelectionFeedbackGenerator().selectionChanged()
    }
    private let violet = Color(red: 0.72, green: 0.48, blue: 0.98)
    private let pink = Color(red: 0.96, green: 0.53, blue: 0.84)
    private enum Page: String { case home, store, alerts, downloads }
    private var english: Bool {
        (language == "system" ? Locale.preferredLanguages.first ?? "en" : language).lowercased().hasPrefix("en")
    }
    private func tr(_ es: String, _ en: String) -> String { english ? en : es }
    private var gradient: LinearGradient { LinearGradient(colors: [violet, pink], startPoint: .topLeading, endPoint: .bottomTrailing) }
    private var updateID: String? { updater.announcedRelease.map { "update:" + $0.id } }
    private var noticeIDs: Set<String> {
        var ids = Set(uniqueDelivered.map { noteID($0) })
        ids.formUnion(activity.map(\.id))
        if let updateID { ids.insert(updateID) }
        return ids
    }
    private var unreadCount: Int { noticeIDs.subtracting(readIDs).count }
    private var readKey: String { "BloomBoxLegacyReadV1." + profileID }
    private var matches: [String] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean.isEmpty ? currentApps : keys).filter { clean.isEmpty || (names[$0] ?? $0).localizedCaseInsensitiveContains(clean) }
    }
    private func select(_ page: Page) {
        if tab != page { UISelectionFeedbackGenerator().selectionChanged(); searching = false }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { tab = page }
        if page == .alerts { refreshAlerts() }
    }
    var body: some View {
        ZStack {
            Color(red: 0.055, green: 0.045, blue: 0.085).ignoresSafeArea()
            RadialGradient(colors: [violet.opacity(0.30), .clear], center: .topTrailing, startRadius: 8, endRadius: 340)
                .ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        switch tab {
                        case .home: home
                        case .store: store
                        case .alerts: alerts
                        case .downloads: downloads
                        }
                    }
                    .frame(maxWidth: 740)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
                .id(tab)
                .legacyKeyboardDismissal()
                bottomBar
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onAppear {
            readIDs = Set(UserDefaults.standard.stringArray(forKey: readKey) ?? [])
            pins = Array((UserDefaults.standard.stringArray(forKey: pinsKey) ?? []).prefix(8))
            if let data = UserDefaults.standard.data(forKey: activityKey), let saved = try? JSONDecoder().decode([Activity].self, from: data) { activity = Array(saved.prefix(50)) }
            refreshAlerts()
        }
        .onChange(of: scenePhase) { phase in if phase == .active { refreshAlerts() } }
        .onChange(of: installCompleted) { complete in
            if complete { record("installed") }
        }
        .sheet(isPresented: $showProfiles) {
            NavigationView {
                BloomBoxProfileManagementView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Listo", "Done")) { showProfiles = false }
                        }
                    }
            }.navigationViewStyle(.stack).preferredColorScheme(.dark)
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.focus)) { note in
            guard let intent = note.object as? String else { return }
            select(.home)
            allApps = intent == "library" || intent == "context"
            query = ""
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxTourEvents.explore)) { note in
            switch note.object as? String {
            case "library": select(.home); allApps = true
            case "news": select(.home); allApps = false; query = ""
            case "appstore", "apkstore", "themes": select(.store)
            default: break
            }
        }
        .accessibilityIdentifier("bloombox.legacy")
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("BLOOM LEGACY").font(.caption2.weight(.heavy)).tracking(3).foregroundStyle(violet)
                Text(pageTitle).font(.system(.largeTitle, design: .rounded).weight(.bold)).lineLimit(1).minimumScaleFactor(0.65)
            }
            Spacer()
            Button { showProfiles = true } label: {
                Image(systemName: "person.crop.circle.fill").font(.title3).frame(width: 44, height: 44)
                    .background(violet.opacity(0.18), in: Circle())
            }.buttonStyle(.plain).accessibilityLabel(tr("Perfiles", "Profiles")).bloomBoxTourAnchor("profiles")
            Button(action: openInterface) {
                Image(systemName: "square.grid.2x2").font(.title3).frame(width: 44, height: 44)
                    .background(.white.opacity(0.09), in: Circle())
            }
            .accessibilityLabel(tr("Cambiar interfaz", "Change interface"))
            .buttonStyle(.plain)
            Button { openShortcut(.settings) } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
                    .background(.white.opacity(0.09), in: Circle())
            }
            .buttonStyle(.plain).accessibilityLabel(tr("Ajustes", "Settings"))
            .bloomBoxTourAnchor("news:settings")
        }.padding(.horizontal, 18).padding(.vertical, 10)
    }
    private var pageTitle: String {
        switch tab {
        case .home: return tr("Inicio", "Home")
        case .store: return tr("Tienda", "Store")
        case .alerts: return tr("Notificaciones", "Notifications")
        case .downloads: return tr("Descargas", "Downloads")
        }
    }
    private var home: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text(tr("Hola, ", "Hello, ") + BloomBoxProfileStore.active.name).font(.title2.bold()).lineLimit(2)
                    Text("Bloom Legacy").font(.system(.title, design: .rounded).bold()).foregroundStyle(gradient)
                    Text(tr("Apps, noticias y juegos en un solo lugar.", "Apps, news and games in one place.")).font(.subheadline).foregroundStyle(.white.opacity(0.77))
                }
                Spacer()
                LegacyBloomMark().frame(width: 92, height: 100).accessibilityHidden(true)
            }.padding(18).background { RoundedRectangle(cornerRadius: 25).fill(gradient).opacity(0.34) }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(violet)
                TextField(tr("Buscar aplicaciones", "Search apps"), text: $query).autocorrectionDisabled().focused($searching)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(tr("Borrar búsqueda", "Clear search"))
                }
            }.padding(14).legacySurface()
            HStack {
                Text(tr("Tus aplicaciones", "Your apps")).font(.headline)
                Spacer()
                Button(allApps ? tr("Ver menos", "Show less") : tr("Ver todas", "See all")) { allApps.toggle() }
                    .font(.subheadline).foregroundStyle(violet)
            }
            .bloomBoxTourAnchor("library")
            if matches.isEmpty {
                Text(tr("No hay aplicaciones que coincidan.", "No matching apps.")).font(.subheadline).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72, maximum: 110), spacing: 12)], spacing: 17) {
                    ForEach(allApps || !query.isEmpty ? matches : Array(matches.prefix(8)), id: \.self) { key in
                        Button { launch(key) } label: {
                            VStack(spacing: 7) {
                                icon(key, 52).frame(width: 56, height: 56)
                                    .overlay(alignment: .topTrailing) {
                                        if pins.contains(key) { Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold)).padding(4).background(violet, in: Circle()).offset(x: 3, y: -3) }
                                    }
                                Text(names[key] ?? key).font(.caption).lineLimit(1)
                            }.frame(maxWidth: .infinity)
                        }.buttonStyle(.plain)
                        .contextMenu {
                            Button { launch(key) } label: { Label(tr("Abrir", "Open"), systemImage: "arrow.up.right") }
                            if installedKeys.contains(key) {
                                Button { togglePin(key) } label: { Label(pins.contains(key) ? tr("Desfijar", "Unpin") : tr("Fijar en inicio", "Pin to Home"), systemImage: pins.contains(key) ? "pin.slash" : "pin") }
                                    .disabled(!pins.contains(key) && pinnedKeys.count >= 8)
                            }
                            Button { manage(key) } label: { Label(tr("Administrar apps", "Manage apps"), systemImage: "gearshape") }
                        }
                    }
                }
            }
            if query.isEmpty && !allApps {
                HStack(spacing: 10) {
                    quick(tr("Temas", "Themes"), "paintpalette.fill", violet) { openShortcut(.themes) }
                    quick(tr("Módulos", "Modules"), "puzzlepiece.fill", .blue) { openShortcut(.modules) }
                        .bloomBoxTourAnchor("manzana:modules")
                    quick(tr("Archivos", "Files"), "folder.fill", .cyan) { openShortcut(.files) }
                    quick("GameBox", "gamecontroller.fill", pink, action: openGameBox)
                        .bloomBoxTourAnchor("gamebox")
                }
                if liveActivityCount > 0 || updateID != nil {
                    storeRow(tr("Actividad de BloomBox", "BloomBox activity"), liveActivityCount > 0 ? tr("Descargas e instalaciones en curso", "Downloads and installations in progress") : tr("Actualización disponible", "Update available"), "arrow.down.circle.fill", violet) { select(.downloads) }
                }
                BloomBoxRemoteNewsSection().padding(14).legacySurface().bloomBoxTourAnchor("news")
            }
        }
    }
    private func quick(_ title: String, _ symbol: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Image(systemName: symbol).font(.title2).foregroundStyle(tint)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity).padding(.vertical, 16).legacySurface()
        }.buttonStyle(.plain)
    }
    private var store: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { openShortcut(.appStore) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "cube.transparent.fill").font(.system(size: 52, weight: .light))
                    Text("BloomBox Store").font(.title.bold())
                    Text(tr("Descubre apps y ports para iPhone.", "Discover iPhone apps and ports.")).font(.subheadline)
                    Label(tr("Explorar catálogo", "Browse catalog"), systemImage: "arrow.right").font(.headline)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
                    .background { RoundedRectangle(cornerRadius: 26).fill(gradient).opacity(0.43) }
            }.buttonStyle(.plain).bloomBoxTourAnchor("manzana:appstore")
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(violet)
                TextField(tr("Buscar categoría", "Search category"), text: $storeQuery).autocorrectionDisabled()
                if !storeQuery.isEmpty { Button { storeQuery = "" } label: { Image(systemName: "xmark.circle.fill") } }
            }.padding(13).legacySurface()
            Text(tr("Categorías", "Categories")).font(.headline)
            if storeMatches("App Store iOS iPhone") {
                storeRow("App Store", tr("Apps y ports iOS", "iOS apps and ports"), "apple.logo", .blue) { openShortcut(.appStore) }
            }
            if storeMatches("APK Store Android") {
                storeRow("APK Store", tr("Ports Android compatibles", "Compatible Android ports"), "cube", violet) { openShortcut(.apkStore) }
                    .bloomBoxTourAnchor("manzana:portstore")
            }
            if storeMatches("Temas Themes") {
                storeRow(tr("Temas", "Themes"), tr("Personaliza BloomBox", "Customize BloomBox"), "paintbrush.pointed", pink) { openShortcut(.themes) }
            }
            if storeMatches("Tweak Store extensiones extensions") {
                storeRow("Tweak Store", tr("Extensiones y complementos", "Extensions and add-ons"), "puzzlepiece.extension", .orange) { launch("manzana:tweakstore") }
            }
            if storeMatches("Instalar Install IPA TIPA APK") {
                storeRow(tr("Instalar archivo", "Install file"), "IPA · TIPA · APK", "square.and.arrow.down", .cyan, action: openInstall)
            }
            if !["App Store iOS iPhone","APK Store Android","Temas Themes","Tweak Store extensiones extensions","Instalar Install IPA TIPA APK"].contains(where: storeMatches) {
                Text(tr("No hay categorías que coincidan.", "No matching categories.")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
    private func storeMatches(_ text: String) -> Bool {
        let q = storeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty || text.localizedCaseInsensitiveContains(q)
    }
    private func storeRow(_ title: String, _ subtitle: String, _ symbol: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol).font(.title2).frame(width: 50, height: 50)
                    .background(tint.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(violet)
            }.padding(13).legacySurface()
        }.buttonStyle(.plain)
    }
    private var alerts: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { unreadOnly.toggle() } label: {
                    Label(unreadOnly ? tr("Sin leer", "Unread") : tr("Todas", "All"), systemImage: "line.3.horizontal.decrease")
                        .font(.subheadline.weight(.semibold)).padding(10).background(violet.opacity(0.24), in: Capsule())
                }.buttonStyle(.plain)
                Spacer()
                Button { markAll() } label: { Text(tr("Marcar como leídas", "Mark as read")).font(.caption.weight(.semibold)) }
                    .foregroundStyle(violet).disabled(unreadCount == 0)
                Button(action: refreshAlerts) { Image(systemName: "arrow.clockwise").frame(width: 34, height: 34) }
                    .accessibilityLabel(tr("Actualizar", "Refresh"))
            }
            if let release = updater.announcedRelease, let id = updateID, !unreadOnly || !readIDs.contains(id) {
                Button { mark(id); updater.openDetails(release) } label: {
                    alertRow(id, tr("Actualización de BloomBox", "BloomBox update"), release.id, "arrow.triangle.2.circlepath", nil)
                }.buttonStyle(.plain)
            }
            ForEach(activity.filter { !unreadOnly || !readIDs.contains($0.id) }) { event in
                Button { mark(event.id); select(.downloads) } label: {
                    alertRow(event.id, tr("Instalación completada", "Installation completed"), tr("BloomBox terminó de instalar una aplicación.", "BloomBox finished installing an app."), "checkmark.circle.fill", event.date)
                }.buttonStyle(.plain)
            }
            ForEach(uniqueDelivered.filter { !unreadOnly || !readIDs.contains(noteID($0)) }, id: \.request.identifier) { note in
                let id = noteID(note)
                Button { mark(id) } label: {
                    alertRow(id, note.request.content.title, note.request.content.body, "bell.fill", note.date)
                }.buttonStyle(.plain)
            }
            if noticeIDs.isEmpty || (unreadOnly && unreadCount == 0) {
                VStack(spacing: 12) {
                    Image(systemName: "bell.slash").font(.largeTitle).foregroundStyle(violet)
                    Text(tr("Estás al día", "You're all caught up")).font(.headline)
                }.frame(maxWidth: .infinity).padding(30).legacySurface()
            }
            Text(tr("Avisos de BloomBox y notificaciones entregadas a esta app. iOS no da acceso a las notificaciones de otras apps instaladas en el teléfono.",
                    "BloomBox alerts and notifications delivered to this app. iOS does not expose other installed apps' notifications."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func alertRow(_ id: String, _ title: String, _ message: String, _ symbol: String, _ date: Date?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).frame(width: 42, height: 42)
                .background(violet.opacity(0.24), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 5) {
                Text(title.isEmpty ? "BloomBox" : title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                if let date { Text(date, style: .relative).font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer()
            if !readIDs.contains(id) { Circle().fill(violet).frame(width: 8, height: 8).padding(.top, 7) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(13).legacySurface()
    }
    private func refreshAlerts() {
        UNUserNotificationCenter.current().getDeliveredNotifications { notes in
            DispatchQueue.main.async {
                delivered = Array(notes.sorted { $0.date > $1.date }.prefix(100))
            }
        }
    }
    private func mark(_ id: String) { readIDs.insert(id); persistRead() }
    private func markAll() { readIDs.formUnion(noticeIDs); persistRead() }
    private func persistRead() {
        readIDs.formIntersection(noticeIDs)
        UserDefaults.standard.set(Array(readIDs.sorted().prefix(151)), forKey: readKey)
    }
    private var downloads: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(tr("Actividad", "Activity"), selection: $downloadTab) {
                Text(tr("Descargas", "Downloads")).tag(DownloadTab.activity)
                Text(tr("Actualizaciones", "Updates")).tag(DownloadTab.updates)
                Text(tr("Instaladas", "Installed")).tag(DownloadTab.installed)
            }.pickerStyle(.segmented)
            if downloadTab == .activity {
            Text(tr("Actividad", "Activity")).font(.headline)
            if installInProgress {
                progressRow(tr("Instalando aplicación", "Installing app"), fraction: installProgress)
            }
            if let tag = updater.downloadingTag {
                progressRow("BloomBox · " + tag, fraction: updater.downloadFraction)
            }
            if !installInProgress && updater.downloadingTag == nil {
                Text(tr("No hay descargas de BloomBox ni instalaciones activas.", "No active BloomBox downloads or installations."))
                    .font(.subheadline).foregroundStyle(.secondary).padding(16).frame(maxWidth: .infinity, alignment: .leading).legacySurface()
            }
            if !activity.isEmpty {
                Text(tr("Recientes", "Recent")).font(.headline)
                ForEach(activity.prefix(5)) { event in
                    alertRow(event.id, tr("Instalación completada", "Installation completed"), tr("Aplicación instalada en BloomBox", "App installed in BloomBox"), "checkmark.circle.fill", event.date)
                }
            }
            }
            if downloadTab == .updates {
            Text(tr("Actualizaciones", "Updates")).font(.headline)
            if let release = updater.announcedRelease {
                storeRow("BloomBox", release.id, "arrow.triangle.2.circlepath", violet) { updater.openDetails(release) }
            }
            if !updater.status.isEmpty { Text(updater.status).font(.caption).foregroundStyle(.secondary) }
            Button {
                Task { await updater.check(force: true, allowDownload: false) }
            } label: {
                HStack {
                    if updater.busy { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                    Text(tr("Buscar actualizaciones", "Check for updates")).font(.subheadline.bold())
                }.frame(maxWidth: .infinity).padding(14).legacySurface()
            }.buttonStyle(.plain).disabled(updater.busy)
            Button { updater.panelReleaseTag = nil; updater.showPanel = true } label: {
                Label(tr("Centro de actualizaciones", "Update center"), systemImage: "arrow.up.circle")
                    .font(.headline).frame(maxWidth: .infinity).padding(14)
                    .background { RoundedRectangle(cornerRadius: 18).fill(gradient).opacity(0.40) }
            }.buttonStyle(.plain)
            }
            if downloadTab == .installed {
            Text(tr("Aplicaciones instaladas", "Installed apps")).font(.headline)
            ForEach(installedKeys, id: \.self) { key in
                HStack(spacing: 13) {
                    icon(key, 44).frame(width: 48, height: 48)
                    Text(names[key] ?? key).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Spacer()
                    Button(tr("Abrir", "Open")) { launch(key) }.font(.caption.bold()).padding(9).background(violet.opacity(0.24), in: Capsule()).buttonStyle(.plain)
                }.padding(12).legacySurface()
            }
            storeRow(tr("Administrar aplicaciones", "Manage apps"), tr("Biblioteca y datos de apps", "App library and data"), "square.grid.2x2", .blue, action: openManagement)
            storeRow("SideStore", tr("Firmas y renovación", "Signing and renewal"), "clock.arrow.circlepath", .cyan) { openShortcut(.sideStore) }
            }
        }
    }
    private func progressRow(_ title: String, fraction: Double?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if let fraction, fraction.isFinite {
                let safe = min(1, max(0, fraction))
                ProgressView(value: safe).tint(violet)
                Text(safe, format: .percent.precision(.fractionLength(0))).font(.caption.monospacedDigit())
            } else { ProgressView().tint(violet) }
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading).legacySurface()
    }
    private var bottomBar: some View {
        HStack(spacing: 3) {
            nav(.home, "house.fill", tr("Inicio", "Home"))
            nav(.store, "bag.fill", tr("Tienda", "Store"))
            Button(action: openInstall) {
                Image(systemName: "plus").font(.system(size: 23, weight: .semibold)).frame(width: 50, height: 50)
                    .background(gradient, in: Circle()).foregroundStyle(.black.opacity(0.8))
            }.buttonStyle(.plain).accessibilityLabel(tr("Instalar aplicación", "Install app"))
                .bloomBoxTourAnchor("manzana:install")
                .frame(maxWidth: .infinity)
            nav(.alerts, "bell.fill", tr("Avisos", "Alerts"), count: unreadCount)
            nav(.downloads, "arrow.down.circle.fill", tr("Descargas", "Downloads"), count: liveActivityCount + (updateID == nil ? 0 : 1))
        }.padding(.horizontal, 10).padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 29))
            .padding(.horizontal, 12).padding(.bottom, 5)
    }
    private func nav(_ page: Page, _ symbol: String, _ title: String, count: Int = 0) -> some View {
        Button { select(page) } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 21, weight: .medium))
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count > 99 ? "99+" : String(count)).font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                                .padding(.horizontal, 4).frame(minHeight: 15).background(pink, in: Capsule()).offset(x: 10, y: -7)
                        }
                    }
                Text(title).font(.caption2.weight(tab == page ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            }.foregroundStyle(tab == page ? violet : Color.white.opacity(0.72))
                .background(tab == page ? violet.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 15))
                .frame(maxWidth: .infinity).frame(minHeight: 48)
        }.buttonStyle(.plain).accessibilityAddTraits(tab == page ? .isSelected : [])
    }
}
private extension View {
    @ViewBuilder func legacyKeyboardDismissal() -> some View {
        if #available(iOS 16.0, *) { self.scrollDismissesKeyboard(.interactively) }
        else { self }
    }
    func legacySurface() -> some View {
        self.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.10), lineWidth: 1))
    }
}

private struct LegacyBloomMark: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.purple.opacity(0.24)).blur(radius: 18)
            ForEach(-1...1, id: \.self) { petal in
                Ellipse()
                    .fill(LinearGradient(colors: [Color.pink.opacity(0.9), Color(red: 0.48, green: 0.31, blue: 0.94).opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .overlay(Ellipse().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .frame(width: 34, height: 66)
                    .rotationEffect(.degrees(Double(petal) * 38), anchor: .bottom)
                    .offset(y: -9)
            }
            Ellipse().fill(Color.pink.opacity(0.18)).frame(width: 66, height: 10).offset(y: 30).blur(radius: 7)
        }
    }
}

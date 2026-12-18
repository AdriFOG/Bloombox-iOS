import SwiftUI

fileprivate enum LCStorageSummaryCategory {
    case hostBundle
    case appBundle
    case containers
    case appGroup
    case tweaks
    case temporaryFiles
    case other
}

fileprivate struct LCStorageSummaryDisplayItem: Identifiable {
    let category: LCStorageSummaryCategory
    let size: Int64

    var id: LCStorageSummaryCategory { category }

    var title: String {
        switch category {
        case .hostBundle:
            return "BloomBox (aplicación)"
        case .appBundle:
            return "lc.storage.appBundle".loc
        case .containers:
            return "lc.storage.containers".loc
        case .appGroup:
            return "lc.storage.appGroupData".loc
        case .tweaks:
            return "lc.storage.tweaks".loc
        case .temporaryFiles:
            return "lc.storage.temporaryFiles".loc
        case .other:
            return "lc.storage.other".loc
        }
    }

    var color: Color {
        switch category {
        case .hostBundle:
            return .cyan
        case .appBundle:
            return .blue
        case .containers:
            return .green
        case .appGroup:
            return .purple
        case .tweaks:
            return .pink
        case .temporaryFiles:
            return .orange
        case .other:
            return .gray
        }
    }
}

private struct LCStorageSummaryBarView: View {
    let items: [LCStorageSummaryDisplayItem]

    private var totalSize: Int64 {
        items.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        if totalSize > 0 {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(items) { item in
                        Rectangle()
                            .fill(item.color)
                            .frame(width: segmentWidth(for: item, totalWidth: geometry.size.width))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
    }

    private func segmentWidth(for item: LCStorageSummaryDisplayItem, totalWidth: CGFloat) -> CGFloat {
        guard totalSize > 0 else { return 0 }

        let spacing: CGFloat = 2
        let totalSpacing = max(0, CGFloat(items.count - 1) * spacing)
        let availableWidth = max(0, totalWidth - totalSpacing)

        return max(0, availableWidth * CGFloat(item.size) / CGFloat(totalSize))
    }
}

struct LCStorageSummarySection: View {
    let breakdown: LCStorageBreakdown?
    let isCalculating: Bool
    let errorInfo: String?

    var body: some View {
        Section("lc.storage.totalStorage".loc) {
            VStack(alignment: .leading, spacing: 12) {
                if isCalculating {
                    HStack {
                        Spacer()
                        ProgressView("lc.storage.calculating".loc)
                            .controlSize(.regular)
                        Spacer()
                    }
                }

                if let breakdown {
                    Text(formatStorageSize(breakdown.totalSize + breakdown.hostBundleSize))
                        .font(.title2)
                        .fontWeight(.semibold)
                }

                if let errorInfo {
                    Text(errorInfo)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if let breakdown {
                    let displayItems = self.displayItems

                    if !displayItems.isEmpty {
                        LCStorageSummaryBarView(items: displayItems)
                            .padding(.top, 2)
                    }

                    // Keep the larger category set flattened into one settings-style summary so total-first scanning still works.
                    Text("Incluye BloomBox, SideStore, las apps invitadas y los datos accesibles. No mide apps externas ni archivos del sistema iOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    VStack(spacing: 0) {
                        // Hide zero-sized categories to keep the expanded summary readable even with the larger category set.
                        ForEach(displayItems) { item in
                            storageRow(title: item.title, size: item.size, color: item.color)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var displayItems: [LCStorageSummaryDisplayItem] { Self.displayItems(for: breakdown) }

    fileprivate static func displayItems(for breakdown: LCStorageBreakdown?) -> [LCStorageSummaryDisplayItem] {
        guard let breakdown else { return [] }

        var items: [LCStorageSummaryDisplayItem] = []

        if breakdown.hostBundleSize > 0 {
            items.append(LCStorageSummaryDisplayItem(category: .hostBundle, size: breakdown.hostBundleSize))
        }

        if breakdown.appBundleSize > 0 {
            items.append(
                LCStorageSummaryDisplayItem(
                    category: .appBundle,
                    size: breakdown.appBundleSize
                )
            )
        }

        if breakdown.containersSize > 0 {
            items.append(
                LCStorageSummaryDisplayItem(
                    category: .containers,
                    size: breakdown.containersSize
                )
            )
        }

        if breakdown.temporaryFilesSize > 0 {
            items.append(
                LCStorageSummaryDisplayItem(
                    category: .temporaryFiles,
                    size: breakdown.temporaryFilesSize
                )
            )
        }

        if breakdown.appGroupSize > 0 {
            items.append(
                LCStorageSummaryDisplayItem(
                    category: .appGroup,
                    size: breakdown.appGroupSize
                )
            )
        }

        if breakdown.tweaksSize > 0 {
            items.append(
                LCStorageSummaryDisplayItem(
                    category: .tweaks,
                    size: breakdown.tweaksSize
                )
            )
        }

        // Treat Other as the residual bucket now that more explicit categories are broken out above.
        if breakdown.otherSize > 0 {
            items.append(
                LCStorageSummaryDisplayItem(
                    category: .other,
                    size: breakdown.otherSize
                )
            )
        }

        return items
    }

    @ViewBuilder
    private func storageRow(title: String, size: Int64, color: Color?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(color ?? .clear)
                    .frame(width: 8, height: 8)
                    .opacity(color == nil ? 0 : 1)
                    .accessibilityHidden(true)

                Text(title)
            }

            Spacer(minLength: 12)

            Text(formatStorageSize(size))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 4)
    }
}

struct LCInstalledAppsSection: View {
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) var darkModeIcon = false
    let breakdown: LCStorageBreakdown?
    let onResetCompleted: () -> Void

    var body: some View {
        Section("lc.storage.installedApps".loc) {
            if let breakdown {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.fill")
                        .foregroundStyle(.cyan)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BloomBox").fontWeight(.semibold)
                        Text("Total en este contenedor · incluye las apps de abajo")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(formatStorageSize(breakdown.totalSize + breakdown.hostBundleSize))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .accessibilityIdentifier("bloombox.storage.hostTotal")
            }
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if let breakdown {
            if breakdown.appItems.isEmpty {
                Text("lc.storage.noAppStorageData".loc)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(breakdown.appItems, id: \.id) { appItem in
                    appRow(appItem)
                }
            }
        }
    }

    private func appRow(_ appItem: LCAppStorageItem) -> some View {
        NavigationLink {
            LCAppStorageDetailView(appItem: appItem, onResetCompleted: onResetCompleted)
        } label: {
            HStack(spacing: 12) {
                IconImageView(icon: appItem.appModel.appInfo.iconIsDarkIcon(darkModeIcon))
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(appItem.appModel.displayName)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let lastUsedAt = appItem.appModel.appInfo.lastLaunched {
                        Text("lc.appList.sort.lastLaunched".loc + ": \(formatStorageDate(lastUsedAt))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer()

                Text(formatStorageSize(appItem.totalSize))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct LCAppStorageSummaryHeaderView: View {
    let appItem: LCAppStorageItem

    @ScaledMetric(relativeTo: .title) private var iconSize: CGFloat = 58
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) var darkModeIcon = false
    
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            IconImageView(icon: appItem.appModel.appInfo.iconIsDarkIcon(darkModeIcon))
                .frame(width: iconSize, height: iconSize)

            VStack(alignment: .leading) {
                Text(appItem.appModel.displayName)
                    .font(.headline)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(appItem.appModel.version)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let bundleIdentifier = appItem.appModel.appInfo.bundleIdentifier() {
                    Text(bundleIdentifier)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding([.leading], 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

private struct LCAppStorageDetailView: View {
    let appItem: LCAppStorageItem
    let onResetCompleted: () -> Void

    @EnvironmentObject private var sharedModel: SharedModel
    @State private var resetConfirmation = false
    @State private var resetInProgress = false
    @State private var resetResult: String?
    @State private var resetSucceeded = false
    @State private var needsRefresh = false

    private var canReset: Bool {
        !(appItem.appModel.appInfo is BuiltInSideStoreAppInfo) &&
        !resetInProgress &&
        !appItem.appModel.isAppRunning &&
        !appItem.appModel.isSigningInProgress &&
        !appItem.appModel.isDataBackupInProgress &&
        !appItem.appModel.uiContainers.isEmpty
    }

    var body: some View {
        Form {
            Section {
                LCAppStorageSummaryHeaderView(appItem: appItem)

                if let bundleSize = appItem.bundleSize {
                    HStack(spacing: 12) {
                        Text("lc.storage.appBundle".loc)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 12)

                        Text(formatStorageSize(bundleSize))
                            .strikethrough(appItem.appModel.appInfo is BuiltInSideStoreAppInfo)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 12) {
                    Text("lc.storage.containers".loc)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 12)

                    Text(formatStorageSize(appItem.containersSize))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

            }

            if !appItem.containerDetails.isEmpty {
                Section("lc.storage.containers".loc) {
                    ForEach(appItem.containerDetails, id: \.id) { container in
                        appContainerRow(container)
                    }
                }
            }

            if appItem.appModel.appInfo is BuiltInSideStoreAppInfo {
                Section {
                    Text(BloomBoxL10n.isEnglish
                         ? "Built-in SideStore data cannot be reset here because it includes signing and host information."
                         : "Los datos de SideStore integrado no se pueden restablecer aquí porque incluyen información de firma y del sistema.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Button(role: .destructive) {
                        resetConfirmation = true
                    } label: {
                        Label(BloomBoxL10n.isEnglish ? "Erase app data and cache" : "Borrar datos y caché",
                              systemImage: "trash")
                    }
                    .disabled(!canReset)
                    .accessibilityIdentifier("bloombox.storage.app.reset-data")
                    if resetInProgress {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(BloomBoxL10n.isEnglish ? "Erasing app data…" : "Borrando datos…")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if resetSucceeded {
                        Text(BloomBoxL10n.isEnglish
                             ? "Sizes shown are from before the reset. They will be updated when you go back."
                             : "Estos tamaños son anteriores al borrado. Se actualizarán al regresar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(BloomBoxL10n.isEnglish ? "App data" : "Datos de la app")
                } footer: {
                    Text(BloomBoxL10n.isEnglish
                         ? "Erases files, caches, saved games and accessible sessions for all of this guest app's profiles. Keeps the IPA, host settings, external storage, shared App Groups and cloud data."
                         : "Borra archivos, caché, partidas y sesiones accesibles de todos los perfiles de esta app invitada. Conserva la IPA, los ajustes de BloomBox, archivos externos, App Groups compartidos y datos de la nube.")
                }
            }
        }
        .navigationTitle(appItem.appModel.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .alert(BloomBoxL10n.isEnglish ? "Erase data for this app?" : "¿Borrar los datos de esta app?",
               isPresented: $resetConfirmation) {
            Button(BloomBoxL10n.isEnglish ? "Erase data" : "Borrar datos", role: .destructive) {
                Task { await resetAppData() }
            }
            Button(BloomBoxL10n.isEnglish ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(BloomBoxL10n.isEnglish
                 ? "All LiveContainer profiles for \(appItem.appModel.displayName) will lose their files, caches, local saves and accessible sessions. This cannot be undone. Back up anything important first."
                 : "Todos los perfiles de \(appItem.appModel.displayName) perderán sus archivos, caché, partidas locales y sesiones accesibles. No se puede deshacer. Haz una copia de lo importante.")
        }
        .alert(BloomBoxL10n.isEnglish ? "App data" : "Datos de la app",
               isPresented: Binding(get: { resetResult != nil },
                                    set: { if !$0 { resetResult = nil } })) {
            Button(BloomBoxL10n.isEnglish ? "OK" : "Aceptar", role: .cancel) {
                resetResult = nil
            }
        } message: {
            Text(resetResult ?? "")
        }
        .onDisappear {
            // Refresh only after the detail screen is dismissed, so a scan
            // doesn't remove its NavigationLink while the result is visible.
            if needsRefresh { onResetCompleted() }
        }
    }

    @MainActor
    private func resetAppData() async {
        guard !resetInProgress else { return }
        do {
            // Reuse the same ownership, active-process, external-storage and
            // shared-container checks as the app's own Settings screen.
            let plan = try BloomBoxAppDataReset.plan(
                for: appItem.appModel,
                installedApps: sharedModel.apps + sharedModel.hiddenApps
            )
            resetInProgress = true
            appItem.appModel.isDataBackupInProgress = true
            defer {
                appItem.appModel.isDataBackupInProgress = false
                resetInProgress = false
            }
            try await Task.detached(priority: .utility) {
                try BloomBoxAppDataReset.perform(plan)
            }.value
            resetSucceeded = true
            needsRefresh = true
            resetResult = BloomBoxL10n.isEnglish
                ? "Local data and accessible credentials removed from \(plan.targets.count) profile(s). The app remains installed; shared and cloud data may remain."
                : "Se borraron datos y credenciales accesibles de \(plan.targets.count) perfil(es). La app sigue instalada; los datos compartidos y de la nube pueden permanecer."
        } catch {
            needsRefresh = true
            resetResult = error.localizedDescription
        }
    }
}

private func appContainerRow(_ container: LCAppStorageContainerItem) -> some View {
    HStack(spacing: 12) {
        Text(container.name)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)

        Spacer(minLength: 12)

        Text(formatStorageSize(container.size))
            .strikethrough(container.isExternalContainer)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
    .padding(.vertical, 2)
}

private func formatStorageDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .none
    return formatter.string(from: date)
}

private func formatStorageSize(_ size: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
}

/// Compact projection of the original storage summary, using the same measured
/// categories, colours and bar. Does not scan files or mutate the storage model.
struct LCBloomControlStorageSummary: View {
    let breakdown: LCStorageBreakdown
    let motion: Bool
    @State private var fill: CGFloat = 0

    var body: some View {
        let items = LCStorageSummarySection.displayItems(for: breakdown)
        VStack(alignment: .leading, spacing: 8) {
            Text(ByteCountFormatter.string(fromByteCount: breakdown.totalSize + breakdown.hostBundleSize,
                                           countStyle: .file))
                .font(.title2.bold())
                .monospacedDigit()
            if !items.isEmpty {
                LCStorageSummaryBarView(items: items)
                    .scaleEffect(x: motion ? fill : 1, y: 1, anchor: .leading)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 6)], alignment: .leading, spacing: 5) {
                    ForEach(items) { item in
                        HStack(spacing: 4) {
                            Circle().fill(item.color).frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(item.title).font(.caption2).lineLimit(2)
                        }
                        .foregroundStyle(.secondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                    }
                }
            }
        }
        .task(id: breakdown.scannedAt) {
            fill = 0
            if motion {
                try? await Task.sleep(nanoseconds: 35_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.75)) { fill = 1 }
            } else { fill = 1 }
        }
        .onChange(of: motion) { if !$0 { fill = 1 } }
    }
}

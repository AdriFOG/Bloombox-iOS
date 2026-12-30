import SwiftUI

struct LCStorageSummaryDisplayItem: Identifiable {
    let category: BloomStorageTotals.Bucket
    let size: Int64
    var id: BloomStorageTotals.Bucket { category }

    var title: String {
        switch category {
        case .host: return "BloomBox (aplicación)"
        case .packages: return "lc.storage.appBundle".loc
        case .documents: return "Documentos"
        case .downloads: return "Descargas e importaciones"
        case .games: return "Juegos y ROM"
        case .trash: return "Papelera"
        case .installers: return "Copias temporales de instalación"
        case .tweaks: return "lc.storage.tweaks".loc
        case .library: return "Biblioteca"
        case .support: return "Soporte de la aplicación"
        case .caches: return "Cachés"
        case .temporary: return "lc.storage.temporaryFiles".loc
        case .group: return "Grupo propio"
        }
    }

    var color: Color {
        switch category {
        case .host: return .cyan
        case .packages: return .blue
        case .documents: return .green
        case .downloads: return .mint
        case .games: return .indigo
        case .trash: return .red
        case .installers: return .brown
        case .tweaks: return .pink
        case .library: return .gray
        case .support: return .teal
        case .caches: return .yellow
        case .temporary: return .orange
        case .group: return .purple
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
                    Text("Espacio asignado a BloomBox y sus paquetes. Se excluyen los datos privados de otras apps, los contenedores invitados y las ubicaciones externas.")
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

        return BloomStorageTotals.Bucket.allCases.compactMap { category in
            let size = breakdown.totals[category]
            return size > 0 ? LCStorageSummaryDisplayItem(category: category, size: size) : nil
        }.sorted { $0.size > $1.size }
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
    let breakdown: LCStorageBreakdown?

    var body: some View {
        Section("lc.storage.installedApps".loc) {
            if let breakdown {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.fill")
                        .foregroundStyle(.cyan)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BloomBox").fontWeight(.semibold)
                        Text("Total medido · incluye los paquetes de abajo")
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
        HStack(spacing: 12) {
            Image(systemName: "app").foregroundStyle(.secondary)
            Text(appItem.appModel.displayName).lineLimit(1)
            Spacer()
            Text(formatStorageSize(appItem.bundleSize)).foregroundStyle(.secondary)
        }
    }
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

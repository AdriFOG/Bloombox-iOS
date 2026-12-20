import Foundation

/// Presentation data only. Callers supply one store's already-authorized catalog;
/// this screen never fetches, subscribes, approves, installs or changes policy.
struct BBOriginCatalogStore: Equatable {
    let id: String
    let name: String
    let provenance: String
    var warning: String? = nil
}

struct BBOriginCatalogItem: Identifiable, Equatable {
    let id: String
    let name: String
    let category: String
    fileprivate let searchName: String
    fileprivate let categoryKey: String

    init(id: String, name: String, category: String) {
        self.id = id
        self.name = name
        self.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        self.searchName = BBOriginCatalogFilter.fold(name)
        self.categoryKey = BBOriginCatalogFilter.fold(self.category)
    }
}

/// Keep filter logic independent of SwiftUI, networking and installation state.
/// Stable listing IDs preserve different editions, even with identical names.
enum BBOriginCatalogFilter {
    static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
    }

    static func categories(in items: [BBOriginCatalogItem]) -> [String] {
        var seen = Set<String>()
        return items.map(\.category).filter { !$0.isEmpty && seen.insert(fold($0)).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func results(in items: [BBOriginCatalogItem], query: String,
                        category: String?) -> [BBOriginCatalogItem] {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        let selected = category.map(fold)
        return items.filter { item in
            (selected == nil || item.categoryKey == selected) &&
                words.allSatisfy { item.searchName.contains($0) }
        }
    }
}

#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit

/// A single level of catalog navigation. `onSelect` returns a stable listing ID:
/// the owner replaces its detail route instead of presenting another catalog.
/// Pass the same cached UIColor as the originating install sheet. Artwork uses
/// the owner's existing validated/cached image views, not a second loader.
struct BBStoreOriginCatalog<StoreIcon: View, AppIcon: View>: View {
    let store: BBOriginCatalogStore
    let items: [BBOriginCatalogItem]
    let backdrop: UIColor
    let onBack: () -> Void
    let onSelect: (String) -> Void
    private let storeIcon: () -> StoreIcon
    private let appIcon: (BBOriginCatalogItem) -> AppIcon

    @State private var query = ""
    @State private var category: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 16
    @ScaledMetric(relativeTo: .headline) private var storeNameSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var appNameSize: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var subtitleSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var categorySize: CGFloat = 11

    init(store: BBOriginCatalogStore, items: [BBOriginCatalogItem],
         backdrop: UIColor, onBack: @escaping () -> Void,
         onSelect: @escaping (String) -> Void,
         @ViewBuilder storeIcon: @escaping () -> StoreIcon,
         @ViewBuilder appIcon: @escaping (BBOriginCatalogItem) -> AppIcon) {
        self.store = store
        self.items = items
        self.backdrop = backdrop
        self.onBack = onBack
        self.onSelect = onSelect
        self.storeIcon = storeIcon
        self.appIcon = appIcon
    }

    private var categories: [String] { BBOriginCatalogFilter.categories(in: items) }
    private var visibleItems: [BBOriginCatalogItem] {
        BBOriginCatalogFilter.results(in: items, query: query, category: category)
    }

    var body: some View {
        let rows = visibleItems
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                storeHeader(count: rows.count)
                search
                categoryFilters
                if let warning = store.warning, !warning.isEmpty {
                    Label(warning, systemImage: "exclamationmark.shield.fill")
                        .font(.footnote).foregroundStyle(Color.orange.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                }
                if rows.isEmpty {
                    Text(communityText("No hay apps en esta categoría", "No apps in this category"))
                        .font(.body).foregroundStyle(Color.white.opacity(0.65))
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("originCatalog.empty")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(rows) { item in appRow(item) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            Color(uiColor: backdrop).overlay {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
            }.ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        // A custom 36x5 grabber is already rendered. Keep native swipe dismissal
        // and the real home indicator, without drawing another fake home bar.
        .presentationDragIndicator(.hidden)
        .accessibilityAction(.escape, onBack)
        .onChange(of: store.id) { _ in query = ""; category = nil }
        .onChange(of: items) { updated in
            if let category,
               !BBOriginCatalogFilter.categories(in: updated).contains(where: {
                   BBOriginCatalogFilter.fold($0) == BBOriginCatalogFilter.fold(category)
               }) { self.category = nil }
        }
    }

    private var header: some View {
        VStack(spacing: 16) {
            Capsule().fill(Color.white.opacity(0.30)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).accessibilityHidden(true)
            HStack(spacing: 10) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.12), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(communityText("Volver a la app", "Back to app"))
                Text(communityText("Catálogo", "Catalog"))
                    .font(.system(size: titleSize, weight: .medium))
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            }
        }
    }

    private func storeHeader(count: Int) -> some View {
        HStack(spacing: 13) {
            storeIcon().frame(width: 52, height: 52)
                .background(Color.white.opacity(0.12), in: Circle())
                .clipShape(Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(store.name).font(.system(size: storeNameSize, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text(BloomBoxL10n.isEnglish && count == 1 ? "\(store.provenance) · 1 app" : "\(store.provenance) · \(count) apps")
                    .font(.system(size: subtitleSize)).foregroundStyle(Color.white.opacity(0.60))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("originCatalog.resultCount")
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine)
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.white.opacity(0.55))
                .accessibilityHidden(true)
            TextField(communityText("Buscar en esta tienda", "Search this store"), text: $query)
                .font(.subheadline).textInputAutocapitalization(.never)
                .autocorrectionDisabled().submitLabel(.search)
                .accessibilityIdentifier("originCatalog.search")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(communityText("Borrar búsqueda", "Clear search"))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 48)
        .background(Color.white.opacity(0.10), in: Capsule())
    }

    private var categoryFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryButton(nil, label: communityText("Todas", "All"))
                ForEach(categories, id: \.self) { value in categoryButton(value, label: value) }
            }
        }
        .accessibilityIdentifier("originCatalog.categories")
    }

    private func categoryButton(_ value: String?, label: String) -> some View {
        let selected = category.map(BBOriginCatalogFilter.fold) == value.map(BBOriginCatalogFilter.fold)
        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { category = value }
        } label: {
            Text(label).font(.subheadline.weight(.medium))
                .padding(.horizontal, 16).padding(.vertical, 11)
                .frame(minHeight: 44)
                .foregroundStyle(selected ? Color.black : Color.white)
                .background(selected ? Color.white : Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func appRow(_ item: BBOriginCatalogItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                appIcon(item).frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.name).font(.system(size: appNameSize, weight: .medium))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    Text(item.category.isEmpty ? communityText("Sin categoría", "Uncategorized") : item.category)
                        .font(.system(size: categorySize)).foregroundStyle(Color.white.opacity(0.60))
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize { viewButton(item) }
            }
            if dynamicTypeSize.isAccessibilitySize {
                viewButton(item).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("originCatalog.row." + item.id)
    }

    private func viewButton(_ item: BBOriginCatalogItem) -> some View {
        Button { onSelect(item.id) } label: {
            Text(communityText("Ver", "View")).font(.subheadline.weight(.medium))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color.white.opacity(0.14), in: Capsule())
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(communityText("Ver ", "View ") + item.name)
        .accessibilityHint(communityText("Abre la ficha de esta app", "Opens this app's details"))
    }
}
#endif

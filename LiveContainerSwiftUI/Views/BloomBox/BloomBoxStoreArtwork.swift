import SwiftUI
import ImageIO

extension BBStoreDraft.Ink {
    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .teal: return .teal
        case .pink: return .pink
        case .purple: return .purple
        case .orange: return .orange
        case .graphite: return Color(white: 0.32)
        }
    }

    var label: String {
        switch self {
        case .blue: return communityText("Azul", "Blue")
        case .green: return communityText("Verde", "Green")
        case .teal: return communityText("Turquesa", "Teal")
        case .orange: return communityText("Naranja", "Orange")
        case .purple: return communityText("Morado", "Purple")
        case .pink: return communityText("Rosa", "Pink")
        case .graphite: return communityText("Grafito", "Graphite")
        }
    }
}

extension BBStoreDraft.Icon {
    var label: String {
        switch self {
        case .cube: return communityText("Cubo", "Cube")
        case .star: return communityText("Estrella", "Star")
        case .game: return communityText("Control", "Gamepad")
        case .book: return communityText("Libro", "Book")
        case .music: return communityText("Música", "Music")
        case .wand: return communityText("Varita", "Wand")
        case .leaf: return communityText("Hoja", "Leaf")
        case .heart: return communityText("Corazón", "Heart")
        }
    }
}

struct BBCommunityStoreIcon: View {
    let design: BBStoreDraft?
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23)
                .fill(design?.primary.color.opacity(0.24) ?? Color.secondary.opacity(0.18))
            if let bytes = design?.iconJPEG, let image = UIImage(data: bytes) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size)
            } else {
                Image(systemName: design?.icon.rawValue ?? "storefront.fill")
                    .font(.system(size: size * 0.45, weight: .semibold))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
        .accessibilityHidden(true)
    }
}

extension BBStoreDraft.LinkKind {
    var title: String {
        switch self {
        case .youtube: return "YouTube"
        case .github: return "GitHub"
        case .web: return "Web"
        }
    }

    var symbol: String {
        switch self {
        case .youtube: return "play.fill"
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .web: return "globe"
        }
    }
}

// Shared between the editor, preview and imported stores. No remote image loaders.
private struct BBDescriptionHeight: PreferenceKey {
    static let defaultValue: [Bool: CGFloat] = [:]
    static func reduce(value: inout [Bool: CGFloat], nextValue: () -> [Bool: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: max)
    }
}

struct BBExpandableDescription: View {
    let value: String
    @State private var expanded = false
    @State private var overflows = false

    private func text(full: Bool) -> some View {
        Text(verbatim: value).lineLimit(full ? nil : 3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func sample(full: Bool) -> some View {
        text(full: full).background {
            GeometryReader { geometry in
                Color.clear.preference(key: BBDescriptionHeight.self, value: [full: geometry.size.height])
            }
        }.hidden().accessibilityHidden(true)
    }
    var body: some View {
        Group {
            if overflows {
                Button { expanded.toggle() } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        text(full: expanded)
                        Text(expanded ? communityText("Ver menos", "See less") : communityText("Ver más", "See more"))
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else { text(full: false) }
        }
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) { sample(full: false); sample(full: true) }
                .allowsHitTesting(false)
        }
        .onPreferenceChange(BBDescriptionHeight.self) { heights in
            guard let full = heights[true], let limited = heights[false] else { return }
            let truncated = full > limited + 1
            if overflows != truncated { overflows = truncated }
            if !truncated && expanded { expanded = false }
        }
        .onChange(of: value) { _ in expanded = false }
    }
}

struct BBStoreVerificationBadge: View {
    let verified: Bool
    var body: some View {
        Label(verified ? communityText("Verificado por BloomBox", "Verified by BloomBox") :
                          communityText("Sin verificar", "Unverified"),
              systemImage: verified ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(verified ? Color.green : Color.red)
    }
}

struct BBCommunityBanner: View {
    let design: BBStoreDraft

    var large = false
    var close: (() -> Void)? = nil
    var closeSymbol = "chevron.left"
    var radarVerified = false

    private var art: some View {
        ZStack {
            LinearGradient(colors: [design.primary.color, design.secondary.color],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let data = design.coverJPEG, let image = UIImage(data: data) {
                GeometryReader { proxy in
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            } else if design.cover == .orbit {
                HStack {
                    Spacer()
                    ZStack {
                        ForEach(1...5, id: \.self) { n in
                            Circle().stroke(Color.white.opacity(0.23), lineWidth: 10)
                                .frame(width: CGFloat(n * 43), height: CGFloat(n * 43))
                        }
                    }.frame(width: 150, height: 100)
                }
            } else if design.cover == .stripes {
                HStack(spacing: 12) {
                    ForEach(0..<12, id: \.self) { _ in
                        Rectangle().fill(Color.white.opacity(0.22)).frame(width: 16, height: 260)
                    }
                }.rotationEffect(.degrees(30)).frame(width: 180, height: 100)
            }
        }.frame(height: large ? 152 : 112).clipShape(RoundedRectangle(cornerRadius: large ? 28 : 20, style: .continuous))
    }

    @ViewBuilder private var authorAndStatus: some View {
        if !design.author.isEmpty { Text(communityText("de ", "by ") + design.author) }
        BBStoreVerificationBadge(verified: radarVerified)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            art.overlay(alignment: .bottomLeading) {
                BBCommunityStoreIcon(design: design, size: large ? 76 : 60)
                    .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16))
                    .padding(5)
                    .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 23))
                    .padding(.leading, 14)
                    .offset(y: large ? 24 : -8)
            }
            .overlay(alignment: .topLeading) {
                if let close { BBCommunityRoundControl(symbol: closeSymbol, inverse: false, action: close).padding(10) }
            }
            .padding(.bottom, large ? 29 : 0)
            Text(design.name.isEmpty ? communityText("Mi tienda", "My store") : design.name)
                .font(large ? .largeTitle.bold() : .title2.bold()).accessibilityAddTraits(.isHeader)
            if large {
                Group {
                    if #available(iOS 16.0, *) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) { authorAndStatus }
                            VStack(alignment: .leading, spacing: 5) { authorAndStatus }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 5) { authorAndStatus }
                    }
                }.font(.subheadline).foregroundStyle(.secondary)
                if !design.description.isEmpty { BBExpandableDescription(value: design.description).font(.body).foregroundStyle(.secondary) }
            } else {
                if !design.author.isEmpty { Text(design.author).font(.subheadline).foregroundStyle(.secondary) }
                if !design.description.isEmpty { Text(design.description).font(.body) }
                Label(communityText("Tienda externa sin verificar", "Unverified external store"),
                      systemImage: "person.crop.circle.badge.questionmark").font(.footnote.bold())
                    .foregroundStyle(.secondary)
            }
        }.padding(.vertical, 6)
    }
}

struct BBCommunityCard: View {
    let app: BBStoreDraft.App
    let design: BBStoreDraft
    var prominent = false
    var descriptionLineLimit: Int? = nil
    var expandableDescription = false
    var body: some View {
        let iconSize: CGFloat = prominent ? 55 : 42
        VStack(alignment: .leading, spacing: prominent ? 12 : 6) {
            HStack {
                Group {
                    if let bytes = app.iconJPEG, let artwork = UIImage(data: bytes) {
                        Image(uiImage: artwork).resizable().scaledToFill()
                    } else {
                        Image(systemName: app.icon.rawValue)
                    }
                }
                .frame(width: iconSize, height: iconSize)
                .background(design.primary.color.opacity(0.17))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name.isEmpty ? communityText("Nueva app", "New app") : app.name).font(prominent ? .title3.bold() : .headline)
                    Text([app.version, design.categories.first { $0.id == app.category }?.name ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !app.description.isEmpty {
                if expandableDescription {
                    BBExpandableDescription(value: app.description).font(.subheadline)
                } else if let descriptionLineLimit {
                    Text(app.description).font(.subheadline)
                        .lineLimit(descriptionLineLimit)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(app.description).font(.subheadline)
                }
            }
        }.accessibilityElement(children: .combine)
    }
}

enum BBCommunityArtworkEncoder {
    static func outputSize(cover: Bool) -> CGSize {
        cover ? CGSize(width: 800, height: 320) : CGSize(width: 220, height: 220)
    }

    static func thumbnail(_ data: Data) -> UIImage? {
        guard data.count <= 32 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2400
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail)
    }

    static func crop(_ photo: UIImage, cover: Bool, zoom: CGFloat, focus: CGPoint) -> Data? {
        let size = outputSize(cover: cover)
        let geometry = BBStoreCropGeometry(image: photo.size, viewport: size, zoom: zoom)
        let crop = geometry.imageRect(at: focus)
        guard !crop.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            photo.draw(in: crop)
        }
        for quality: CGFloat in [0.82, 0.62, 0.45, 0.25] {
            if let result = image.jpegData(compressionQuality: quality), BBStoreDraft.validImage(result, cover: cover) {
                return result
            }
        }
        return nil
    }
}

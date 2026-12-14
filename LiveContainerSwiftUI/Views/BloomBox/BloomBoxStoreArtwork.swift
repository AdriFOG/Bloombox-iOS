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

// Shared between the editor, preview and imported stores. No remote image loaders.
struct BBCommunityBanner: View {
    let design: BBStoreDraft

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
        }.frame(height: 112).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            art.overlay(alignment: .bottomLeading) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(Color(uiColor: .systemBackground))
                    if let bytes = design.iconJPEG, let photo = UIImage(data: bytes) {
                        Image(uiImage: photo).resizable().scaledToFill().frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        Image(systemName: design.icon.rawValue).font(.system(size: 30)).foregroundStyle(.primary)
                    }
                }.frame(width: 66, height: 66).padding(12)
            }.accessibilityHidden(true)
            Text(design.name.isEmpty ? communityText("Mi tienda", "My store") : design.name)
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if !design.author.isEmpty { Text(design.author).font(.subheadline).foregroundStyle(.secondary) }
            if !design.description.isEmpty { Text(design.description).font(.body) }
            Label(communityText("Tienda externa sin verificar", "Unverified external store"),
                  systemImage: "person.crop.circle.badge.questionmark").font(.footnote.bold())
                .foregroundStyle(.secondary)
        }.padding(.vertical, 6)
    }
}

struct BBCommunityCard: View {
    let app: BBStoreDraft.App
    let design: BBStoreDraft
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Group {
                    if let bytes = app.iconJPEG, let artwork = UIImage(data: bytes) {
                        Image(uiImage: artwork).resizable().scaledToFill()
                    } else {
                        Image(systemName: app.icon.rawValue)
                    }
                }
                .frame(width: 42, height: 42)
                .background(design.primary.color.opacity(0.17))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name.isEmpty ? communityText("Nueva app", "New app") : app.name).font(.headline)
                    Text([app.version, design.categories.first { $0.id == app.category }?.name ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !app.description.isEmpty { Text(app.description).font(.subheadline) }
        }.accessibilityElement(children: .combine)
    }
}

enum BBCommunityArtworkEncoder {
    static func prepare(_ data: Data, cover: Bool) -> Data? {
        guard data.count <= 32 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: cover ? 960 : 256
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let photo = UIImage(cgImage: thumbnail)
        let size = cover ? CGSize(width: 800, height: 320) : CGSize(width: 220, height: 220)
        let scale = max(size.width / photo.size.width, size.height / photo.size.height)
        let w = photo.size.width * scale, h = photo.size.height * scale
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            photo.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
        for quality: CGFloat in [0.82, 0.62, 0.45, 0.25] {
            if let result = image.jpegData(compressionQuality: quality), BBStoreDraft.validImage(result, cover: cover) {
                return result
            }
        }
        return nil
    }
}

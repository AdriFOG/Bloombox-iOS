import SwiftUI
import UIKit

enum BloomDownloadArtwork: Equatable, Sendable {
    case storeURL(URL)
    case storeImage(Data)
}

@MainActor
struct DownloadStoreIconView: View {
    let name: String
    let artwork: BloomDownloadArtwork?
    @State private var image: UIImage?

    private var hue: Double {
        let hash = name.lowercased().utf8.reduce(UInt32(0)) { ($0 &* 31) &+ UInt32($1) }
        return Double(hash % 360) / 360
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: hue, saturation: 0.56, brightness: 0.50),
                                    Color(hue: hue, saturation: 0.60, brightness: 0.25)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1).uppercased())
                    .font(.title2.bold()).foregroundStyle(.white)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.24), radius: 4, y: 2)
        .accessibilityHidden(true)
        .task(id: artwork) {
            image = nil
            let loaded: UIImage?
            switch artwork {
            case .storeURL(let url)?: loaded = await BBStoreImages.shared.thumbnail(url, pixels: 156)
            case .storeImage(let bytes)?: loaded = await BBStoreImages.shared.communityIcon(bytes)
            case nil: loaded = nil
            }
            if !Task.isCancelled { image = loaded }
        }
    }
}

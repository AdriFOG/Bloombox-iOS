#if DEBUG
import SwiftUI

// PreviewProvider works on iOS 15/16 as well as iOS 17+.
@MainActor
struct BloomDownloadPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample(DownloadCard(name: "Celeste", artwork: nil, status: "Descargando…", stage: .receiving,
                                fraction: 0.64, showsProgress: true, transfer: "64 MB / 100 MB · 2 MB/s",
                                pauseOrResume: {}, cancel: {}), "En curso")
            sample(DownloadCard(name: "Ib", artwork: nil, status: "Completada", stage: .completed,
                                fraction: 1, showsProgress: true, remove: {}, reveal: {}, open: {}), "Completada")
            sample(DownloadCard(name: "Yume Nikki", artwork: nil, status: "Pausada", stage: .paused,
                                fraction: 0.42, showsProgress: true, pauseOrResume: {}, cancel: {}), "Pausada · solo maqueta")
            sample(DownloadCard(name: "ROM", artwork: nil, status: "Falló · Sin conexión", stage: .failed,
                                remove: {}), "Con error")
            sample(DownloadCard(name: "Boy Ichiro", artwork: nil, status: "Descargando…", stage: .receiving,
                                showsProgress: true, cancel: {}), "Sin icono de tienda")
            sample(DownloadEmptyState(), "Vacío")
        }
    }

    private static func sample<C: View>(_ content: C, _ name: String) -> some View {
        content.padding(16).frame(width: 390)
            .background(Color.bbDownloadGlass)
            .preferredColorScheme(.dark)
            .previewLayout(.sizeThatFits)
            .previewDisplayName(name)
    }
}
#endif

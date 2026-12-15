import SwiftUI
import UIKit

/// Uses the existing Photos picker. The caller receives only the confirmed JPEG.
struct BBStoreArtworkPicker: View {
    let cover: Bool
    let title: String
    let commit: (Data) -> Void
    let cancel: () -> Void
    @State private var image: UIImage?
    @State private var failed = false
    @State private var zoom: CGFloat = 1
    @State private var focus = BBStoreCropGeometry.center
    @GestureState private var drag = CGSize.zero
    @GestureState private var magnification: CGFloat = 1

    private var ratio: CGFloat {
        let output = BBCommunityArtworkEncoder.outputSize(cover: cover)
        return output.width / output.height
    }

    var body: some View {
        if let image {
            cropSheet(image)
        } else if failed {
            VStack(spacing: 16) {
                Text(communityText("No se pudo preparar la imagen.", "Could not prepare the image."))
                    .font(.headline)
                Button(communityText("Elegir otra foto", "Choose another photo")) { failed = false }
                    .buttonStyle(.borderedProminent)
                Button(communityText("Cancelar", "Cancel"), action: cancel)
            }.padding(24)
        } else {
            BloomBoxMediaPhotosPicker { data, selected in
                guard selected else { cancel(); return }
                guard let data, let photo = BBCommunityArtworkEncoder.thumbnail(data) else {
                    failed = true
                    return
                }
                image = photo
            }.ignoresSafeArea()
        }
    }

    private func cropSheet(_ photo: UIImage) -> some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Text(communityText("Arrastra la foto para encuadrarla y pellizca para acercar.",
                                       "Drag the photo into position and pinch to zoom."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    GeometryReader { proxy in
                        let width = min(proxy.size.width, proxy.size.height * ratio)
                        let viewport = CGSize(width: width, height: width / ratio)
                        preview(photo, viewport: viewport)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(height: cover ? 162 : 290)
                    HStack(spacing: 12) {
                        Image(systemName: "minus.magnifyingglass").accessibilityHidden(true)
                        Slider(value: Binding(get: { Double(zoom) }, set: { setZoom(CGFloat($0), image: photo) }),
                               in: 1...5, step: 0.05)
                            .accessibilityLabel(communityText("Zoom", "Zoom"))
                            .accessibilityValue(Text(Double(zoom), format: .number.precision(.fractionLength(2))))
                        Image(systemName: "plus.magnifyingglass").accessibilityHidden(true)
                    }
                    Button(communityText("Restablecer encuadre", "Reset crop")) {
                        zoom = 1
                        focus = BBStoreCropGeometry.center
                    }
                    .frame(minHeight: 44)
                    if failed {
                        Text(communityText("La imagen no cabe en el catálogo. Prueba otro encuadre.",
                                           "The image exceeds the catalog limit. Try another crop."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(20)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(communityText("Cancelar", "Cancel"), action: cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(communityText("Usar foto", "Use photo")) {
                        guard let bytes = BBCommunityArtworkEncoder.crop(photo, cover: cover, zoom: zoom, focus: focus) else {
                            failed = true
                            return
                        }
                        commit(bytes)
                    }.fontWeight(.semibold)
                }
            }
        }.navigationViewStyle(.stack)
    }

    private func setZoom(_ amount: CGFloat, image: UIImage) {
        let next = min(BBStoreCropGeometry.zoomRange.upperBound, max(1, amount))
        let output = BBCommunityArtworkEncoder.outputSize(cover: cover)
        focus = BBStoreCropGeometry(image: image.size, viewport: output, zoom: next).clamped(focus)
        zoom = next
    }

    private func preview(_ photo: UIImage, viewport: CGSize) -> some View {
        let liveZoom = min(BBStoreCropGeometry.zoomRange.upperBound, max(1, zoom * magnification))
        let geometry = BBStoreCropGeometry(image: photo.size, viewport: viewport, zoom: liveZoom)
        let rect = geometry.imageRect(at: geometry.moved(focus, by: drag))
        let shape = RoundedRectangle(cornerRadius: cover ? 18 : 24, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color.white
            Image(uiImage: photo).resizable()
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        }
        .frame(width: viewport.width, height: viewport.height)
        .clipShape(shape)
        .overlay {
            Path { lines in
                for n in 1...2 {
                    let x = viewport.width * CGFloat(n) / 3
                    let y = viewport.height * CGFloat(n) / 3
                    lines.move(to: CGPoint(x: x, y: 0))
                    lines.addLine(to: CGPoint(x: x, y: viewport.height))
                    lines.move(to: CGPoint(x: 0, y: y))
                    lines.addLine(to: CGPoint(x: viewport.width, y: y))
                }
            }
            .stroke(.white.opacity(0.5), lineWidth: 1)
            .clipShape(shape)
            .allowsHitTesting(false)
        }
        .overlay(shape.strokeBorder(.white.opacity(0.85), lineWidth: 1))
        .contentShape(shape)
        .highPriorityGesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .local)
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in focus = geometry.moved(focus, by: value.translation) }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .updating($magnification) { value, state, _ in state = value }
                .onEnded { scale in
                    setZoom(zoom * scale, image: photo)
                }
        )
        .accessibilityLabel(communityText("Vista previa del recorte", "Crop preview"))
        .accessibilityAction(named: Text(communityText("Mover a la izquierda", "Move left"))) {
            focus = geometry.moved(focus, by: CGSize(width: -viewport.width / 8, height: 0))
        }
        .accessibilityAction(named: Text(communityText("Mover a la derecha", "Move right"))) {
            focus = geometry.moved(focus, by: CGSize(width: viewport.width / 8, height: 0))
        }
        .accessibilityAction(named: Text(communityText("Mover arriba", "Move up"))) {
            focus = geometry.moved(focus, by: CGSize(width: 0, height: -viewport.height / 8))
        }
        .accessibilityAction(named: Text(communityText("Mover abajo", "Move down"))) {
            focus = geometry.moved(focus, by: CGSize(width: 0, height: viewport.height / 8))
        }
    }
}

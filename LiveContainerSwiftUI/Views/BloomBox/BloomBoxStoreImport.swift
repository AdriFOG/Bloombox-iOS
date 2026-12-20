import SwiftUI
import Network

struct BBStoreImporter {
    let run: @MainActor (URL, String, String) async throws -> Void
}

private enum BBImporterKey: EnvironmentKey {
    static let defaultValue: BBStoreImporter? = nil
}

extension EnvironmentValues {
    var bbStoreImporter: BBStoreImporter? {
        get { self[BBImporterKey.self] }
        set { self[BBImporterKey.self] = newValue }
    }
}

struct BBInstallSlide: View {
    let domain: String
    var installationStyle = false
    var detailStyle = false
    var busy = false
    let action: () -> Void
    @GestureState private var travel: CGFloat = 0
    @State private var confirm = false
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        Group {
            if installationStyle { BBInstallationSlideTrack(busy: busy, detailStyle: detailStyle, action: action) }
            else { GeometryReader { geometry in
            let width = geometry.size.width
            let distance = max(1, width - 52)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.accentColor.opacity(0.16))
                Text(en ? "Slide to install" : "Desliza para instalar")
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.leading, 54).padding(.trailing, 16)
                    .frame(maxWidth: .infinity)
                    .opacity(1 - Double(travel / distance))
                Image(systemName: "chevron.right.2").font(.headline).foregroundStyle(.white)
                    .frame(width: 46, height: 46).background(Color.accentColor, in: Circle())
                    .padding(3).offset(x: travel)
                    .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("bb.install.track"))
                        .updating($travel) { value, state, _ in
                            state = min(distance, max(0, value.translation.width))
                        }
                        .onEnded { value in
                            if BBDownloadChoice.completed(start: value.startLocation.x, translation: value.translation.width, width: width),
                               abs(value.translation.height) < 52 { action() }
                        })
            }
            .coordinateSpace(name: "bb.install.track")
        }
        .frame(height: 52)
            }
        }
        .disabled(busy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((en ? "Install from " : "Instalar desde ") + domain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !busy { confirm = true } }
        .confirmationDialog(domain, isPresented: $confirm, titleVisibility: .visible) {
            Button(en ? "Install at my own risk" : "Instalar bajo mi responsabilidad", role: .destructive) { if !busy { action() } }
            Button(en ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(en ? "Authorize the selected guest IPA only. Its code may put your data at risk."
                    : "Autorizas solo la IPA invitada elegida. Su código puede poner en riesgo tus datos.")
        }
    }
}

// The 5.0 appearance is opt-in; legacy import surfaces retain their existing gesture.
private struct BBInstallationSlideTrack: View {
    let busy: Bool
    let detailStyle: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var travel: CGFloat = 0
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        GeometryReader { geometry in
            let knobWidth: CGFloat = detailStyle ? 112 : 124
            let distance = max(1, geometry.size.width - knobWidth - 8)
            ZStack(alignment: .leading) {
                Capsule().fill(detailStyle ? Color.black.opacity(0.42) : Color.white.opacity(0.14))
                    .overlay { if detailStyle { Capsule().strokeBorder(.white.opacity(0.10)) } }
                Text(busy ? (en ? "Installing…" : "Instalando…") :
                            (en ? "Slide to install" : "Desliza para instalar"))
                    .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.leading, knobWidth + 8).padding(.trailing, detailStyle ? 12 : 32).frame(maxWidth: .infinity)
                    .opacity(busy ? 1 : 1 - Double(travel / distance) * 0.8)
                if !detailStyle {
                    HStack {
                        Spacer()
                        Image(systemName: "chevron.right.2").font(.caption.bold()).padding(.trailing, 14)
                    }.foregroundStyle(.white.opacity(0.55)).accessibilityHidden(true)
                }
                HStack(spacing: detailStyle ? 6 : 8) {
                    Image(systemName: busy ? "hourglass" : "arrow.down")
                    Text(en ? "Install" : "Instalar")
                }
                    .font(.system(size: detailStyle ? 15 : 14, weight: .semibold)).foregroundStyle(.black)
                    .frame(width: knobWidth, height: detailStyle ? 44 : 50).background(.white, in: Capsule())
                    .padding(4).offset(x: travel)
                    .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("bb.install.v5"))
                        .onChanged { value in
                            guard !busy else { return }
                            travel = min(distance, max(0, value.translation.width))
                        }
                        .onEnded { value in
                            let completed = BBInstallationSlideProgress.completed(start: value.startLocation.x,
                                horizontal: value.translation.width, vertical: value.translation.height,
                                width: geometry.size.width, knobWidth: knobWidth, busy: busy, requiresEnd: detailStyle)
                            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)) {
                                travel = 0
                            }
                            if completed { action() }
                        })
            }.coordinateSpace(name: "bb.install.v5")
        }.frame(height: detailStyle ? 52 : 58)
        .onChange(of: busy) { _ in travel = 0 }
    }
}

// Pure presentation gesture policy; no transfer or authorization side effects.
enum BBInstallationSlideProgress {
    static func completed(start: CGFloat, horizontal: CGFloat, vertical: CGFloat,
                          width: CGFloat, knobWidth: CGFloat, busy: Bool, requiresEnd: Bool = false) -> Bool {
        !busy && width >= knobWidth + 36 && start >= 0 && start <= knobWidth + 8 &&
        horizontal >= max(1, width - knobWidth - 8) * (requiresEnd ? 1 : 0.85) && abs(vertical) < 52
    }
}

// The transfer belongs to the listing, never to the transient link reader.
// A page can produce choices only. A choice requires its own explicit tap.
struct BBStoreImportPanel: View {
    let item: BBStoreRecord
    let origin: URL
    @Binding var busy: Bool
    @Environment(\.bbStoreImporter) private var importer
    @Environment(\.dismiss) private var dismiss
    @State private var links: [URL] = []
    @State private var transfer: Task<Void, Never>?
    @State private var importing = false
    @State private var bytes = 0
    @State private var expected: Int?
    @State private var failure: String?
    @State private var session = UUID()
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if busy {
                ProgressView(value: expected.map { min(1, Double(bytes) / Double(max(1, $0))) })
                if expected == nil && bytes > 0 { Text(en ? "Total size unknown" : "Tamaño total desconocido") }
                HStack {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                    Spacer()
                    Button(en ? "Cancel" : "Cancelar", role: .cancel) { transfer?.cancel() }
                        .disabled(importing)
                }
            } else if !links.isEmpty {
                Text(en ? "Downloads on this page" : "Descargas de esta página").font(.headline)
                Text(en ? "Download authorizes importing only this file. The publisher is unverified."
                        : "Descargar autoriza importar solo ese archivo. El autor no está verificado.")
                ForEach(links, id: \.absoluteString) { link in
                    VStack(alignment: .leading) {
                        Text(verbatim: link.absoluteString).font(.caption.monospaced()).textSelection(.enabled)
                        Button(en ? "Download" : "Descargar") { begin(link, chosen: true) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                Button(en ? "Close" : "Cerrar") { links = [] }
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
                Button(en ? "Try again" : "Reintentar") { self.failure = nil }
            } else if importer == nil || item.publisherDigest == "invalid" {
                Text(en ? "Import unavailable or invalid published checksum." : "Importador no disponible o huella publicada inválida.")
            } else if BBPackage.isReviewCandidate(origin) {
                BBInstallSlide(domain: origin.host ?? "") { begin(origin, chosen: false) }
                Text(en ? "Sliding authorizes importing the IPA you choose into BloomBox. It does not certify safety."
                        : "Deslizar autoriza importar en BloomBox la IPA que elijas. No certifica su seguridad.")
            } else {
                Button(en ? "View downloads on this page" : "Ver descargas de la página") {
                    begin(origin, chosen: false)
                }.buttonStyle(.bordered)
            }
        }
        .font(.footnote)
        .onDisappear { if !importing { transfer?.cancel() } }
    }

    private enum ImportStageError: Error {
        case noLinks
        case invalidPackage
    }

    @MainActor private func begin(_ url: URL, chosen: Bool) {
        guard let importer, !busy, chosen ? links.contains(url) : url == origin else { return }
        let profile = BloomBoxProfileStore.active.id
        let attempt = UUID()
        session = attempt
        busy = true
        bytes = 0
        expected = nil
        failure = nil
        links = []
        let pageRequest = !chosen && !BBPackage.isReviewCandidate(origin)
        let record = item
        transfer = Task { @MainActor in
            defer { busy = false; transfer = nil }
            do {
                try await Self.checkSource(record)
                let result: [URL]? = try await BBPublicFetch.transfer(url, kind: pageRequest ? .page : .selection, progress: { received, total in
                    Task { @MainActor in
                        if session == attempt { bytes = received; expected = total }
                    }
                }) { file, final, isPage in
                    guard final.absoluteString == url.absoluteString || (!pageRequest && BBPublicFetch.releaseHop(url, final)) else { throw BBPublicFetch.Failure.origin }
                    if isPage {
                        guard !chosen else { throw BBPublicFetch.Failure.format }
                        let choices = try BBDownloadChoice.links(Data(contentsOf: file), base: final)
                        guard !choices.isEmpty else { throw ImportStageError.noLinks }
                        return choices
                    }
                    guard !pageRequest else { throw BBPublicFetch.Failure.format }
                    let checked: (report: String, hash: String)
                    do {
                        checked = try BBPackageInspection.check(file, final: final,
                            bundle: record.bundle, digest: record.publisherDigest)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch let issue as BBPackageInspection.Failure {
                        throw issue
                    } catch {
                        throw ImportStageError.invalidPackage
                    }
                    try Task.checkCancellation()
                    try await Self.checkSource(record)
                    try await complete(importer, file: file, digest: checked.hash, profile: profile)
                    return nil
                }
                if let result { try Task.checkCancellation(); links = result }
            } catch {
                if Task.isCancelled { return }
                switch error {
                case BBPublicFetch.Failure.origin:
                    failure = en ? "Source or destination changed or unavailable. Check View download." :
                        "El origen o destino cambió o no está disponible. Consulta Ver descarga."
                case BBPublicFetch.Failure.size:
                    failure = en ? "Page too large or invalid size." : "Página demasiado grande o tamaño inválido."
                case BBPublicFetch.Failure.redirectDenied:
                    failure = en ? "Unsupported redirect. Check View download." : "Redirección no admitida. Consulta Ver descarga."
                case BBPublicFetch.Failure.space:
                    failure = en ? "Not enough free space for download and import." : "Falta espacio libre para la descarga y la importación."
                case BBPublicFetch.Failure.truncated:
                    failure = en ? "Incomplete transfer. Retry." : "Descarga incompleta. Vuelve a intentarlo."
                case is NWError, BBPublicFetch.Failure.connection, BBPublicFetch.Failure.timeout:
                    failure = en ? "Connection failed or timed out." : "Falló la conexión o se agotó el tiempo."
                case BBPublicFetch.Failure.response:
                    failure = en ? "Unexpected server response or inconsistent size." : "Respuesta del servidor inesperada o tamaño incoherente."
                case BBPublicFetch.Failure.busy:
                    failure = en ? "Another transfer is in progress." : "Hay otra transferencia en curso."
                case ImportStageError.noLinks:
                    failure = en ? "This page has no compatible direct IPA links." : "Esta página no tiene enlaces directos a IPA compatibles."
                case BBPackageInspection.Failure.checksum:
                    failure = en ? "Downloaded, but the checksum doesn’t match the published one." : "Se descargó, pero no coincide la huella publicada."
                case BBPackageInspection.Failure.archive:
                    failure = en ? "Downloaded, but the file is not a valid IPA." : "Se descargó, pero el archivo no es una IPA válida."
                case BBPackageInspection.Failure.bundle:
                    failure = en ? "Downloaded, but the app identifier is invalid or doesn’t match the listing." : "Se descargó, pero el identificador de la app no es válido o no coincide con la ficha."
                case ImportStageError.invalidPackage:
                    failure = en ? "Downloaded, but the file couldn’t be read for verification." : "Se descargó, pero no se pudo leer el archivo para verificarlo."
                default:
                    failure = pageRequest
                        ? (en ? "Could not read the download page." : "No se pudo leer la página de descarga.")
                        : (en ? "The server did not return a downloadable IPA." : "El servidor no devolvió una IPA descargable.")
                }
            }
        }
    }

    nonisolated private static func checkSource(_ record: BBStoreRecord) async throws {
        let snapshot = await BBStoreRepository.shared.offline()
        guard record.external, snapshot.rows.contains(where: {
            $0.id == record.id && $0.version == record.version && $0.origin == record.origin &&
                $0.bundle == record.bundle && $0.publisherDigest == record.publisherDigest
        }) else { throw BBPublicFetch.Failure.origin }
        try Task.checkCancellation()
    }

    @MainActor private func complete(_ installer: BBStoreImporter, file: URL, digest: String, profile: String) async throws {
        try Task.checkCancellation()
        guard profile == BloomBoxProfileStore.active.id else { throw BBPublicFetch.Failure.origin }
        importing = true
        dismiss()
        NotificationCenter.default.post(name: Notification.Name("BloomBox.StoreImportReady"), object: nil)
        try await installer.run(file, digest, profile)
    }
}

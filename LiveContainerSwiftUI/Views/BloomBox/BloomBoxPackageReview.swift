import SwiftUI
import Network
import CryptoKit

// Inspection only. This view cannot mint an install authorization or hand
// unapproved bytes to the local-file import route.
struct BBPackageReview: View {
    let target: URL
    let source: String
    let expectedBundle: String?
    let publisherHash: String?
    var snapshotID: String? = nil
    var builtInSource: BBBuiltInStoreID? = nil
    @State private var consent = false
    @State private var job: Task<Void, Never>?
    @State private var report: String?
    @State private var errorText: String?
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(source + " · " + (target.host ?? "—")).font(.caption.bold())
            if BBPublicFetch.valid(target) {
                if let job {
                    HStack {
                        ProgressView()
                        Button(en ? "Cancel" : "Cancelar") { job.cancel() }
                    }
                } else {
                    Button { consent = true } label: {
                        Label(en ? "Download and review" : "Descargar y revisar", systemImage: "doc.text.magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityIdentifier("store.review")
                }
                if let report {
                    Text(report).font(.caption.monospaced()).textSelection(.enabled)
                    Text(en ? "Structure checked. The temporary copy was deleted. This digest does not verify the publisher or authorize installation."
                            : "Estructura comprobada. Se eliminó la copia temporal. La huella no acredita al autor ni autoriza la instalación.")
                }
                if let errorText { Text(errorText).foregroundStyle(.secondary) }
            } else {
                Text(en ? "The URL does not meet the review requirements." : "La URL no cumple los requisitos de revisión.")
            }
        }
        .font(.footnote)
        .confirmationDialog(source + " · " + (target.host ?? "—"), isPresented: $consent, titleVisibility: .visible) {
            Button(en ? "Download and review" : "Descargar y revisar") { begin() }
            Button(en ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(en ? "Unverified binary. BloomBox has not reviewed the code and takes no responsibility for its operation. An untrusted app may put your data at risk. Requires free disk space. Downloads temporarily without installing or running it."
                    : "Binario sin verificar. BloomBox no revisó el código ni se hace responsable del funcionamiento. Una app no confiable puede poner en riesgo tus datos. Requiere espacio libre. La descarga es temporal, sin instalar ni ejecutar la app.")
        }
        .onDisappear { job?.cancel() }
    }

    @MainActor private func begin() {
        guard job == nil else { return }
        report = nil
        errorText = nil
        let url = target, bundle = expectedBundle, digest = publisherHash
        job = Task { @MainActor in
            defer { job = nil }
            do {
                if let builtInSource, !(await BBBuiltInStoreGate.shared.permitsDownload(builtInSource)) {
                    errorText = en ? "This catalog is paused." : "Este catálogo está en pausa."
                    return
                }
                if let snapshotID {
                    let snapshot = await BBStoreRepository.shared.offline()
                    guard snapshot.rows.contains(where: { $0.id == snapshotID && $0.origin == url && $0.publisherDigest == digest })
                    else { throw BBPublicFetch.Failure.origin }
                }
                let text = try await BBPublicFetch.staged(url, kind: .package) { file, final in
                    try BBPackageInspection.inspect(file, final: final, bundle: bundle, digest: digest)
                }
                try Task.checkCancellation()
                report = text
            } catch {
                if Task.isCancelled { return }
                switch error {
                case BBPublicFetch.Failure.size:
                    errorText = en ? "Page too large or invalid size." : "Página demasiado grande o tamaño inválido."
                case BBPublicFetch.Failure.redirectDenied:
                    errorText = en ? "Unsupported redirect. Check View download." : "Redirección no admitida. Consulta Ver descarga."
                case BBPublicFetch.Failure.space:
                    errorText = en ? "Not enough free space for download and import." : "Falta espacio libre para la descarga y la importación."
                case BBPublicFetch.Failure.truncated:
                    errorText = en ? "Incomplete transfer. Retry." : "Descarga incompleta. Vuelve a intentarlo."
                case is NWError, BBPublicFetch.Failure.connection, BBPublicFetch.Failure.timeout:
                    errorText = en ? "Connection failed or timed out." : "Falló la conexión o se agotó el tiempo."
                case BBPublicFetch.Failure.response:
                    errorText = en ? "Unexpected server response or inconsistent size." : "Respuesta del servidor inesperada o tamaño incoherente."
                case BBPublicFetch.Failure.origin:
                    errorText = en ? "Origin, address or redirect not allowed." : "Origen, dirección o redirección no admitida."
                case BBPublicFetch.Failure.format:
                    errorText = en ? "Incompatible file or metadata mismatch." : "Archivo incompatible o metadatos distintos."
                case BBPublicFetch.Failure.busy:
                    errorText = en ? "Another transfer is in progress." : "Hay otra transferencia en curso."
                default:
                    errorText = en ? "Could not validate the connection, response or IPA structure. View the download for details."
                                   : "No se pudo validar la conexión, la respuesta o la estructura de la IPA. Consulta Ver descarga."
                }
            }
        }
    }
}

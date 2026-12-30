import SwiftUI
import UniformTypeIdentifiers

struct RegisteredApp: Decodable, Identifiable {
    let id, title: String
    let expires: Double
    let memory: Bool
}

struct BariIdentities: View {
    @ObservedObject var model: SigningModel
    @State private var pickCertificate = false

    var body: some View {
        Section("Certificados") {
            Text("Se reutiliza la identidad disponible para esta cuenta. Si tienes el P12 de SideStore, puedes seleccionarlo después de iniciar sesión. No revoques el certificado que usas para abrir BloomBox.")
                .font(.footnote)
            Button("Reutilizar un certificado P12") { pickCertificate = true }
                .fileImporter(isPresented: $pickCertificate, allowedContentTypes: [.data]) { result in
                    guard case let .success(url) = result else { return }
                    Task { await model.adopt(url) }
                }
        }
        Section("Registradas por BariStore") {
            ForEach(model.registered) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.headline)
                    Text(item.id).font(.caption).foregroundStyle(.secondary)
                    if item.expires > 0 {
                        Text(Date(timeIntervalSince1970: item.expires), style: .date)
                            .font(.footnote)
                    }
                    if item.memory { Label("Perfil con memoria ampliada", systemImage: "memorychip") }
                }
            }
            Button("Consultar registros") { Task { await model.run("inventory") } }
            Text("Solo incluye instalaciones registradas por esta copia de BariStore. Tus otras apps conservan su registro en SideStore.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

extension SigningModel {
    func adopt(_ url: URL) async {
        guard unlocked, !busy, !working else { return }
        let grant = url.startAccessingSecurityScopedResource()
        defer { if grant { url.stopAccessingSecurityScopedResource() } }
        do {
            guard ["p12", "bscert"].contains(url.pathExtension.lowercased()),
                  let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  (1...1048576).contains(size) else { throw CocoaError(.fileReadCorruptFile) }
            let input = try Data(contentsOf: url)
            guard input.count == size else { throw CocoaError(.fileReadCorruptFile) }
            await run("adopt", ["payload":input.base64EncodedString()])
        } catch { self.error = "Selecciona un P12 válido de hasta 1 MB." }
    }
}

import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct Package: Decodable, Identifiable {
    struct Signer: Decodable, Identifiable {
        let id: String
        let name: String
    }
    var id: String { token }
    let host: Bool
    let token: String
    let title: String
    let identifier: String
    let version: String
    let signers: [Signer]
}

enum LocalFiles {
    static func location(_ folder: String, token: String) throws -> URL {
        guard UUID(uuidString: token) != nil else { throw CocoaError(.fileReadInvalidFileName) }
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                              appropriateFor: nil, create: false)
        return base.appendingPathComponent("Firmas").appendingPathComponent(folder)
            .appendingPathComponent(token).appendingPathExtension("ipa")
    }

    static func stage(_ source: URL, token: String, representation: Bool = false) throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        guard source.isFileURL, representation || ["ipa", "tipa"].contains(source.pathExtension.lowercased()),
              try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw CocoaError(.fileReadCorruptFile) }
        var coordinationError: NSError?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true,
                      let expected = values.fileSize, expected > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                try write(token: token) { output in
                    var count = 0
                    while let bytes = try input.read(upToCount: 512 * 1024), !bytes.isEmpty {
                        try output.write(contentsOf: bytes)
                        count += bytes.count
                    }
                    guard count == expected else { throw CocoaError(.fileReadCorruptFile) }
                }
            } catch { readError = error }
        }
        if let error = readError ?? coordinationError { throw error }
    }

    static func write(token: String, copy: (FileHandle) throws -> Void) throws {
        let destination = try location("Inbox", token: token)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.complete])
        try Data().write(to: destination, options: [.withoutOverwriting, .completeFileProtection])
        do {
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            try copy(output)
            try output.synchronize()
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }
}

struct SaveSignedIPA: UIViewControllerRepresentable {
    let url: URL
    let saved: () -> Void
    final class Delegate: NSObject, UIDocumentPickerDelegate {
        let saved: () -> Void
        init(_ saved: @escaping () -> Void) { self.saved = saved }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if !urls.isEmpty { saved() }
        }
    }
    func makeCoordinator() -> Delegate { Delegate(saved) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ view: UIDocumentPickerViewController, context: Context) {}
}

struct IPAControls: View {
    @ObservedObject var model: SigningModel
    @State private var importing = false
    @State private var choosingHost = false
    @State private var saving = false

    var body: some View {
        Group {
            if let signed = model.output {
                Button("Guardar IPA firmada en Archivos") { saving = true }
                    .sheet(isPresented: $saving) {
                        SaveSignedIPA(url: signed) {
                            model.discardOutput()
                            model.message = "IPA guardada."
                            saving = false
                        }
                    }
                Button("Descartar copia firmada", role: .destructive) { model.discardOutput() }
            } else {
                if model.ramOnly {
                    Text("Usa la IPA completa de BloomBox y el mismo equipo de Apple. Se revisarán los perfiles de BloomBox y LiveProcess. Actualizar requiere confirmar después de firmar. Puedes elegir solo guardar la copia.")
                        .font(.footnote)
                    Button {
                        model.installing = true
                        importing = true
                    } label: { Label("Actualizar BloomBox con RAM+", systemImage: "arrow.down.app") }
                } else {
                    Toggle("Solicitar RAM+ (Increased Memory Limit)", isOn: $model.memory)
                    Text("Si BariStore ya lo solicita en sus ajustes, también se comprobará. Un perfil sin el permiso detiene la operación.")
                        .font(.footnote)
                    Button {
                        model.installing = true
                        importing = true
                    } label: { Label("Instalar", systemImage: "arrow.down.app") }
                }
                Button {
                    model.installing = false
                    importing = true
                } label: { Label(model.ramOnly ? "Solo firmar BloomBox con RAM+" : "Firmar", systemImage: "signature") }
                Text("Instalar agrega la app a iOS. Firmar crea una copia para guardar en Archivos.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task(id: model.requestHostIPA) {
            if model.requestHostIPA {
                model.requestHostIPA = false
                choosingHost = true
                importing = true
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { choice in
            let host = choosingHost
            choosingHost = false
            guard case let .success(url) = choice else { return }
            Task { await model.inspect(url, requireHost: host) }
        }
        .confirmationDialog(model.installing ? "Instalar en el iPhone" : "Firmar sin instalar",
            isPresented: Binding(get: { model.package != nil },
                                 set: { if !$0 { model.package = nil } }),
            titleVisibility: .visible, presenting: model.package) { item in
                ForEach(item.signers) { signer in
                    let install = model.installing
                    Button((install ? "Instalar con " : "Firmar con ") + signer.name) {
                        Task {
                            model.message = install ? "Instalando…" : "Firmando…"
                            await model.run(install ? "install" : "sign",
                                            ["token":item.token, "signer":signer.id, "memory":model.memory,
                                             "hostOnly":model.ramOnly])
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {
                    if let url = try? LocalFiles.location("Inbox", token: item.token) {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
            } message: { item in
                Text("\(item.title) \(item.version)\n\(item.identifier)" + (item.host
                    ? "\nBloomBox conservará su identidad. Instalar requiere otra confirmación. Firmar solo exporta una copia."
                    : model.memory ? "\nSe solicitará RAM+." : ""))
            }
    }
}

import SwiftUI
import UIKit
import SafariServices
import UniformTypeIdentifiers

struct BBGuestShortcut: Codable, Identifiable {
    let id: UUID
    let profile: String
    let key: String
    let bundle: String
    let title: String
    private static let storage = "BloomBox.LocalShortcutTargets.v1"
    // Standard, host-local preferences, like the existing shortcut targets.
    static let webClipExperimentKey = "BloomBox.ExperimentalWebClipShortcuts.v1"

    static func shortcutText(_ es: String, _ en: String, _ pt: String) -> String {
        if BloomBoxL10n.isBrazilianPortuguese { return pt }
        return BloomBoxL10n.isEnglish ? en : es
    }

    private static var all: [Self] {
        guard let data = UserDefaults.standard.data(forKey: storage) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }

    func register(scheme: String) -> URL? {
        guard !scheme.isEmpty else { return nil }
        var targets = Self.all
        let existing = targets.first { $0.key == key && $0.bundle == bundle && $0.profile == profile }
        let target = existing ?? self
        if existing == nil {
            guard !targets.contains(where: { $0.id == id }) else { return nil }
            targets.append(target)
            guard let encoded = try? JSONEncoder().encode(targets) else { return nil }
            UserDefaults.standard.set(encoded, forKey: Self.storage)
        }
        return URL(string: "\(scheme)://bb-guest/\(target.id.uuidString)")
    }

    static func target(_ url: URL, scheme: String) -> Self? {
        guard !scheme.isEmpty, url.scheme == scheme, url.host == "bb-guest",
              let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString == "\(scheme)://bb-guest/\(id.uuidString)" else { return nil }
        return all.first { $0.id == id }
    }
}

// The HTTPS resource is constant. Only the fragment contains per-shortcut data.
enum BBPreShortcut {
    static let page = "https://adrifog.github.io/Bloombox-iOS-Installer/shortcut/index.html"

    static func title(_ raw: String) -> String {
        guard raw.utf8.count <= 256 else { return "BloomBox" }
        let name = raw.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)
        guard UUID(uuidString: name) == nil,
              name.range(of: #"^[\p{L}\p{M}\p{N} _+&'()!-]+\z"#, options: .regularExpression) != nil,
              name.range(of: "[0-9]{7}", options: .regularExpression) == nil else { return "BloomBox" }
        let short = String(name.prefix(24)).trimmingCharacters(in: .whitespaces)
        guard short.utf8.count <= 96, short.range(of: #"\p{L}"#, options: .regularExpression) != nil else { return "BloomBox" }
        return short
    }

    private static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func url(link: URL, name: String, png: Data?, language: String) -> URL? {
        guard let scheme = link.scheme, ["livecontainer", "bloombox"].contains(scheme),
              let id = UUID(uuidString: link.lastPathComponent),
              link.absoluteString == "\(scheme)://bb-guest/\(id.uuidString)",
              ["es", "en", "pt-BR"].contains(language), (png?.count ?? 0) <= 5600 else { return nil }
        let fields = ["1", scheme, id.uuidString, language, encode(Data(title(name).utf8)), png.map(encode) ?? ""]
        let value = page + "#" + fields.joined(separator: ".")
        guard value.utf8.count <= 8000 else { return nil }
        return URL(string: value)
    }

    // Render only pixels, never copy the guest's original file or metadata.
    @MainActor static func thumbnail(_ image: UIImage?) -> Data? {
        guard let image = image, let cg = image.cgImage,
              cg.width > 0, cg.height > 0, cg.width <= 2048, cg.height <= 2048,
              cg.bytesPerRow <= 16384, cg.bytesPerRow * cg.height <= 16_777_216 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        for size in [96, 64, 48, 32] {
            let side = CGFloat(size)
            let bounds = CGRect(x: 0, y: 0, width: side, height: side)
            let data = UIGraphicsImageRenderer(size: bounds.size, format: format).pngData { context in
                UIColor.black.setFill()
                context.fill(bounds)
                UIImage(cgImage: cg, scale: 1, orientation: image.imageOrientation).draw(in: bounds)
            }
            if data.count <= 5600 { return data }
        }
        return nil
    }
}

private struct BBShortcutSafari: UIViewControllerRepresentable, Identifiable {
    let url: URL
    let id = UUID()
    let onLoadFailure: () -> Void

    @Environment(\.dismiss) private var dismiss

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let finish: () -> Void
        let loadFailure: () -> Void
        init(finish: @escaping () -> Void, loadFailure: @escaping () -> Void) {
            self.finish = finish
            self.loadFailure = loadFailure
        }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { finish() }
        func safariViewController(_ controller: SFSafariViewController, didCompleteInitialLoad didLoadSuccessfully: Bool) {
            if !didLoadSuccessfully { loadFailure() }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(finish: { dismiss() }, loadFailure: onLoadFailure)
    }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

    // The Web Clip is an alternative carrier for the exact same registered
    // URL as Shortcuts. No guest bundle/container path or extra payloads.
private struct BBWebClipDocument: FileDocument {
    static let profileType = UTType(filenameExtension: "mobileconfig") ?? .data
    static var readableContentTypes: [UTType] { [profileType] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme) // export only
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    static func make(target: BBGuestShortcut, icon: Data, title: String) throws -> Self {
        guard UserDefaults.standard.bool(forKey: BBGuestShortcut.webClipExperimentKey),
              !icon.isEmpty, icon.count <= 1_048_576,
              let link = target.register(),
              let token = UUID(uuidString: link.lastPathComponent),
              BBGuestShortcut.target(link) != nil else { throw CocoaError(.fileWriteUnknown) }

        let identifier = "com.bloombox.webclip.\(token.uuidString.lowercased())"
        let description = BBGuestShortcut.shortcutText(
            "Acceso directo a una app en BloomBox. No instala apps ni administra el dispositivo.",
            "Shortcut to an app in BloomBox. Does not install apps or manage the device.",
            "Atalho para um app no BloomBox. Não instala apps nem gerencia o dispositivo.")
        // Reproduce only LiveContainer's removable Web Clip payload. UUIDs
        // and identifiers are separate per registered profile/app target.
        let payload: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": identifier + ".icon",
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": title,
            "PayloadDescription": description,
            "PayloadOrganization": "BloomBox",
            "Label": title,
            "URL": link.absoluteString,
            "Icon": icon,
            "FullScreen": true,
            "IgnoreManifestScope": true,
            "IsRemovable": true,
            "Precomposed": false
        ]
        let profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": identifier,
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "BloomBox – " + title,
            "PayloadDescription": description,
            "PayloadOrganization": "BloomBox",
            "PayloadRemovalDisallowed": false,
            "ConsentText": ["default": description],
            "PayloadContent": [payload]
        ]
        return Self(data: try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0))
    }
}

struct BBShortcutGuide: View {
    let target: BBGuestShortcut
    @EnvironmentObject private var model: SharedModel
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @AppStorage(BBGuestShortcut.webClipExperimentKey, store: .standard)
    private var webClipExperimentEnabled = false
    @State private var webClipDocument: BBWebClipDocument?
    @State private var exportingWebClip = false
    @State private var webClipExported = false
    @State private var webClipFailed = false
    @State private var safari: BBShortcutSafari?
    private func tr(_ es: String, _ en: String, _ pt: String) -> String {
        BBGuestShortcut.shortcutText(es, en, pt)
    }

    var body: some View {
        if #available(iOS 17.0, *), !webClipExperimentEnabled {
            if let safari {
                safari.ignoresSafeArea()
            } else if failed {
                fallbackGuide
            } else {
                ProgressView()
                    .task { @MainActor in start() }
            }
        } else {
            fallbackGuide
                .fullScreenCover(item: $safari) { browser in browser.ignoresSafeArea() }
        }
    }

    private var fallbackGuide: some View {
        NavigationView {
            Form {
                Section {
                    Text(verbatim: BBPreShortcut.title(target.title)).font(.headline)
                    Text(tr("Solo funciona en el perfil actual de BloomBox.",
                            "Only works in the current BloomBox profile.",
                            "Funciona apenas no perfil atual do BloomBox."))
                }
                if #available(iOS 17.0, *) {
                    Section {
                        Text(tr("Safari puede conservar el enlace, el nombre y el icono. Necesitas conexión para cargar la página.",
                                "Safari may keep the link, name and icon. Loading the page requires a connection.",
                                "O Safari pode guardar o link, o nome e o ícone. É preciso conexão para carregar a página."))
                        Button { start() } label: {
                            Label(tr("Continuar en Safari", "Continue in Safari", "Continuar no Safari"), systemImage: "safari")
                        }
                    }
                    Section {
                        DisclosureGroup(tr("Usar Atajos si Safari falla", "Use Shortcuts if Safari fails", "Usar Atalhos se o Safari falhar")) {
                            manual
                        }
                    }
                } else {
                    Section { manual }
                }
                if failed {
                    Text(tr("Comprueba el perfil, la app y el método de apertura.",
                            "Check the profile, app and opening method.",
                            "Confira o perfil, o app e o método de abertura."))
                }
                if webClipExperimentEnabled {
                    Section(header: Text(BBGuestShortcut.shortcutText("Perfil Web Clip (LiveContainer)", "Web Clip profile (LiveContainer)", "Perfil Web Clip (LiveContainer)"))) {
                        Text(BBGuestShortcut.shortcutText(
                            "Alternativa experimental sin Atajos. Guarda y abre el perfil .mobileconfig en Archivos; si iOS muestra Perfil descargado, entra en Ajustes y confirma Instalar.",
                            "Experimental alternative to Shortcuts. Save and open the .mobileconfig in Files; if iOS shows Profile Downloaded, open Settings and confirm Install.",
                            "Alternativa experimental ao Atalhos. Salve e abra o perfil .mobileconfig em Arquivos; se o iOS mostrar Perfil Baixado, abra Ajustes e confirme Instalar."))
                        Button {
                            prepareWebClip()
                        } label: {
                            Label(BBGuestShortcut.shortcutText("Crear perfil Web Clip", "Create Web Clip profile", "Criar perfil Web Clip"), systemImage: "appclip")
                        }
                        .accessibilityIdentifier("bloombox.shortcut.webclip.export")
                        if webClipExported {
                            Text(BBGuestShortcut.shortcutText(
                                "Perfil guardado; todavía no está instalado. Ábrelo y revisa el aviso de iOS. Para retirarlo, elimina su perfil desde Ajustes.",
                                "Profile saved, not installed. Open it and review the iOS prompt. Remove its profile in Settings to undo.",
                                "Perfil salvo, ainda não instalado. Abra e confira o aviso do iOS. Para removê-lo, apague o perfil em Ajustes."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if webClipFailed {
                            Text(BBGuestShortcut.shortcutText("No se pudo preparar o guardar el perfil. Comprueba que la app siga disponible.", "Could not prepare or save the profile. Check that the app is still available.", "Não foi possível preparar ou salvar o perfil. Verifique se o app ainda está disponível."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(tr("Inicio del iPhone", "iPhone Home Screen", "Tela de Início do iPhone"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Listo", "Done", "OK")) { dismiss() } }
        }
        .navigationViewStyle(.stack)
        // SafariView's data: URL from upstream is not part of Apple's
        // supported HTTP(S) initializer contract. Export the local profile
        // instead; iOS alone decides whether it can be installed.
        .fileExporter(isPresented: $exportingWebClip,
                      document: webClipDocument,
                      contentType: BBWebClipDocument.profileType,
                      defaultFilename: "BloomBox-Shortcut.mobileconfig") { outcome in
            webClipDocument = nil
            switch outcome {
            case .success: webClipExported = true
            case .failure: webClipFailed = true
            }
        }
    }

    @MainActor private func start() {
        failed = false
        guard safari == nil, let app = target.resolve(model.apps),
              let link = target.register(), let stored = BBGuestShortcut.target(link),
              stored.resolve(model.apps) === app else { failed = true; return }
        let icon = BBPreShortcut.thumbnail(app.appInfo.generateLiveContainerWrappedIcon(with: .Light))
        guard let url = BBPreShortcut.url(link: link, name: app.displayName, png: icon,
                                         language: tr("es", "en", "pt-BR")) else { failed = true; return }
        safari = BBShortcutSafari(url: url, onLoadFailure: {
            safari = nil
            failed = true
        })
    }

    @ViewBuilder private var manual: some View {
        Text(tr("1. Copia el enlace y abre el editor de Atajos.", "1. Copy the link and open the Shortcuts editor.",
                "1. Copie o link e abra o editor de Atalhos."))
        Text(tr("2. Añade Abrir URLs, pega el enlace y pon nombre al atajo.",
                "2. Add Open URLs, paste the link and name the shortcut.",
                "2. Adicione Abrir URLs, cole o link e dê um nome ao atalho."))
        Text(tr("3. En Detalles, elige Añadir a pantalla de inicio y confirma Añadir.",
                "3. In Details, choose Add to Home Screen and confirm Add.",
                "3. Em Detalhes, escolha Adicionar à Tela de Início e confirme Adicionar."))
        Button(tr("Copiar enlace y abrir Atajos", "Copy link and open Shortcuts", "Copiar link e abrir Atalhos")) {
            guard target.resolve(model.apps) != nil, let link = target.register(),
                  let editor = URL(string: "shortcuts://create-shortcut") else { failed = true; return }
            UIPasteboard.general.setItems([["public.utf8-plain-text": link.absoluteString]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
            UIApplication.shared.open(editor) { opened in failed = !opened }
        }
    }

    @MainActor private func prepareWebClip() {
        webClipFailed = false
        webClipExported = false
        guard webClipExperimentEnabled, let app = target.resolve(model.apps),
              let image = app.appInfo.generateLiveContainerWrappedIcon(with: .Light),
              let png = image.pngData() else {
            webClipFailed = true
            return
        }
        do {
            // Explicit tap above, current profile and guest revalidated;
            // the profile contains only the opaque, existing launch URL.
            webClipDocument = try BBWebClipDocument.make(target: target, icon: png, title: app.displayName)
            exportingWebClip = true
        } catch {
            webClipFailed = true
        }
    }
}

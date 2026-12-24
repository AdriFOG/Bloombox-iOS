import SwiftUI
import UIKit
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
        let target = targets.first { $0.key == key && $0.bundle == bundle && $0.profile == profile } ?? self
        if target.id == id {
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
    private var en: Bool { BloomBoxL10n.isEnglish }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text(target.title).font(.headline)
                    Text(en ? "The link only works in the current BloomBox profile." : "El enlace solo funciona en el perfil actual de BloomBox.")
                }
                Section {
                    Text(en ? "1. Copy the link and open the Shortcuts editor." : "1. Copia el enlace y abre el editor de Atajos.")
                    Text(en ? "2. Add Open URLs, paste the link and name the shortcut." : "2. Añade la acción Abrir URLs, pega el enlace y pon nombre al atajo.")
                    Text(en ? "3. In Details, choose Add to Home Screen and confirm Add." : "3. En Detalles, elige Añadir a pantalla de inicio y confirma Añadir.")
                    Button(en ? "Copy link and open Shortcuts" : "Copiar enlace y abrir Atajos") {
                        guard target.resolve(model.apps) != nil, let link = target.register(),
                              let editor = URL(string: "shortcuts://create-shortcut") else { failed = true; return }
                        UIPasteboard.general.setItems([["public.utf8-plain-text": link.absoluteString]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
                        UIApplication.shared.open(editor) { opened in failed = !opened }
                    }
                    if failed { Text(en ? "Check the profile, installed app and Shortcuts." : "Comprueba el perfil, la app instalada y Atajos.") }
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
            .navigationTitle(en ? "iPhone Home Screen" : "Inicio del iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(en ? "Done" : "Listo") { dismiss() } }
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

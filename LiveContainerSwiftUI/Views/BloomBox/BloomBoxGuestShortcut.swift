import SwiftUI
import UIKit

struct BBGuestShortcut: Codable, Identifiable {
    let id: UUID
    let profile: String
    let key: String
    let bundle: String
    let title: String
    private static let storage = "BloomBox.LocalShortcutTargets.v1"

    static func eligible(_ app: LCAppModel) -> Bool {
        !(app.appInfo is BuiltInSideStoreAppInfo) && !app.uiIsHidden &&
            !app.bundleIdentifier.isEmpty && app.appInfo.relativeBundlePath?.hasSuffix(".app") == true
    }

    static func make(_ app: LCAppModel) -> Self {
        Self(id: UUID(), profile: BloomBoxProfileStore.active.id, key: liveBoardAppKey(app),
             bundle: app.bundleIdentifier, title: app.displayName)
    }

    func resolve(_ apps: [LCAppModel]) -> LCAppModel? {
        guard profile == BloomBoxProfileStore.active.id else { return nil }
        let matches = apps.filter { Self.eligible($0) && liveBoardAppKey($0) == key && $0.bundleIdentifier == bundle }
        guard matches.count == 1, let app = matches.first, let path = app.appInfo.bundlePath(),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return app
    }

    private static var all: [Self] {
        guard let data = UserDefaults.standard.data(forKey: storage) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }

    func register() -> URL? {
        guard let scheme = LCUtils.appUrlScheme(), !scheme.isEmpty else { return nil }
        var targets = Self.all
        let target = targets.first { $0.key == key && $0.bundle == bundle && $0.profile == profile } ?? self
        if target.id == id {
            targets.append(target)
            guard let encoded = try? JSONEncoder().encode(targets) else { return nil }
            UserDefaults.standard.set(encoded, forKey: Self.storage)
        }
        return URL(string: "\(scheme)://bb-guest/\(target.id.uuidString)")
    }

    static func target(_ url: URL) -> Self? {
        guard let scheme = LCUtils.appUrlScheme(), url.scheme == scheme, url.host == "bb-guest",
              let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString == "\(scheme)://bb-guest/\(id.uuidString)" else { return nil }
        return all.first { $0.id == id }
    }
}

struct BBShortcutGuide: View {
    let target: BBGuestShortcut
    @EnvironmentObject private var model: SharedModel
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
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
            }
            .navigationTitle(en ? "iPhone Home Screen" : "Inicio del iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(en ? "Done" : "Listo") { dismiss() } }
        }.navigationViewStyle(.stack)
    }
}

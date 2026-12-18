import CryptoKit
import SwiftUI
import UIKit

extension Notification.Name {
    static let bloomBoxROMArtworkChanged = Self("BloomBox.ROMArtworkChanged")
}

/// Artwork comes from the local validated catalogs or the Photos picker.
/// Looking up an icon does not visit a download link or transmit game names.
enum BloomBoxROMStoreArtwork {
    struct Candidate: Identifiable, Sendable {
        let id: String
        let title: String
        let source: String
        let bytes: Data
    }

    static func candidates() async -> [Candidate] {
        let defaults = UserDefaults.standard
        guard BBExternalStoreConsent.accepted(defaults.integer(forKey: BBExternalStoreConsent.key)) else { return [] }
        let stores = await BBCommunityCache.shared.list()
        let approved = Set(await BBVerifiedDirectory.shared.cached().map(\.catalogKey))
        let overrides = BBStoreVisibility.overrides(defaults.data(forKey: BBStoreVisibility.homeOverridesKey) ?? Data())
        let paused = BBStoreVisibility.paused(defaults.data(forKey: BBStoreVisibility.pausedKey) ?? Data())
        guard BBExternalStoreConsent.accepted(defaults.integer(forKey: BBExternalStoreConsent.key)) else { return [] }
        let active = stores.filter { $0.catalog.isROMStore &&
            BBStoreVisibility.activeInListings($0, overrides: overrides, legacyPaused: paused, approved: approved)
        }
        return active.flatMap { store -> [Candidate] in
            guard let design = store.catalog.design else { return [] }
            return design.apps.compactMap { app in
                guard let bytes = app.iconJPEG else { return nil } // already validated by the catalog
                let category = design.categories.first { $0.id == app.category }?.name
                let source = [design.name, category].compactMap { $0 }.joined(separator: " · ")
                return Candidate(id: store.id.uuidString + ":" + app.id, title: app.name, source: source, bytes: bytes)
            }
        }
    }

    private static func key(_ game: BloomBoxRPGGameLibrary.Game, profile: String) -> String {
        let digest = SHA256.hash(data: Data((profile + "\u{0}" + game.id).utf8))
        return "BloomBox.ROMArtwork.v1." + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func resolved(games: [BloomBoxRPGGameLibrary.Game], local: [String: Data], profile: String,
                         candidates: [Candidate]) -> [String: Data] {
        let index = Dictionary(grouping: candidates) { BloomBoxRPGGameLibrary.artworkTitleKey($0.title) }
        let byID = Dictionary(candidates.map { ($0.id, $0.bytes) }, uniquingKeysWith: { first, _ in first })
        let defaults = UserDefaults.standard
        var output = local
        for game in games {
            let name = key(game, profile: profile)
            if let photo = defaults.data(forKey: name), photo.count <= 24_576 {
                output[game.id] = photo
            } else if let pick = defaults.string(forKey: name) {
                if let bytes = byID[pick] { output[game.id] = bytes }
            } else if output[game.id] == nil {
                let title = BloomBoxRPGGameLibrary.artworkTitleKey(game.title)
                if !title.isEmpty, let exact = index[title], exact.count == 1 {
                    output[game.id] = exact[0].bytes
                }
            }
        }
        return output
    }

    static func save(_ value: Any?, to game: BloomBoxRPGGameLibrary.Game, profile: String) {
        let name = key(game, profile: profile)
        if let value { UserDefaults.standard.set(value, forKey: name) }
        else { UserDefaults.standard.removeObject(forKey: name) }
        NotificationCenter.default.post(name: .bloomBoxROMArtworkChanged, object: nil)
    }
}

struct BloomBoxROMArtworkSheet: View {
    let game: BloomBoxRPGGameLibrary.Game
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BloomBoxProfileStore.activeKey, store: LCUtils.appGroupUserDefault)
    private var profile = BloomBoxUserProfile.primaryID
    @State private var rows: [BloomBoxROMStoreArtwork.Candidate] = []
    @State private var query = ""
    @State private var loading = true
    @State private var pickingPhoto = false

    private var results: [BloomBoxROMStoreArtwork.Candidate] {
        let key = BloomBoxRPGGameLibrary.artworkTitleKey(query)
        guard !key.isEmpty else { return [] }
        return Array(rows.filter { BloomBoxRPGGameLibrary.artworkTitleKey($0.title).contains(key) }.prefix(30))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        pickingPhoto = true
                    } label: { Label(communityText("Elegir imagen", "Choose image"), systemImage: "photo") }
                    Button {
                        BloomBoxROMStoreArtwork.save(nil, to: game, profile: profile); dismiss()
                    } label: { Label(communityText("Usar icono automático", "Use automatic icon"), systemImage: "arrow.counterclockwise") }
                }
                Section(communityText("Iconos de tus tiendas de ROMs", "Icons from your ROM stores")) {
                    TextField(communityText("Buscar por título", "Search by title"), text: $query)
                    if loading {
                        ProgressView()
                    } else if results.isEmpty {
                        Text(communityText("No hay iconos coincidentes. Prueba otro título o elige una imagen.",
                                           "No matching icons. Try another title or choose an image."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(results) { candidate in
                        Button {
                            BloomBoxROMStoreArtwork.save(candidate.id, to: game, profile: profile); dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                BloomBoxROMIcon(image: UIImage(data: candidate.bytes), size: 42)
                                VStack(alignment: .leading) {
                                    Text(verbatim: candidate.title)
                                    Text(verbatim: candidate.source).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(communityText("Icono del juego", "Game icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(communityText("Listo", "Done")) { dismiss() }
                }
            }
        }
        .task {
            query = BloomBoxRPGGameLibrary.artworkTitleKey(game.title)
            rows = await BloomBoxROMStoreArtwork.candidates()
            loading = false
        }
        .sheet(isPresented: $pickingPhoto) {
            BBStoreArtworkPicker(cover: false, title: communityText("Icono del juego", "Game icon"), commit: { jpeg in
                BloomBoxROMStoreArtwork.save(jpeg, to: game, profile: profile)
                pickingPhoto = false
                dismiss()
            }, cancel: { pickingPhoto = false })
        }
    }
}

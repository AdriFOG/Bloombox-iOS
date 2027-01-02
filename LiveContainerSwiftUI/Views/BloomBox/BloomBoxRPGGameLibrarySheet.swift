import SwiftUI
import UIKit

struct BloomBoxRPGGameLibrarySheet: View {
    let onTestLaunch: @MainActor (BloomBoxRPGGameLibrary.Game) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: BloomBoxRPGGameLibrary.Snapshot?
    @State private var failed = false
    @State private var failureCode = ""
    @State private var scanID = UUID()
    @State private var icons: [String: UIImage] = [:]
    @State private var artworkGame: BloomBoxRPGGameLibrary.Game?
    @Environment(\.bloomBoxROMTiles) private var romTiles
    @State private var selectedGame: BloomBoxRPGGameLibrary.Game?
    @State private var launching = false
    @State private var launchIssue = ""

    private func text(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("ROMs", systemImage: "folder")
                    Text(text("BloomBox detecta juegos descomprimidos sin copiar archivos ni cambiar partidas. La apertura directa es experimental.",
                              "BloomBox finds extracted games without copying files or changing saves. Direct launch is experimental."))
                        .foregroundStyle(.secondary)
                }
                Section(text("Juegos detectados", "Detected games")) {
                    if failed {
                        Text(text("No se pudo leer la carpeta ROMs.", "Could not read the ROMs folder."))
                        Text(verbatim: failureCode).font(.caption).foregroundStyle(.secondary)
                    } else if let snapshot {
                        if snapshot.missingFolder != nil {
                            Text(text("BloomBox no ve la carpeta ROMs.", "BloomBox can't see the ROMs folder."))
                                .foregroundStyle(.secondary)
                        } else if snapshot.games.isEmpty {
                            Text(snapshot.incomplete
                                 ? text("La búsqueda quedó incompleta; no se pudo confirmar si hay juegos.",
                                        "The scan was incomplete; games may still be present.")
                                 : text("No se encontraron ROMs compatibles. Los juegos de RPG Legacy necesitan RPG_RT.ldb y RPG_RT.lmt juntos.",
                                        "No supported ROMs found. RPG Legacy needs both RPG_RT.ldb and RPG_RT.lmt in the same folder."))
                                .foregroundStyle(.secondary)
                            Text(verbatim: text("Carpetas intentadas: ", "Folders attempted: ") + String(snapshot.scannedFolders))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(snapshot.games) { game in
                            HStack(spacing: 12) {
                                BloomBoxROMIcon(image: romTiles.icons[game.id] ?? icons[game.id], size: 54)
                                VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: game.title).font(.headline)
                                if let platform = game.platform {
                                    Text(verbatim: platform.rawValue).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(verbatim: game.relativePath).font(.caption).foregroundStyle(.secondary)
                                Button(text("Probar en RetroArch", "Test in RetroArch")) {
                                    selectedGame = game
                                }
                                .buttonStyle(.borderless)
                                .disabled(launching)
                                Button(text("Buscar o cambiar icono", "Find or change icon")) { artworkGame = game }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                }
                            }
                        }
                        if let issue = snapshot.readFailure {
                            Text(verbatim: text("Error de lectura en ", "Read error in ") + issue.relativeFolder +
                                 " (" + issue.domain + " " + String(issue.code) + ")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if snapshot.incomplete {
                            Label(text("No se pudo revisar toda la carpeta.", "Some folders couldn’t be scanned."),
                                  systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ProgressView(text("Buscando juegos…", "Finding games…"))
                    }
                }
            }
            .navigationTitle(text("Biblioteca de ROMs", "ROM Library"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text("Listo", "Done")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { scanID = UUID() } label: { Label(text("Actualizar", "Refresh"), systemImage: "arrow.clockwise") }
                }
            }
        }
        .sheet(item: $artworkGame) { game in
            BloomBoxROMArtworkSheet(game: game)
        }
        .alert(text("Probar apertura directa", "Test direct launch"), isPresented: Binding(
            get: { selectedGame != nil }, set: { if !$0 { selectedGame = nil } }
        ), presenting: selectedGame) { game in
            Button(text("Abrir", "Open")) { Task { await testLaunch(game) } }
            Button(text("Cancelar", "Cancel"), role: .cancel) {}
        } message: { game in
            Text(verbatim: game.title + "\n" + text(
                "RetroArch podrá modificar los archivos de la carpeta que ya compartiste.",
                "RetroArch can modify files in the folder you already shared."))
        }
        .alert("RetroArch", isPresented: Binding(
            get: { !launchIssue.isEmpty }, set: { if !$0 { launchIssue = "" } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(launchIssue)
        }
        .onReceive(NotificationCenter.default.publisher(for: .bloomBoxROMFilesChanged)) { _ in scanID = UUID() }
        .task(id: scanID) {
            snapshot = nil
            failed = false
            failureCode = ""
            let worker = Task.detached(priority: .utility) {
                guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                else { throw CocoaError(.fileReadNoSuchFile) }
                let result = try BloomBoxRPGGameLibrary.scan(documents: documents)
                return (result, BloomBoxROMIconReader.thumbnails(documents: documents, games: result.games))
            }
            do {
                let (result, thumbnails) = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                   onCancel: { worker.cancel() })
                try Task.checkCancellation()
                icons = thumbnails.compactMapValues { UIImage(data: $0) }
                snapshot = result
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled {
                    let issue = error as NSError
                    failureCode = issue.domain + " " + String(issue.code)
                    failed = true
                }
            }
        }
    }

    @MainActor
    private func testLaunch(_ game: BloomBoxRPGGameLibrary.Game) async {
        guard !launching else { return }
        launching = true
        defer { launching = false }
        do {
            try await onTestLaunch(game)
            dismiss()
        } catch {
            launchIssue = error.localizedDescription
        }
    }
}

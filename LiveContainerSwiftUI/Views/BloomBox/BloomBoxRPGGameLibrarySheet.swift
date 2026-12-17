import SwiftUI

struct BloomBoxRPGGameLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: BloomBoxRPGGameLibrary.Snapshot?
    @State private var failed = false
    @State private var scanID = UUID()

    private func text(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("ROMs / RPG Legacy", systemImage: "folder")
                    Text(text("BloomBox detecta juegos descomprimidos sin copiar archivos ni cambiar partidas. Por ahora, abre el juego desde RetroArch.",
                              "BloomBox finds extracted games without copying files or changing saves. For now, open the game in RetroArch."))
                        .foregroundStyle(.secondary)
                }
                Section(text("Juegos detectados", "Detected games")) {
                    if failed {
                        Text(text("No se pudo leer la carpeta RPG Legacy.", "Could not read the RPG Legacy folder."))
                    } else if let snapshot {
                        if snapshot.games.isEmpty {
                            Text(text("No se encontraron juegos. Cada juego necesita RPG_RT.ldb y RPG_RT.lmt en la misma carpeta.",
                                      "No games found. Each game needs RPG_RT.ldb and RPG_RT.lmt in the same folder."))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(snapshot.games) { game in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: game.title).font(.headline)
                                Text(verbatim: game.relativePath).font(.caption).foregroundStyle(.secondary)
                            }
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
            .navigationTitle("RPG Legacy")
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
        .task(id: scanID) {
            snapshot = nil
            failed = false
            let worker = Task.detached(priority: .utility) {
                guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                else { throw CocoaError(.fileReadNoSuchFile) }
                return try BloomBoxRPGGameLibrary.scan(documents: documents)
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                   onCancel: { worker.cancel() })
                try Task.checkCancellation()
                snapshot = result
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

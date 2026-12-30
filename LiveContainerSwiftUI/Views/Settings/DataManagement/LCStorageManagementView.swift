import Foundation
import SwiftUI

struct LCStorageManagementView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @StateObject private var model: LCStorageManagementModel
    @State private var refreshed: Bool = false
    @AppStorage("BloomBox.Storage.Baseline.v1") private var savedBaseline = Data()
    private struct Baseline: Codable {
        let totals: BloomStorageTotals
        let date: Date
    }
    private var baseline: Baseline? {
        try? JSONDecoder().decode(Baseline.self, from: savedBaseline)
    }
    private let reuseSnapshot: Bool

    init(model: LCStorageManagementModel? = nil) {
        _model = StateObject(wrappedValue: model ?? LCStorageManagementModel())
        reuseSnapshot = model != nil
    }

    var body: some View {
        BloomSettingsForm {
            LCStorageSummarySection(
                breakdown: model.breakdown,
                isCalculating: model.isCalculating,
                errorInfo: model.errorInfo
            )
            Section {
                NavigationLink {
                    BloomStorageCleanupView(clearIcons: {
                        for app in sharedModel.apps { app.appInfo.clearIconCache() }
                    }, didChange: { await refresh() })
                } label: {
                    Label("Liberar espacio", systemImage: "trash")
                }.accessibilityIdentifier("bloombox.storage.cleanup")
            }
            if let snapshot = model.breakdown {
                comparison(snapshot)
            }
            LCInstalledAppsSection(breakdown: model.breakdown)
        }
        .navigationTitle("lc.settings.storageManagement".loc)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await refresh() }
                } label: {
                    Label("Actualizar tamaños", systemImage: "arrow.clockwise")
                }
                .disabled(model.isCalculating)
                .accessibilityIdentifier("bloombox.storage.refresh")
            }
        }
        .task {
            if !refreshed {
                if !reuseSnapshot || model.breakdown == nil { await refresh() }
                refreshed = true
            }

        }
    }

    @ViewBuilder
    private func comparison(_ snapshot: LCStorageBreakdown) -> some View {
        let reference = baseline
        Section {
            if snapshot.totals.incomplete {
                Label("Medición parcial. Actualiza para volver a intentarlo.", systemImage: "exclamationmark.triangle")
            }
            Text("Medición actual · " + snapshot.scannedAt.formatted())
                .font(.caption).foregroundStyle(.secondary)
            if let reference {
                Text("Desde " + reference.date.formatted()).font(.headline)
                ForEach(BloomStorageTotals.Bucket.allCases, id: \.self) { category in
                    let delta = snapshot.totals[category] - reference.totals[category]
                    if delta != 0 {
                        HStack {
                            Text(LCStorageSummaryDisplayItem(category: category, size: snapshot.totals[category]).title)
                            Spacer()
                            Text(change(delta)).monospacedDigit()
                        }
                    }
                }
                LabeledContent("Cambio total", value: change(snapshot.totals.total - reference.totals.total))
                    .accessibilityIdentifier("bloombox.storage.delta")
            }
            Button(reference == nil ? "Guardar referencia" : "Actualizar referencia") {
                Task {
                    await refresh()
                    guard let current = model.breakdown, !current.totals.incomplete else { return }
                    let value = Baseline(totals: current.totals, date: current.scannedAt)
                    if let encoded = try? JSONEncoder().encode(value) { savedBaseline = encoded }
                }
            }.disabled(model.isCalculating)
                .accessibilityIdentifier("bloombox.storage.baseline")
            ShareLink(item: snapshot.totals.report(since: reference?.totals)) {
                Label("Compartir resumen CSV", systemImage: "square.and.arrow.up")
            }.accessibilityIdentifier("bloombox.storage.export")
        } header: {
            Text("Comparar almacenamiento")
        } footer: {
            Text("Guarda una referencia antes de descargar. Después, vuelve y pulsa Actualizar tamaños. El CSV incluye bytes asignados y lógicos por categoría, sin nombres ni rutas. Los cambios incluyen cualquier actividad entre las dos mediciones.")
        }
    }

    private func change(_ bytes: Int64) -> String {
        if bytes == 0 { return "0 B" }
        return (bytes > 0 ? "+" : "−") + ByteCountFormatter.string(fromByteCount: abs(bytes), countStyle: .file)
    }

    private func refresh() async {
        await model.refresh(apps: sharedModel.apps, hiddenApps: sharedModel.hiddenApps)
    }
}

import SwiftUI

/// Read only the records already supplied to the authenticated BloomBox panel.
struct BloomRegistrationPage: View {
    @ObservedObject var model: SigningModel
    let readOnly: Bool

    private var ordered: [RegisteredApp] {
        model.registered.sorted {
            let a = $0.expires > 0 ? $0.expires : .infinity
            let b = $1.expires > 0 ? $1.expires : .infinity
            return a != b ? a < b : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    var body: some View {
        Form {
            Section {
                if !model.message.isEmpty {
                    Text(model.message).font(.callout)
                }
                if !model.inventoryLoaded {
                    Text(model.busy ? "Consultando registros…" : "No se ha podido confirmar la lista.")
                } else if model.registered.isEmpty {
                    Text("No hay apps registradas en esta copia de BariStore. Si falta BloomBox, usa Renovar BloomBox con una IPA en Aplicaciones.")
                } else if !readOnly {
                    Button("Renovar todas") {
                        model.message = "Renovando las apps de BariStore…"
                        Task { await model.run("refresh") }
                    }.accessibilityIdentifier("bloombox.renew.all")
                    Text("Usa la VPN local y mantén abierto el panel. Sigue las indicaciones de conexión de BariStore.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Actualizar lista") { Task { await model.run("inventory") } }
            } header: { Text(readOnly ? "Vigencia" : "Renovación") }
            Section {
                ForEach(ordered) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.headline)
                        Text(item.id).font(.caption).foregroundStyle(.secondary)
                        if item.expires > 0 {
                            let date = Date(timeIntervalSince1970: item.expires)
                            Text((date < Date() ? "Caducó el " : "Vence el ") + date.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                            if date > Date() {
                                Text(date, style: .relative).font(.caption).foregroundStyle(.secondary)
                            }
                        } else { Text("Vigencia desconocida").font(.caption) }
                        if !readOnly {
                            Button("Renovar esta app") {
                                model.message = "Renovando \(item.title)…"
                                Task { await model.run("refreshOne", ["id": item.id]) }
                            }.buttonStyle(.borderless)
                        }
                    }
                }
            } header: { Text("Registradas por BariStore") }
            Button("Abrir My Apps en BariStore") { Task { await model.openPage("apps") } }
        }
    }
}

/// Dedicated entry points for the existing IPA controls. The native review
/// continues to own identity selection and the final installation prompt.
struct BloomPackagePage: View {
    @ObservedObject var model: SigningModel
    let host: Bool
    private var hostVersion: String {
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        Form {
            if host {
                Section {
                    Label("BloomBox · \(hostVersion)", systemImage: "cpu")
                        .font(.title2.bold())
                    Text("Versión instalada en este iPhone")
                    if model.ramOnly && model.memory {
                        Label("Increased Memory Limit solicitado", systemImage: "checkmark.circle")
                    }
                    Text("El permiso depende del perfil y de iOS. Tras actualizar, vuelve a RAM+ y pulsa Comprobar RAM+.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                if !host || model.ramOnly {
                    IPAControls(model: model)
                } else { ProgressView() }
                if !model.message.isEmpty { Text(model.message).font(.callout) }
            } header: { Text(host ? "Actualizar BloomBox" : "Instalar IPA") }
            if !host && model.output == nil {
                Button("Abrir BariStore para elegir la IPA allí") { Task { await model.run("page") } }
            }
        }
    }
}

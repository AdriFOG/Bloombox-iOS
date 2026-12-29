import SwiftUI

struct BRCapabilitiesView: View {
    let reader: BRSession.Phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(\.openURL) private var openURL
    @State private var probe = BRPresentationProbe()
    @State private var handoff = BRHandoff()

    var body: some View {
        NavigationStack {
            List {
                Section("Lectura de la pantalla principal") {
                    Text(readerStatus)
                    Text("La prueba de presentación usa solo las tres fichas ficticias de Swift.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Presentación local") {
                    Button(probe.phase == .idle ? "Probar WebKit" : "Reiniciar prueba") {
                        probe.start()
                    }
                    .disabled(scene != .active)
                    .accessibilityIdentifier("bloomruntime.probe")
                    Text(probeStatus).accessibilityIdentifier("bloomruntime.probe.status")
                    preview
                }

                Section("BariStore externo") {
                    Text("Disponibilidad de BariStore y estado interno: sin consulta pública.")
                    Text("Puedes pedir a iOS que abra BariStore en el anfitrión que ya tengas configurado. Elige uno de confianza.")
                        .font(.footnote).foregroundStyle(.secondary)
                    externalControls
                }
            }
            .navigationTitle("Pruebas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } }
            }
        }
        .onChange(of: scene) { next in
            if next != .active {
                probe.stop()
                handoff.cancelReview()
            }
        }
        .onDisappear {
            probe.stop()
            handoff.cancelReview()
            if let ticket = handoff.pending { handoff.receive(nil, ticket: ticket) }
        }
        .task(id: handoff.pending) {
            guard let ticket = handoff.pending else { return }
            do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }
            handoff.receive(nil, ticket: ticket)
        }
    }

    private var readerStatus: String {
        switch reader {
        case .idle: return "Lectura pendiente."
        case .loading: return "Leyendo…"
        case .paused: return "En pausa. Vuelve a abrir el catálogo para comprobar la lectura."
        case .failed: return "No se pudo completar la presentación del catálogo."
        case .visible(let catalog, _):
            if let version = catalog.runtime, let count = catalog.reading {
                return "CPython \(version) · Lectura \(count) validada"
            }
            return "Solo Swift · CPython no incluido."
        }
    }

    private var probeStatus: String {
        switch probe.phase {
        case .idle: return "Sin probar."
        case .loading: return "Cargando el documento local…"
        case .list: return "WebKit cargó la lista. Toca una ficha."
        case .detail: return "Detalle cargado. Toca «Volver al catálogo»."
        case .returned: return "Lista, detalle y regreso comprobados."
        case .failed: return "Error de presentación. Puedes reiniciar la prueba."
        case .paused: return "Prueba en pausa. Reiníciala para continuar."
        }
    }

    @ViewBuilder private var preview: some View {
        if scene == .active, case .visible(let sample, let route) = probe.session.phase {
            let ticket = probe.document
            BRWebPage(html: BRPage.html(sample, route: route), follow: {
                probe.follow($0, ticket: ticket)
            }, failed: {
                probe.fail(ticket)
            }, finished: {
                probe.finish(ticket)
            })
            .id(ticket)
            .frame(height: 310)
        }
    }

    @ViewBuilder private var externalControls: some View {
        if case .review(let host) = handoff.state {
            Text("¿Salir a \(host.name)? iOS enviará solo la apertura de BariStore. No se puede verificar qué app responderá.")
            Button("Confirmar apertura en \(host.name)") {
                guard let request = handoff.confirm(host, active: scene == .active) else { return }
                openURL(request.url) { accepted in
                    handoff.receive(accepted, ticket: request.ticket)
                }
            }
            .disabled(scene != .active)
            .accessibilityIdentifier("bloomruntime.confirm")
            Button("Cancelar", role: .cancel) { handoff.cancelReview() }
        } else {
            ForEach(BRHandoff.Host.allCases, id: \.self) { host in
                Button("Elegir \(host.name)") { handoff.select(host) }
                    .disabled(scene != .active || handoff.pending != nil)
            }
            Text(deliveryStatus).accessibilityIdentifier("bloomruntime.dispatch")
        }
    }

    private var deliveryStatus: String {
        switch handoff.state {
        case .idle, .review: return "No se ha solicitado ninguna apertura."
        case .waiting(let host, _): return "Esperando a iOS para \(host.name)…"
        case .accepted(let host): return "iOS aceptó la solicitud para \(host.name). BariStore sin confirmar."
        case .unavailable(let host): return "iOS no pudo abrir el enlace para \(host.name)."
        case .unknown(let host): return "Sin respuesta de iOS para \(host.name)."
        }
    }
}

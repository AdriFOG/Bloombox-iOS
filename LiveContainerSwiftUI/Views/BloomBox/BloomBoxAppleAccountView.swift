import SwiftUI
import Network

/// Observe network availability only. A path cannot confirm local VPN readiness.
struct BBWizardNetworkView: View {
    let signer: BBSigner
    let onBack: () -> Void
    let onNext: () -> Void
    @State private var status = "Comprobando la conexión…"
    @State private var monitor: NWPathMonitor?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Revisa tu conexión").font(.title.bold())
                Label(status, systemImage: "network")
                    .accessibilityIdentifier("bloombox.wizard.network.status")
                Text("Si falta la conexión, elige una red en Ajustes de iOS → Wi-Fi y vuelve aquí.")
                Text(signer == .bari
                     ? "Para renovar, activa la VPN local. Puedes usar Wi-Fi o elegir datos móviles. Si BariStore pide modo avión, actívalo y pulsa Check. Vuelve a desactivarlo al terminar."
                     : "Antes de renovar con SideStore, revisa la VPN local en sus ajustes de conexión.")
                Label("VPN sin verificar. Comprueba en iOS que esté conectada cuando el firmador la necesite.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Continuar", action: onNext).buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("bloombox.wizard.network.next")
                Button("Atrás", action: onBack)
            }.padding(24)
        }
        .onAppear {
            let observer = NWPathMonitor()
            monitor = observer
            observer.pathUpdateHandler = { path in
                let message = path.status != .satisfied ? "Sin conexión de red"
                    : (path.usesInterfaceType(.wifi) ? "Conectado por Wi-Fi" : "Red disponible · Wi-Fi sin confirmar")
                DispatchQueue.main.async { status = message }
            }
            observer.start(queue: DispatchQueue(label: "BloomBox.wizard.network"))
        }
        .onDisappear { monitor?.cancel(); monitor = nil }
    }
}

/// Returning from the provider never implies success or triggers setup.
struct BBWizardAccountView: View {
    let signer: BBSigner
    let isPreview: Bool
    let onBack: () -> Void
    let onNext: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "person.crop.circle").font(.largeTitle)
                if signer == .bari {
                    Text("Tu cuenta en BariStore").font(.title.bold())
                    Text("Inicia sesión en el panel de BariStore. Si te pide confirmar tu identidad, hazlo allí.")
                    BBPanelLink("Abrir cuenta de BariStore", "person.badge.key", "account")
                        .disabled(isPreview).accessibilityIdentifier("bloombox.wizard.account.bari")
                } else if UserDefaults.sideStoreExist() {
                    Text("Tu cuenta en SideStore").font(.title.bold())
                    Text("Inicia sesión en SideStore. Vuelve a BloomBox cuando termines. Este paso quedará guardado.")
                    SideStoreLink("Iniciar sesión en SideStore", "person.badge.key", .signin)
                        .disabled(isPreview)
                } else {
                    Text("SideStore no está disponible").font(.title.bold())
                    Text("Puedes volver y elegir otro firmador o continuar sin iniciar sesión.")
                }
                Text("Puedes hacerlo después en Ajustes → Configuración avanzada → Firmador.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Continuar", action: onNext).buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("bloombox.wizard.account.next")
                Button("Atrás", action: onBack).buttonStyle(.plain)
            }.buttonStyle(.borderedProminent).padding(24)
        }
    }
}

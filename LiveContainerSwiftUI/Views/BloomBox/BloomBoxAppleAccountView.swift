import SwiftUI
import Network

/// Observe network availability only. A path cannot confirm local VPN readiness.
struct BBWizardNetworkView: View {
    let signer: BBSigner
    @State private var status: String?
    @State private var monitor: NWPathMonitor?

    private func words(_ es: String, _ en: String) -> String {
        BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish)
    }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(words("Si estás sin conexión, abre Ajustes del iPhone → Wi-Fi y elige una red.",
                           "If you're offline, open iPhone Settings → Wi-Fi and choose a network."))
                Text(signer == .bari
                     ? words("Para renovar necesitas la VPN local. Puedes usar Wi-Fi o datos móviles. Si BariStore solicita el modo avión, actívalo, pulsa Check y desactívalo al terminar.",
                             "Renewal requires the local VPN. You can use Wi-Fi or cellular data. If BariStore asks for Airplane Mode, turn it on, tap Check and turn it off when done.")
                     : words("Antes de renovar, comprueba la VPN local en los ajustes de conexión de SideStore.",
                             "Before renewing, check the local VPN in SideStore connection settings."))
            }.font(.footnote).padding(.top, 8)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(status ?? words("Comprobando conexión…", "Checking connection…"), systemImage: "network")
                    .font(.subheadline.bold())
                    .accessibilityIdentifier("bloombox.wizard.network.status")
                Text(words("VPN sin verificar · Ver ayuda", "VPN not verified · Get help"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .onAppear {
            let observer = NWPathMonitor()
            monitor = observer
            observer.pathUpdateHandler = { [weak observer] path in
                guard let observer else { return }
                let online = path.status == .satisfied
                let wifi = path.usesInterfaceType(.wifi)
                let cellular = path.usesInterfaceType(.cellular)
                DispatchQueue.main.async {
                    guard monitor === observer else { return }
                    if !online { status = words("Sin conexión", "Offline") }
                    else if wifi { status = words("Wi-Fi disponible", "Wi-Fi available") }
                    else if cellular { status = words("Datos móviles disponibles", "Cellular data available") }
                    else { status = words("Red disponible", "Network available") }
                }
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
        VStack(alignment: .leading, spacing: 16) {
            if signer == .bari {
                Text("Tu cuenta en BariStore").font(.headline)
                Text("Inicia sesión en el panel de BariStore. Si te pide confirmar tu identidad, hazlo allí.")
                BBPanelLink("Abrir cuenta de BariStore", "person.badge.key", "account")
                    .disabled(isPreview).accessibilityIdentifier("bloombox.wizard.account.bari")
            } else if UserDefaults.sideStoreExist() {
                Text("Tu cuenta en SideStore").font(.headline)
                Text("Inicia sesión en SideStore. Vuelve a BloomBox cuando termines. Este paso quedará guardado.")
                SideStoreLink("Iniciar sesión en SideStore", "person.badge.key", .signin)
                    .disabled(isPreview)
            } else {
                Text("SideStore no está disponible").font(.headline)
                Text("Puedes volver y elegir otro firmador o continuar sin iniciar sesión.")
            }
            Text("Puedes hacerlo después en Ajustes → Configuración avanzada → Firmador.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Continuar", action: onNext).buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("bloombox.wizard.account.next")
            Button("Cambiar firmador", action: onBack).buttonStyle(.plain).frame(minHeight: 44)
        }.buttonStyle(.borderedProminent).padding(18)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
    }
}

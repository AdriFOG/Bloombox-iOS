import SwiftUI
import Network

// Explicit app destinations for the protected BloomBox extension.
// The daily flow asks for approval on the lock screen before renewal.
enum BloomProviderPage: String, Identifiable {
    case account, localIPA, apps, expiry, renewal, daily, host, memory, network, help
    var id: String { rawValue }
    var route: String {
        switch self {
        case .account: return "account"
        case .localIPA: return "picker"
        case .apps: return "apps"
        case .expiry: return "expiry"
        case .renewal: return "renewal"
        case .daily: return "refreshRegistered"
        case .host: return "renewHost"
        case .memory: return "ram"
        case .network: return "loopback"
        case .help: return "help"
        }
    }

    func present(_ open: (String) -> Void) { open(route) }

    static func shouldOffer(enabled: Bool, available: Bool, last: Double, now: Double) -> Bool {
        enabled && available && (last <= 0 || now - last >= 86_400)
    }

    // BariStore's documented app link opens a catalog page in a-Shell.
    // Accept a validated identifier only, never a source URL or a command.
    static func catalog(_ id: String) -> URL? {
        guard id.utf8.count <= 255, id.contains("."),
              id.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                  !$0.isEmpty && $0.utf8.allSatisfy { byte in
                      (65...90).contains(byte) || (97...122).contains(byte) ||
                      (48...57).contains(byte) || byte == 45
                  }
              }) else { return nil }
        let part = Data(id.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "ashell://baristore%20open%20app." + part)
    }
}

enum BloomProviderStatus: String {
    case unconfigured = "Sin configurar"
    case available = "Disponible"
    case unknown = "Vigencia desconocida"
    case pending = "Pendiente de confirmación"
    case error = "Error al abrir el destino"
    case unverified = "Resultado no verificado"
}

struct BloomProviderButton: View {
    let page: BloomProviderPage
    let title: String
    let symbol: String
    private struct Destination: Identifiable { let id: String }
    @State private var status: BloomProviderStatus?
    @State private var destination: Destination?

    init(_ page: BloomProviderPage, _ title: String, _ symbol: String) {
        self.page = page
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                guard BBSigner.current == .bari, BBSigner.supported else {
                    status = .unconfigured
                    return
                }
                page.present { route in
                    destination = Destination(id: route)
                    status = .pending
                }
            } label: {
                Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("bloombox.provider." + page.id)
            .fullScreenCover(item: $destination, onDismiss: {
                status = [BloomProviderPage.localIPA, .renewal, .host, .memory].contains(page) ? .unverified : nil
            }) { target in
                BBSigningPanel(route: target.id).ignoresSafeArea()
            }
            if let status {
                Text(status.rawValue).font(.caption).foregroundStyle(.secondary)
                if status == .unverified && (page == .renewal || page == .host) {
                    Text("Comprueba la nueva fecha en My Apps o en el perfil instalado.").font(.caption)
                }
            }
        }
    }
}

struct BloomConnectionHelp: View {
    @State private var monitor: NWPathMonitor?
    @State private var summary = "Comprobando la red…"
    var body: some View {
        BloomSettingsForm {
            Section("Conexión") {
                Label(summary, systemImage: "network")
                Text("VPN local sin verificar. Comprueba que esté conectada en iOS.")
                BloomProviderButton(.network, "Revisar VPN local", "link")
            }
            Section("Renovación") {
                Text("Con Wi-Fi, mantén la VPN local activa. Con datos móviles, abre Mis aplicaciones y elige Refresh all. Si BariStore lo pide, activa el modo avión, pulsa Check y desactívalo cuando te lo indique.")
                Text("Si la pantalla no abre, entra en BariStore → Options → Help.")
                BloomProviderButton(.help, "Ayuda de BariStore", "questionmark.circle")
            }
        }
        .navigationTitle("Diagnóstico de conexión")
        .onAppear {
            let observer = NWPathMonitor()
            observer.pathUpdateHandler = { path in
                let value = path.status != .satisfied ? "Sin conexión" :
                    path.usesInterfaceType(.wifi) ? "Wi-Fi disponible" :
                    path.usesInterfaceType(.cellular) ? "Datos móviles disponibles" : "Red disponible"
                DispatchQueue.main.async { summary = value }
            }
            monitor = observer
            observer.start(queue: DispatchQueue(label: "BloomBox.ConnectionHelp"))
        }
        .onDisappear { monitor?.cancel(); monitor = nil }
    }
}

struct BloomCatalogPageLink: View {
    let url: URL
    @Environment(\.openURL) private var openURL
    @State private var status: BloomProviderStatus?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button("Ver ficha en BariStore · a-Shell") {
                status = .pending
                openURL(url) { accepted in
                    status = accepted ? .unverified : .error
                }
            }
            .accessibilityIdentifier("bloombox.provider.catalog")
            Text("Requiere BariStore en a-Shell y una fuente con esta app. Verifica el editor y la versión en la ficha.")
                .font(.caption)
            if let status {
                Text(status.rawValue).font(.caption.bold())
                if status == .error { Text("Abre BariStore y busca la app en tu fuente.").font(.caption) }
            }
        }
    }
}

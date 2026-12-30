import Foundation
import SwiftUI

// This preference routes UI only. It is never permission to use an identity.
enum BBSigner: String, CaseIterable, Identifiable {
    case bari, side
    static let key = "BloomBox.Signing.Provider.v1"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bari: return BloomBoxL10n.isEnglish ? "BariStore (Recommended)" : "BariStore (Recomendado)"
        case .side: return "SideStore (Legacy)"
        }
    }
    static var supported: Bool {
        if #available(iOS 17.4, *) { return true }
        return false
    }
    static var saved: Self? {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:))
    }
    // Before explicit consent, existing installations keep their original routes.
    static var current: Self { saved ?? .side }
    static func choose(_ signer: Self) {
        UserDefaults.standard.set(signer.rawValue, forKey: key)
    }
}

struct BBSignerChoices: View {
    @Binding var selection: BBSigner
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(BBSigner.allCases) { option in
                Button {
                    selection = option
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selection == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Color.accentColor)
                        Text(option.title).foregroundStyle(.primary)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(option == .bari && !BBSigner.supported)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
                .accessibilityIdentifier("bloombox.signer." + option.rawValue)
            }
            Text(BBSigner.supported
                ? "Se usará para nuevas instalaciones en iOS. Las apps existentes se renuevan con su firmador original. Cambiar esta opción conserva los certificados y la firma sin JIT."
                : "BariStore requiere iOS 17.4 o posterior.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct BBSignerSettings: View {
    @AppStorage(BBSigner.key) private var choice = ""
    @State private var explainReuse = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Firmador", systemImage: "signature").font(.headline)
            if choice.isEmpty {
                Text("Elige el firmador que quieres usar. Mientras tanto se conserva el modo anterior.")
                    .font(.callout)
            }
            BBSignerChoices(selection: Binding(
                get: { BBSigner(rawValue: choice) ?? .side },
                set: { next in
                    guard choice != next.rawValue else { return }
                    choice = next.rawValue
                    explainReuse = true
                }))
            if explainReuse {
                Text(choice == BBSigner.bari.rawValue
                    ? "BariStore usará su certificado si sigue vigente. Si usabas SideStore, puedes exportar su P12 protegido y abrir Reutilizar un certificado P12 en Firmas con la misma cuenta de Apple."
                    : "SideStore mantiene su certificado local. Si ya tienes un P12 de la misma cuenta, puedes importarlo antes de firmar. La identidad sin JIT sigue aparte.")
                    .font(.callout)
                Button("Entendido") { explainReuse = false }.font(.footnote)
            }
            NavigationLink {
                BloomSignSigningAssetsView(transferOnly: true)
            } label: {
                Label("Importar o exportar P12 de SideStore", systemImage: "key")
            }
            if choice == BBSigner.bari.rawValue {
                Divider()
                BBSigningAccess()
                NavigationLink("Apps y certificados anteriores · SideStore") {
                    Form {
                        NavigationLink("Apps de SideStore") { BloomSignNativeAppsView(showAdvancedActions: true) }
                        NavigationLink("Certificados de SideStore") { BloomSignManagementView(certificates: true) }
                    }.navigationTitle("SideStore")
                }
            }
        }.padding(16)
    }
}

struct BBPanelLink: View {
    let title, icon, route: String
    @State private var presented = false
    init(_ title: String, _ icon: String, _ route: String) {
        self.title = title
        self.icon = icon
        self.route = route
    }
    var body: some View {
        Button { presented = true } label: {
            Label(title, systemImage: icon)
        }
        .fullScreenCover(isPresented: $presented) { BBSigningPanel(route: route).ignoresSafeArea() }
    }
}

struct BBBariTools: View {
    var body: some View {
        Form {
            Section("Firmas") {
                BBSigningAccess()
                BBPanelLink("Mis apps y actualizaciones", "square.grid.2x2", "apps")
                BBPanelLink("Opciones de instalación", "slider.horizontal.3", "install")
                BBPanelLink("Repositorios", "shippingbox", "sources")
                BBPanelLink("Almacenamiento de BariStore", "externaldrive", "storage")
            }
            Section("Cuenta y dispositivos") {
                BBPanelLink("Apple ID y equipos", "person.crop.circle", "account")
                BBPanelLink("Certificados de Apple", "key", "certs")
                BBPanelLink("Certificados y perfiles propios", "doc.badge.gearshape", "enterprises")
                BBPanelLink("Identificadores de apps", "list.number", "appids")
                BBPanelLink("Emparejamiento", "network", "pairing")
                BBPanelLink("VPN local", "link", "loopback")
                BBPanelLink("Anisette", "server.rack", "anisette")
            }
            Section("SideStore (Legacy)") {
                NavigationLink("Renovar apps registradas por SideStore") {
                    BloomSignNativeAppsView(showAdvancedActions: true)
                }
                Text("Solo se renuevan desde su firmador. Revisa el identificador si tienes la misma app en ambos registros.")
                    .font(.footnote)
            }
        }.navigationTitle("BariStore")
    }
}

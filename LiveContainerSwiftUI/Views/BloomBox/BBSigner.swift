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
    var compact = false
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
            if !compact || !BBSigner.supported {
                Text(BBSigner.supported
                    ? "Se usará para nuevas instalaciones en iOS. Las apps existentes se renuevan con su firmador original. Cambiar esta opción conserva los certificados y la firma sin JIT."
                    : "BariStore requiere iOS 17.4 o posterior.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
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
                Text("Cada firmador conserva su certificado. Cambiar esta opción no revoca certificados ni cambia la firma sin JIT.")
                    .font(.callout)
                Button("Entendido") { explainReuse = false }.font(.footnote)
            }
            Divider()
            if choice == BBSigner.bari.rawValue {
                BBSigningAccess()
            } else {
                SideStoreLink("Abrir SideStore", "app", .apps)
            }
            NavigationLink("Gestionar apps y firmas") { BBSignerTools() }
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
        BloomSettingsForm {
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
        }.navigationTitle("BariStore")
    }
}

struct SideStoreLink: View {
    let title, icon: String
    let destination: BloomBoxAccountPolicy.Destination
    @State private var opening = false
    @State private var errorText = ""
    @State private var showError = false

    init(_ title: String, _ icon: String, _ destination: BloomBoxAccountPolicy.Destination) {
        self.title = title
        self.icon = icon
        self.destination = destination
    }

    var body: some View {
        Button {
            guard !opening else { return }
            opening = true
            Task { @MainActor in
                defer { opening = false }
                do {
                    try await BloomBoxAppleAccount.open(mode: destination.rawValue)
                } catch {
                    errorText = error.localizedDescription
                    showError = true
                }
            }
        } label: {
            Label(title, systemImage: icon)
        }
        .disabled(opening)
        .accessibilityIdentifier("bloombox.sidestore." + destination.rawValue)
        .alert("SideStore", isPresented: $showError) {} message: { Text(errorText) }
    }
}

struct BBSignerTools: View {
    @AppStorage(BBSigner.key) private var choice = ""
    var body: some View {
        if choice == BBSigner.bari.rawValue {
            BBBariTools()
        } else {
            BloomSettingsForm {
                Section("Apps y firma") {
                    SideStoreLink("Mis apps y renovación", "arrow.clockwise", .apps)
                    SideStoreLink("Repositorios", "shippingbox", .sources)
                    SideStoreLink("Personalizar instalación y firma", "slider.horizontal.3", .customizations)
                    SideStoreLink("Preferencias de renovación", "clock", .renewal)
                    SideStoreLink("Respaldos", "externaldrive", .backups)
                }
                Section("Cuenta y dispositivos") {
                    SideStoreLink("Iniciar sesión", "person.crop.circle", .signin)
                    SideStoreLink("Cuenta y ajustes", "gearshape", .manage)
                    SideStoreLink("Certificados", "key", .certificates)
                    SideStoreLink("Perfiles", "doc", .profiles)
                    SideStoreLink("Dispositivos y App IDs", "iphone", .devices)
                }
                Section("Conexión") {
                    SideStoreLink("Emparejamiento", "link", .pairing)
                    SideStoreLink("Anisette", "server.rack", .anisette)
                    SideStoreLink("VPN local", "network", .connection)
                    SideStoreLink("Descubrimiento de red", "wifi", .discovery)
                    SideStoreLink("Servidor JIT", "bolt", .jit)
                    SideStoreLink("Diagnóstico", "stethoscope", .diagnostics)
                }
            }.navigationTitle("SideStore")
        }
    }
}

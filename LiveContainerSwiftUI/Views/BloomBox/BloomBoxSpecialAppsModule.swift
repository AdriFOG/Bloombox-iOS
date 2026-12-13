import SwiftUI

/// Entry points for guest apps that BloomBox already integrates with.
/// Do not create a second Android filesystem, signing engine, or guest launcher.
struct BloomBoxSpecialAppsModule: View {
    // Host-specific checks and destinations arrive from the existing
    // Modules panel. This view never reads a guest, signer or its files.
    enum HuskStatus {
        case missing, locked, available
    }

    let sideStoreAvailable: Bool
    let signingToolsAvailable: Bool
    let huskStatus: HuskStatus
    let openSideStore: () -> Void
    let sideStoreConnection: () -> AnyView
    let sideStoreCertificates: () -> AnyView
    let jitlessDiagnostics: () -> AnyView
    let huskSettings: () -> AnyView

    @State private var showingHuskFiles = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Apps especiales", systemImage: "square.stack.3d.up")
                        .font(.title2.bold())
                    Text("Herramientas para apps con integración propia en BloomBox.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    appHeading("SideStore", symbol: "arrow.down.app.fill", tint: .orange,
                               status: sideStoreAvailable ? "Disponible" : "No disponible")
                    if sideStoreAvailable {
                        specialButton(
                            "Abrir SideStore",
                            subtitle: "Instalaciones, certificados y renovación",
                            symbol: "arrow.up.forward.app"
                        ) {
                            openSideStore()
                        }
                        if signingToolsAvailable {
                            separator
                            NavigationLink(destination: sideStoreConnection()) {
                                specialRow("Conexión y pairing",
                                           subtitle: "VPN local, Clash Mi y emparejamiento",
                                           symbol: "network")
                            }
                            separator
                            NavigationLink(destination: sideStoreCertificates()) {
                                specialRow("Certificados y firma",
                                           subtitle: "Certificados administrados por BloomBox",
                                           symbol: "checkmark.seal")
                            }
                        } else {
                            Text("La configuración de firma no está disponible en esta instalación.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 7)
                        }
                        separator
                        NavigationLink(destination: jitlessDiagnostics()) {
                            specialRow("Diagnóstico JIT-less",
                                       subtitle: "Comprobar instalación y permisos",
                                       symbol: "waveform.path.ecg")
                        }
                    } else {
                        Text("SideStore no está integrado en esta instalación de BloomBox.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    appHeading("Husk", symbol: "gamecontroller.fill", tint: .green,
                               status: huskStatus == .missing ? "No instalado" :
                                        (huskStatus == .locked ? "Bloqueado" : "Detectado"))

                    specialButton(
                        "Administrador de archivos Android",
                        subtitle: "Juegos, carpetas compartidas, datos y OBB",
                        symbol: "folder.badge.gearshape"
                    ) {
                        showingHuskFiles = true
                    }
                    .disabled(huskStatus == .locked)
                    .accessibilityHint(huskStatus == .locked
                                       ? "Desbloquea Husk en BloomBox para acceder a sus archivos"
                                       : "Abre el administrador de archivos de Husk")
                    .accessibilityIdentifier("bloombox.modules.special.husk.files")

                    if huskStatus == .available {
                        separator
                        NavigationLink(destination: huskSettings()) {
                            specialRow("Ajustes de Husk",
                                       subtitle: "Contenedores, JIT, orientación y permisos",
                                       symbol: "slider.horizontal.3")
                        }
                        .accessibilityIdentifier("bloombox.modules.special.husk.settings")
                    } else {
                        Text(huskStatus == .locked
                             ? "Desbloquea Husk en BloomBox para administrar sus archivos y ajustes."
                             : "El administrador te mostrará cómo instalar Husk si aún no lo tienes.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                }

                Text("Estas opciones reutilizan los gestores existentes. Solo se muestran archivos y funciones a los que Bloombox tiene acceso.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(BloomBoxProfileThemeBackdrop())
        .navigationTitle("Apps especiales")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingHuskFiles) {
            BloomBoxAndroidFilesView()
        }
    }

    private func appHeading(_ title: String, symbol: String, tint: Color, status: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(BloomBoxL10n.t(title))
                .font(.title3.bold())
            Spacer(minLength: 4)
            Text(BloomBoxL10n.t(status))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 5)
    }

    private func specialRow(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(BloomBoxL10n.t(title))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(BloomBoxL10n.t(subtitle))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func specialButton(_ title: String, subtitle: String, symbol: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            specialRow(title, subtitle: subtitle, symbol: symbol)
        }
        .buttonStyle(.plain)
    }

    private var separator: some View {
        Divider().opacity(0.35).padding(.leading, 40)
    }
}

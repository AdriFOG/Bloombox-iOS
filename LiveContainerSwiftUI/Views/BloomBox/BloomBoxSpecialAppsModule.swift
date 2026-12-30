import SwiftUI

/// Entry points for guest apps that BloomBox already integrates with.
/// Do not create a second Android filesystem, signing engine, or guest launcher.
struct BloomBoxSpecialAppsModule: View {
    // Host-specific checks and destinations arrive from the existing
    // Modules panel. This view never reads a guest, signer or its files.
    enum HuskStatus {
        case missing, locked, available
    }

    enum RetroArchStatus {
        case missing, locked, duplicate, available

        var label: String {
            switch self {
            case .missing: return BloomBoxL10n.pick("No instalado", "Not installed", useEnglish: BloomBoxL10n.isEnglish)
            case .locked: return BloomBoxL10n.pick("Bloqueado", "Locked", useEnglish: BloomBoxL10n.isEnglish)
            case .duplicate: return BloomBoxL10n.isEnglish ? "Multiple copies" : "Varias copias"
            case .available: return BloomBoxL10n.pick("Detectado", "Detected", useEnglish: BloomBoxL10n.isEnglish)
            }
        }
    }

    let sideStoreAvailable: Bool
    let signingToolsAvailable: Bool
    let huskStatus: HuskStatus
    let openSideStore: () -> Void
    let sideStoreConnection: () -> AnyView
    let sideStoreCertificates: () -> AnyView
    let jitlessDiagnostics: () -> AnyView
    let huskSettings: () -> AnyView
    let retroArchStatus: RetroArchStatus
    let openRetroArch: @MainActor () async throws -> Void
    let retroArchSettings: () -> AnyView

    @State private var showingHuskFiles = false
    @State private var openingRetroArch = false
    @State private var retroArchError: String?

    private func retroText(_ spanish: String, _ english: String) -> String {
        BloomBoxL10n.pick(spanish, english, useEnglish: BloomBoxL10n.isEnglish)
    }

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
                    if BBSigner.current == .bari {
                        appHeading("BariStore", symbol: "signature", tint: .indigo, status: "Firmador elegido")
                        BBSigningAccess()
                        NavigationLink("Herramientas de firma") { BBBariTools() }
                        NavigationLink("Diagnóstico JIT-less", destination: jitlessDiagnostics())
                    } else {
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

                retroArchSection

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

    private var retroArchSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            appHeading("RetroArch", symbol: "gamecontroller.fill", tint: .purple, status: retroArchStatus.label)
            switch retroArchStatus {
            case .available:
                specialButton(
                    retroText("Abrir RetroArch", "Open RetroArch"),
                    subtitle: retroText("Iniciar en el perfil actual", "Launch in the current profile"),
                    symbol: "play.fill"
                ) {
                    guard !openingRetroArch else { return }
                    openingRetroArch = true
                    Task { @MainActor in
                        defer { openingRetroArch = false }
                        do { try await openRetroArch() }
                        catch is CancellationError { }
                        catch { retroArchError = error.localizedDescription }
                    }
                }
                .disabled(openingRetroArch)
                .accessibilityIdentifier("bloombox.modules.special.retroarch.open")
                separator
                NavigationLink(destination: retroArchSettings()) {
                    specialRow(retroText("Ajustes de RetroArch", "RetroArch settings"),
                               subtitle: retroText("Contenedores, carpetas y permisos", "Containers, folders and permissions"),
                               symbol: "slider.horizontal.3")
                }
                .disabled(openingRetroArch)
                .accessibilityIdentifier("bloombox.modules.special.retroarch.settings")
                retroArchHelp(retroText(
                    "Si aún no configuraste las carpetas de este contenedor, al iniciar se comparte ROMs con lectura y escritura. RetroArch puede editar y borrar archivos de esa carpeta. Puedes cambiarlo en Carpetas compartidas.",
                    "If this container’s folders aren’t configured yet, launching shares ROMs with read and write access. RetroArch can edit and delete files there. You can change this under Shared Folders."
                ))
            case .missing:
                retroArchHelp(retroText("Instala RetroArch como app invitada para abrirlo desde aquí.",
                                        "Install RetroArch as a guest app to open it here."))
            case .locked:
                retroArchHelp(retroText("Desbloquea RetroArch antes de abrirlo o gestionar sus ajustes.",
                                        "Unlock RetroArch before opening it or managing its settings."))
            case .duplicate:
                retroArchHelp(retroText("Hay más de una copia visible. Abre o administra la que quieras desde Tus aplicaciones.",
                                        "More than one copy is visible. Open or manage the one you want from Your Apps."))
            }
        }
        .alert(retroText("No se pudo abrir RetroArch", "Couldn’t open RetroArch"),
               isPresented: Binding(get: { retroArchError != nil }, set: { if !$0 { retroArchError = nil } })) {
            Button(retroText("Aceptar", "OK"), role: .cancel) { retroArchError = nil }
        } message: {
            Text(verbatim: retroArchError ?? "")
        }
    }

    private func retroArchHelp(_ message: String) -> some View {
        Text(verbatim: message).font(.footnote).foregroundStyle(.secondary).padding(.vertical, 8)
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

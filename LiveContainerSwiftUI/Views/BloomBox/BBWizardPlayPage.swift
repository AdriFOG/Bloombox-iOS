import SwiftUI

/// A pairing record alone never proves that JIT is active.
struct BBWizardPlayPage: View {
    enum Page {
        case performance
        case summary(launcher: String, provider: String, deferred: Bool)
    }

    let page: Page
    let preview: Bool
    let english: Bool
    let accent: Color
    let ink: Color
    let paired: Bool
    let ramConfirmed: Bool
    let ramDetail: String
    let openJIT: () -> Void
    let openRAM: () -> Void
    let back: () -> Void
    let next: () -> Void
    let guide: () -> Void

    private func words(_ es: String, _ en: String) -> String {
        BloomBoxL10n.pick(es, en, useEnglish: english)
    }

    private var jitState: String {
        if preview { return words("Vista previa", "Preview") }
        return paired
            ? words("Emparejado · Se comprueba al abrir el juego", "Paired · Checked at game launch")
            : words("Sin verificar", "Not verified")
    }

    private var ramState: String {
        if preview { return words("Vista previa", "Preview") }
        return ramConfirmed ? words("Permiso confirmado", "Permission confirmed") : ramDetail
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch page {
                case .performance:
                    header("03 / 05", words("Mejora el rendimiento", "Improve performance"),
                           words("Si tu juego no pide estas opciones, puedes continuar y volver después desde Módulos.",
                                 "If your game doesn't ask for these options, continue and come back later in Modules."))
                    card("JIT", symbol: "bolt.fill", color: .purple,
                         detail: words("Algunos emuladores lo necesitan para arrancar o ir más rápido. El JIT integrado requiere Modo desarrollador y LocalDevVPN.",
                                       "Some emulators need this to start or run faster. Built-in JIT requires Developer Mode and LocalDevVPN."),
                         status: jitState, button: paired ? words("Revisar JIT", "Review JIT") : words("Configurar JIT", "Set up JIT"),
                         id: "jit", action: openJIT)
                    card("RAM+", symbol: "memorychip.fill", color: .teal,
                         detail: words("Permite usar más memoria en dispositivos compatibles. Puede ayudar si el juego se cierra al cargar. No desinstales BloomBox.",
                                       "Allows more memory on supported devices. It can help if a game closes while loading. Keep BloomBox installed."),
                         status: ramState, button: ramConfirmed ? words("Ver detalles", "View details") : words("Configurar RAM+", "Set up RAM+"),
                         id: "ram", action: openRAM)
                    primary(words("Continuar", "Continue"), id: "validation.finish")
                case let .summary(launcher, provider, deferred):
                    header("05 / 05", words("¡A jugar!", "Let's play!"),
                           words("Abre tu biblioteca o añade tu primer juego. Si necesita algo más, revisa Módulos.",
                                 "Open your library or add your first game. Check Modules if it needs anything else."))
                    VStack(alignment: .leading, spacing: 16) {
                        Label(launcher, systemImage: "gamecontroller.fill")
                        Label(words("Firmador elegido · ", "Selected signer · ") + provider, systemImage: "signature")
                        if deferred {
                            Text(words("Configúralo cuando quieras en Ajustes → Configuración avanzada → Firmador.",
                                       "Set it up anytime in Settings → Advanced Settings → Signer."))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Divider()
                        Label("JIT · " + jitState, systemImage: "bolt.fill")
                        Label("RAM+ · " + ramState, systemImage: "memorychip.fill")
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    primary(preview ? words("Cerrar prueba", "Close preview") : words("Comenzar a jugar", "Start playing"), id: "finish")
                    if !preview {
                        Button(action: guide) {
                            Label(words("Ver guía rápida", "Show quick tour"), systemImage: "map")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityIdentifier("bloombox.wizard.guide")
                    }
                }
                Button(words("Atrás", "Back"), action: back)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("bloombox.wizard.back")
            }
            .padding(22).frame(maxWidth: 550).frame(maxWidth: .infinity)
        }
    }

    private func header(_ step: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("BloomBox", systemImage: "sparkle")
                Spacer()
                Text(step).monospacedDigit()
            }.font(.caption.bold()).foregroundStyle(.secondary)
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func primary(_ title: String, id: String) -> some View {
        Button(action: next) {
            Text(title).font(.headline).foregroundStyle(ink)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bloombox.wizard." + id)
    }

    private func card(_ title: String, symbol: String, color: Color, detail: String,
                      status: String, button: String, id: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(title).font(.title2.bold())
            } icon: {
                Image(systemName: symbol).foregroundStyle(color)
                    .frame(width: 36, height: 36).background(color.opacity(0.15), in: Circle())
            }
            Text(detail).font(.subheadline)
            Text(status).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                .accessibilityIdentifier("bloombox.wizard." + id + ".status")
            Button(action: action) {
                HStack {
                    Text(button).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(color)
                }
                .padding(.horizontal, 16).frame(minHeight: 46)
                .background(color.opacity(0.14), in: Capsule())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(preview)
            .accessibilityIdentifier("bloombox.wizard." + id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(17).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(color.opacity(0.25)))
    }
}

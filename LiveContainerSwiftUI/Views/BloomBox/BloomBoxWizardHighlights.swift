import SwiftUI

/// Optional feature tour from the experience screen.
/// All graphics are native SF Symbols and shapes, with no remote artwork.
struct BloomBoxWizardHighlightsView: View {
    let accentHex: String
    let onBack: () -> Void
    let onNext: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults)
    private var language = "system"
    @State private var appeared = false

    private var spanish: Bool {
        language == "es" || (language == "system" &&
                            (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es"))
    }
    private var ink: Color {
        scheme == .dark ? .white : Color(red: 0.13, green: 0.13, blue: 0.21)
    }
    private var accent: Color { BloomBoxWizardPalette.color(accentHex) }
    private var background: Color {
        scheme == .dark ? Color(red: 0.042, green: 0.045, blue: 0.063)
                        : Color(red: 0.977, green: 0.973, blue: 0.985)
    }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            RadialGradient(colors: [accent.opacity(0.16), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 470)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            BloomBoxWizardAmbientSymbols(isDark: scheme == .dark, accentHex: accentHex)
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            VStack(spacing: 14) {
                HStack {
                    Label("BloomBox", systemImage: "sparkle")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Spacer()
                    Text("04 / 05")
                        .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                }
                .foregroundStyle(ink.opacity(0.7))
                .padding(.horizontal, 28)
                .padding(.top, 20)

                Spacer(minLength: 3)

                VStack(spacing: 9) {
                    Text(BloomBoxL10n.pick("Todo en un solo lugar", "Everything in one place", useEnglish: !spanish))
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                        .multilineTextAlignment(.center)
                    Text(BloomBoxL10n.pick("Estas son algunas de las cosas que hacen especial a BloomBox.", "Here's what makes BloomBox yours.", useEnglish: !spanish))
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(ink.opacity(0.61))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 25)

                VStack(spacing: 12) {
                    featureCard(symbol: "square.grid.2x2.fill",
                                title: BloomBoxL10n.pick("Tu escritorio", "Your home", useEnglish: !spanish),
                                detail: BloomBoxL10n.pick("Widgets vivos, temas y fondos animados", "Living widgets, themes and animated wallpapers", useEnglish: !spanish),
                                color: accent, index: 0)
                    featureCard(symbol: "gamecontroller.fill",
                                title: "GameBox",
                                detail: BloomBoxL10n.pick("Tus juegos, controles y portadas", "Games, controllers and artwork", useEnglish: !spanish),
                                color: Color(red: 0.31, green: 0.65, blue: 0.90), index: 1)
                    featureCard(symbol: "cpu.fill",
                                title: "RAM+",
                                detail: BloomBoxL10n.pick("Permiso de memoria ampliada para apps compatibles", "Increased memory limit for compatible apps", useEnglish: !spanish),
                                color: Color(red: 0.65, green: 0.44, blue: 0.91), index: 2)
                    featureCard(symbol: "bolt.fill",
                                title: "JIT",
                                detail: BloomBoxL10n.pick("Acelera apps compatibles cuando se activa", "Unlocks JIT for supported apps when enabled", useEnglish: !spanish),
                                color: Color(red: 0.97, green: 0.64, blue: 0.22), index: 3)
                    featureCard(symbol: "person.2.fill",
                                title: BloomBoxL10n.pick("Tus perfiles", "Your profiles", useEnglish: !spanish),
                                detail: BloomBoxL10n.pick("Un espacio de datos distinto por persona", "Separate app data for each person", useEnglish: !spanish),
                                color: Color(red: 0.32, green: 0.72, blue: 0.60), index: 4)
                }
                .padding(.horizontal, 25)

                Spacer(minLength: 4)

                HStack(spacing: 12) {
                    Button(action: onBack) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ink)
                            .frame(width: 60, height: 54)
                            .background(ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .accessibilityLabel(BloomBoxL10n.pick("Atrás", "Back", useEnglish: !spanish))

                    Button(action: onNext) {
                        HStack(spacing: 9) {
                            Text(BloomBoxL10n.pick("Volver", "Go back", useEnglish: !spanish))
                            Image(systemName: "arrow.right")
                        }
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(accentHex == "E5B83F" ? Color.black : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(accent, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .accessibilityIdentifier("bloombox.wizard.highlights.next")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 25)
                .padding(.bottom, 22)
            }
        }
        .onAppear { appeared = true }
    }

    private func featureCard(symbol: String, title: String, detail: String,
                             color: Color, index: Int) -> some View {
        HStack(spacing: 15) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 53, height: 53)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                .rotationEffect(.degrees(appeared && !reduceMotion ? 0 : -5))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(detail)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(ink.opacity(0.60))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color.opacity(0.55))
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ink.opacity(scheme == .dark ? 0.06 : 0.035),
                    in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23)
            .strokeBorder(color.opacity(0.16), lineWidth: 1))
        .offset(y: appeared || reduceMotion ? 0 : CGFloat(12 + index * 3))
        .opacity(appeared ? 1 : 0.15)
        .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.78)
            .delay(Double(index) * 0.08), value: appeared)
    }
}

/// Live checks with a direct route to the existing RAM+ and JIT setup screens.
/// Pairing is not the same as a successful JIT attach, so it never claims JIT is active.
struct BloomBoxWizardValidationView: View {
    let page: BBWizardPlayPage.Page
    let accentHex: String
    let isPreview: Bool
    let onBack: () -> Void
    let onFinish: () -> Void
    let onGuide: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var ram = BloomBoxRAMPlus.shared
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults)
    private var language = "system"
    @AppStorage("LCJITEnablerType", store: LiveContainerPreferencesAdapter.defaults)
    private var jitProvider = 0
    @State private var hasPairing = false
    @State private var showRAM = false
    @State private var showJIT = false

    private var spanish: Bool {
        language == "es" || (language == "system" &&
                            (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es"))
    }
    private var accent: Color { BloomBoxWizardPalette.color(accentHex) }
    private var jitConfigured: Bool {
        jitProvider == JITEnablerType.BuiltIn.rawValue && hasPairing
    }

    var body: some View {
        BBWizardPlayPage(page: page, preview: isPreview, english: !spanish,
                         accent: accent, ink: BloomBoxProfileTheme.ink(for: accentHex),
                         paired: !isPreview && jitConfigured,
                         ramConfirmed: !isPreview && ram.validation.confirmed,
                         ramDetail: spanish ? ram.status : BloomBoxL10n.pick("Permiso sin confirmar", "Permission not confirmed", useEnglish: true),
                         openJIT: { if !isPreview { showJIT = true } },
                         openRAM: { if !isPreview { showRAM = true } },
                         back: onBack, next: onFinish, guide: onGuide)
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { phase in
            if phase == .active { refresh() }
        }
        .sheet(isPresented: $showRAM, onDismiss: refresh) {
            NavigationView {
                BloomBoxRAMPlusView {
                    BloomBoxAppleAccount.openGuest()
                }
                .navigationTitle("RAM+")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(BloomBoxL10n.pick("Listo", "Done", useEnglish: !spanish)) { showRAM = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $showJIT, onDismiss: refresh) {
            BloomBoxJITSetup()
        }
    }

    private func refresh() {
        guard !isPreview else { return }
        ram.refresh()
        hasPairing = BloomBoxJITPairingStorage().hasRecord
    }
}

import SwiftUI
import PhotosUI
import UIKit

/// Full first-launch wizard; preview goes through the same pages but never
/// writes profile/container metadata and never marks onboarding complete.
struct BloomBoxWizardFlowView: View {
    let isPreview: Bool
    let onFinish: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var page = 0
    @State private var signer = BBSigner.saved ?? (BBSigner.supported ? BBSigner.bari : .side)
    @State private var signerConfirmed = false
    @State private var name = ""
    @State private var accentHex = BloomBoxProfileStore.active.accentHex
    @State private var photo: UIImage?
    @State private var selectedTheme = "KirbyPink"
    @State private var selectedLauncher = "minimal"
    @State private var autoGameBox = false
    @State private var restoredCheckpoint = false
    @State private var renewal = true
    @State private var automaticUpdates = true
    @State private var wifi = true
    @State private var importantAlerts = true
    @State private var safeCleanup = true
    @State private var experimental = false
    @State private var showBloomCatalog = true
    @State private var showAccretionCatalog = false
    @State private var externalAcknowledged = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch page {
            case 0:
                BloomBoxWizardWelcomeView(
                    isPreview: isPreview, accentHex: accentHex,
                    onFinish: { forward(to: 1) },
                    onClosePreview: onFinish
                )
            case 1:
                BloomBoxProfileEditorView(
                    name: $name, accentHex: $accentHex, photo: $photo,
                    isPreview: isPreview, isWizardPage: true, isEditing: false,
                    onBack: { forward(to: 0) },
                    onContinue: { completeProfile() }
                )
            case 2:
                if !signerConfirmed {
                    signerPage
                } else if signer == .bari {
                    ScrollView {
                        VStack(spacing: 22) {
                            Image(systemName: "lock.shield.fill").font(.largeTitle)
                            Text("Configura BariStore").font(.title.bold())
                            Text("En el panel protegido puedes emparejar el iPhone, iniciar sesión con Apple ID, verificar el código o importar un certificado. Puedes hacerlo después en Ajustes → Firmador.")
                            BBSigningAccess().disabled(isPreview)
                            Button("Continuar") { forward(to: 3) }.buttonStyle(.borderedProminent)
                            Button("Cambiar firmador") { signerConfirmed = false }
                        }.padding(24)
                    }
                } else {
                    BloomBoxAppleAccountView(accentHex: accentHex, isPreview: isPreview,
                        onBack: { signerConfirmed = false }, onNext: { forward(to: 3) })
                }
            case 3:
                BloomBoxWizardHighlightsView(
                    accentHex: accentHex,
                    onBack: { forward(to: 2) },
                    onNext: { forward(to: 4) }
                )
            case 4:
                BloomBoxWizardValidationView(
                    accentHex: accentHex, isPreview: isPreview,
                    onBack: { forward(to: 3) },
                    onFinish: { forward(to: 5) }
                )
            case 5:
                BloomBoxWizardThemeChoiceView(
                    selectedID: $selectedTheme, accentHex: accentHex,
                    isPreview: isPreview,
                    onBack: { forward(to: 4) },
                    onFinish: { forward(to: 6) }
                )
            case 6:
                automationPage
            case 7:
                BBWizardStoreChoice(bloom: $showBloomCatalog, accretion: $showAccretionCatalog,
                                    acknowledged: $externalAcknowledged, isPreview: isPreview,
                                    tint: BloomBoxWizardPalette.color(accentHex),
                                    onBack: { forward(to: 6) }, onNext: { forward(to: 8) })
            default:
                BloomBoxWizardLauncherChoiceView(
                    selection: $selectedLauncher, autoGameBox: $autoGameBox, accentHex: accentHex,
                    onBack: { forward(to: 7) },
                    onFinish: {
                        if !isPreview {
                            // Save the theme and profile before the launcher mode.
                            // Pre-existing installs are not changed by wizard previews.
                            let defaults = LiveContainerPreferencesAdapter.defaults
                            defaults.set(selectedTheme, forKey: BloomBoxBundledThemes.chosenKey)
                            BloomBoxProfileStore.finishInitialSetup(
                                name: name, accentHex: accentHex, image: photo)
                            BloomBoxLaunchPreferences.setPreferredMode(
                                selectedLauncher, profileID: BloomBoxUserProfile.primaryID,
                                defaults: defaults)
                            BloomBoxLaunchPreferences.setAutoGameBox(autoGameBox, profileID: BloomBoxUserProfile.primaryID, defaults: defaults)
                            defaults.set(
                                BloomBoxLaunchPreferences.runtimeMode(for: selectedLauncher),
                                forKey: BloomBoxLaunchPreferences.sessionKey)
                            BBExternalStoreConsent.finishWizard(bloom: showBloomCatalog, accretion: showAccretionCatalog,
                                                                acknowledged: externalAcknowledged, preview: isPreview)
                            let standard = UserDefaults.standard
                            standard.set(signer == .side && renewal, forKey: BloomBoxAutomaticPolicy.renewalKey)
                            standard.set(signer == .side && automaticUpdates, forKey: BloomBoxAutomaticPolicy.installKey)
                            standard.set(importantAlerts, forKey: BloomBoxAutomaticPolicy.alertsKey)
                            standard.set(safeCleanup, forKey: BloomBoxAutomaticPolicy.cleanupKey)
                            let updater = BloomBoxUpdater.shared
                            updater.autoInstallStable = signer == .side && automaticUpdates
                            updater.autoDownload = automaticUpdates
                            updater.wifiOnly = wifi
                            updater.notifyBeta = experimental
                            updater.notifyNightly = experimental
                            if importantAlerts {
                                Task { await updater.requestNotifications() }
                            }
                            defaults.removeObject(forKey: BloomBoxAccountPolicy.resumeKey)
                        }
                        onFinish()
                    }
                )
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: page)
        .onAppear { restoreAccountCheckpoint() }
    }

    private var signerPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "signature").font(.largeTitle)
                Text("¿Con qué quieres firmar tus apps?").font(.title.bold())
                Text("BariStore usa un panel protegido. SideStore conserva el flujo anterior.")
                BBSignerChoices(selection: $signer)
                Button {
                    if !isPreview {
                        BBSigner.choose(signer)
                        if signer == .bari {
                            renewal = false
                            automaticUpdates = false
                        }
                    }
                    signerConfirmed = true
                } label: {
                    Text("Continuar").frame(maxWidth: .infinity, minHeight: 40)
                }.buttonStyle(.borderedProminent)
                Button("Atrás") { forward(to: 1) }
            }.padding(24)
        }
    }

    private var automationPage: some View {
        let en = BloomBoxL10n.isEnglish
        let tint = BloomBoxWizardPalette.color(accentHex)
        return ZStack {
            RadialGradient(colors: [tint.opacity(0.15), .clear], center: .topLeading, startRadius: 0, endRadius: 480).ignoresSafeArea()
            BloomBoxWizardAmbientSymbols(isDark: scheme == .dark, accentHex: accentHex).ignoresSafeArea().allowsHitTesting(false)
            ScrollView {
                VStack(spacing: 18) {
                    HStack { Spacer(); Text("07 / 09").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    Image(systemName: "sparkles").font(.system(size: 52)).foregroundStyle(tint)
                    Text(BloomBoxL10n.pick("Haz que BloomBox trabaje por ti", "Let BloomBox work for you", useEnglish: en))
                        .font(.system(size: 29, weight: .bold, design: .rounded)).multilineTextAlignment(.center)
                    Text(BloomBoxL10n.pick("Configúralo una vez y disfruta de tus aplicaciones.", "Set it up once and enjoy your apps.", useEnglish: en))
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    VStack(spacing: 16) {
                        if signer == .bari {
                            Label("Renueva tus apps desde Firmas → Renovar. Mantén abierto el panel hasta que termine.", systemImage: "arrow.clockwise")
                        } else {
                        automationToggle(BloomBoxL10n.pick("Renovación automática", "Automatic renewal", useEnglish: en), BloomBoxL10n.pick("Renueva BloomBox con la VPN de firma activa.", "Refresh BloomBox when its signature needs renewal.", useEnglish: en), "arrow.clockwise", $renewal)
                        Divider()
                        automationToggle(BloomBoxL10n.pick("Actualizaciones automáticas", "Automatic updates", useEnglish: en), BloomBoxL10n.pick("Descarga versiones estables y solicita su instalación.", "Download stable updates and request installation.", useEnglish: en), "arrow.down.circle", $automaticUpdates)
                        Divider()
                        }
                        automationToggle(BloomBoxL10n.pick("Solo mediante Wi-Fi", "Wi-Fi only", useEnglish: en), BloomBoxL10n.pick("Evita usar datos móviles para actualizar.", "Avoid using mobile data for updates.", useEnglish: en), "wifi", $wifi)
                        Divider()
                        automationToggle(BloomBoxL10n.pick("Notificaciones importantes", "Important notifications", useEnglish: en), BloomBoxL10n.pick("Avisos de firma y actualizaciones, con permiso de iOS.", "Signing and update alerts, with iOS permission.", useEnglish: en), "bell", $importantAlerts)
                        Divider()
                        automationToggle(BloomBoxL10n.pick("Limpieza automática", "Automatic cleanup", useEnglish: en), BloomBoxL10n.pick("Elimina temporales antiguos de BloomBox sin tocar apps.", "Remove old BloomBox-owned temporary files.", useEnglish: en), "trash", $safeCleanup)
                        Divider()
                        automationToggle(BloomBoxL10n.pick("Versiones experimentales", "Experimental versions", useEnglish: en), BloomBoxL10n.pick("Recibe avisos de Beta y Nightly.", "Receive Beta and Nightly alerts.", useEnglish: en), "flask", $experimental)
                    }.padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
                    Button { forward(to: 7) } label: {
                        Text(BloomBoxL10n.pick("Continuar", "Continue", useEnglish: en)).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                    }.buttonStyle(.borderedProminent).tint(tint)
                    Button(BloomBoxL10n.pick("Atrás", "Back", useEnglish: en)) { forward(to: 5) }.font(.footnote)
                }.padding(22)
            }
        }
    }

    private func automationToggle(_ title: String, _ detail: String, _ icon: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.title3).foregroundStyle(BloomBoxWizardPalette.color(accentHex)).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.tint(BloomBoxWizardPalette.color(accentHex))
    }

    @MainActor private func completeProfile() {
        if isPreview { forward(to: 2); return }
        // Guest authentication can restart the host. Save profile and checkpoint first.
        BloomBoxProfileStore.finishInitialSetup(name: name, accentHex: accentHex, image: photo)
        let defaults = LiveContainerPreferencesAdapter.defaults
        defaults.set(true, forKey: BloomBoxAccountPolicy.resumeKey)
        defaults.synchronize()
        forward(to: 2)
    }

    @MainActor private func restoreAccountCheckpoint() {
        guard !restoredCheckpoint else { return }
        restoredCheckpoint = true
        guard !isPreview, LiveContainerPreferencesAdapter.defaults.bool(forKey: BloomBoxAccountPolicy.resumeKey),
              let profile = BloomBoxProfileStore.profiles.first(where: { $0.id == BloomBoxUserProfile.primaryID }) else { return }
        name = profile.name
        accentHex = profile.accentHex
        photo = BloomBoxProfileStore.photo(for: profile)
        signerConfirmed = BBSigner.saved != nil
        if signerConfirmed && signer == .bari {
            renewal = false
            automaticUpdates = false
        }
        page = signerConfirmed && signer == .side ? BloomBoxAccountPolicy.initialAccountPage(BloomBoxAppleAccount.state()) : 2
    }

    private func forward(to newPage: Int) {
        if !isPreview && newPage < 2 { LiveContainerPreferencesAdapter.defaults.removeObject(forKey: BloomBoxAccountPolicy.resumeKey) }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.34)) { page = newPage }
    }
}

/// Shared by the wizard's second page and "Add profile" in Experiments.
struct BloomBoxProfileEditorView: View {
    @Binding var name: String
    @Binding var accentHex: String
    @Binding var photo: UIImage?
    let isPreview: Bool
    let isWizardPage: Bool
    let isEditing: Bool
    let onBack: () -> Void
    let onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults)
    private var language = "system"
    @State private var photoPickerOpen = false
    @FocusState private var nameFocused: Bool

    private var spanish: Bool {
        language == "es" || (language == "system"
                            && (Locale.preferredLanguages.first ?? "en").hasPrefix("es"))
    }
    private var dark: Bool { colorScheme == .dark }
    private var ink: Color { dark ? .white : Color(red: 0.14, green: 0.14, blue: 0.20) }
    private var accent: Color { BloomBoxWizardPalette.color(accentHex) }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                (dark ? Color(red: 0.042, green: 0.045, blue: 0.063)
                      : Color(red: 0.977, green: 0.973, blue: 0.985))
                    .ignoresSafeArea()
                RadialGradient(colors: [accent.opacity(dark ? 0.21 : 0.12), .clear],
                               center: .top, startRadius: 5,
                               endRadius: geometry.size.height * 0.8)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                BloomBoxWizardAmbientSymbols(isDark: dark, accentHex: accentHex)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)

                ScrollView {
                    VStack(spacing: 22) {
                        HStack {
                            Label("BloomBox", systemImage: "sparkle")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                            Spacer()
                            Text("02 / 09")
                                .font(.system(size: 12, weight: .medium, design: .rounded)
                                        .monospacedDigit())
                        }
                        .foregroundStyle(ink.opacity(0.7))
                        .padding(.top, 18)

                        VStack(spacing: 8) {
                            Text(BloomBoxL10n.isBrazilianPortuguese
                                 ? (isEditing ? "Edite seu perfil" : "Escolha a foto do perfil e sua cor favorita")
                                 : spanish
                                 ? (isEditing ? "Edita tu perfil" : "Elige tu foto de perfil y tu color favorito")
                                 : (isEditing ? "Edit your profile" : "Choose your profile photo and favorite color"))
                                .font(.system(size: 27, weight: .heavy, design: .rounded))
                                .foregroundStyle(ink)
                                .multilineTextAlignment(.center)
                            Text(BloomBoxL10n.pick("Tu espacio, tu estilo.", "Your space, your style.", useEnglish: !spanish))
                                .font(.system(size: 15, weight: .medium, design: .rounded))
                                .foregroundStyle(ink.opacity(0.61))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 5)

                        Button { photoPickerOpen = true } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Circle()
                                    .fill(accent.opacity(dark ? 0.3 : 0.19))
                                    .frame(width: 162, height: 162)
                                    .overlay {
                                        Circle().stroke(accent.opacity(0.7), lineWidth: 3)
                                            .padding(4)
                                    }
                                    .overlay {
                                        if let photo {
                                            Image(uiImage: photo)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 148, height: 148)
                                                .clipShape(Circle())
                                        } else {
                                            Image(systemName: "person.crop.circle.fill")
                                                .resizable()
                                                .scaledToFit()
                                                .foregroundStyle(accent)
                                                .frame(width: 126, height: 126)
                                        }
                                    }
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 43, height: 43)
                                    .background(accent, in: Circle())
                                    .overlay(Circle().stroke(dark ? .black : .white, lineWidth: 3))
                            }
                            .frame(width: 178, height: 175)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(BloomBoxL10n.pick("Elegir foto de perfil", "Choose profile photo", useEnglish: !spanish))
                        .accessibilityIdentifier("bloombox.wizard.profile.photo")
                        .sheet(isPresented: $photoPickerOpen) {
                            BloomBoxProfilePhotoPicker(image: $photo)
                        }

                        if isEditing && photo != nil {
                            Button {
                                photo = nil
                            } label: {
                                Label(BloomBoxL10n.pick("Quitar foto", "Remove photo", useEnglish: !spanish), systemImage: "person.crop.circle.badge.xmark")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(ink.opacity(0.70))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("bloombox.profiles.edit.removePhoto")
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(BloomBoxL10n.pick("TU NOMBRE", "YOUR NAME", useEnglish: !spanish))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(ink.opacity(0.55))
                            TextField(BloomBoxL10n.pick("¿Cómo te llamas?", "What's your name?", useEnglish: !spanish), text: $name)
                                .font(.system(size: 19, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .focused($nameFocused)
                                .padding(.horizontal, 17)
                                .frame(height: 54)
                                .background(ink.opacity(dark ? 0.085 : 0.045),
                                            in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18)
                                    .strokeBorder(accent.opacity(0.22), lineWidth: 1))
                                .accessibilityIdentifier("bloombox.wizard.profile.name")
                        }

                        VStack(alignment: .leading, spacing: 14) {
                            Text(BloomBoxL10n.pick("TU COLOR FAVORITO", "YOUR FAVORITE COLOR", useEnglish: !spanish))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(ink.opacity(0.55))
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                                      count: 4), spacing: 17) {
                                ForEach(BloomBoxProfileStore.palette, id: \.self) { color in
                                    Button {
                                        nameFocused = false
                                        withAnimation(.spring(response: 0.28,
                                                              dampingFraction: 0.68)) {
                                            accentHex = color
                                        }
                                        UISelectionFeedbackGenerator().selectionChanged()
                                    } label: {
                                        Circle()
                                            .fill(BloomBoxWizardPalette.color(color))
                                            .frame(width: 46, height: 46)
                                            .overlay {
                                                if color == accentHex {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 17, weight: .heavy))
                                                        .foregroundStyle(color == "E5B83F"
                                                                         ? Color.black : Color.white)
                                                }
                                            }
                                            .padding(5)
                                            .overlay {
                                                Circle()
                                                    .strokeBorder(
                                                        color == accentHex
                                                            ? BloomBoxWizardPalette.color(color)
                                                            : ink.opacity(0.12),
                                                        lineWidth: color == accentHex ? 2.3 : 1)
                                            }
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("bloombox.wizard.profile.color.\(color)")
                                }
                            }
                            Text(BloomBoxL10n.pick("Este color acompañará tu perfil y el wizard.", "This color follows your profile and the wizard.", useEnglish: !spanish))
                                .font(.system(size: 12, weight: .regular, design: .rounded))
                                .foregroundStyle(ink.opacity(0.49))
                        }

                        if isPreview {
                            Label(BloomBoxL10n.pick("Vista de prueba: no se guardarán perfiles ni fotos.", "Preview only: no profile or photo will be saved.", useEnglish: !spanish),
                                  systemImage: "eye")
                                .font(.system(size: 12))
                                .foregroundStyle(ink.opacity(0.61))
                                .multilineTextAlignment(.center)
                        }

                        HStack(spacing: 12) {
                            Button(action: onBack) {
                                Image(systemName: "arrow.left")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(ink)
                                    .frame(width: 60, height: 56)
                                    .background(ink.opacity(0.09),
                                                in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                            Button {
                                nameFocused = false
                                onContinue()
                            } label: {
                                HStack(spacing: 8) {
                                    Text(isWizardPage
                                         ? (BloomBoxL10n.pick("Continuar", "Continue", useEnglish: !spanish))
                                         : (isEditing
                                             ? (BloomBoxL10n.pick("Guardar cambios", "Save changes", useEnglish: !spanish))
                                             : (BloomBoxL10n.pick("Crear perfil", "Create profile", useEnglish: !spanish))))
                                    Image(systemName: "arrow.right")
                                }
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(accentHex == "E5B83F" ? .black : .white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 56)
                                .background(accent, in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("bloombox.wizard.profile.continue")
                        }
                        .padding(.top, 5)
                        .padding(.bottom, 24)
                    }
                    .padding(.horizontal, 28)
                    .frame(maxWidth: 500)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// PHPicker gives photo access to an individual chosen image without requesting
/// full Photo Library permissions or touching the user's originals.
private struct BloomBoxProfilePhotoPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        var parent: BloomBoxProfilePhotoPicker
        init(_ parent: BloomBoxProfilePhotoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else { return }
            _ = provider.loadObject(ofClass: UIImage.self) { value, _ in
                guard let image = value as? UIImage else { return }
                DispatchQueue.main.async { self.parent.image = image }
            }
        }
    }
}

struct BloomBoxAddProfileFlow: View {
    @State private var name = ""
    @State private var accent = BloomBoxProfileStore.palette[0]
    @State private var photo: UIImage?
    let onCancel: () -> Void
    let onCreate: (BloomBoxUserProfile) -> Void

    var body: some View {
        BloomBoxProfileEditorView(
            name: $name, accentHex: $accent, photo: $photo,
            isPreview: false, isWizardPage: false, isEditing: false,
            onBack: onCancel,
            onContinue: {
                onCreate(BloomBoxProfileStore.add(name: name, accentHex: accent, image: photo))
            }
        )
        .preferredColorScheme(BloomBoxWizardSystemAppearance.current)
    }
}

/// Switches the active profile without replacing or deleting any guest data.
/// Secondary containers are created lazily by the launch adapter, per app.
struct BloomBoxProfileManagementView: View {
    @State private var profiles = BloomBoxProfileStore.profiles
    @State private var activeID = BloomBoxProfileStore.active.id
    @State private var creating = false
    @State private var editingProfile: BloomBoxUserProfile?
    @State private var editName = ""
    @State private var editAccent = BloomBoxProfileStore.palette[0]
    @State private var editPhoto: UIImage?
    @State private var pendingDeletion: BloomBoxUserProfile?
    @State private var introProfile: BloomBoxUserProfile?
    @State private var introSequence = 0

    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults)
    private var language = "system"
    private var spanish: Bool {
        language == "es" || (language == "system"
                            && (Locale.preferredLanguages.first ?? "en").hasPrefix("es"))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(BloomBoxL10n.pick("Tus perfiles", "Your profiles", useEnglish: !spanish))
                    .font(.system(size: 29, weight: .heavy, design: .rounded))
                Text(BloomBoxL10n.pick("El primer perfil conserva los datos actuales. Los demás tendrán su propio contenedor por app.", "Your first profile keeps existing app data. Other profiles get a separate container per app.", useEnglish: !spanish))
                    .foregroundStyle(.secondary)
                    .font(.subheadline)

                ForEach(profiles) { profile in
                    profileRow(profile)
                }

                Button { creating = true } label: {
                    Label(BloomBoxL10n.pick("Crear otro perfil", "Create another profile", useEnglish: !spanish),
                          systemImage: "person.crop.circle.badge.plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(16)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("bloombox.profiles.add")

                Text(BloomBoxL10n.pick("El perfil activo se usa al abrir apps. Si alguna sigue abierta, ciérrala antes de cambiar: no se moverán sus archivos ni se reiniciará por la fuerza.", "The active profile is used on the next app launch. Close any running apps before switching; their files won't be moved or force-closed.", useEnglish: !spanish))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .navigationTitle(BloomBoxL10n.pick("Perfiles", "Profiles", useEnglish: !spanish))
        .onAppear(perform: reload)
        .overlay(alignment: .top) {
            if let introProfile {
                BloomBoxActiveProfileIntro(profile: introProfile) {
                    self.introProfile = nil
                }
                .id(introSequence)
                .padding(.top, 10)
                .allowsHitTesting(false)
            }
        }
        .fullScreenCover(isPresented: $creating) {
            BloomBoxAddProfileFlow(onCancel: { creating = false }) { new in
                BloomBoxProfileStore.activate(new.id)
                reload()
                creating = false
                playProfileIntro(new)
            }
        }
        .fullScreenCover(item: $editingProfile) { original in
            BloomBoxProfileEditorView(
                name: $editName, accentHex: $editAccent, photo: $editPhoto,
                isPreview: false, isWizardPage: false, isEditing: true,
                onBack: { editingProfile = nil },
                onContinue: {
                    let updated = BloomBoxProfileStore.edit(
                        id: original.id, name: editName, accentHex: editAccent,
                        image: editPhoto)
                    editingProfile = nil
                    reload()
                    if let updated, updated.id == activeID {
                        playProfileIntro(updated)
                    }
                }
            )
            .preferredColorScheme(BloomBoxWizardSystemAppearance.current)
        }
        .alert(item: $pendingDeletion) { profile in
            Alert(
                title: Text(BloomBoxL10n.pick("¿Eliminar perfil?", "Delete profile?", useEnglish: !spanish)),
                message: Text(BloomBoxL10n.isBrazilianPortuguese
                    ? "O perfil “\(profile.name)” e a foto serão removidos do BloomBox. Os contêineres e os dados dos apps serão mantidos. Não é possível desfazer esta ação aqui."
                    : spanish
                    ? "Se eliminará «\(profile.name)» de BloomBox y su foto. Los contenedores y datos de sus apps NO se borrarán. Esta acción no se puede deshacer desde aquí."
                    : "«\(profile.name)» and its picture will be removed from BloomBox. Guest app containers and data will NOT be deleted. This action can't be undone here."),
                primaryButton: .destructive(
                    Text(BloomBoxL10n.pick("Eliminar perfil", "Delete profile", useEnglish: !spanish))
                ) {
                    let wasActive = BloomBoxProfileStore.active.id == profile.id
                    if BloomBoxProfileStore.delete(id: profile.id) {
                        reload()
                        if wasActive {
                            playProfileIntro(BloomBoxProfileStore.active)
                        }
                    }
                },
                secondaryButton: .cancel(Text(BloomBoxL10n.pick("Cancelar", "Cancel", useEnglish: !spanish)))
            )
        }
    }

    private func profileRow(_ profile: BloomBoxUserProfile) -> some View {
        HStack(spacing: 0) {
            Button {
                if activeID != profile.id {
                    BloomBoxProfileStore.activate(profile.id)
                    reload()
                    playProfileIntro(profile)
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            } label: {
                HStack(spacing: 15) {
                    BloomBoxProfileAvatar(profile: profile, size: 62)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(profile.id == BloomBoxUserProfile.primaryID
                             ? (BloomBoxL10n.pick("Contenedores originales", "Original containers", useEnglish: !spanish))
                             : (BloomBoxL10n.pick("Contenedores separados", "Separate containers", useEnglish: !spanish)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 5)
                    Image(systemName: activeID == profile.id
                          ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(BloomBoxWizardPalette.color(profile.accentHex))
                }
                .contentShape(Rectangle())
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bloombox.profiles.select.\(profile.id)")

            Menu {
                Button {
                    beginEditing(profile)
                } label: {
                    Label(BloomBoxL10n.pick("Editar perfil", "Edit profile", useEnglish: !spanish), systemImage: "pencil")
                }
                if profile.id != BloomBoxUserProfile.primaryID {
                    Button(role: .destructive) {
                        pendingDeletion = profile
                    } label: {
                        Label(BloomBoxL10n.pick("Eliminar perfil", "Delete profile", useEnglish: !spanish),
                              systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 43, height: 62)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(BloomBoxL10n.isBrazilianPortuguese ? "Opções de \(profile.name)" : spanish ? "Opciones de \(profile.name)" : "Options for \(profile.name)")
            .accessibilityIdentifier("bloombox.profiles.options.\(profile.id)")
        }
        .padding(14)
        .background(Color.secondary.opacity(activeID == profile.id ? 0.13 : 0.06),
                    in: RoundedRectangle(cornerRadius: 24))
    }

    private func beginEditing(_ profile: BloomBoxUserProfile) {
        editName = profile.name
        editAccent = profile.accentHex
        editPhoto = BloomBoxProfileStore.photo(for: profile)
        editingProfile = profile
    }

    private func playProfileIntro(_ profile: BloomBoxUserProfile) {
        introProfile = profile
        introSequence += 1
    }

    private func reload() {
        profiles = BloomBoxProfileStore.profiles
        activeID = BloomBoxProfileStore.active.id
    }
}


/// Last onboarding page: choose the actual first-run experience.
/// Hybrid is recommended for new profiles and works without an attached controller.
struct BloomBoxWizardLauncherChoiceView: View {
    @Binding var selection: String
    @Binding var autoGameBox: Bool
    let accentHex: String
    let onBack: () -> Void
    let onFinish: () -> Void

    @Environment(\.colorScheme) private var scheme
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults)
    private var language = "system"

    private var english: Bool {
        language == "en" || (language == "system" &&
            (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("en"))
    }
    private var tint: Color { BloomBoxWizardPalette.color(accentHex) }
    private var ink: Color {
        scheme == .dark ? .white : Color(red: 0.14, green: 0.13, blue: 0.22)
    }

    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.042, green: 0.045, blue: 0.063) :
             Color(red: 0.977, green: 0.973, blue: 0.985))
                .ignoresSafeArea()
            RadialGradient(colors: [tint.opacity(0.16), .clear],
                           center: .topLeading, startRadius: 12, endRadius: 620)
                .ignoresSafeArea()
            BloomBoxWizardAmbientSymbols(isDark: scheme == .dark, accentHex: accentHex)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            ScrollView {
                VStack(alignment: .leading, spacing: 21) {
                    HStack {
                        Label(BloomBoxL10n.pick("TU EXPERIENCIA", "YOUR EXPERIENCE", useEnglish: english), systemImage: "gamecontroller.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(tint)
                        Spacer()
                        Text("09 / 09").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Text(BloomBoxL10n.pick("¿Cómo quieres usar BloomBox?", "How do you want to use BloomBox?", useEnglish: english))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(BloomBoxL10n.pick("Puedes cambiarlo cuando quieras. Tus apps y perfiles se conservan.", "You can change this at any time. Your apps and profiles stay intact.", useEnglish: english))
                        .font(.subheadline)
                        .foregroundStyle(ink.opacity(0.68))

                    option("minimal", symbol: "rectangle.grid.1x2",
                           title: "Minimal", englishTitle: "Minimal",
                           detail: "Escritorio compacto con tus apps, noticias y recomendaciones.",
                           englishDetail: "Compact Home with apps, news and recommendations.", recommended: true)
                    option("ios", symbol: "square.grid.3x3.fill",
                           title: "iOS Home", englishTitle: "iOS Home",
                           detail: "Escritorio, widgets y Dock.",
                           englishDetail: "Home Screen, widgets and Dock.")
                    if selection == "ios" {
                        Toggle(BloomBoxL10n.pick("Abrir juegos compatibles en GameBox", "Open compatible games in GameBox", useEnglish: english),
                               isOn: $autoGameBox)
                            .font(.subheadline.weight(.medium))
                            .tint(tint)
                            .foregroundStyle(ink)
                            .padding(15)
                            .background(ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                    }
                    option("gamebox", symbol: "gamecontroller.fill",
                           title: "GameBox", englishTitle: "GameBox",
                           detail: "Inicia directamente en tu biblioteca de juegos.",
                           englishDetail: "Start directly in your game library.")

                    HStack(spacing: 12) {
                        Button(action: onBack) {
                            Label(BloomBoxL10n.pick("Atrás", "Back", useEnglish: english), systemImage: "chevron.left")
                                .frame(maxWidth: .infinity)
                                .frame(height: 53)
                                .background(ink.opacity(0.09),
                                            in: RoundedRectangle(cornerRadius: 17))
                        }
                        Button(action: onFinish) {
                            HStack {
                                Text(BloomBoxL10n.pick("Iniciar BloomBox", "Start BloomBox", useEnglish: english))
                                Image(systemName: "arrow.right")
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 53)
                            .foregroundStyle(BloomBoxProfileTheme.ink(for: accentHex))
                            .background(tint, in: RoundedRectangle(cornerRadius: 17))
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(ink)
                    .padding(.top, 8)
                }
                .padding(.horizontal, 22)
                .padding(.top, 44)
                .padding(.bottom, 36)
            }
        }
        .accessibilityIdentifier("bloombox.wizard.launcher")
    }

    private func option(_ id: String, symbol: String, title: String,
                        englishTitle: String, detail: String, englishDetail: String,
                        recommended: Bool = false) -> some View {
        let chosen = selection == id
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { selection = id }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 53, height: 53)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(english ? englishTitle : title)
                            .font(.headline)
                        if recommended {
                            Text(BloomBoxL10n.pick("RECOMENDADO", "RECOMMENDED", useEnglish: english))
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(BloomBoxProfileTheme.ink(for: accentHex))
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(tint, in: Capsule())
                        }
                    }
                    Text(BloomBoxL10n.pick(detail, englishDetail, useEnglish: english))
                        .font(.caption)
                        .foregroundStyle(ink.opacity(0.69))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? tint : ink.opacity(0.40))
                    .font(.title3)
            }
            .foregroundStyle(ink)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(chosen ? 0.14 : 0.055),
                        in: RoundedRectangle(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(chosen ? tint.opacity(0.80) : ink.opacity(0.11),
                                  lineWidth: chosen ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("bloombox.wizard.launcher." + id)
    }
}
